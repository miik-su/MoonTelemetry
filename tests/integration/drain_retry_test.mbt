// SPDX-FileCopyrightText: 2026 MoonTelemetry contributors
// SPDX-License-Identifier: Apache-2.0

///|
async fn check_drain_retry(budget : Int32, stall : Bool) -> Unit {
  let sink = @http.Server(@socket.Addr::new(2130706433U, 0))
  defer sink.close()
  let reserve = @http.Server(@socket.Addr::new(2130706433U, 0))
  let port = reserve.addr.port()
  reserve.close()
  let retries = if stall { 0 } else { 1 }
  let source =
    $|{"receivers":{"otlp":{"port":\{port}}},
    $| "exporters":{"otlp":{"endpoint":"http://127.0.0.1:\{sink.addr.port()}","json":true,"timeout_ms":8000,"retries":\{retries}}},
    $| "service":{"shutdown_timeout_ms":\{budget},"pipelines":{"logs":{"receivers":["otlp"],"processors":[],"exporters":["otlp"]}}}}
  let runtime = @service.Runtime::new(@config.parse(source))
  let times = []
  @async.with_timeout(7000, async fn() {
    @async.with_task_group(group => {
      let target = group.spawn(async fn() {
        sink.run_forever(async fn(_, reader, conn) {
          ignore(reader.read_all())
          times.push(@async.now())
          if stall {
            @async.sleep(10000)
            return
          }
          conn.send_response(
            503,
            "busy",
            extra_headers=Map::from_array([
              (@http.CaseInsensitiveString("Retry-After"), "2"),
            ]),
          )
          conn.end_response()
        })
      })
      defer target.cancel()
      let collector = group.spawn(async fn() { runtime.run() })
      while !runtime.health().stringify().contains("\"status\":\"ready\"") {
        @async.sleep(5)
      }
      let logs = @data.from_json(Logs, {
        "resourceLogs": [
          {
            "scopeLogs": [
              {
                "logRecords": [
                  { "body": { "stringValue": "one" } },
                  { "body": { "stringValue": "two" } },
                ],
              },
            ],
          },
        ],
      })
      assert_eq(runtime.submit("otlp", logs), 0)
      while times.is_empty() {
        @async.sleep(5)
      }
      @async.sleep(200)
      collector.cancel()
      collector.wait()
    })
  })
  let can_retry = !stall && budget >= 2000
  assert_eq(times.length(), if can_retry { 2 } else { 1 })
  if can_retry {
    assert_true(times[1] - times[0] >= 2000L)
  }
  assert_eq(runtime.destinations[0].retries, if can_retry { 1L } else { 0L })
  assert_eq(runtime.budget.used(), 0L)
  guard runtime.health() is Object(health) &&
    health.get("pipelines") is Some(Array([Object(pipe)])) &&
    pipe.get("outputs") is Some(Array([Object(output)])) else {
    abort("expected final output")
  }
  assert_eq(
    output.get("shutdownInFlight"),
    Some(Json::string(if can_retry { "0" } else { "2" })),
  )
  assert_eq(output.get("retainedBytes"), Some(Json::number(0)))
  assert_eq(
    output.get("shutdownLost"),
    Some(Json::string(if can_retry { "0" } else { "2" })),
  )
}

///|
async test "drain preserves Retry-After and the single retry allowance" {
  check_drain_retry(3500, false)
}

///|
async test "short drain cannot turn scheduled backoff into an HTTP retry" {
  check_drain_retry(150, false)
}

///|
async test "drain does not replay an unacknowledged zero-retry batch" {
  check_drain_retry(150, true)
}
