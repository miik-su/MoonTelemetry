// SPDX-FileCopyrightText: 2026 MoonTelemetry contributors
// SPDX-License-Identifier: Apache-2.0

///|
async test "burst reserves last output slot before workers wake and rolls back failed admission" {
  let sink = @http.Server(@socket.Addr::new(2130706433U, 0))
  defer sink.close()
  let listener = @http.Server(@socket.Addr::new(2130706433U, 0))
  let port = listener.addr.port()
  listener.close()
  let source =
    $|{"receivers":{"otlp":{"port":\{port}}},"exporters":{"debug":{},"otlp":{"endpoint":"http://127.0.0.1:\{sink.addr.port()}","timeout_ms":10000,"retries":0}},
    $|"service":{"delivery_policy":"reject_on_overload","queue_capacity":2,"shutdown_timeout_ms":100,
    $|"pipelines":{"logs":{"receivers":["otlp"],"processors":[],"exporters":["debug","otlp"]}}}}
  let runtime = @service.Runtime::new(@config.parse(source))
  let logs = @data.decode(
    Logs,
    @fs.read_file("tests/fixtures/logs.json").binary(),
    json=true,
  )
  let bytes = logs.encode(json=false).length().to_int64()
  let mut seen = false
  @async.with_timeout(5000, async fn() {
    @async.with_task_group(group => {
      let server = group.spawn(async fn() {
        sink.run_forever(async fn(_, reader, _) {
          ignore(reader.read_all())
          seen = true
          @async.sleep(15000)
        })
      })
      defer server.cancel()
      let collector = group.spawn(async fn() { runtime.run() })
      while !runtime.health().stringify().contains("\"status\":\"ready\"") {
        @async.sleep(5)
      }
      // Enough for both output holds, but not the input fanout.
      let pressure = runtime.budget.available() - 2L * bytes
      assert_true(runtime.budget.reserve(pressure))
      assert_true(
        try {
          ignore(runtime.submit("otlp", logs))
          false
        } catch {
          @component.Backpressure(_) => true
          e => raise e
        },
      )
      assert_eq(runtime.budget.available(), 2L * bytes)
      runtime.budget.release(pressure)
      assert_eq(runtime.submit("otlp", logs), 0)
      while !seen {
        @async.sleep(5)
      }
      // No await between submissions, so the input queue still has room.
      assert_eq(runtime.submit("otlp", logs), 0)
      let used = runtime.budget.used()
      assert_true(
        try {
          ignore(runtime.submit("otlp", logs))
          false
        } catch {
          @component.Backpressure(_) => true
          e => raise e
        },
      )
      assert_eq(runtime.budget.used(), used)
      collector.cancel()
      collector.wait()
    })
  })
  assert_eq(runtime.budget.used(), 0L)
  guard runtime.health() is Object(root) &&
    root.get("pipelines") is Some(Array([Object(pipe)])) &&
    pipe.get("outputs") is Some(Array(outputs)) else {
    abort("pipeline stats")
  }
  assert_eq(pipe.get("reservedSlotsPerOutput"), Some(Json::number(0)))
  for output in outputs {
    guard output is Object(fields) else { abort("output stats") }
    assert_eq(fields.get("accepted"), Some(Json::string("2")))
    assert_eq(fields.get("overflowDropped"), Some(Json::string("0")))
  }
}
