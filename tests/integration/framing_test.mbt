// SPDX-FileCopyrightText: 2026 MoonTelemetry contributors
// SPDX-License-Identifier: Apache-2.0

///|
async test "bounded HTTP head rejects ambiguous framing before Continue and admission" {
  let server = @http.Server(@socket.Addr::new(2130706433U, 0))
  defer server.close()
  let cfg = access_config({ "max_body_bytes": 128 })
  let mut accepted = 0
  let prefix = "POST /v1/logs HTTP/1.1\r\nHost: localhost\r\nContent-Type: application/json\r\n"
  let many = StringBuilder()
  for i in 0..<99 {
    many.write_string("X-\{i}: a\r\n")
  }
  let large = String::make(8160, 'x')
  let total = "A: \{large}\r\nB: \{large}\r\nC: \{large}\r\nD: \{large}\r\nE: \{large}"
  @async.with_timeout(10000, async fn() {
    @async.with_task_group(group => {
      let task = group.spawn(async fn() {
        @otlp.serve(server, cfg.receivers["otlp"], _ => {
          accepted += 1
          0
        })
      })
      defer task.cancel()
      for
        (input, expected) in [
          ("POST /" + String::make(8192, 'a'), 431),
          (prefix + "X: " + String::make(8192, 'b'), 431),
          (prefix + many.to_string() + "\r\n", 431),
          (prefix + total + "\r\n\r\n", 431),
          (prefix + "Content-Length: 2\r\ncontent-length: 2\r\n\r\n", 400),
          (
            prefix +
            "Transfer-Encoding: chunked\r\nContent-Length: 2\r\nExpect: 100-continue\r\n\r\n",
            400,
          ),
          (prefix + "Transfer-Encoding: gzip, chunked\r\n\r\n", 400),
          (prefix + "Content-Length : 2\r\n\r\n", 400),
          (prefix + "Content-Length: +2\r\n\r\n", 400),
          (prefix + "Content-Length: 129\r\nExpect: 100-continue\r\n\r\n", 413),
          (prefix + "Transfer-Encoding: chunked\r\n\r\nZ\r\n", 400),
          (prefix + "Transfer-Encoding: chunked\r\n\r\n2\r\n{}X\r\n", 400),
        ] {
        let tcp = @socket.Tcp::connect(server.addr)
        defer tcp.close()
        tcp.write(input)
        let status = tcp.read_until("\r\n").unwrap_or("")
        assert_true(status.has_prefix("HTTP/1.1 \{expected} "), msg=status)
      }
      assert_eq(accepted, 0)
      let tcp = @socket.Tcp::connect(server.addr)
      defer tcp.close()
      tcp.write(prefix + "X: " + String::make(8189, 'x') + "\r")
      tcp.write(
        "\nTransfer-Encoding: chunked\r\n\r\n1\r\n{\r\n1\r\n}\r\n0\r\n\r\n" +
        prefix +
        "Content-Length: 2\r\nConnection: close\r\n\r\n{}",
      )
      let responses = tcp.read_all().text()
      assert_eq(responses.split("HTTP/1.1 200 ").collect().length(), 3)
      assert_eq(accepted, 2)
    })
  })
}
