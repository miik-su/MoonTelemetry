// SPDX-FileCopyrightText: 2026 MoonTelemetry contributors
// SPDX-License-Identifier: Apache-2.0

///|
async test "two recovering OTLP targets count failures once in the final snapshot" {
  let sink = @http.Server(@socket.Addr::new(2130706433U, 0))
  defer sink.close()
  let reserve = @http.Server(@socket.Addr::new(2130706433U, 0))
  let port = reserve.addr.port()
  reserve.close()
  let url = "http://127.0.0.1:\{sink.addr.port()}"
  let source =
    $|{"receivers":{"otlp":{"port":\{port}}},"exporters":{
    $|"otlp/a":{"endpoint":"\{url}/a","json":true,"retries":1},
    $|"otlp/b":{"endpoint":"\{url}/b","json":true,"retries":1},
    $|"otlp/self":{"endpoint":"\{url}/self","json":true,"retries":0}},
    $|"service":{"pipelines":{"logs":{"receivers":["otlp"],"processors":[],"exporters":["otlp/a","otlp/b"]}},
    $|"self_metrics":{"exporter":"otlp/self","instance_id":"recovery","interval_ms":60000,"final_timeout_ms":1500}}}
  let runtime = @service.Runtime::new(@config.parse(source))
  let calls : Map[String, Int32] = Map([])
  let samples = []
  @async.with_timeout(8000, async fn() {
    @async.with_task_group(group => {
      let mock = group.spawn(async fn() {
        sink.run_forever(async fn(request, reader, conn) {
          let path = request.path
          let bytes = reader.read_all().binary()
          if path == "/self/v1/metrics" {
            samples.push(@data.decode(Metrics, bytes, json=true).to_json())
          } else {
            let n = calls.get(path).unwrap_or(0) + 1
            calls[path] = n
            let msg = @data.decode(Logs, bytes, json=true).to_json().stringify()
            assert_true(
              msg.contains(if n <= 2 { "first-batch" } else { "second-batch" }),
            )
            if n <= 2 {
              conn.send_response(503, "Service Unavailable")
              conn.end_response()
              return
            }
          }
          conn.send_response(
            200,
            "OK",
            extra_headers=Map::from_array([
              (@http.CaseInsensitiveString("Content-Type"), "application/json"),
            ]),
          )
          conn.write("{}")
          conn.end_response()
        })
      })
      defer mock.cancel()
      let collector = group.spawn(async fn() { runtime.run() })
      defer collector.cancel()
      while !runtime.health().stringify().contains("\"status\":\"ready\"") {
        @async.sleep(5)
      }
      for marker in ["first-batch", "second-batch"] {
        let input = @data.from_json(Logs, {
          "resourceLogs": [
            {
              "scopeLogs": [
                {
                  "logRecords": [
                    { "body": { "stringValue": Json::string(marker) } },
                  ],
                },
              ],
            },
          ],
        })
        assert_eq(runtime.submit("otlp", input), 0)
      }
      while calls.get("/a/v1/logs") != Some(3) ||
            calls.get("/b/v1/logs") != Some(3) {
        @async.sleep(5)
      }
      collector.cancel()
      collector.wait()
    })
  })
  assert_eq(samples.length(), 1)
  for
    name in [
      "exporter.failed_batches", "exporter.retry_attempts", "output.delivered",
    ] {
    guard metric_by_name(samples[0], name) is Object(metric) &&
      metric.get("sum") is Some(Object(sum)) &&
      sum.get("dataPoints") is Some(Array([Object(point)])) else {
      abort("missing cumulative sum")
    }
    assert_eq(point.get("asInt"), Some(Json::string("2")), msg=name)
  }
  guard runtime.health() is Object(h) else { abort("missing health") }
  assert_eq(h.get("logicalMemoryUsed"), Some(Json::string("0")))
}
