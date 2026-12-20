// SPDX-FileCopyrightText: 2026 MoonTelemetry contributors
// SPDX-License-Identifier: Apache-2.0

///|
fn ca_config(endpoint : String, ca : String?) -> @config.Config raise {
  let fields : Map[String, Json] = Map([
    ("endpoint", Json::string(endpoint)),
    ("json", true),
    ("retries", 0),
  ])
  if ca is Some(path) {
    fields["ca_file"] = Json::string(path)
  }
  let source : Json = {
    "receivers": { "otlp": {} },
    "exporters": { "otlp": Json::object(fields) },
    "service": {
      "pipelines": {
        "logs": {
          "receivers": ["otlp"],
          "processors": [],
          "exporters": ["otlp"],
        },
      },
    },
  }
  @config.parse(source.stringify())
}

///|
async test "custom roots require HTTPS and an administrator supplied PEM" {
  for
    (endpoint, path) in [
      ("http://localhost:9443", "root.pem"),
      ("https://localhost:9443", ""),
    ] {
    assert_true(
      try {
        ignore(ca_config(endpoint, Some(path)))
        false
      } catch {
        _ => true
      },
    )
  }
  let url = "https://localhost:9443"
  for path in ["tests/fixtures/logs.json", "tests/fixtures/no-such-root.pem"] {
    let invalid = @service.Runtime::new(ca_config(url, Some(path)))
    assert_true(
      try {
        invalid.preflight()
        false
      } catch {
        _ => true
      },
    )
  }
  // Deployment CI starts a server with a fresh, locally trusted test root.
  if @env.get_env_var("MOONTELEMETRY_TEST_CA") is Some(cert) {
    let logs = @data.decode(
      Logs,
      @fs.read_file("tests/fixtures/logs.json").binary(),
      json=true,
    )
    for
      (endpoint, ca, expected) in [
        (url, None, logs.count()),
        (url, Some(cert), 0),
        ("https://127.0.0.1:9443", Some(cert), logs.count()),
      ] {
      let runtime = @service.Runtime::new(ca_config(endpoint, ca))
      runtime.preflight()
      let dest = runtime.destinations[0]
      assert_eq(dest.send(logs), expected)
      dest.close()
    }
    println("Verified custom CA, default rejection and wrong host rejection")
  }
}
