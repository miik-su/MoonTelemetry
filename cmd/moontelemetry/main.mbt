// SPDX-FileCopyrightText: 2026 MoonTelemetry contributors
// SPDX-License-Identifier: Apache-2.0

///|
async fn main {
  @signal.set_global_cancellation_signals([SIGINT, SIGTERM, SIGBREAK])
  let args = @env.args()
  match @cli.parse(args[1:]) {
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
      let config = @config.parse(
        @fs.read_file(path).text(),
        env=@env.get_env_var,
      )
      let runtime = @service.Runtime::new(config)
      runtime.preflight()
      println("Configuration valid: \{config.pipelines.length()} pipeline(s)")
    }
    Run(path) => {
      let config = @config.parse(
        @fs.read_file(path).text(),
        env=@env.get_env_var,
      )
      let runtime = @service.Runtime::new(config)
      println(
        "MoonTelemetry starting: \{config.pipelines.length()} pipeline(s); Ctrl+C to drain",
      )
      runtime.run()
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
