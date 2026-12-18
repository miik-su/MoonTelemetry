// SPDX-FileCopyrightText: 2026 MoonTelemetry contributors
// SPDX-License-Identifier: Apache-2.0

///|
test "legacy transform constructors preserve canonical behavior" {
  let input = @data.from_json(Logs, {
    "resourceLogs": [
      {
        "scopeLogs": [
          {
            "logRecords": [
              {
                "body": { "stringValue": "synthetic" },
                "attributes": [
                  { "key": "secret", "value": { "stringValue": "value" } },
                ],
              },
            ],
          },
        ],
      },
    ],
  })
  let operand : Json = { "stringValue": "value" }
  assert_eq(
    DropAttribute("secret", operand).process(input).to_json(),
    DropRecordIfAttributeEquals("secret", operand).process(input).to_json(),
  )
  assert_eq(
    Redact(["secret"], body=true).process(input).to_json(),
    Redaction(keys=["secret"], allowlist=None, remove=false, body=true)
    .process(input)
    .to_json(),
  )
}
