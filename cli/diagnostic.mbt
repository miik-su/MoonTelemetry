// SPDX-FileCopyrightText: 2026 MoonTelemetry contributors
// SPDX-License-Identifier: Apache-2.0

///|
/// Project a configuration exception onto fixed diagnostic text. Messages in
/// the library API can contain administrator-supplied names, expanded values,
/// paths or plugin text. Never echo them from the default CLI.
pub fn configuration_diagnostic(message : String) -> String {
  let section = if message.has_prefix("receivers.") ||
    message.has_prefix("receivers:") {
    "receiver configuration"
  } else if message.has_prefix("processors.") ||
    message.has_prefix("processors:") {
    "processor configuration"
  } else if message.has_prefix("exporters.") || message.has_prefix("exporters:") {
    "exporter configuration"
  } else if message.has_prefix("service.") || message.has_prefix("service:") {
    "service configuration"
  } else if message.has_prefix("endpoint:") {
    "exporter endpoint"
  } else if message.has_prefix("file.path:") {
    "exporter file path"
  } else if message.has_prefix("environment:") {
    "environment reference"
  } else {
    "configuration"
  }
  // The output always comes from these constants, never from an exception
  // substring. Keep a generic fallback for errors introduced by future code.
  let reasons = [
    "usage: moontelemetry <run|validate> --config <file.json> | version | components",
    "exporter file must be private with exactly one hard link", "exporter output must be a regular non-symlink file",
    "exporter files or rotation archives overlap", "exporter output metadata unavailable",
    "exporter parent directory unavailable", "existing exporter file exceeds rotation limit",
    "expected readable PEM CA bundle (regular file up to 4 MiB)", "duplicate normalized file path",
    "combined file retention exceeds budget", "global budget must cover workspaces, request budget and queue headroom",
    "global budget cannot cover pipeline workspaces", "batch max_bytes must not exceed service.queue_bytes",
    "request budget exceeds global budget", "total receiver connection limit exceeded",
    "receiver names resolve to the same listener endpoint", "receiver endpoint unavailable",
    "overlapping listener endpoints", "non-loopback listeners require auth_token or explicit allow_remote_without_auth",
    "health_token required when enabling health on a non-loopback listener", "non-loopback listeners require distinct ingest and health tokens",
    "expected literal IP addresses", "expected at least one IP or omit to inherit allowed_ips",
    "requires health_enabled", "host must not be empty", "custom roots require HTTPS",
    "timeout_ms and attempt_timeout_ms are aliases; choose one", "expected best_effort or reject_on_overload; durable delivery is unsupported",
    "at least one pipeline required", "receiver and exporter required", "expected unique nonempty string IDs",
    "expected positive integer within limit", "expected object", "expected string",
    "expected boolean", "expected array", "unknown field", "missing variable", "unreferenced component",
    "unknown receiver type", "unknown receiver", "unknown exporter type", "unknown exporter",
    "unknown processor type", "unknown processor", "unknown signal", "batch must be last",
    "invalid filter condition", "severityNumber filter requires a logs pipeline",
    "severityNumber routing condition requires a logs pipeline", "fallback must name at least one attached exporter",
    "rule must name an attached exporter", "unused attached exporter", "expected 1–16 rules and at most 16 attached exporters",
    "redaction mode must be mask or remove", "actions array required", "key and equals required",
    "action key required", "unknown action", "value must contain one OTLP AnyValue field",
    "path required", "control character forbidden", "UNC/device paths unsupported",
    "path escapes root", "nonportable file character", "nonportable file name", "file name required",
    "whitespace/control characters are forbidden", "HTTP(S) scheme required", "userinfo query and fragment are forbidden",
    "host required", "invalid IPv6 authority", "invalid IPv6 address", "invalid IPv4 address",
    "IPv6 addresses require brackets", "invalid port", "empty port", "port out of range",
    "invalid hostname", "invalid hostname character", "invalid DNS label", "dot segments and escaped paths unsupported",
  ]
  for reason in reasons {
    if message == reason ||
      message.has_prefix(reason + ": ") ||
      message.has_prefix(reason + " ") ||
      message.has_suffix(": " + reason) ||
      message.contains(": " + reason + " ") {
      return section + ": " + reason
    }
  }
  section +
  ": invalid or inconsistent settings (check fields and component references)"
}
