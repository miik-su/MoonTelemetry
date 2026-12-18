// SPDX-FileCopyrightText: 2026 MoonTelemetry contributors
// SPDX-License-Identifier: Apache-2.0

///|
test "RSS observations are positive when available" {
  if @memory.rss_bytes() is Some(bytes) {
    assert_true(bytes > 0L)
  }
}
