// SPDX-FileCopyrightText: 2026 MoonTelemetry contributors
// SPDX-License-Identifier: Apache-2.0

///|
#derive(Eq, Debug)
pub(all) enum Signal {
  Logs
  Metrics
  Traces
}

///|
pub fn Signal::path(self : Signal) -> String {
  match self {
    Logs => "/v1/logs"
    Metrics => "/v1/metrics"
    Traces => "/v1/traces"
  }
}

///|
pub fn signal_from_name(name : String) -> Signal? {
  match name {
    "logs" => Some(Logs)
    "metrics" => Some(Metrics)
    "traces" => Some(Traces)
    _ => None
  }
}

///|
pub(all) enum Envelope {
  Future(Signal, Bytes, Json)
  Logs(@logs.ExportLogsServiceRequest)
  Metrics(@metrics.ExportMetricsServiceRequest)
  Traces(@traces.ExportTraceServiceRequest)
}

///|
pub fn Envelope::signal(self : Envelope) -> Signal {
  match self {
    Future(signal, _, _) => signal
    Logs(_) => Logs
    Metrics(_) => Metrics
    Traces(_) => Traces
  }
}

///|
pub fn Envelope::to_json(self : Envelope) -> Json raise DataError {
  if self is Future(_, _, j) {
    return j
  }
  let json = match self {
    Future(_, _, j) => j
    Logs(x) => x.to_json()
    Metrics(x) => x.to_json()
    Traces(x) => x.to_json()
  }
  otlp_json_out(ids(json, false))
}

///|
pub fn Envelope::count(self : Envelope) -> Int32 {
  match self {
    Future(_, _, j) => count_records(j)
    Logs(x) =>
      x.resource_logs.fold(init=0, (n, r) => {
        n + r.scope_logs.fold(init=0, (n, s) => n + s.log_records.length())
      })
    Traces(x) =>
      x.resource_spans.fold(init=0, (n, r) => {
        n + r.scope_spans.fold(init=0, (n, s) => n + s.spans.length())
      })
    Metrics(x) => {
      let mut count = 0
      for resource in x.resource_metrics {
        for scope in resource.scope_metrics {
          for metric in scope.metrics {
            count += match metric.data {
              Gauge(points) => points.data_points.length()
              Sum(points) => points.data_points.length()
              Histogram(points) => points.data_points.length()
              ExponentialHistogram(points) => points.data_points.length()
              Summary(points) => points.data_points.length()
              NotSet => 0
            }
          }
        }
      }
      count
    }
  }
}

///|
#derive(Debug)
pub(all) suberror DataError {
  Invalid(String)
}

///|
pub fn from_json(
  signal : Signal,
  json : Json,
  limits~ : Limits = Limits::default(),
) -> Envelope raise {
  validate_json_shape(json, [0, 0], 0, limits)
  decode(signal, json_to_wire(json, root_kind(signal), 0), json=false, limits~)
}

///|
pub fn decode(
  signal : Signal,
  body : Bytes,
  json~ : Bool,
  limits~ : Limits = Limits::default(),
) -> Envelope raise {
  if json {
    let text = @utf8.decode(body)
    validate_json_text(text, limits)
    return from_json(
      signal,
      @json.parse(text, reject_duplicate_keys=true, preserve_number_repr=true),
      limits~,
    )
  }
  validate_wire(body)
  let metadata = [0, 0]
  let body = normalize_wire(body, root_kind(signal), 0, metadata, limits~)
  validate_message(
    body,
    0,
    body.length(),
    root_kind(signal),
    0,
    [0, 0],
    limits~,
  )
  if metadata[1] > 0 {
    return Future(signal, body, wire_json(body, root_kind(signal)))
  }
  let reader = @protobuf.BytesReader::from_bytes(body)
  let result = match signal {
    Logs => Envelope::Logs(@protobuf.Read::read(reader))
    Metrics => Envelope::Metrics(@protobuf.Read::read(reader))
    Traces => Envelope::Traces(@protobuf.Read::read(reader))
  }
  validate_ids(result.to_json())
  result
}

///|
pub fn Envelope::encode(self : Envelope, json~ : Bool) -> Bytes raise {
  if self is Future(_, bytes, j) {
    return if json { @utf8.encode(j.stringify()) } else { bytes }
  }
  if json {
    return @utf8.encode(self.to_json().stringify())
  }
  // The pinned generated Metric Sized implementation measures signed zigzag
  // fields as plain int32. Reuse the canonical field adapter for metric wire
  // output so nested lengths remain correct for negative offsets/scales.
  if self is Metrics(_) {
    return json_to_wire(self.to_json(), "Metrics", 0)
  }
  let buffer = @buffer.Buffer()
  match self {
    Future(_, _, _) => ()
    Logs(x) => x.write(buffer)
    Metrics(x) => x.write(buffer)
    Traces(x) => x.write(buffer)
  }
  buffer.to_bytes()
}

///|
fn hex_value(c : UInt16) -> Int32 raise DataError {
  match c {
    '0'..<='9' => c.to_int() - 48
    'a'..<='f' => c.to_int() - 87
    'A'..<='F' => c.to_int() - 55
    _ => raise Invalid("invalid hexadecimal ID")
  }
}

///|
fn id_size(key : String) -> Int32 {
  match key {
    "traceId" => 16
    "spanId" | "parentSpanId" => 8
    _ => 0
  }
}

///|
fn ids(j : Json, inbound : Bool) -> Json raise DataError {
  match j {
    Object(m) => {
      let out = Map([])
      for key, v in m {
        out[key] = if id_size(key) > 0 && v is String(s) {
          if s.is_empty() {
            v
          } else if inbound {
            guard s.length() == id_size(key) * 2 else {
              raise Invalid("invalid ID length: " + key)
            }
            let bytes = Bytes::from_array(
              Array::makei(id_size(key), i => {
                ((hex_value(s[i * 2]) << 4) + hex_value(s[i * 2 + 1])).to_byte()
              }),
            )
            Json::string(@protobuf.base64_encode(bytes))
          } else {
            let bytes = @protobuf.base64_decode(s) catch {
              _ => raise Invalid("invalid base64 ID")
            }
            guard bytes.length() == id_size(key) else {
              raise Invalid("invalid ID length: " + key)
            }
            let digits = "0123456789abcdef"
            let out = StringBuilder()
            for b in bytes {
              out.write_char(digits.get_char(b.to_int() >> 4).unwrap())
              out.write_char(digits.get_char(b.to_int() & 15).unwrap())
            }
            Json::string(out.to_string())
          }
        } else {
          ids(v, inbound)
        }
      }
      Json::object(out)
    }
    Array(a) => Json::array(a.map(v => ids(v, inbound)))
    _ => j
  }
}

///|
fn validate_ids(j : Json) -> Unit raise {
  let _ = ids(j, true)
}
