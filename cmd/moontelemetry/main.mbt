// SPDX-FileCopyrightText: 2026 MoonTelemetry contributors
// SPDX-License-Identifier: Apache-2.0

///|
async fn[T] configuration_failed(reason : String) -> T {
  @stdio.stderr.write("MoonTelemetry: " + reason + "\n")
  @env.exit(1)
}

///|
async fn load_config(path : String) -> @config.Config {
  let source = @fs.read_file(path).text() catch {
    _ =>
      configuration_failed(
        "cannot read configuration file (check path and permissions)",
      )
  }
  @config.parse(source, env=@env.get_env_var) catch {
    @component.Configuration(message) =>
      configuration_failed(@cli.configuration_diagnostic(message))
    _ =>
      configuration_failed(
        "invalid configuration data (check JSON syntax, duplicate keys and typed values)",
      )
  }
}

///|
async fn main {
  @signal.set_global_cancellation_signals([SIGINT, SIGTERM, SIGBREAK])
  let args = @env.args()
  let command = @cli.parse(args[1:]) catch {
    @component.Configuration(message) =>
      configuration_failed(@cli.configuration_diagnostic(message))
    error => raise error
  }
  match command {
    Help =>
      println(
        "moontelemetry <run|validate> --config <file.json> | version | components",
      )
    Version => println("MoonTelemetry " + @component.version())
    Components =>
      for item in @component.catalog() {
        println(item.name + ": " + item.description)
      }
    Validate(path) => {
      let config = load_config(path)
      let runtime = @service.Runtime::new(config) catch {
        @component.Configuration(message) =>
          configuration_failed(@cli.configuration_diagnostic(message))
        error => raise error
      }
      runtime.preflight() catch {
        @component.Configuration(message) =>
          configuration_failed(@cli.configuration_diagnostic(message))
        _ =>
          configuration_failed(
            "configuration preflight failed (check file permissions and output directories)",
          )
      }
      println("Configuration valid: \{config.pipelines.length()} pipeline(s)")
    }
    Run(path) => {
      let config = load_config(path)
      let runtime = @service.Runtime::new(config) catch {
        @component.Configuration(message) =>
          configuration_failed(@cli.configuration_diagnostic(message))
        error => raise error
      }
      println(
        "MoonTelemetry starting: \{config.pipelines.length()} pipeline(s); Ctrl+C to drain",
      )
      runtime.run() catch {
        @component.Configuration(message) =>
          configuration_failed(@cli.configuration_diagnostic(message))
        error => raise error
      }
      // The signal handler may restore the original signal immediately after
      // cleanup. Write the final local snapshot before returning to it.
      @async.protect_from_cancel(async fn() {
        let event : Json = {
          "event": "moontelemetry.shutdown",
          "health": runtime.health(),
        }
        @async.with_timeout(1000, async fn() {
          @stdio.stderr.write(event.stringify() + "\n")
        }) catch {
          _ => ()
        }
      })
    }
  }
}
