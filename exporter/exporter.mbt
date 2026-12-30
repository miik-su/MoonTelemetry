// SPDX-FileCopyrightText: 2026 MoonTelemetry contributors
// SPDX-License-Identifier: Apache-2.0

///|
pub struct Destination {
  spec : @config.ExporterSpec
  lock : @async.Mutex
  mut client : @http.Client?
  priv ca_file : String?
  mut closed : Bool
  max_response_bytes : Int32
  total_timeout_ms : Int32
  max_retry_delay_ms : Int32
  budget : @component.MemoryBudget?
  id : String
  mut successes : Int64
  mut failures : Int64
  mut retries : Int64
  mut rejected : Int64
  mut last_error : String
  mut last_failure_ms : Int64
  mut current_error : String
  priv mut send_calls : Int64
  priv mut active_sends : Int32
  priv mut total_send_ms : Int64
  priv mut last_send_ms : Int64
  priv mut max_send_ms : Int64
}

///|
pub fn Destination::new(
  spec : @config.ExporterSpec,
  max_response_bytes~ : Int32 = 4194304,
  budget? : @component.MemoryBudget,
  ca_file? : String,
  id~ : String = "",
  total_timeout_ms~ : Int32 = 30000,
  max_retry_delay_ms~ : Int32 = 10000,
) -> Destination {
  {
    spec,
    lock: @async.Mutex(),
    client: None,
    ca_file,
    closed: false,
    max_response_bytes,
    total_timeout_ms: total_timeout_ms.max(1),
    max_retry_delay_ms: max_retry_delay_ms.max(1),
    budget,
    id,
    successes: 0L,
    failures: 0L,
    retries: 0L,
    rejected: 0L,
    last_error: "",
    last_failure_ms: 0L,
    current_error: "",
    send_calls: 0L,
    active_sends: 0,
    total_send_ms: 0L,
    last_send_ms: 0L,
    max_send_ms: 0L,
  }
}

///|
pub fn retryable(code : Int32) -> Bool {
  code == 429 || code == 502 || code == 503 || code == 504
}

///|
pub fn retry_delay(attempt : Int32) -> Int32 {
  100 * (1 << attempt.max(0).min(6))
}

///|
#derive(Debug)
pub(all) suberror ExportError {
  Permanent(Int32)
  Transient(Int32)
  InvalidResponse
}

///|
pub async fn read_bounded(reader : &@io.Reader, max_bytes : Int32) -> Bytes {
  let out = @buffer.Buffer()
  for ;; {
    match reader.read_some(max_len=(max_bytes - out.length() + 1).min(8192)) {
      None => break
      Some(chunk) => {
        if chunk.length() > max_bytes - out.length() {
          raise InvalidResponse
        }
        out.write_bytesview(chunk[:])
      }
    }
  }
  out.to_bytes()
}

///|
// The pinned HTTP client allocates wire metadata before exposing the parsed
// response. These are post-parse acceptance limits, not wire allocation caps.
fn response_metadata_ok(reason : String, headers : @http.Headers) -> Bool {
  if reason.length() > 8192 || headers.length() > 100 {
    return false
  }
  let mut total = @utf8.encode(reason).length()
  if total > 8192 {
    return false
  }
  for name, value in headers {
    let name = name.0
    if name.length() > 8192 || value.length() > 8192 {
      return false
    }
    let size = @utf8.encode(name).length() + @utf8.encode(value).length() + 4
    if size > 8192 || size > 32768 - total {
      return false
    }
    total += size
  }
  true
}

///|
fn validate_response_metadata(response : @http.Response) -> Unit raise {
  // Cookies are not part of the OTLP export contract. Do not accept them.
  if !response.cookies.is_empty() ||
    !response_metadata_ok(response.reason, response.headers) {
    raise InvalidResponse
  }
}

///|
async fn send_once(
  destination : Destination,
  endpoint : String,
  input : @data.Envelope,
  body : Bytes,
  json : Bool,
  timeout_ms : Int32,
  retry : Bool,
) -> Int32 {
  @async.with_timeout(timeout_ms, async fn() {
    let parsed = @config.endpoint(endpoint)
    let client = match destination.client {
      Some(client) => client
      None => {
        let client = match destination.ca_file {
          None => @http.Client(parsed.origin)
          Some(path) => {
            guard parsed.origin.has_prefix("https://") else {
              raise @component.Configuration("custom roots require HTTPS")
            }
            @http.Client(parsed.origin, trust=CustomPemFile(path))
          }
        }
        destination.client = Some(client)
        client
      }
    }
    let headers = Map::from_array([
      (
        @http.CaseInsensitiveString("Content-Type"),
        if json {
          "application/json"
        } else {
          "application/x-protobuf"
        },
      ),
    ])
    if retry {
      destination.retries += 1L
    }
    let response = client.post(
      parsed.base_path + input.signal().path(),
      body,
      extra_headers=headers,
    )
    validate_response_metadata(response)
    if response.code != 200 {
      if retryable(response.code) {
        let delay = retry_after(
          response.headers
          .get(@http.CaseInsensitiveString("Retry-After"))
          .unwrap_or(""),
        )
        raise Transient(delay)
      } else {
        raise Permanent(response.code)
      }
    }
    let media = response.headers
      .get(@http.CaseInsensitiveString("Content-Type"))
      .unwrap_or("")
      .split(";")
      .next()
      .unwrap_or("")
      .trim()
      .to_owned()
      .to_lower()
    if media !=
      (if json { "application/json" } else { "application/x-protobuf" }) {
      raise InvalidResponse
    }
    let bytes = read_bounded(client, destination.max_response_bytes)
    if !response_metadata_ok("", client.trailer()) {
      raise InvalidResponse
    }
    let n = @data.rejected(input.signal(), bytes, json~) catch {
      _ => raise InvalidResponse
    }
    if n > input.count().to_int64() {
      raise InvalidResponse
    }
    if response.headers
      .get(@http.CaseInsensitiveString("Connection"))
      .unwrap_or("")
      .to_lower() ==
      "close" {
      destination.reset_client()
    }
    n.to_int()
  })
}

///|
// Return rejected item count. Successful partial responses are never retried.
pub async fn Destination::send(
  self : Destination,
  input : @data.Envelope,
) -> Int32 {
  let started = @async.now()
  self.send_calls += 1L
  self.active_sends += 1
  defer {
    let elapsed = (@async.now() - started).max(0L)
    self.active_sends -= 1
    self.last_send_ms = elapsed
    self.total_send_ms += elapsed
    self.max_send_ms = self.max_send_ms.max(elapsed)
  }
  let deadline = @async.now() + self.total_timeout_ms.to_int64()
  @async.with_timeout(self.total_timeout_ms, async fn() {
    self.send_serialized(input, deadline)
  }) catch {
    @async.TimeoutError => {
      self.failures += 1L
      self.rejected += input.count().to_int64()
      self.last_error = "export_total_timeout"
      self.last_failure_ms = @env.now().reinterpret_as_int64()
      input.count()
    }
    error => raise error
  }
}

///|
async fn Destination::send_serialized(
  self : Destination,
  input : @data.Envelope,
  deadline : Int64,
) -> Int32 {
  self.lock.acquire()
  defer self.lock.release()
  errdefer self.reset_client()
  if self.closed {
    raise Permanent(503)
  }
  self.current_error = ""
  let wire = input.wire_size()
  let charge = wire +
    (if self.spec is Otlp(..) {
      self.max_response_bytes.to_int64()
    } else {
      0L
    })
  let reservation = OutputReservation::{ budget: self.budget, held: 0L, }
  defer reservation.release()
  if !reservation.reserve(charge) {
    self.failures += 1L
    self.rejected += input.count().to_int64()
    self.last_error = "global_export_budget_exhausted"
    self.last_failure_ms = @env.now().reinterpret_as_int64()
    return input.count()
  }
  let rejected = {
    errdefer (if !@async.is_being_cancelled() {
      self.failures += 1L
      self.rejected += input.count().to_int64()
      self.last_error = match self.spec {
        File(_) | RotatingFile(..) => "file_io_error"
        Plugin(_) => "plugin_error"
        _ => "export_io_error"
      }
      self.last_failure_ms = @env.now().reinterpret_as_int64()
    })
    let body = self.prepare_body(input, wire, reservation)
    if !self.current_error.is_empty() {
      input.count()
    } else {
      self.send_locked(input, body, deadline) catch {
        UnsafeFilePermissions => {
          self.current_error = "file_permissions_private_required"
          input.count()
        }
        UnsafeFileLinks => {
          self.current_error = "file_single_link_required"
          input.count()
        }
        UnsafeFileSlot => {
          self.current_error = "file_regular_required"
          input.count()
        }
        error => raise error
      }
    }
  }
  let invalid_count = rejected < 0 || rejected > input.count()
  let rejected = if invalid_count {
    self.current_error = "invalid_rejected_count"
    input.count()
  } else {
    rejected
  }
  self.rejected += rejected.to_int64()
  if rejected > 0 || invalid_count {
    self.failures += 1L
    self.last_error = if self.current_error.is_empty() {
      "remote_partial_rejection"
    } else {
      self.current_error
    }
    self.last_failure_ms = @env.now().reinterpret_as_int64()
  } else {
    self.successes += 1L
  }
  rejected
}

///|
async fn Destination::send_locked(
  self : Destination,
  input : @data.Envelope,
  body : Bytes,
  deadline : Int64,
) -> Int32 {
  match self.spec {
    Plugin(destination) => destination.send(input)
    Debug(detailed~) => {
      if detailed {
        println(@utf8.decode_lossy(body))
      } else {
        println("\{input.signal().path()} records=\{input.count()}")
      }
      0
    }
    File(path) => {
      append_private(path, body)
      0
    }
    RotatingFile(path~, max_bytes~, max_files~) => {
      let size = body.length().to_int64()
      if size > max_bytes.to_int64() {
        self.current_error = "file_line_too_large"
        return input.count()
      }
      let current = if file_slot_exists(path) {
        @fs.file_size(path)
      } else {
        0L
      }
      if current > max_bytes.to_int64() - size {
        validate_file_permissions(path)
        for i in 1..<max_files {
          let archive = path + ".\{i}"
          if file_slot_exists(archive) {
            validate_file_permissions(archive)
          }
        }
        for i = max_files - 1; i >= 1; i = i - 1 {
          let old = path + ".\{i}"
          if file_slot_exists(old) {
            if i == max_files - 1 {
              @fs.remove(old)
            } else {
              @fs.rename(old, path + ".\{i+1}", replace=true)
            }
          }
        }
        if max_files == 1 {
          @fs.remove(path)
        } else {
          @fs.rename(path, path + ".1", replace=true)
        }
      }
      append_private(path, body, regular_only=true)
      0
    }
    Otlp(endpoint~, json~, timeout_ms~, retries~) =>
      for attempt = 0; ; attempt = attempt + 1 {
        let remaining = deadline - @async.now()
        if remaining <= 0 {
          self.current_error = "export_total_timeout"
          return input.count()
        }
        try {
          return send_once(
            self,
            endpoint,
            input,
            body,
            json,
            timeout_ms.min(remaining.to_int()),
            attempt > 0,
          )
        } catch {
          Permanent(code) => {
            self.current_error = "http_permanent_\{code}"
            self.reset_client()
            return input.count()
          }
          InvalidResponse => {
            self.current_error = "invalid_response"
            self.reset_client()
            return input.count()
          }
          e => {
            self.reset_client()
            if @async.is_being_cancelled() {
              raise e
            }
            // A total-budget-clipped attempt can time out just before the
            // outer timer fires. It has consumed its allowance; do not turn
            // that race into a retry-policy failure or start another attempt.
            if e is @async.TimeoutError && remaining <= timeout_ms.to_int64() {
              self.current_error = "export_total_timeout"
              return input.count()
            }
            if attempt >= retries {
              self.current_error = "retry_exhausted"
              return input.count()
            }
            let floor = match e {
              Transient(delay) => delay
              _ => 0
            }
            let jitter = match @env.rand(1) {
              Some(b) => b[0].to_int() * retry_delay(attempt) / 510
              None => 0
            }
            let delay = (retry_delay(attempt) + jitter).max(floor)
            if delay > self.max_retry_delay_ms ||
              delay.to_int64() >= deadline - @async.now() {
              self.current_error = "retry_delay_exceeds_deadline_or_policy"
              return input.count()
            }
            @async.sleep(delay)
          }
        }
      }
  }
}

///|
pub fn Destination::stats(self : Destination) -> Json {
  {
    "componentId": Json::string(self.id),
    "successfulBatches": Json::string(self.successes.to_string()),
    "failedBatches": Json::string(self.failures.to_string()),
    "retryAttempts": Json::string(self.retries.to_string()),
    "rejectedRecords": Json::string(self.rejected.to_string()),
    "lastErrorClass": Json::string(self.last_error),
    "lastFailureUnixMs": Json::string(self.last_failure_ms.to_string()),
    "sendCalls": Json::string(self.send_calls.to_string()),
    "activeSends": Json::number(self.active_sends.to_double()),
    "lastSendDurationMs": Json::string(self.last_send_ms.to_string()),
    "totalSendDurationMs": Json::string(self.total_send_ms.to_string()),
    "maxSendDurationMs": Json::string(self.max_send_ms.to_string()),
  }
}

///|
pub async fn Destination::close(self : Destination) -> Unit {
  self.lock.acquire()
  defer self.lock.release()
  if self.closed {
    return
  }
  self.closed = true
  self.reset_client()
  if self.spec is Plugin(destination) {
    destination.close()
  }
}

///|
fn Destination::reset_client(self : Destination) -> Unit {
  if self.client is Some(client) {
    client.close()
  }
  self.client = None
}

///|
pub fn retry_after(
  value : String,
  now_ms~ : Int64 = @env.now().reinterpret_as_int64(),
) -> Int32 {
  let mut seconds = 0
  if value.is_empty() {
    return 0
  }
  for c in value {
    if c < '0' || c > '9' {
      return match @httpdate.parse(value, now_ms~) {
        Some(timestamp) => (timestamp - now_ms).max(0L).min(3600000L).to_int()
        None => 0
      }
    }
    seconds = (seconds * 10 + c.to_int() - 48).min(3600)
  }
  seconds * 1000
}
