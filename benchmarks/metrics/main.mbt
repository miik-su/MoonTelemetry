// SPDX-FileCopyrightText: 2026 MoonTelemetry contributors
// SPDX-License-Identifier: Apache-2.0

///|
async fn main {
  let fixture = @fs.read_file("tests/fixtures/expanded/metrics.json").binary()
  let base = @data.decode(Metrics, fixture, json=true)
  guard base.to_json() is Object(root) &&
    root.get("resourceMetrics") is Some(Array([resource])) else {
    abort("fixture")
  }
  let input = @data.from_json(Metrics, {
    "resourceMetrics": Json::array(Array::make(100, resource)),
  })
  let rule = @processor.Filter::parse({
    "attribute": "kind",
    "operator": "exists",
  })
  let targets = [([rule, rule], false), ([], true)]
  for json in [true, false] {
    let body = input.encode(json~)
    let start = @async.now()
    let mut records = 0
    for _ in 0..<20 {
      let decoded = @data.decode(Metrics, body, json~)
      let counts = @processor.route_records(decoded, targets, (_, part) => {
        ignore(part.encode(json~))
        records += part.count()
      })
      assert_eq(counts.matched, 100L)
      assert_eq(counts.fallback, 400L)
      assert_eq(counts.duplicates, 100L)
      assert_eq(counts.failed_copies, 0L)
    }
    let elapsed = (@async.now() - start).max(1L)
    assert_eq(records, 10000)
    println(
      "{\"json\":\{json},\"bytes_per_input\":\{body.length()},\"iterations\":20,\"records\":\{records},\"elapsed_ms\":\{elapsed},\"records_per_second\":\{records.to_int64()*1000L/elapsed}}",
    )
  }
}
