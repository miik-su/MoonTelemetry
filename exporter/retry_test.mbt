// SPDX-FileCopyrightText: 2026 MoonTelemetry contributors
// SPDX-License-Identifier: Apache-2.0

///|
test "Retry-After defaults to Unix time for HTTP dates" {
  assert_eq(@exporter.retry_after("Sat, 01 Jan 2000 00:00:00 GMT"), 0)
  assert_eq(@exporter.retry_after("Fri, 31 Dec 9999 23:59:59 GMT"), 3600000)
}

///|
test "OTLP retries only retryable statuses and delay is capped" {
  assert_eq(@exporter.retry_after("2"), 2000)
  assert_eq(@exporter.retry_after("999999999999999999999999999"), 3600000)
  assert_eq(@exporter.retry_after("bad"), 0)
  assert_eq(
    @exporter.retry_after("Thu, 01 Jan 1970 00:00:02 GMT", now_ms=0L),
    2000,
  )
  assert_eq(
    @exporter.retry_after("Thu, 01 Jan 1970 00:00:02 GMT", now_ms=3000L),
    0,
  )
  for code in [429, 502, 503, 504] {
    assert_true(@exporter.retryable(code))
  }
  for
    date in [
      "Sun, 06 Nov 1994 08:49:37 GMT", "Sunday, 06-Nov-94 08:49:37 GMT", "Sun Nov  6 08:49:37 1994",
    ] {
    assert_eq(@exporter.retry_after(date, now_ms=784111775000L), 2000)
  }
  for code in [200, 400, 401, 404, 500, 501] {
    assert_false(@exporter.retryable(code))
  }
  assert_eq(@exporter.retry_delay(100), 6400)
}

///|
test "partial success decodes equally for all signal encodings" {
  for name in ["logs", "metrics", "traces"] {
    let s = @data.signal_from_name(name).unwrap()
    for json in [true, false] {
      assert_eq(
        @data.rejected(
          s,
          @data.response(s, rejected=7, message="rejected", json~),
          json~,
        ),
        7L,
      )
    }
  }
}
