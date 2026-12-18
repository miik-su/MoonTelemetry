// SPDX-FileCopyrightText: 2026 MoonTelemetry contributors
// SPDX-License-Identifier: Apache-2.0

///|
test "JSON output counts escapes, UTF-8 and nesting before serialization" {
  let sample : Json = {
    "key": [
      "é文🌙",
      "\u0001\n\\\"",
      { "nested": [true, false, null, 1.25] },
    ],
  }
  let measured = @utf8.encode(sample.stringify()).length().to_int64()
  assert_eq(json_output_bytes(sample, measured), measured)
  assert_true(
    try {
      ignore(json_output_bytes(sample, measured - 1L))
      false
    } catch {
      PayloadTooLarge => true
      _ => false
    },
  )
}
