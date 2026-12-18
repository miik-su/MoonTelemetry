// SPDX-FileCopyrightText: 2026 MoonTelemetry contributors
// SPDX-License-Identifier: Apache-2.0

///|
test "HTTP dates use Unix epoch and accept all three wire forms" {
  let utc = 784111777000L
  for
    value in [
      "Sun, 06 Nov 1994 08:49:37 GMT", "Sunday, 06-Nov-94 08:49:37 GMT", "Sun Nov  6 08:49:37 1994",
    ] {
    assert_eq(parse(value, now_ms=utc), Some(utc))
  }
  assert_eq(format(0L), "Thu, 01 Jan 1970 00:00:00 GMT")
  assert_eq(format(utc), "Sun, 06 Nov 1994 08:49:37 GMT")
  assert_eq(
    parse("Thu, 29 Feb 2024 00:00:00 GMT", now_ms=utc),
    Some(1709164800000L),
  )
  assert_eq(parse("Wed, 29 Feb 2023 00:00:00 GMT", now_ms=utc), None)
  assert_eq(parse("Thu, 01 Jan 1970 24:01:00 GMT", now_ms=0L), None)
}
