// SPDX-FileCopyrightText: 2026 MoonTelemetry contributors
// SPDX-License-Identifier: Apache-2.0

///|
pub(all) enum ProcessorSpec {
  Plugin(&@component.Processor)
  Transform(@processor.Transform)
  Memory(Int32)
  Batch(size~ : Int32, timeout_ms~ : Int32, max_bytes~ : Int32)
}

///|
pub(all) enum ExporterSpec {
  Plugin(&@component.Exporter)
  Debug(detailed~ : Bool)
  File(String)
  RotatingFile(path~ : String, max_bytes~ : Int32, max_files~ : Int32)
  Otlp(endpoint~ : String, json~ : Bool, timeout_ms~ : Int32, retries~ : Int32)
}

///|
pub struct ExportPolicy {
  ca_file : String?
  total_timeout_ms : Int32
  max_retry_delay_ms : Int32
}

///|
pub struct ReceiverSpec {
  host : String
  port : Int32
  max_body_bytes : Int32
  timeout_ms : Int32
  max_connections : Int32
  header_timeout_ms : Int32
  body_idle_timeout_ms : Int32
  processing_timeout_ms : Int32
  health_enabled : Bool
  health_token : String
  auth_token : String
  allowed_ips : Array[String]
  health_allowed_ips : Array[String]?
  health_connection_reserve : Int32
  log_denied_peers : Bool
  allow_remote_without_auth : Bool
}

///|
pub struct PipelineSpec {
  id : String
  signal : @data.Signal
  receivers : Array[String]
  processors : Array[ProcessorSpec]
  processor_ids : Array[String]
  exporters : Array[String]
  routing : RoutingSpec?
}

///|
pub struct RoutingSpec {
  rules : Array[(String, @processor.Filter)]
  default_exporters : Array[String]
}

///|
pub struct SelfMetricsSpec {
  exporter : String
  instance_id : String
  interval_ms : Int32
  final_timeout_ms : Int32
}

///|
pub struct Config {
  delivery_policy : String
  limits : @data.Limits
  response_limits : Map[String, Int32]
  export_policies : Map[String, ExportPolicy]
  memory_budget_bytes : Int32
  file_budget_bytes : Int32
  request_memory_budget_bytes : Int32
  max_total_connections : Int32
  receivers : Map[String, ReceiverSpec]
  exporters : Map[String, ExporterSpec]
  pipelines : Array[PipelineSpec]
  self_metrics : SelfMetricsSpec?
  queue_capacity : Int32
  queue_bytes : Int32
  shutdown_timeout_ms : Int32
}
