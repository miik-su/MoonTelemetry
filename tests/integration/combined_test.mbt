// SPDX-FileCopyrightText: 2026 MoonTelemetry contributors
// SPDX-License-Identifier: Apache-2.0

///|
async test "two listeners isolate bearer identity, connection pressure and log pipelines" {
  let a = @http.Server(@socket.Addr::new(2130706433U, 0))
  let b = @http.Server(@socket.Addr::new(2130706433U, 0))
  let pa = a.addr.port()
  let pb = b.addr.port()
  a.close()
  b.close()
  let left = RouteCapture::{ records: [], }
  let right = RouteCapture::{ records: [], }
  let factories = @component.Factories::new()
  factories.register_exporter("left", _ => left)
  factories.register_exporter("right", _ => right)
  let source =
    $|{"receivers":{"otlp/a":{"port":\{pa},"auth_token":"alpha","max_connections":1,"health_connection_reserve":1},
    $|"otlp/b":{"port":\{pb},"auth_token":"beta"}},"exporters":{"left":{},"right":{}},
    $|"service":{"pipelines":{
    $|"logs/a":{"receivers":["otlp/a"],"processors":[],"exporters":["left"]},
    $|"logs/b":{"receivers":["otlp/b"],"processors":[],"exporters":["right"]}}}}
  let runtime = @service.Runtime::new(@config.parse(source, factories~))
  @async.with_timeout(6000, async fn() {
    @async.with_task_group(group => {
      let task = group.spawn(async fn() { runtime.run() })
      defer task.cancel()
      while !runtime.health().stringify().contains("\"status\":\"ready\"") {
        @async.sleep(5)
      }
      let url = "http://127.0.0.1:\{pa}"
      let other = "http://127.0.0.1:\{pb}"
      for (endpoint, token) in [(url, "beta"), (other, "alpha")] {
        let denied = @http.Client(endpoint)
        defer denied.close()
        assert_eq(access_post(denied, "logs", token), 401)
      }
      let held = @http.Client(url)
      defer held.close()
      assert_eq(access_post(held, "logs", "alpha"), 200)
      let extra = @http.Client(url)
      defer extra.close()
      assert_eq(access_post(extra, "logs", "alpha"), 503)
      let writer = @http.Client(other)
      defer writer.close()
      for _ in 0..<2 {
        assert_eq(access_post(writer, "logs", "beta"), 200)
      }
      task.cancel()
      task.wait()
    })
  })
  assert_eq(left.records.length(), 1)
  assert_eq(right.records.length(), 2)
  guard runtime.health() is Object(h) else { abort("missing health") }
  assert_eq(h.get("logicalMemoryUsed"), Some(Json::string("0")))
}

///|
async test "HTTP routes all signals once per target with fallback and proxy metadata" {
  let reserve = @http.Server(@socket.Addr::new(2130706433U, 0))
  let port = reserve.addr.port()
  reserve.close()
  let selected = RouteCapture::{ records: [], }
  let other = RouteCapture::{ records: [], }
  let factories = @component.Factories::new()
  factories.register_exporter("selected", _ => selected)
  factories.register_exporter("other", _ => other)
  let names = ["metrics", "traces", "logs"]
  let pipelines = names
    .map(name => {
      (
        $|"\{name}":{"receivers":["otlp"],"processors":[],"exporters":["selected","other"],
        $|"routing":{"rules":[
        $|{"exporter":"selected","condition":{"resource_attribute":"service.name","operator":"prefix","value":"integration-"}},
        $|{"exporter":"selected","condition":{"resource_attribute":"service.name","operator":"equals","value":{"stringValue":"integration-\{name}-json"}}}],
        $|"default_exporters":["other"]}}
      )
    })
    .join(",")
  let source =
    $|{"receivers":{"otlp":{"port":\{port},"allowed_ips":["127.0.0.1"]}},
    $|"exporters":{"selected":{},"other":{}},"service":{"pipelines":{\{pipelines}}}}
  let runtime = @service.Runtime::new(@config.parse(source, factories~))
  @async.with_timeout(6000, async fn() {
    @async.with_task_group(group => {
      let task = group.spawn(async fn() { runtime.run() })
      defer task.cancel()
      while !runtime.health().stringify().contains("\"status\":\"ready\"") {
        @async.sleep(5)
      }
      let client = @http.Client("http://127.0.0.1:\{port}")
      defer client.close()
      for json in [true, false] {
        for name in names {
          let signal = @data.signal_from_name(name).unwrap()
          let fixture = @fs.read_file("tests/fixtures/" + name + ".json").text()
          let text = if json {
            fixture
          } else {
            fixture.replace_all(old="integration-", new="fallback-")
          }
          let body = @data.from_json(signal, @json.parse(text)).encode(json~)
          let headers = Map::from_array([
            (
              @http.CaseInsensitiveString("Content-Type"),
              if json {
                "application/json"
              } else {
                "application/x-protobuf"
              },
            ),
            (
              @http.CaseInsensitiveString("X-Forwarded-For"),
              "192.0.2.10, 192.0.2.11",
            ),
            (@http.CaseInsensitiveString("Via"), "1.1 example.test"),
          ])
          let resp = client.post(signal.path(), body, extra_headers=headers)
          ignore(client.read_all())
          assert_eq(resp.code, 200)
        }
      }
      task.cancel()
      task.wait()
    })
  })
  for (output, prefix) in [(selected, "integration-"), (other, "fallback-")] {
    assert_eq(output.records.length(), 3)
    for name in names {
      let matching = output.records.filter(r => {
        r.signal().path() == "/v1/" + name
      })
      assert_eq(matching.length(), 1)
      assert_true(
        matching[0].to_json().stringify().contains(prefix + name + "-json"),
      )
      let input = @data.decode(
        matching[0].signal(),
        @fs.read_file("tests/fixtures/" + name + ".json").binary(),
        json=true,
      )
      assert_eq(matching[0].count(), input.count())
    }
  }
  guard runtime.health() is Object(h) &&
    h.get("pipelines") is Some(Array(routes)) else {
    abort("routes")
  }
  assert_eq(routes.length(), 3)
  for route in routes {
    guard route is Object(stats) else { abort("stats") }
    assert_eq(
      stats.get("routingMatchedRecords"),
      stats.get("routingDeduplicatedCopies"),
    )
    assert_eq(
      stats.get("routingFallbackRecords"),
      stats.get("routingMatchedRecords"),
    )
    assert_eq(stats.get("routingFailedCopies"), Some(Json::string("0")))
  }
}
