# Project scope

0.1.9 limits inbound HTTP/1.1 lines, field counts and field bytes during reads.
The [supported subset](COMPATIBILITY.md) rejects ambiguous framing. Inbound
TLS still requires a trusted proxy. Outbound OTLP can select a PEM trust bundle
per HTTPS exporter. 0.1.10 is an unreleased candidate. It rejects oversized parsed final response metadata and parsed trailers after HTTP parsing. This is not a pre-allocation wire limit. The pinned async HTTP client can allocate response status lines, headers, informational responses, chunk-size lines and trailer metadata before these checks; use an administrator-controlled upstream or a trusted gateway enforcing wire limits. Outbound responses from arbitrary hostile servers are outside this resource-boundary contract.

MoonTelemetry is a native MoonBit observability Collector. It receives Logs,
Metrics and Traces over OTLP/HTTP, processes them in configured order and fans
out to independently bounded destination queues. Applications instrument with
an SDK; the Collector runs as a separate service.

Data adapters, configuration, orchestration, network handling, processors,
exporters, CLI, examples, tests, benchmarks and automation use MoonBit.
Generated protocol models and async I/O are dependencies. A small original C
shim supplies operating-system RSS measurements on native platforms.

Native is the deployment target. JSON configuration is strict. Components
extend through MoonBit traits and factory registration. Receiver, processor,
exporter and service contracts stay separate. Shared exporter instances
serialize sends and close after active sends finish.

Bounded all/any/not predicates, typed record/resource attributes and log severity
are shared by exclusion filtering and per-record routing. Routing uses only
pipeline-attached destinations, after processing and batching. Plugin
registration uses a versioned source API. Health JSON exposes queue and
destination details. Optional process-wide self metrics use a dedicated
OTLP/HTTP destination with fixed metric names and no per-record labels.
See [routing and self metrics](docs/ROUTING_AND_SELF_METRICS.md).

In 0.1.7 strict admission reserves the original packet size and one slot on
every attached output. Processing can expand a packet beyond its reservation.
Unselected destinations are counted separately from overflow and export loss.
An optional final self-metrics send after drain adds up to 5 seconds of
cooperative waiting. Large decodes yield before and after synchronous work.
An individual decode remains non-preemptible.
Synchronous transforms share this limitation. The receiver checks
`processing_timeout_ms` after decoding. An overrun can delay other connections
before the receiver returns 503. Normal model re-encoding may drop unknown
Protobuf fields. Metrics and traces receive structural checks only, as
detailed in the [compatibility matrix](COMPATIBILITY.md).

This 0.1.x project remains experimental. Volatile queues, bounded retries,
logical memory budgets and rotating files do not provide durable delivery,
exactly-once semantics, a hard RSS ceiling or a filesystem security boundary.
See [compatibility](COMPATIBILITY.md), [operations](docs/OPERATIONS.md) and
[security policy](SECURITY.md) for concrete contracts.

gRPC, YAML, profiles, durable queues, tail sampling, dashboard and distributed
coordination are outside the current implementation. Long-duration production
qualification remains separate from focused regressions and the explicitly
dated synthetic load evidence recorded in [validation](docs/VALIDATION.md).
Container/TLS templates have a synthetic Linux CI check. Target hosts,
certificate operations and deployment capacity require separate qualification.
