// SPDX-FileCopyrightText: 2026 MoonTelemetry contributors
// SPDX-License-Identifier: Apache-2.0

///|
fn log_with_severity_varint(value : UInt64) -> Bytes raise {
  let record = @buffer.Buffer()
  @protobuf.write_uint32(record, 16U)
  @protobuf.write_uint64(record, value)
  tagged_message(
    10U,
    tagged_message(18U, tagged_message(18U, record.to_bytes())),
  )
}

///|
test "protobuf enum accepts signed int32 boundaries without truncation" {
  for expected in [-2147483648L, 2147483647L] {
    let envelope = decode(
      Logs,
      log_with_severity_varint(expected.reinterpret_as_uint64()),
      json=false,
    )
    assert_true(
      envelope.to_json().stringify().contains("\"severityNumber\":\{expected}"),
    )
  }
  for invalid in [2147483648UL, 4294967295UL, 4294967296UL] {
    let input = log_with_severity_varint(invalid)
    assert_true(
      try {
        ignore(decode(Logs, input, json=false))
        false
      } catch {
        Invalid("protobuf enum exceeds signed int32 range") => true
        _ => false
      },
    )
  }
}
