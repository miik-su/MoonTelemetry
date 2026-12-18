// SPDX-FileCopyrightText: 2026 MoonTelemetry contributors
// SPDX-License-Identifier: Apache-2.0

///|
priv struct AccessPolicy {
  ingest : Set[String]
  health : Set[String]
}

///|
fn ip_key(address : @socket.Addr) -> String {
  let text = address.to_string()
  if address.is_ipv6() {
    let end = text.find("]").unwrap()
    let ip = text[1:end]
    // Only the IPv4-mapped range shares an identity with an IPv4 address.
    if ip.has_prefix("::ffff:") && !ip.contains("%") {
      ip[7:].to_owned()
    } else {
      ip.to_owned()
    }
  } else {
    text[:text.find(":").unwrap()].to_owned()
  }
}

///|
fn compile_sources(ips : Array[String]) -> Set[String] raise {
  let result = Set([])
  for ip in ips {
    let socket = if ip.contains(":") { "[" + ip + "]:0" } else { ip + ":0" }
    result.insert(ip_key(@socket.Addr::parse(socket)))
  }
  result
}

///|
fn AccessPolicy::new(cfg : @config.ReceiverSpec) -> AccessPolicy raise {
  let ingest = compile_sources(cfg.allowed_ips)
  let health = match cfg.health_allowed_ips {
    Some(ips) => compile_sources(ips)
    None => ingest
  }
  { ingest, health, }
}

///|
fn AccessPolicy::allows(
  self : AccessPolicy,
  peer : @socket.Addr,
  health~ : Bool,
) -> Bool {
  let sources = if health { self.health } else { self.ingest }
  sources.is_empty() || sources.contains(ip_key(peer))
}

///|
fn token_equal(a : String, b : String) -> Bool {
  let mut different = a.length() ^ b.length()
  for i in 0..<b.length() {
    different = different |
      ((if i < a.length() { a[i].to_int() } else { 0 }) ^ b[i].to_int())
  }
  different == 0
}

///|
fn bearer_matches(header : String, token : String) -> Bool {
  guard header.find(" ") is Some(separator) &&
    header[:separator].to_owned().to_lower() == "bearer" else {
    return false
  }
  let mut offset = separator + 1
  while offset < header.length() && header[offset] == ' ' {
    offset += 1
  }
  token_equal(header[offset:].to_owned(), token)
}

///|
fn trace_denial(
  cfg : @config.ReceiverSpec,
  stats : ReceiverStats,
  peer : @socket.Addr,
  code : Int32,
  health~ : Bool,
) -> Unit {
  if !cfg.log_denied_peers {
    return
  }
  let now = @async.now()
  if stats.last_denial_log is Some(last) && now - last < 1000L {
    return
  }
  stats.last_denial_log = Some(now)
  let endpoint = if health { "health" } else { "ingest" }
  println(
    "MoonTelemetry access denied endpoint=\{endpoint} status=\{code} peer=\{ip_key(peer)}",
  )
}
