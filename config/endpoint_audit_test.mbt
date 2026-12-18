// SPDX-FileCopyrightText: 2026 MoonTelemetry contributors
// SPDX-License-Identifier: Apache-2.0

///|
test "endpoint canonicalizes the HTTP scheme and enforces the authority boundary" {
  assert_eq(
    @config.endpoint("HtTpS://collector.example.com:4318/otlp").origin,
    "https://collector.example.com:4318",
  )
  assert_eq(@config.endpoint("http://[::1]:4318").origin, "http://[::1]:4318")
  assert_eq(
    @config.endpoint("http://127.0.0.1:4318").origin,
    "http://127.0.0.1:4318",
  )
  for
    invalid in [
      "", "http://", "http://localhost:65536", "http://name@localhost", "http://localhost/query?x=1",
      "http://localhost#fragment", "http://localhost/%zz",
    ] {
    assert_true(
      try {
        ignore(@config.endpoint(invalid))
        false
      } catch {
        _ => true
      },
    )
  }
}
