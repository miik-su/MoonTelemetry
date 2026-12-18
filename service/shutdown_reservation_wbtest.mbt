// SPDX-FileCopyrightText: 2026 MoonTelemetry contributors
// SPDX-License-Identifier: Apache-2.0

///|
test "forced cleanup releases batch and queued holds exactly once" {
  let source =
    $|{"receivers":{"otlp":{}},"exporters":{"debug/a":{},"debug/b":{}},
    $|"processors":{"batch":{"size":10,"timeout_ms":1000,"max_bytes":65536}},
    $|"service":{"delivery_policy":"reject_on_overload","pipelines":{"logs":{
    $|"receivers":["otlp"],"processors":["batch"],"exporters":["debug/a","debug/b"]}}}}
  let runtime = Runtime::new(@config.parse(source))
  runtime.lifecycle.start()
  let route = runtime.routes[0]
  guard route.batch is Some(batch) else { abort("batch missing") }
  let logs = @data.from_json(Logs, {
    "resourceLogs": [
      {
        "scopeLogs": [
          { "logRecords": [{ "body": { "stringValue": "queued" } }] },
        ],
      },
    ],
  })
  // Keep an unrelated allocation alive to detect excess releases.
  assert_true(runtime.budget.reserve(37L))
  for _ in 0..<3 {
    assert_eq(runtime.submit("otlp", logs), 0)
  }
  for _ in 0..<2 {
    guard route.input.take() is Some(packet) else { abort("empty queue") }
    assert_true(batch.push(packet.decode(), now=1L).is_empty())
    route.batch_slots += 1
    route.batch_bytes += packet.body.length()
    route.input.finish()
  }
  assert_eq(route.held_slots, 3)
  assert_eq(
    runtime.budget.used(),
    37L + 7L * logs.encode(json=false).length().to_int64(),
  )
  for _ in 0..<2 {
    route.discard_pending()
    assert_eq(route.batch_slots, 0)
    assert_eq(route.batch_bytes, 0)
    assert_eq(route.held_slots, 0)
    assert_eq(route.held_bytes, 0)
    assert_eq(route.shutdown_lost, 2L)
    assert_true(batch.pending.is_empty())
    assert_eq(route.input.shutdown_lost, 1L)
    assert_eq(runtime.budget.used(), 37L)
  }
  runtime.budget.release(37L)
  runtime.lifecycle.close()
}
