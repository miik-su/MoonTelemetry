# Changelog

## 0.1.10 (unreleased candidate)

- Reject hard-linked output and rotation files, dangling symlinks and late link collisions; CLI reports configuration failures without revealing private values.
- Reject oversized parsed final HTTP response metadata, cookies and oversized parsed trailers, without retrying invalid responses. These checks occur after the pinned HTTP client parses metadata; they do not cap wire allocations. Use administrator-controlled upstreams or a trusted gateway that enforces wire limits.
- Add candidate-specific release gates for Native suites and fuzz regression, and distinguish previous versions, source evidence and linked-library redistribution duties.

## 0.1.9

- Enforce HTTP/1.1 line, field and framing limits before body admission. Reject repeated fields, ambiguous lengths, chunk extensions and trailers. Review COMPATIBILITY.md before upgrading.
- Add HTTPS exporter ca_file support and TLS host rejection checks. Source consumers constructing ExportPolicy must supply ca_file (None for system roots).
- Limit Nginx request headers, run C shim sanitizer probes and check upstream advisory listings. Guard against omissions in package CI.

## 0.1.8

- Discard interrupted batches without re-encoding. Clear batch reservations before releasing remaining input holds.
- Clarify HTTP dates, routing counters and legacy health aliases. Exercise wall-clock timestamps and shutdown accounting.
- Add SPDX headers and record the pinned protobuf runtime file comparison.

## 0.1.7

- Reserve strict output capacity across input admission and batches. Authenticate enabled endpoints before method and media checks.
- Reuse packets on broadcast-only pipelines, size batch inputs once and evaluate routing predicates once per record.
- Expose selection, fallback, deduplication and failure counters. Add an opt-in post-drain self-metrics timeout (default off).
- Add macOS Native checks and a mixed metric-type benchmark. Source users constructing SelfMetricsSpec directly must supply final_timeout_ms (0 preserves previous behavior).

## 0.1.6

- Preserve in-flight exports, Retry-After waits, retry budgets and total deadlines during drain.
- Count retries when invoking HTTP POST and report final local shutdown accounting as JSON on stderr.
- Separate load-client rejections, receiver totals and Collector termination in mixed-load evidence.

## 0.1.5

- Export cumulative business retry attempts and failed batches over OTLP.
  Shared destinations count once and the self-metrics exporter is excluded.

- Match IP allowlists by canonical socket address, including IPv4-mapped IPv6.
- Add independent health source lists, optional probe connection headroom and
  rate-limited access diagnostics. Existing health source policy is inherited.
- Add a secured quickstart and dedicated access-control regression coverage.
- Match the accepted socket's actual peer on dual-stack listeners and honor
  payload guard order independently in each pipeline.
- Use Unix timestamps for metrics, failure records and Retry-After dates.
  Keep rate limits, deadlines and elapsed timing on the monotonic clock.
- Bound encoded JSON output before allocation, preserve private POSIX file
  modes, and reuse one encoded request across OTLP retries.
- Accept case-insensitive Bearer schemes and HTTP(S) endpoint schemes. Validate
  legacy AnyValue operands and reject log severity conditions on other signals.
- Return HTTP authentication and method headers and support 100 Continue.

## 0.1.4

- Add per-record conditional routing after processors and batching, with
  multi-target matches, target deduplication, fallback and copy accounting.
- Add independent OTLP/HTTP export of fixed process-level cumulative counters
  and gauges, derived from existing runtime statistics.
- Add configuration, privacy, routing and dual-encoding export regressions.

## 0.1.3 — source maintenance candidate

- Preserve the requested OTLP response encoding for source-policy rejection;
  classify total-budget-clipped attempt timeouts consistently on both platforms.
- Expand typed AnyValue and trace-relationship model checks, privacy/filter
  integration and bounded filter configuration mutation seeds.
- Add package-content/license/version checks, manifest provenance, separate
  process quickstart checks and dated synthetic evidence. All automation is
  MoonBit; no registry publication is performed.
- Clarify code/data/protocol licenses, plugin trust, compatibility evidence,
  deployment assumptions and the maintained roadmap. Supply unqualified
  container/TLS templates without claiming deployment certification.
- Remove the redundant force-flush before SDK shutdown that emitted the same
  cumulative metric snapshot twice in the demo. Verify one log, metric point
  and span reaches a separate Collector process and its file output.
- Version plugin registration contracts without breaking default v1 callers;
  reject incompatible registrations before mutating names. Reject invalid
  plugin rejection counts instead of recording false success. Add shared
  destination timing/call statistics and logical/request budget headroom.
- Add bounded exclusion filters with all/any/not, resource attributes,
  existence/prefix predicates and log severity comparisons; preserve legacy
  attribute equality configuration. Conditions reject unknown fields and
  enforce explicit depth/node/string limits before processing telemetry.

## 0.1.2 — 2026-11-14

- Grow request-body/decompression reservations incrementally; release them on
  errors and cancellation. Bound total export time including lock wait/backoff.
- Separate liveness/readiness, add opt-in overload rejection and a strict privacy
  example; document volatile admission and structural metric-validation limits.
- Fix metric nested protobuf lengths for signed zigzag fields. Accept quoted
  finite doubles while rejecting overflow, preserving explicit nonfinite values.
- Expand Go Collector fixture roundtrips to five metric branches and complex
  logs/traces, with 14 differential boundary cases and checksum-pinned helpers.
- Add CLI/receiver key CI checks, compiler-counter mutation feedback, committed
  corpus replay, dependency-manifest policy/provenance and Linux lifecycle faults.
- Publish dated synthetic raw results and generated delivery-loss charts.
  Correct the benchmark's async sample-ID race; preserve older affected evidence
  and its transport errors without treating its latency as qualified.
- Document ecosystem differentiation and architecture-reference licensing;
  add distribution guidance and a runnable protocol-library example.

## 0.1.1 — 2026-11-08

- Shared request/queue/workspace budgets, configurable parsing limits and RSS observation.
- Exact 64-bit numeric JSON input, future enums, packed/unpacked interoperability,
  semantic IDs, duplicate-key rejection and strict successful-response validation.
- Persistent serialized HTTP destinations, Retry-After seconds/HTTP dates, jitter,
  configurable response limits and per-plugin close deadlines.
- Endpoint/listener/file collision validation, bounded JSONL rotation, authenticated
  ingress/health, source allowlists, slow-body protection and nested redaction.
- Combined file-retention budgets, Windows path-alias guards, oversized archive
  preflight and component-specific failure accounting without exception payloads.
- Component catalog/version generation, upstream descriptor consistency checks,
  deterministic malformed-input regression tests and a Collector-level benchmark.
- Startup-failure plugin cleanup, strict generated-interface/format checks on a
  fixed toolchain, successful Windows/Linux key CI, lossless real Go Collector
  roundtrip and a ten-minute HTTP run with no loss of accepted records.

This is a pre-production release. It does not add gRPC, durable queues or
exactly-once delivery. See COMPATIBILITY.md for explicit support boundaries.

## 0.1.0

Initial native Collector implementation with three signals, processors,
independent exporter queues, JSON configuration, CLI and SDK examples.
