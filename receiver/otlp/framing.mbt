// SPDX-FileCopyrightText: 2026 MoonTelemetry contributors
// SPDX-License-Identifier: Apache-2.0

///|
#derive(Debug)
priv suberror FrameError {
  InvalidHead
  HeadLimit
  EndOfStream
}

///|
priv struct Incoming {
  meth : String
  path : String
  headers : Map[@http.CaseInsensitiveString, String]
}

///|
/// One bounded lookahead buffer per connection, including pipelined bytes.
priv struct Wire {
  conn : @http.ServerConnection
  mut block : Bytes
  mut pos : Int32
  mut left : Int32
  mut chunks : Bool
  mut ended : Bool
  mut head : Bool
}

///|
async fn Wire::fill(self : Wire) -> Unit {
  if self.pos == self.block.length() {
    guard self.conn.read_some(max_len=8192) is Some(data) else {
      raise EndOfStream
    }
    self.block = data
    self.pos = 0
  }
}

///|
async fn Wire::line(self : Wire, limit : Int32) -> String {
  let buf = @buffer.Buffer()
  for ;; {
    self.fill()
    let start = self.pos
    while self.pos < self.block.length() && self.block[self.pos] != b'\r' {
      let byte = self.block[self.pos]
      if (byte < 32 && byte != 9) || byte > 126 {
        raise InvalidHead
      }
      self.pos += 1
      if self.pos - start > limit - buf.length() {
        raise HeadLimit
      }
    }
    buf.write_bytesview(self.block[start:self.pos])
    if self.pos < self.block.length() {
      self.pos += 1
      self.fill()
      guard self.block[self.pos] == b'\n' else { raise InvalidHead }
      self.pos += 1
      return @utf8.decode(buf.to_bytes())
    }
  }
}

///|
fn http_token(s : StringView) -> Bool {
  !s.is_empty() &&
  s
  .iter()
  .all(c => {
    (c >= 'a' && c <= 'z') ||
    (c >= 'A' && c <= 'Z') ||
    (c >= '0' && c <= '9') ||
    "!#$%&'*+-.^_`|~".contains(c.to_string())
  })
}

///|
fn parse_size(value : String, base : Int32) -> Int32 raise {
  guard !value.is_empty() else { raise InvalidHead }
  let mut size = 0
  for c in value {
    let n = match c {
      '0'..<='9' => c.to_int() - 48
      'a'..<='f' => c.to_int() - 87
      'A'..<='F' => c.to_int() - 55
      _ => raise InvalidHead
    }
    guard n < base else { raise InvalidHead }
    guard size <= (2147483647 - n) / base else { raise TooLarge }
    size = size * base + n
  }
  size
}

///|
async fn Wire::read_request(self : Wire) -> Incoming {
  self.head = false
  let first = self.line(8192)
  guard first.split(" ").collect() is [verb, target, "HTTP/1.1"] &&
    http_token(verb) &&
    target.has_prefix("/") &&
    !target.contains("\t") else {
    raise InvalidHead
  }
  self.head = verb == "HEAD"
  let headers : Map[@http.CaseInsensitiveString, String] = Map([])
  let mut remaining = 32768
  for count = 0; ; count = count + 1 {
    guard remaining >= 2 else { raise HeadLimit }
    let line = self.line((remaining - 2).min(8192))
    remaining -= line.length() + 2
    if line.is_empty() {
      break
    }
    guard count < 100 else { raise HeadLimit }
    guard line.find(":") is Some(i) && http_token(line[:i]) else {
      raise InvalidHead
    }
    let key = @http.CaseInsensitiveString(line[:i].to_owned().to_lower())
    guard !headers.contains(key) else { raise InvalidHead }
    headers[key] = line[i + 1:].trim().to_owned()
  }
  guard headers.get(@http.CaseInsensitiveString("Host")) is Some(host) &&
    !host.is_empty() &&
    !host.contains(" ") &&
    !host.contains("\t") &&
    !host.contains(",") else {
    raise InvalidHead
  }
  let length = headers.get(@http.CaseInsensitiveString("Content-Length"))
  let coding = headers.get(@http.CaseInsensitiveString("Transfer-Encoding"))
  self.chunks = coding is Some(_)
  self.left = 0
  if coding is Some(te) {
    guard length is None && te.to_lower() == "chunked" else {
      raise InvalidHead
    }
  } else if length is Some(size) {
    self.left = parse_size(size, 10)
  }
  { meth: verb.to_owned(), path: target.to_owned(), headers, }
}

///|
async fn Wire::read_part(self : Wire, limit : Int32) -> Bytes? {
  if self.left == 0 && self.chunks {
    self.left = parse_size(self.line(64), 16)
    if self.left == 0 {
      guard self.line(0) == "" else { raise InvalidHead }
      self.chunks = false
    }
  }
  if self.left == 0 {
    return None
  }
  self.fill()
  let start = self.pos
  let n = limit.min(self.left).min(self.block.length() - start)
  self.pos += n
  self.left -= n
  let part = self.block[start:self.pos].to_owned()
  if self.left == 0 && self.chunks {
    guard self.line(0) == "" else { raise InvalidHead }
  }
  Some(part)
}

///|
fn Wire::close(self : Wire) -> Unit {
  self.ended = true
  self.conn.close()
}
