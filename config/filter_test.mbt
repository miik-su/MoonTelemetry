// SPDX-FileCopyrightText: 2026 MoonTelemetry contributors
// SPDX-License-Identifier: Apache-2.0

///|
test "filter configuration accepts predicates and rejects legacy mixtures" {
  let source : Json = {
    "receivers": { "otlp": {} },
    "processors": {
      "filter": { "all": [{ "attribute": "secret", "operator": "exists" }] },
    },
    "exporters": { "debug": {} },
    "service": {
      "pipelines": {
        "logs": {
          "receivers": ["otlp"],
          "processors": ["filter"],
          "exporters": ["debug"],
        },
      },
    },
  }
  let _ = @config.parse(source.stringify())
  for
    bad in [
      "{\"key\":\"secret\",\"equals\":true,\"all\":[]}", "{\"all\":[]}", "{\"attribute\":\"secret\",\"operator\":\"script\"}",
    ] {
    guard source is Object(root) else { abort("fixture") }
    root["processors"] = { "filter": @json.parse(bad) }
    assert_true(
      try {
        let _ = @config.parse(Json::object(root).stringify())
        false
      } catch {
        _ => true
      },
    )
  }
}

///|
test "legacy filters validate typed AnyValue operands and severity stays log-only" {
  fn config(signal : String, filter : Json) -> String {
    (
      {
        "receivers": { "otlp": {} },
        "processors": { "filter": filter },
        "exporters": { "debug": {} },
        "service": {
          "pipelines": Json::object(
            Map([
              (
                signal,
                {
                  "receivers": ["otlp"],
                  "processors": ["filter"],
                  "exporters": ["debug"],
                },
              ),
            ]),
          ),
        },
      } : Json).stringify()
  }
  let operands : Array[Json] = [
    { "stringValue": "prod" },
    { "boolValue": true },
    { "intValue": "1" },
    { "doubleValue": 1.5 },
    { "bytesValue": "YQ==" },
    { "arrayValue": { "values": [{ "stringValue": "prod" }] } },
    {
      "kvlistValue": {
        "values": [{ "key": "env", "value": { "boolValue": true } }],
      },
    },
  ]
  for operand in operands {
    let _ = @config.parse(config("logs", { "key": "env", "equals": operand }))
  }
  let invalid_configurations : Array[(String, Json)] = [
    ("logs", { "key": "env", "equals": "prod" }),
    ("metrics", { "field": "severityNumber", "operator": "gte", "value": 13 }),
    (
      "traces",
      { "not": { "field": "severityNumber", "operator": "gte", "value": 13 } },
    ),
  ]
  for (signal, invalid) in invalid_configurations {
    assert_true(
      try {
        ignore(@config.parse(config(signal, invalid)))
        false
      } catch {
        _ => true
      },
    )
  }
}
