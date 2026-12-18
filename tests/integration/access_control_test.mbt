// SPDX-FileCopyrightText: 2026 MoonTelemetry contributors
// SPDX-License-Identifier: Apache-2.0

///|
fn access_config(receiver : Json) -> @config.Config raise {
  let config : Json = {
    "receivers": { "otlp": receiver },
    "exporters": { "debug": {} },
    "service": {
      "pipelines": {
        "logs": {
          "receivers": ["otlp"],
          "processors": [],
          "exporters": ["debug"],
        },
      },
    },
  }
  @config.parse(config.stringify())
}

///|
async test "health allowlist and token can differ from ingest policy" {
  let server = @http.Server(@socket.Addr::new(2130706433U, 0))
  defer server.close()
  let cfg = access_config({
    "allowed_ips": ["127.0.0.2"],
    "health_allowed_ips": ["127.0.0.1"],
    "auth_token": "ingest-key",
    "health_token": "health-key",
  })
  let url = "http://127.0.0.1:\{server.addr.port()}"
  let mut ready = false
  @async.with_task_group(async fn(group) {
    let task = group.spawn(async fn() {
      @otlp.serve(
        server,
        cfg.receivers["otlp"],
        _ => abort("denied ingest must not be admitted"),
        health=() => {
          ({ "status": if ready { "ready" } else { "starting" } } : Json)
        },
      )
    })
    for
      (path, token, expected) in [
        ("/health/live", "health-key", 200),
        ("/health/ready", "health-key", 503),
        ("/health/ready", "ingest-key", 401),
      ] {
      let client = @http.Client(url)
      defer client.close()
      assert_eq(access_health(client, path, token), expected)
    }
    ready = true
    let probe = @http.Client(url)
    defer probe.close()
    assert_eq(access_health(probe, "/health/ready", "health-key"), 200)
    let writer = @http.Client(url)
    defer writer.close()
    assert_eq(access_post(writer, "logs", "ingest-key"), 403)
    task.cancel()
  })
}

///|
async test "readiness responds while all 32 admitted ingest connections are held" {
  let server = @http.Server(@socket.Addr::new(2130706433U, 0))
  defer server.close()
  let receive = access_config({
      "allowed_ips": ["127.0.0.1"],
      "health_connection_reserve": 1,
      "auth_token": "ingest-key",
      "health_token": "health-key",
    }).receivers["otlp"]
  let url = "http://127.0.0.1:\{server.addr.port()}"
  let writers : Array[@http.Client] = []
  defer (for writer in writers {
    writer.close()
  })
  let mut admitted = 0
  @async.with_task_group(async fn(group) {
    let task = group.spawn(async fn() {
      @otlp.serve(server, receive, _ => {
        admitted += 1
        0
      })
    })
    let wrong_token = @http.Client(url)
    defer wrong_token.close()
    assert_eq(access_post(wrong_token, "logs", "health-key"), 401)
    for _ in 0..<32 {
      let writer = @http.Client(url)
      writers.push(writer)
      assert_eq(access_post(writer, "logs", "ingest-key"), 200)
    }
    let excess = @http.Client(url)
    defer excess.close()
    assert_eq(access_post(excess, "logs", "ingest-key"), 503)
    @async.with_task_group(async fn(parallel) {
      for writer in writers[:4] {
        parallel.spawn_bg(async fn() {
          for _ in 0..<8 {
            assert_eq(access_post(writer, "logs", "ingest-key"), 200)
            @async.sleep(20)
          }
        })
      }
      for _ in 0..<8 {
        @async.with_timeout(1500, async fn() {
          let probe = @http.Client(url)
          defer probe.close()
          assert_eq(access_health(probe, "/health/ready", "health-key"), 200)
        })
        @async.sleep(20)
      }
    })
    assert_eq(access_post(writers[0], "logs", "ingest-key"), 200)
    assert_eq(admitted, 65)
    task.cancel()
  })
}

///|
async fn access_post(
  client : @http.Client,
  signal : String,
  token : String,
) -> Int32 {
  let headers = Map::from_array([
    (@http.CaseInsensitiveString("Content-Type"), "application/json"),
    (@http.CaseInsensitiveString("Authorization"), "Bearer " + token),
  ])
  let fixture = @fs.read_file("tests/fixtures/" + signal + ".json").binary()
  let response = client.post("/v1/" + signal, fixture, extra_headers=headers)
  let _ = client.read_all()
  response.code
}

///|
async fn access_health(
  client : @http.Client,
  path : String,
  token : String,
) -> Int32 {
  let headers = Map::from_array([
    (@http.CaseInsensitiveString("Authorization"), "Bearer " + token),
  ])
  let response = client.get(path, extra_headers=headers)
  let _ = client.read_all()
  response.code
}

///|
async test "mapped allowlist admits IPv4 OTLP signals and authenticated readiness" {
  let server = @http.Server(@socket.Addr::new(2130706433U, 0))
  defer server.close()
  let cfg = access_config({
    "allowed_ips": ["::ffff:127.0.0.1"],
    "auth_token": "ingest-key",
    "health_token": "health-key",
  })
  let url = "http://127.0.0.1:\{server.addr.port()}"
  let admitted : Array[@data.Signal] = []
  @async.with_task_group(async fn(group) {
    let task = group.spawn(async fn() {
      @otlp.serve(server, cfg.receivers["otlp"], envelope => {
        assert_true(envelope.count() > 0)
        admitted.push(envelope.signal())
        0
      })
    })
    let client = @http.Client(url)
    defer client.close()
    for signal in ["logs", "metrics", "traces"] {
      assert_eq(access_post(client, signal, "ingest-key"), 200)
    }
    assert_eq(admitted, [@data.Logs, @data.Metrics, @data.Traces])
    assert_eq(access_health(client, "/health/ready", "health-key"), 200)
    task.cancel()
  })
}

///|
async test "IPv4 client on a dual-stack listener matches the literal IPv4 allowlist" {
  let server = @http.Server(@socket.Addr::parse("[::]:0"), dual_stack=true)
  defer server.close()
  let cfg = access_config({
    "host": "::",
    "allowed_ips": ["127.0.0.1"],
    "health_enabled": true,
    "auth_token": "ingest-key",
    "health_token": "health-key",
  })
  let url = "http://127.0.0.1:\{server.addr.port()}"
  @async.with_task_group(async fn(group) {
    let task = group.spawn(async fn() {
      @otlp.serve(server, cfg.receivers["otlp"], _ => 0)
    })
    defer task.cancel()
    let client = @http.Client(url)
    defer client.close()
    assert_eq(access_post(client, "logs", "ingest-key"), 200)
    assert_eq(access_health(client, "/health/ready", "health-key"), 200)
  })
}

///|
async fn assert_ipv6_response(
  address : @socket.Addr,
  path : String,
  token : String,
  body? : Bytes,
) -> Unit {
  // Connect to the literal socket address so this test depends on IPv6,
  // even when the HTTP client cannot resolve a bracketed URL host.
  @async.with_timeout(5000, async fn() {
    let conn = @socket.Tcp::connect(address)
    defer conn.close()
    let verb = if body is Some(_) { "POST" } else { "GET" }
    let payload = body.unwrap_or(b"")
    conn.write(
      "\{verb} \{path} HTTP/1.1\r\nHost: [::1]\r\nAuthorization: Bearer \{token}\r\nContent-Type: application/json\r\nContent-Length: \{payload.length()}\r\n\r\n",
    )
    if !payload.is_empty() {
      conn.write(payload)
    }
    let status = conn.read_until("\r\n").unwrap_or("")
    assert_true(status.has_prefix("HTTP/1.1 200 "), msg=status)
  })
}

///|
async test "native IPv6 loopback admits all signals with equivalent address spelling" {
  let server = @http.Server(@socket.Addr::parse("[::1]:0"))
  defer server.close()
  let cfg = access_config({
    "host": "::1",
    "allowed_ips": ["0:0:0:0:0:0:0:1"],
    "auth_token": "ingest-key",
    "health_token": "health-key",
  })
  let mut admitted = 0
  @async.with_task_group(async fn(group) {
    let task = group.spawn(async fn() {
      @otlp.serve(server, cfg.receivers["otlp"], _ => {
        admitted += 1
        0
      })
    })
    for signal in ["logs", "metrics", "traces"] {
      let fixture = @fs.read_file("tests/fixtures/" + signal + ".json").binary()
      assert_ipv6_response(
        server.addr,
        "/v1/" + signal,
        "ingest-key",
        body=fixture,
      )
    }
    assert_ipv6_response(server.addr, "/health/live", "health-key")
    assert_ipv6_response(server.addr, "/health/ready", "health-key")
    assert_eq(admitted, 3)
    task.cancel()
  })
}

///|
async test "health inherits a denied source and does not accept a forwarded header" {
  let server = @http.Server(@socket.Addr::new(2130706433U, 0))
  defer server.close()
  let cfg = access_config({
    "allowed_ips": ["192.0.2.1"],
    "health_token": "health-key",
  })
  @async.with_task_group(async fn(group) {
    let task = group.spawn(async fn() {
      @otlp.serve(server, cfg.receivers["otlp"], _ => 0)
    })
    let client = @http.Client("http://127.0.0.1:\{server.addr.port()}")
    defer client.close()
    let response = client.get(
      "/health/ready",
      extra_headers=Map([
        (@http.CaseInsensitiveString("Authorization"), "Bearer health-key"),
        (@http.CaseInsensitiveString("X-Forwarded-For"), "192.0.2.1"),
      ]),
    )
    assert_eq(response.code, 403)
    let _ = client.read_all()
    task.cancel()
  })
}
