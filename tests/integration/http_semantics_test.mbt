// SPDX-FileCopyrightText: 2026 MoonTelemetry contributors
// SPDX-License-Identifier: Apache-2.0

///|
async test "header and total timeouts account for each idle request once" {
  for (header_ms, total_ms) in [(80, 1500), (1500, 80)] {
    let server = @http.Server(@socket.Addr::new(2130706433U, 0))
    defer server.close()
    let cfg = access_config({
      "header_timeout_ms": Json::number(header_ms.to_double()),
      "timeout_ms": Json::number(total_ms.to_double()),
    })
    let stats = @otlp.ReceiverStats::new()
    @async.with_task_group(async fn(group) {
      let task = group.spawn(async fn() {
        @otlp.serve(server, cfg.receivers["otlp"], _ => 0, stats~)
      })
      defer task.cancel()
      let idle = @socket.Tcp::connect(server.addr)
      defer idle.close()
      @async.with_timeout(1500, async fn() { ignore(idle.read_all()) })
      guard stats.to_json() is Object(fields) else {
        abort("receiver stats expected")
      }
      for key in ["requests", "rejectedRequests", "timeouts"] {
        assert_eq(fields.get(key), Some(Json::string("1")), msg=key)
      }
      assert_eq(fields.get("successfulRequests"), Some(Json::string("0")))
    })
  }
}

///|
async test "OTLP methods and bearer schemes follow HTTP response contracts" {
  let server = @http.Server(@socket.Addr::new(2130706433U, 0))
  defer server.close()
  let cfg = access_config({
    "allowed_ips": ["127.0.0.1"],
    "auth_token": "CaseKey",
    "health_token": "ProbeKey",
  })
  let url = "http://127.0.0.1:\{server.addr.port()}"
  @async.with_task_group(async fn(group) {
    let task = group.spawn(async fn() {
      @otlp.serve(server, cfg.receivers["otlp"], _ => 0)
    })
    defer task.cancel()
    for
      (path, token, code) in [
        ("/v1/logs", "bEaReR   CaseKey", 200),
        ("/v1/logs", "bearer casekey", 401),
        ("/health/ready", "BEARER ProbeKey", 200),
        ("/health/ready", "Bearer CaseKey", 401),
      ] {
      let client = @http.Client(url)
      defer client.close()
      let headers = Map([
        (@http.CaseInsensitiveString("Authorization"), token),
        (@http.CaseInsensitiveString("Content-Type"), "application/json"),
      ])
      let response = if path == "/v1/logs" {
        client.post(
          path,
          @fs.read_file("tests/fixtures/logs.json").binary(),
          extra_headers=headers,
        )
      } else {
        client.get(path, extra_headers=headers)
      }
      assert_eq(response.code, code)
      assert_true(
        response.headers
        .get(@http.CaseInsensitiveString("Date"))
        .unwrap_or("")
        .has_suffix(" GMT"),
      )
      if code == 401 {
        assert_eq(
          response.headers.get(@http.CaseInsensitiveString("WWW-Authenticate")),
          Some("Bearer"),
        )
      }
      let _ = client.read_all()
    }
    for (token, code) in [("wrong", 401), ("CaseKey", 415)] {
      let client = @http.Client(url)
      defer client.close()
      let response = client.post(
        "/v1/logs",
        b"x",
        extra_headers=Map([
          (@http.CaseInsensitiveString("Authorization"), "Bearer " + token),
          (@http.CaseInsensitiveString("Content-Type"), "text/plain"),
        ]),
      )
      assert_eq(response.code, code)
      ignore(client.read_all())
    }
    for (path, allowed) in [("/v1/logs", "POST"), ("/health/ready", "GET")] {
      let denied = @http.Client(url)
      defer denied.close()
      let unauth = if allowed == "POST" {
        denied.get(path)
      } else {
        denied.post(path, b"")
      }
      assert_eq(unauth.code, 401)
      ignore(denied.read_all())
      let headers = Map([
        (
          @http.CaseInsensitiveString("Authorization"),
          if allowed == "POST" {
            "Bearer CaseKey"
          } else {
            "Bearer ProbeKey"
          },
        ),
      ])
      let client = @http.Client(url)
      defer client.close()
      let response = if allowed == "POST" {
        client.get(path, extra_headers=headers)
      } else {
        client.post(path, b"", extra_headers=headers)
      }
      assert_eq(response.code, 405)
      assert_eq(
        response.headers.get(@http.CaseInsensitiveString("Allow")),
        Some(allowed),
      )
      let _ = client.read_all()
    }
  })
}

///|
async test "OTLP waits for the entity only after sending 100 Continue" {
  let server = @http.Server(@socket.Addr::new(2130706433U, 0))
  defer server.close()
  let cfg = access_config({ "auth_token": "key", "header_timeout_ms": 100 })
  let body = @fs.read_file("tests/fixtures/logs.json").binary()
  @async.with_task_group(async fn(group) {
    let task = group.spawn(async fn() {
      @otlp.serve(server, cfg.receivers["otlp"], _ => 0)
    })
    defer task.cancel()
    @async.with_timeout(2500, async fn() {
      for
        (expectation, token, expected) in [
          ("100-continue", "wrong", "401"),
          ("something-else", "key", "417"),
          ("100-continue", "key", "100"),
        ] {
        let conn = @socket.Tcp::connect(server.addr)
        defer conn.close()
        conn.write(
          "POST /v1/logs HTTP/1.1\r\nHost: localhost\r\nAuthorization: Bearer \{token}\r\nContent-Type: application/json\r\nContent-Length: \{body.length()}\r\nExpect: \{expectation}\r\n\r\n",
        )
        let header = conn.read_until("\r\n\r\n").unwrap_or("")
        assert_true(header.has_prefix("HTTP/1.1 " + expected + " "), msg=header)
        if expected == "100" {
          conn.write(body)
          let status = conn.read_until("\r\n").unwrap_or("")
          assert_true(status.has_prefix("HTTP/1.1 200 "), msg=status)
        }
      }
      let slow = @socket.Tcp::connect(server.addr)
      defer slow.close()
      slow.write("POST /v1/logs HTTP/1.1\r\nHost: localhost\r\n")
      let status = slow.read_until("\r\n").unwrap_or("")
      assert_true(status.has_prefix("HTTP/1.1 408 "), msg=status)
    })
  })
}
