// SPDX-FileCopyrightText: 2026 MoonTelemetry contributors
// SPDX-License-Identifier: Apache-2.0

///|
#derive(Debug)
pub(all) suberror RequestError {
  TooLarge
  BadEncoding
}

///|
pub fn route(path : String) -> @data.Signal? {
  match path {
    "/v1/logs" => Some(Logs)
    "/v1/metrics" => Some(Metrics)
    "/v1/traces" => Some(Traces)
    _ => None
  }
}

///|
pub fn json_encoding(content_type : String) -> Bool? {
  match
    content_type.split(";").next().unwrap_or("").trim().to_owned().to_lower() {
    "application/json" => Some(true)
    "application/x-protobuf" => Some(false)
    _ => None
  }
}

///|
pub async fn read_body(
  reader : &@io.Reader,
  limit : Int32,
  idle_timeout_ms~ : Int32 = 10000,
) -> Bytes {
  read_reserved(reader, limit, idle_timeout_ms, _ => ())
}

///|
async fn read_reserved(
  reader : &@io.Reader,
  limit : Int32,
  idle_timeout_ms : Int32,
  reserve : (Int32) -> Unit raise,
) -> Bytes {
  collect_body(
    async fn(n) { reader.read_some(max_len=n) },
    limit,
    idle_timeout_ms,
    reserve,
  )
}

///|
async fn collect_body(
  next : async (Int32) -> Bytes?,
  limit : Int32,
  idle_timeout_ms : Int32,
  reserve : (Int32) -> Unit raise,
) -> Bytes {
  let b = @buffer.Buffer()
  for ;; {
    let chunk_limit = (limit - b.length() + 1).min(8192)
    reserve(b.length() + chunk_limit)
    match
      @async.with_timeout(idle_timeout_ms, async fn() { next(chunk_limit) }) {
      None => break
      Some(chunk) => {
        if chunk.length() > limit - b.length() {
          raise TooLarge
        }
        b.write_bytesview(chunk[:])
      }
    }
  }
  b.to_bytes()
}

///|
pub async fn decompress(body : Bytes, limit : Int32) -> Bytes {
  decompress_reserved(body, limit, _ => ())
}

///|
async fn decompress_reserved(
  body : Bytes,
  limit : Int32,
  reserve : (Int32) -> Unit raise,
) -> Bytes {
  let source = @io.MemoryReader(async fn(w) { w.write(body) })
  defer source.close()
  let replays : Array[@io.MemoryReader] = []
  defer (for reader in replays {
    reader.close()
  })
  let mut input : &@io.Reader = source
  let output = @buffer.Buffer()
  for _ in 0..<16 {
    let decoder = @gzip.Decoder(input)
    let expanded = read_reserved(decoder, limit - output.length(), 10000, target => {
      reserve(output.length() + target)
    })
    output.write_bytesview(expanded[:])
    match input.read_some(max_len=1) {
      None => return output.to_bytes()
      Some(first) => {
        let previous = input
        let replay = @io.MemoryReader(async fn(w) {
          w.write(first)
          w.write_reader(previous)
        })
        replays.push(replay)
        input = replay
      }
    }
  }
  raise BadEncoding
}

///|
async fn respond(
  conn : Wire,
  code : Int32,
  body : Bytes,
  json : Bool,
  close~ : Bool = false,
  allowed? : String,
) -> Unit {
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
  headers[@http.CaseInsensitiveString("Date")] = @httpdate.format(
    @env.now().reinterpret_as_int64(),
  )
  if code == 401 {
    headers[@http.CaseInsensitiveString("WWW-Authenticate")] = "Bearer"
  }
  if allowed is Some(methods) {
    headers[@http.CaseInsensitiveString("Allow")] = methods
  }
  if close {
    headers[@http.CaseInsensitiveString("Connection")] = "close"
  }
  let reason = if code == 200 { "OK" } else { "Request failed" }
  let head = StringBuilder()
  head.write_string(
    "HTTP/1.1 \{code} \{reason}\r\nContent-Length: \{body.length()}\r\n",
  )
  for name, value in headers {
    head.write_string("\{name.to_string()}: \{value}\r\n")
  }
  head.write_string("\r\n")
  conn.conn.write(head.to_string())
  if !conn.head {
    conn.conn.write(body)
  }
  conn.conn.flush()
}

///|
async fn send_failure(
  conn : Wire,
  code : Int32,
  message : String,
  json : Bool,
  attempt : RequestAttempt,
  allowed? : String,
) -> Unit {
  attempt.finish(code)
  let status = match code {
    400 => 3
    401 => 16
    403 => 7
    404 => 5
    405 | 415 | 417 => 12
    408 => 4
    413 | 431 => 8
    500 => 13
    503 => 14
    _ => 2
  }
  let b = @buffer.Buffer()
  @protobuf.write_uint32(b, 8U)
  @protobuf.write_int32(b, status)
  @protobuf.write_uint32(b, 18U)
  @protobuf.write_string(b, message)
  let body = if json {
    let j : Json = {
      "code": Json::number(status.to_double()),
      "message": Json::string(message),
    }
    @utf8.encode(j.stringify())
  } else {
    b.to_bytes()
  }
  respond(conn, code, body, json, close=true, allowed?)
  conn.close()
}

///|
async fn handle(
  conn : Wire,
  peer : @socket.Addr,
  cfg : @config.ReceiverSpec,
  policy : AccessPolicy,
  admit_ingest : () -> Bool,
  consume : (@data.Envelope) -> Int32 raise,
  health : () -> Json,
  budget : @component.MemoryBudget,
  requests : @component.MemoryBudget,
  limits : @data.Limits,
  attempt : RequestAttempt,
) -> Unit {
  let stats = attempt.stats
  let memory = RequestMemory::{ global: budget, requests, held: 0L, }
  defer memory.release()
  let failure = async fn(conn, code, message, json) {
    // A peer can observe the status line before the rest of the reply is written.
    memory.release()
    send_failure(conn, code, message, json, attempt)
  }
  let request = @async.with_timeout(cfg.header_timeout_ms, async fn() {
    conn.read_request()
  }) catch {
    HeadLimit => {
      failure(conn, 431, "request headers too large", true)
      return
    }
    InvalidHead => {
      failure(conn, 400, "invalid request framing", true)
      return
    }
    TooLarge => {
      failure(conn, 413, "request body too large", true)
      return
    }
    @async.TimeoutError => {
      @async.with_timeout(250, async fn() {
        failure(conn, 408, "request header timeout", true)
      }) catch {
        _ => ()
      }
      return
    }
    error => raise error
  }
  attempt.count()
  let wants_close = request.headers
    .get(@http.CaseInsensitiveString("Connection"))
    .unwrap_or("")
    .to_lower()
    .split(",")
    .any(item => item.trim() == "close")
  let health_request = ["/health", "/health/live", "/health/ready"].contains(
    request.path,
  )
  if health_request {
    stats.health_requests += 1L
  }
  let error_json = if route(request.path) is Some(_) {
    json_encoding(
      request.headers
      .get(@http.CaseInsensitiveString("Content-Type"))
      .unwrap_or(""),
    ).unwrap_or(true)
  } else {
    true
  }
  if !policy.allows(peer, health=health_request) {
    trace_denial(cfg, stats, peer, 403, health=health_request)
    failure(conn, 403, "source not allowed", error_json)
    return
  }
  if health_request {
    if !cfg.health_enabled {
      failure(conn, 404, "not found", true)
      return
    }
    if !cfg.health_token.is_empty() {
      let supplied = request.headers
        .get(@http.CaseInsensitiveString("Authorization"))
        .unwrap_or("")
      if !bearer_matches(supplied, cfg.health_token) {
        trace_denial(cfg, stats, peer, 401, health=true)
        failure(conn, 401, "authentication required", true)
        return
      }
    }
    if request.meth != "GET" {
      send_failure(conn, 405, "GET required", true, attempt, allowed="GET")
      return
    }
    let snapshot = health()
    let ready = snapshot is Object(fields) &&
      fields.get("status") == Some(Json::string("ready"))
    let code = if request.path == "/health/ready" && !ready { 503 } else { 200 }
    // Return probe capacity immediately when a reserve is configured.
    let close = cfg.health_connection_reserve > 0 ||
      conn.left > 0 ||
      conn.chunks ||
      wants_close
    respond(conn, code, @utf8.encode(snapshot.stringify()), true, close~)
    attempt.finish(code)
    if code == 200 {
      stats.health_successes += 1L
    }
    if close {
      conn.close()
    }
    return
  }
  let signal = match route(request.path) {
    Some(s) => s
    None => {
      failure(conn, 404, "unknown endpoint", true)
      return
    }
  }
  if !cfg.auth_token.is_empty() &&
    !bearer_matches(
      request.headers
      .get(@http.CaseInsensitiveString("Authorization"))
      .unwrap_or(""),
      cfg.auth_token,
    ) {
    trace_denial(cfg, stats, peer, 401, health=false)
    failure(conn, 401, "authentication required", error_json)
    return
  }
  let content_type = request.headers
    .get(@http.CaseInsensitiveString("Content-Type"))
    .unwrap_or("")
  if request.meth != "POST" {
    send_failure(
      conn,
      405,
      "POST required",
      error_json,
      attempt,
      allowed="POST",
    )
    return
  }
  let json = match json_encoding(content_type) {
    Some(b) => b
    None => {
      failure(conn, 415, "unsupported content type", true)
      return
    }
  }
  let encoding = request.headers
    .get(@http.CaseInsensitiveString("Content-Encoding"))
    .unwrap_or("identity")
    .to_lower()
  if encoding != "identity" && encoding != "gzip" {
    failure(conn, 415, "unsupported content encoding", json)
    return
  }
  if !admit_ingest() {
    failure(conn, 503, "ingest connection limit reached", json)
    return
  }
  if request.headers.get(@http.CaseInsensitiveString("Expect"))
    is Some(expectation) {
    if expectation.trim().to_owned().to_lower() != "100-continue" {
      failure(conn, 417, "unsupported expectation", json)
      return
    }
    if conn.left <= cfg.max_body_bytes {
      conn.conn.write("HTTP/1.1 100 Continue\r\n\r\n")
      conn.conn.flush()
    }
  }
  if conn.left > cfg.max_body_bytes {
    failure(conn, 413, "request body too large", json)
    return
  }
  // Charge each phase before growth rather than reserving the maximum body.
  let raw_capacity = [0]
  let expanded_capacity = [0]
  let body = try {
    let bytes = collect_body(
      async fn(n) { conn.read_part(n) },
      cfg.max_body_bytes,
      cfg.body_idle_timeout_ms,
      target => reserve_growth(memory, raw_capacity, target),
    )
    if encoding == "gzip" {
      decompress_reserved(bytes, cfg.max_body_bytes, target => {
        reserve_growth(memory, expanded_capacity, target)
      })
    } else {
      bytes
    }
  } catch {
    RequestBudgetExhausted => {
      failure(conn, 503, "request memory budget exhausted", json)
      return
    }
    GlobalBudgetExhausted => {
      failure(conn, 503, "global memory budget exhausted", json)
      return
    }
    @async.TimeoutError => {
      failure(conn, 408, "request body idle timeout", json)
      return
    }
    TooLarge => {
      failure(conn, 413, "request body too large", json)
      return
    }
    _ => {
      failure(conn, 400, "invalid request body or gzip stream", json)
      return
    }
  }
  memory.reserve(body.length().to_int64() * 3L) catch {
    _ => {
      failure(conn, 503, "parsing memory budget exhausted", json)
      return
    }
  }
  // Give health probes a scheduling point around large synchronous decodes.
  if body.length() >= 262144 {
    @async.pause()
  }
  let started = @async.now()
  let input = @data.decode(signal, body, json~, limits~) catch {
    _ => {
      failure(conn, 400, "invalid OTLP payload", json)
      return
    }
  }
  if @async.now() - started > cfg.processing_timeout_ms.to_int64() {
    failure(conn, 503, "parsing time budget exceeded", json)
    return
  }
  if body.length() >= 262144 {
    @async.pause()
  }
  let rejected = consume(input) catch {
    @component.NotConfigured => {
      failure(conn, 404, "signal pipeline not configured", json)
      return
    }
    @component.Backpressure(_) | @component.Stopped => {
      failure(conn, 503, "collector busy or draining", json)
      return
    }
    _ => {
      failure(conn, 500, "pipeline failed", json)
      return
    }
  }
  memory.release()
  respond(
    conn,
    200,
    @data.response(
      signal,
      rejected~,
      message=if rejected > 0 {
        "filtered by configured processors"
      } else {
        ""
      },
      json~,
    ),
    json,
    close=wants_close,
  )
  attempt.finish(200)
  if wants_close {
    conn.close()
  }
}

///|
pub async fn serve(
  server : @http.Server,
  cfg : @config.ReceiverSpec,
  consume : (@data.Envelope) -> Int32 raise,
  health~ : () -> Json = () => ({ "status": "ready" } : Json),
  budget~ : @component.MemoryBudget = @component.MemoryBudget::new(1073741824L),
  requests~ : @component.MemoryBudget = @component.MemoryBudget::new(268435456L),
  limits~ : @data.Limits = @data.Limits::default(),
  stats~ : ReceiverStats = ReceiverStats::new(),
) -> Unit {
  let policy = AccessPolicy::new(cfg)
  let permits = @async.Semaphore(
    cfg.max_connections + cfg.health_connection_reserve,
  )
  let ingest_permits = @async.Semaphore(cfg.max_connections)
  @async.with_task_group(async fn(group) {
    for ;; {
      permits.acquire()
      // The second return value is the remote peer. In async 0.22.5 the
      // wrapped TCP address on an accepted connection is the local listener.
      let (stream, peer) = {
        errdefer permits.release()
        server.accept()
      }
      group.spawn_bg(async fn() {
        let mut ingest_slot = false
        fn admit_ingest() {
          if !ingest_slot {
            ingest_slot = ingest_permits.try_acquire()
          }
          ingest_slot
        }
        stats.connections += 1
        defer {
          stats.connections -= 1
        }
        defer permits.release()
        defer (if ingest_slot { ingest_permits.release() })
        defer stream.close()
        stream.enter_passthrough_mode()
        let conn : Wire = {
          conn: stream,
          block: b"",
          pos: 0,
          left: 0,
          chunks: false,
          ended: false,
          head: false,
        }
        while !conn.ended {
          let attempt : RequestAttempt = {
            stats,
            counted: false,
            finished: false,
          }
          @async.with_timeout(cfg.timeout_ms, async fn() {
            handle(
              conn, peer, cfg, policy, admit_ingest, consume, health, budget, requests,
              limits, attempt,
            )
          }) catch {
            @async.TimeoutError => {
              attempt.finish(408)
              break
            }
            _ => break
          }
        }
      })
    }
  })
}
