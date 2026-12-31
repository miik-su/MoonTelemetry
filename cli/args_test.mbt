// SPDX-FileCopyrightText: 2026 MoonTelemetry contributors
// SPDX-License-Identifier: Apache-2.0

///|
test "CLI commands reject missing paths and unknown arguments" {
  assert_eq(@cli.parse(["run", "--config", "config.json"]), Run("config.json"))
  assert_eq(@cli.parse(["version"]), Version)
  for
    args in [
      ["run"],
      ["run", "--config"],
      ["run", "--bad", "x"],
      ["version", "extra"],
    ] {
    assert_true(
      try {
        let _ = @cli.parse(args)
        false
      } catch {
        _ => true
      },
    )
  }
}

///|
test "CLI configuration diagnostics retain reasons without echoing private input" {
  assert_eq(
    @cli.configuration_diagnostic(
      "exporter file must be private with exactly one hard link: private/path/token",
    ),
    "configuration: exporter file must be private with exactly one hard link",
  )
  assert_eq(
    @cli.configuration_diagnostic(
      "service.queue_capacity: expected positive integer within limit",
    ),
    "service configuration: expected positive integer within limit",
  )
  assert_eq(
    @cli.configuration_diagnostic(
      "service.pipelines.logs: unknown exporter secret-token\nextra",
    ),
    "service configuration: unknown exporter",
  )
  assert_eq(
    @cli.configuration_diagnostic(
      "environment: missing variable PRIVATE_VARIABLE_NAME",
    ),
    "environment reference: missing variable",
  )
  assert_false(
    @cli.configuration_diagnostic("private arbitrary value").contains(
      "private arbitrary value",
    ),
  )
}
