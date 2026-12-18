// SPDX-FileCopyrightText: 2026 MoonTelemetry contributors
// SPDX-License-Identifier: Apache-2.0

///|
priv struct OutputReservation {
  budget : @component.MemoryBudget?
  mut held : Int64
}

///|
fn OutputReservation::reserve(self : OutputReservation, bytes : Int64) -> Bool {
  match self.budget {
    Some(budget) if budget.reserve(bytes) => {
      self.held += bytes
      true
    }
    Some(_) => false
    None => true
  }
}

///|
fn OutputReservation::release(self : OutputReservation) -> Unit {
  if self.budget is Some(budget) {
    budget.release(self.held)
  }
}

///|
priv suberror PayloadTooLarge

///|
fn json_text_bytes(value : String, quoted : Bool, limit : Int64) -> Int64 raise {
  let mut bytes = if quoted { 2L } else { 0L }
  for c in value {
    let code = c.to_int()
    bytes += if quoted &&
      (
        c == '"' ||
        c == '\\' ||
        c == '\b' ||
        c == '\t' ||
        c == '\n' ||
        c == '\u000c' ||
        c == '\r'
      ) {
      2L
    } else if quoted && code < 0x20 {
      6L
    } else if code <= 0x7f {
      1L
    } else if code <= 0x7ff {
      2L
    } else if code <= 0xffff {
      3L
    } else {
      4L
    }
    guard bytes <= limit else { raise PayloadTooLarge }
  }
  bytes
}

///|
fn json_output_bytes(value : Json, limit : Int64) -> Int64 raise {
  guard limit >= 0L else { raise PayloadTooLarge }
  let bytes = match value {
    String(s) => json_text_bytes(s, true, limit)
    Number(n, repr~) =>
      match repr {
        Some(s) => json_text_bytes(s, false, limit)
        None =>
          if n.is_finite() {
            n.to_string().length().to_int64()
          } else {
            Json(n).stringify().length().to_int64()
          }
      }
    True | Null => 4L
    False => 5L
    Array(items) => {
      let mut bytes = 2L + (items.length() - 1).max(0).to_int64()
      for item in items {
        bytes += json_output_bytes(item, limit - bytes)
      }
      bytes
    }
    Object(fields) => {
      let mut bytes = 2L +
        fields.length().to_int64() +
        (fields.length() - 1).max(0).to_int64()
      for key, item in fields {
        bytes += json_text_bytes(key, true, limit - bytes)
        bytes += json_output_bytes(item, limit - bytes)
      }
      bytes
    }
  }
  guard bytes <= limit else { raise PayloadTooLarge }
  bytes
}

///|
fn Destination::prepare_body(
  self : Destination,
  input : @data.Envelope,
  wire : Int64,
  reservation : OutputReservation,
) -> Bytes raise {
  let file_limit : Int64? = match self.spec {
    RotatingFile(max_bytes~, ..) => Some(max_bytes.to_int64())
    _ => None
  }
  let newline = self.spec is (File(_) | RotatingFile(..))
  let json = newline ||
    self.spec is (Debug(detailed=true) | Otlp(json=true, ..))
  if !json {
    return if self.spec is Otlp(..) { input.encode(json=false) } else { b"" }
  }
  // Charge model-to-JSON workspace before constructing the JSON tree.
  guard reservation.reserve(wire * 16L + 1024L) else {
    self.current_error = "global_export_budget_exhausted"
    return b""
  }
  let value = input.to_json()
  let budget_limit = match reservation.budget {
    Some(budget) => budget.available() / 4L
    None => 2147483647L
  }
  let ceiling = file_limit.unwrap_or(2147483647L).min(budget_limit)
  let suffix = if newline { 1L } else { 0L }
  let content_size = json_output_bytes(value, ceiling - suffix) catch {
    PayloadTooLarge => {
      self.current_error = if file_limit is Some(limit) && limit <= budget_limit {
        "file_line_too_large"
      } else {
        "global_export_budget_exhausted"
      }
      return b""
    }
    error => raise error
  }
  let size = content_size + suffix
  // Account for string construction, final UTF-8 bytes and transient copies.
  guard reservation.reserve(size * 4L) else {
    self.current_error = "global_export_budget_exhausted"
    return b""
  }
  let text = value.stringify()
  @utf8.encode(if newline { text + "\n" } else { text })
}
