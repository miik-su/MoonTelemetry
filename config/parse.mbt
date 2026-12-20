// SPDX-FileCopyrightText: 2026 MoonTelemetry contributors
// SPDX-License-Identifier: Apache-2.0

///|
fn error(
  path : String,
  message : String,
) -> Unit raise @component.CollectorError {
  raise @component.Configuration(path + ": " + message)
}

///|
fn object(
  j : Json,
  path : String,
) -> Map[String, Json] raise @component.CollectorError {
  match j {
    Object(m) => m
    _ => {
      error(path, "expected object")
      Map([])
    }
  }
}

///|
fn fields(
  m : Map[String, Json],
  allowed : Array[String],
  path : String,
) -> Unit raise @component.CollectorError {
  for k, _ in m {
    if !allowed.contains(k) {
      error(path + "." + k, "unknown field")
    }
  }
}

///|
fn text(
  m : Map[String, Json],
  k : String,
  default : String,
  path : String,
) -> String raise @component.CollectorError {
  match m.get(k) {
    None => default
    Some(String(s)) => s
    _ => {
      error(path + "." + k, "expected string")
      ""
    }
  }
}

///|
fn number(
  m : Map[String, Json],
  k : String,
  default : Int32,
  path : String,
  max~ : Int32 = 1073741824,
  min~ : Int32 = 1,
) -> Int32 raise @component.CollectorError {
  match m.get(k) {
    None => default
    Some(Number(n, ..)) if n >= min.to_double() &&
      n <= max.to_double() &&
      n.to_int().to_double() == n => n.to_int()
    _ => {
      error(path + "." + k, "expected positive integer within limit")
      0
    }
  }
}

///|
fn boolean(
  m : Map[String, Json],
  k : String,
  default : Bool,
  path : String,
) -> Bool raise @component.CollectorError {
  match m.get(k) {
    None => default
    Some(True) => true
    Some(False) => false
    _ => {
      error(path + "." + k, "expected boolean")
      false
    }
  }
}

///|
fn names(
  m : Map[String, Json],
  k : String,
  path : String,
) -> Array[String] raise @component.CollectorError {
  let out = []
  match m.get(k) {
    Some(Array(a)) =>
      for v in a {
        match v {
          String(s) if !s.is_empty() && !out.contains(s) => out.push(s)
          _ => error(path + "." + k, "expected unique nonempty string IDs")
        }
      }
    _ => error(path + "." + k, "expected array")
  }
  out
}

///|
fn component_type(id : String) -> String {
  id.split("/").next().unwrap_or("").to_owned()
}

///|
fn action(j : Json, path : String) -> @processor.Action raise {
  let m = object(j, path)
  fields(m, ["action", "key", "value"], path)
  let key = text(m, "key", "", path)
  if key.is_empty() {
    error(path, "action key required")
  }
  let op = text(m, "action", "upsert", path)
  if op == "delete" {
    return @processor.Delete(key)
  }
  let value = m.get("value").unwrap_or(Json::null())
  // A generated AnyValue decoder validates the typed value later; require the
  // OTLP oneof shape up front, including for unused components.
  let v = object(value, path + ".value")
  fields(
    v,
    [
      "stringValue", "boolValue", "intValue", "doubleValue", "bytesValue", "arrayValue",
      "kvlistValue",
    ],
    path + ".value",
  )
  if v.length() != 1 {
    error(path, "value must contain one OTLP AnyValue field")
  }
  let _ = @data.from_json(Logs, {
    "resourceLogs": [
      {
        "resource": {
          "attributes": [{ "key": Json::string(key), "value": value }],
        },
      },
    ],
  })
  match op {
    "upsert" => @processor.Upsert(key, value)
    "insert" => @processor.Insert(key, value)
    "update" => @processor.Update(key, value)
    _ => {
      error(path, "unknown action")
      @processor.Delete(key)
    }
  }
}

///|
fn processor_spec(
  id : String,
  j : Json,
  factories : @component.Factories,
) -> ProcessorSpec raise {
  let m = object(j, "processors." + id)
  let p = "processors." + id
  match component_type(id) {
    "redaction" => {
      fields(m, ["keys", "body", "mode", "allowlist"], p)
      let keys = if m.contains("keys") {
        names(m, "keys", p)
      } else {
        [
          "authorization", "password", "token", "api_key", "secret", "access_token",
          "cookie", "session_id",
        ]
      }
      let mode = text(m, "mode", "mask", p)
      if mode != "mask" && mode != "remove" {
        error(p, "redaction mode must be mask or remove")
      }
      let allowlist = if m.contains("allowlist") {
        Some(names(m, "allowlist", p))
      } else {
        None
      }
      Transform(
        @processor.Redaction(
          keys~,
          allowlist~,
          remove=mode == "remove",
          body=boolean(m, "body", false, p),
        ),
      )
    }
    "memory_limiter" | "payload_size_guard" => {
      fields(m, ["max_bytes"], p)
      Memory(number(m, "max_bytes", 16777216, p))
    }
    "batch" => {
      fields(m, ["size", "timeout_ms", "max_bytes"], p)
      Batch(
        size=number(m, "size", 512, p),
        timeout_ms=number(m, "timeout_ms", 1000, p, max=600000),
        max_bytes=number(m, "max_bytes", 16777216, p),
      )
    }
    "attributes" | "resource" => {
      fields(m, ["actions"], p)
      let a = match m.get("actions") {
        Some(Array(a)) => a.map(j => action(j, p + ".actions"))
        _ => {
          error(p, "actions array required")
          []
        }
      }
      Transform(
        if component_type(id) == "resource" {
          @processor.Resource(a)
        } else {
          @processor.Attributes(a)
        },
      )
    }
    "filter" => {
      if !m.contains("key") && !m.contains("equals") {
        return Transform(@processor.DropMatching(@processor.Filter::parse(j)))
      }
      fields(m, ["key", "equals"], p)
      let key = text(m, "key", "", p)
      if key.is_empty() || !m.contains("equals") {
        error(p, "key and equals required")
      }
      Transform(@processor.checked_legacy_filter(key, m.get("equals").unwrap()))
    }
    _ => Plugin(factories.processor(component_type(id), j))
  }
}

///|
pub fn parse(
  source : String,
  env~ : (String) -> String? = _ => None,
  factories~ : @component.Factories = @component.Factories::new(),
) -> Config raise {
  validate_keys(source)
  let root = object(expand(@json.parse(source), env), "config")
  fields(
    root,
    ["receivers", "processors", "exporters", "service", "limits"],
    "config",
  )
  // Reject unused components before invoking any custom factory.
  let used_receivers : Map[String, Bool] = Map([])
  let used_processors : Map[String, Bool] = Map([])
  let used_exporters : Map[String, Bool] = Map([])
  let planned_service = object(
    root.get("service").unwrap_or(Json::null()),
    "service",
  )
  for
    id, j in object(
      planned_service.get("pipelines").unwrap_or(Json::null()),
      "service.pipelines",
    ) {
    let m = object(j, "service.pipelines." + id)
    for name in names(m, "receivers", id) {
      used_receivers[name] = true
    }
    for name in names(m, "processors", id) {
      used_processors[name] = true
    }
    for name in names(m, "exporters", id) {
      used_exporters[name] = true
    }
  }
  let self_metrics = parse_self_metrics(planned_service.get("self_metrics"))
  if self_metrics is Some(metrics) {
    if used_exporters.contains(metrics.exporter) {
      error(
        "service.self_metrics.exporter", "must be dedicated to self metrics",
      )
    }
    used_exporters[metrics.exporter] = true
  }
  let limits_config = object(root.get("limits").unwrap_or({}), "limits")
  fields(
    limits_config,
    [
      "max_records_per_request", "max_attributes_per_record", "max_total_fields_per_request",
      "max_nesting_depth",
    ],
    "limits",
  )
  let limits : @data.Limits = {
    max_records_per_request: number(
      limits_config,
      "max_records_per_request",
      100000,
      "limits",
      max=100000,
    ),
    max_attributes_per_record: number(
      limits_config,
      "max_attributes_per_record",
      256,
      "limits",
      max=256,
    ),
    max_total_fields_per_request: number(
      limits_config,
      "max_total_fields_per_request",
      1000000,
      "limits",
      max=1000000,
    ),
    max_nesting_depth: number(
      limits_config,
      "max_nesting_depth",
      64,
      "limits",
      max=64,
    ),
  }
  let receivers = Map([])
  let processors = Map([])
  let exporters = Map([])
  let response_limits = Map([])
  let export_policies = Map([])
  let registry = @component.builtins()
  for
    id, j in object(root.get("receivers").unwrap_or(Json::null()), "receivers") {
    let p = "receivers." + id
    if !used_receivers.contains(id) {
      error(p, "unreferenced component")
    }
    if !registry.contains(component_type(id), Receiver) {
      error(p, "unknown receiver type")
    }
    let m = object(j, p)
    fields(
      m,
      [
        "host", "port", "max_body_bytes", "timeout_ms", "max_connections", "header_timeout_ms",
        "body_idle_timeout_ms", "processing_timeout_ms", "health_enabled", "health_token",
        "auth_token", "allowed_ips", "health_allowed_ips", "health_connection_reserve",
        "allow_remote_without_auth", "log_denied_peers",
      ],
      p,
    )
    let host = text(m, "host", "127.0.0.1", p)
    if host.is_empty() {
      error(p, "host must not be empty")
    }
    receivers[id] = ReceiverSpec::{
      header_timeout_ms: number(m, "header_timeout_ms", 3000, p, max=600000),
      body_idle_timeout_ms: number(
        m,
        "body_idle_timeout_ms",
        3000,
        p,
        max=600000,
      ),
      processing_timeout_ms: number(
        m,
        "processing_timeout_ms",
        1000,
        p,
        max=600000,
      ),
      health_enabled: boolean(
        m,
        "health_enabled",
        ["127.0.0.1", "::1", "localhost"].contains(host.to_lower()),
        p,
      ),
      health_token: text(m, "health_token", "", p),
      auth_token: text(m, "auth_token", "", p),
      allowed_ips: if m.contains("allowed_ips") {
        names(m, "allowed_ips", p)
      } else {
        []
      },
      health_allowed_ips: if m.contains("health_allowed_ips") {
        Some(names(m, "health_allowed_ips", p))
      } else {
        None
      },
      health_connection_reserve: number(
        m,
        "health_connection_reserve",
        0,
        p,
        min=0,
        max=16,
      ),
      log_denied_peers: boolean(m, "log_denied_peers", false, p),
      allow_remote_without_auth: boolean(
        m, "allow_remote_without_auth", false, p,
      ),
      host,
      port: number(m, "port", 4318, p, max=65535),
      max_body_bytes: number(m, "max_body_bytes", 33554432, p),
      timeout_ms: number(m, "timeout_ms", 10000, p, max=600000),
      max_connections: number(m, "max_connections", 32, p, max=65536),
    }
    let receiver = receivers[id]
    if !["127.0.0.1", "::1", "localhost"].contains(host.to_lower()) &&
      receiver.auth_token.is_empty() &&
      !receiver.allow_remote_without_auth {
      error(
        p, "non-loopback listeners require auth_token or explicit allow_remote_without_auth",
      )
    }
    for
      (field, ips) in [
        ("allowed_ips", receiver.allowed_ips),
        ("health_allowed_ips", receiver.health_allowed_ips.unwrap_or([])),
      ] {
      for ip in ips {
        let _ = @socket.Addr::parse(
          (if ip.contains(":") { "[" + ip + "]" } else { ip }) + ":1",
        ) catch {
          _ =>
            raise @component.Configuration(
              p + "." + field + ": expected literal IP addresses",
            )
        }
      }
    }
    if receiver.health_allowed_ips is Some(ips) && ips.is_empty() {
      error(
        p + ".health_allowed_ips",
        "expected at least one IP or omit to inherit allowed_ips",
      )
    }
    if !receiver.health_enabled && receiver.health_connection_reserve > 0 {
      error(p + ".health_connection_reserve", "requires health_enabled")
    }
    if receiver.health_enabled &&
      receiver.health_token.is_empty() &&
      !["127.0.0.1", "::1", "localhost"].contains(host.to_lower()) {
      error(
        p, "health_token required when enabling health on a non-loopback listener",
      )
    }
    if receiver.health_enabled &&
      !receiver.health_token.is_empty() &&
      receiver.health_token == receiver.auth_token &&
      !["127.0.0.1", "::1", "localhost"].contains(host.to_lower()) {
      error(
        p, "non-loopback listeners require distinct ingest and health tokens",
      )
    }
  }
  for id, j in object(root.get("processors").unwrap_or({}), "processors") {
    if !used_processors.contains(id) {
      error("processors." + id, "unreferenced component")
    }
    processors[id] = processor_spec(id, j, factories)
  }
  for
    id, j in object(root.get("exporters").unwrap_or(Json::null()), "exporters") {
    let p = "exporters." + id
    if !used_exporters.contains(id) {
      error(p, "unreferenced component")
    }
    let m = object(j, p)
    exporters[id] = match component_type(id) {
      "debug" => {
        fields(m, ["detailed"], p)
        Debug(detailed=boolean(m, "detailed", false, p))
      }
      "file" => {
        fields(m, ["path", "max_bytes", "max_files"], p)
        let path = text(m, "path", "", p)
        if path.is_empty() {
          error(p, "path required")
        }
        RotatingFile(
          path=file_path(path),
          max_bytes=number(m, "max_bytes", 67108864, p),
          max_files=number(m, "max_files", 5, p, max=100),
        )
      }
      "otlp" => {
        fields(
          m,
          [
            "endpoint", "json", "timeout_ms", "attempt_timeout_ms", "total_timeout_ms",
            "max_retry_delay_ms", "retries", "max_response_bytes", "ca_file",
          ],
          p,
        )
        response_limits[id] = number(
          m,
          "max_response_bytes",
          4194304,
          p,
          max=67108864,
        )
        let endpoint = text(m, "endpoint", "", p)
        let parsed = self_endpoint(endpoint)
        let ca_file = if m.contains("ca_file") {
          if !parsed.origin.has_prefix("https://") {
            error(p + ".ca_file", "custom roots require HTTPS")
          }
          Some(file_path(text(m, "ca_file", "", p)))
        } else {
          None
        }
        if m.contains("timeout_ms") && m.contains("attempt_timeout_ms") {
          error(p, "timeout_ms and attempt_timeout_ms are aliases; choose one")
        }
        export_policies[id] = ExportPolicy::{
          ca_file,
          total_timeout_ms: number(m, "total_timeout_ms", 30000, p, max=600000),
          max_retry_delay_ms: number(
            m,
            "max_retry_delay_ms",
            10000,
            p,
            max=600000,
          ),
        }
        Otlp(
          endpoint~,
          json=boolean(m, "json", false, p),
          timeout_ms=number(
            m,
            if m.contains("attempt_timeout_ms") {
              "attempt_timeout_ms"
            } else {
              "timeout_ms"
            },
            10000,
            p,
            max=600000,
          ),
          retries=number(m, "retries", 3, p, max=10, min=0),
        )
      }
      _ => Plugin(factories.exporter(component_type(id), j))
    }
  }
  let service = object(root.get("service").unwrap_or(Json::null()), "service")
  fields(
    service,
    [
      "pipelines", "queue_capacity", "queue_bytes", "shutdown_timeout_ms", "memory_budget_bytes",
      "request_memory_budget_bytes", "max_total_connections", "file_budget_bytes",
      "delivery_policy", "self_metrics",
    ],
    "service",
  )
  let pipelines = []
  let delivery_policy = text(
    service, "delivery_policy", "best_effort", "service",
  )
  if delivery_policy != "best_effort" && delivery_policy != "reject_on_overload" {
    error(
      "service.delivery_policy", "expected best_effort or reject_on_overload; durable delivery is unsupported",
    )
  }
  for
    id, j in object(
      service.get("pipelines").unwrap_or(Json::null()),
      "service.pipelines",
    ) {
    let p = "service.pipelines." + id
    let signal = match @data.signal_from_name(component_type(id)) {
      Some(s) => s
      None => {
        error(p, "unknown signal")
        @data.Signal::Logs
      }
    }
    let m = object(j, p)
    fields(m, ["receivers", "processors", "exporters", "routing"], p)
    let rs = names(m, "receivers", p)
    let ps = names(m, "processors", p)
    let es = names(m, "exporters", p)
    if rs.is_empty() || es.is_empty() {
      error(p, "receiver and exporter required")
    }
    for r in rs {
      if !receivers.contains(r) {
        error(p, "unknown receiver " + r)
      }
    }
    for e in es {
      if !exporters.contains(e) {
        error(p, "unknown exporter " + e)
      }
    }
    let specs = []
    for i, id in ps {
      match processors.get(id) {
        Some(spec) => {
          if spec is Batch(..) && i != ps.length() - 1 {
            error(p, "batch must be last")
          }
          if spec is Transform(@processor.DropMatching(filter)) &&
            !filter.supports(signal) {
            error(p, "severityNumber filter requires a logs pipeline")
          }
          specs.push(spec)
        }
        None => error(p, "unknown processor " + id)
      }
    }
    pipelines.push(PipelineSpec::{
      id,
      signal,
      receivers: rs,
      processors: specs,
      processor_ids: ps,
      exporters: es,
      routing: parse_routing(m.get("routing"), es, signal, p + ".routing"),
    })
  }
  if pipelines.is_empty() {
    error("service.pipelines", "at least one pipeline required")
  }
  if self_metrics is Some(metrics) && !exporters.contains(metrics.exporter) {
    error("service.self_metrics.exporter", "unknown exporter")
  }
  let file_paths : Map[String, Bool] = Map([])
  for _, spec in exporters {
    if spec is RotatingFile(path~, ..) {
      if file_paths.contains(path) {
        error("exporters", "duplicate normalized file path")
      }
      file_paths[path] = true
    }
  }
  let listeners : Array[(String, Int32)] = []
  for id, r in receivers {
    if pipelines.any(p => p.receivers.contains(id)) {
      for previous in listeners {
        if previous.1 == r.port &&
          (
            previous.0 == r.host.to_lower() ||
            ["0.0.0.0", "::", "[::]"].contains(previous.0) ||
            ["0.0.0.0", "::", "[::]"].contains(r.host)
          ) {
          error("receivers", "overlapping listener endpoints")
        }
      }
      listeners.push((r.host.to_lower(), r.port))
    }
  }
  let memory_budget_bytes = number(
    service, "memory_budget_bytes", 1073741824, "service",
  )
  let file_budget_bytes = number(
    service,
    "file_budget_bytes",
    1073741824,
    "service",
    max=2147483647,
  )
  let mut retained_files = 0L
  for _, spec in exporters {
    if spec is RotatingFile(max_bytes~, max_files~, ..) {
      retained_files += max_bytes.to_int64() * max_files.to_int64()
    }
  }
  if retained_files > file_budget_bytes.to_int64() {
    error("service.file_budget_bytes", "combined file retention exceeds budget")
  }
  let request_memory_budget_bytes = number(
    service, "request_memory_budget_bytes", 268435456, "service",
  )
  let max_total_connections = number(
    service,
    "max_total_connections",
    1024,
    "service",
    max=65536,
  )
  if request_memory_budget_bytes > memory_budget_bytes {
    error("service", "request budget exceeds global budget")
  }
  let mut connections = 0L
  for id, r in receivers {
    if pipelines.any(p => p.receivers.contains(id)) {
      connections += (r.max_connections + r.health_connection_reserve).to_int64()
      if (r.max_body_bytes + 1).min(8192).to_int64() * 3L >
        request_memory_budget_bytes.to_int64() {
        error(
          "receivers." + id,
          "request budget must cover the initial read chunk",
        )
      }
    }
  }
  if connections > max_total_connections.to_int64() {
    error("service", "total receiver connection limit exceeded")
  }
  {
    memory_budget_bytes,
    delivery_policy,
    file_budget_bytes,
    limits,
    response_limits,
    export_policies,
    request_memory_budget_bytes,
    max_total_connections,
    receivers,
    exporters,
    pipelines,
    self_metrics,
    queue_capacity: number(service, "queue_capacity", 64, "service", max=65536),
    queue_bytes: number(service, "queue_bytes", 33554432, "service"),
    shutdown_timeout_ms: number(
      service,
      "shutdown_timeout_ms",
      30000,
      "service",
      max=600000,
    ),
  }
}

///|
fn expand(
  j : Json,
  env : (String) -> String?,
) -> Json raise @component.CollectorError {
  match j {
    String(s) if s.has_prefix("${env:") && s.has_suffix("}") => {
      let name = s[6:s.length() - 1].to_owned()
      match env(name) {
        Some(v) => Json::string(v)
        None => {
          error("environment", "missing variable " + name)
          Json::null()
        }
      }
    }
    Object(m) => {
      let out = Map([])
      for k, v in m {
        out[k] = expand(v, env)
      }
      Json::object(out)
    }
    Array(a) => Json::array(a.map(j => expand(j, env)))
    _ => j
  }
}
