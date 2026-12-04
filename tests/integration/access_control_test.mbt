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
    @async.with_timeout(1500, async fn() {
      let probe = @http.Client(url)
      defer probe.close()
      assert_eq(access_health(probe, "/health/ready", "health-key"), 200)
    })
    assert_eq(access_post(writers[0], "logs", "ingest-key"), 200)
    assert_eq(admitted, 33)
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
async test "native IPv6 loopback admits all signals with equivalent address spelling" {
  let server = @http.Server(@socket.Addr::parse("[::1]:0"))
  defer server.close()
  let cfg = access_config({
    "host": "::1",
    "allowed_ips": ["0:0:0:0:0:0:0:1"],
    "auth_token": "ingest-key",
    "health_token": "health-key",
  })
  let url = "http://[::1]:\{server.addr.port()}"
  let mut admitted = 0
  @async.with_task_group(async fn(group) {
    let task = group.spawn(async fn() {
      @otlp.serve(server, cfg.receivers["otlp"], _ => {
        admitted += 1
        0
      })
    })
    let client = @http.Client(url)
    defer client.close()
    for signal in ["logs", "metrics", "traces"] {
      assert_eq(access_post(client, signal, "ingest-key"), 200)
    }
    assert_eq(access_health(client, "/health/live", "health-key"), 200)
    assert_eq(access_health(client, "/health/ready", "health-key"), 200)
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
