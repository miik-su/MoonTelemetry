# Operations and delivery semantics

## HTTP request limits

Since 0.1.9 the receiver enters raw mode before reading HTTP requests. It reads
up to 8192 bytes at a time and preserves lookahead for subsequent requests.
Before authentication each request line and field line is limited to 8192 bytes
excluding CRLF. The field section may contain up to 100 fields and 32768 bytes
including CRLF and the final blank line. Excess head data yields 431, invalid
framing 400 and header timeout 408. Errors close the connection. Header storage
is separately bounded per connection, outside body accounting.

Send decimal Content-Length or plain chunked data with size lines up to 64 bytes.
Without either framing header the body is empty. The receiver checks declared
length before 100 Continue. Chunked and decompressed bodies retain cumulative
size limits. See the [compatibility restrictions](../COMPATIBILITY.md).

## Admission and memory

Start with examples/collector.json. Listener defaults are loopback, 32 MiB
maximum body, 32 connections, 3 s header deadline, 3 s body-idle deadline,
1 s processing deadline and 10 s total request deadline. Connections can serve
multiple requests; idle headers eventually release connection permits.
Synchronous parsing cannot be preempted mid-operation: complexity checks bound
its work, and elapsed processing time is checked afterwards.

service.memory_budget_bytes defaults to 1 GiB and request_memory_budget_bytes
to 256 MiB. Reads grow reservations in chunks of at most 8 KiB, charging three
logical buffer bytes per prospective byte before each read. Gzip expansion has
its own growing reservation, and parsing reserves another three decoded-body
bytes per byte before decoding. Both budgets must accept every increase atomically.
The final one-byte body-limit probe is charged too. A small request no longer
reserves three maximum-body buffers. Reservations release
on success, failure, timeout and cancellation. max_total_connections defaults
to 1024 and bounds configured listeners' combined connection limits.

Each pipeline reserves three queue-byte limits for processing workspace;
batching reserves three batch-byte limits. These reservations last until runtime
shutdown. Validation requires workspace plus request budget to fit the global
budget. Queues additionally charge retained serialized batches, including those
in flight. Outbound encoding/response work reserves against the same budget.

These are conservative logical byte/workspace budgets, not a hard RSS ceiling.
Decoded object overhead, allocation behavior and trusted plugins can consume
additional memory. /health reports RSS independently where supported. Apply
deployment-level memory/CPU limits and observe actual usage.
payload_size_guard.max_bytes bounds a payload's serialized size; memory_limiter
remains a compatibility alias for that processor. It runs in declared order and
only drops from its own pipeline. The receiver's limits govern admission before
fan-out. A receiver acknowledgment can precede a later processor rejection.
The public `DropAttribute` constructor remains a compatibility alias that drops
whole records. New code should use `DropRecordIfAttributeEquals`. Use
`Redaction` in new code in place of the legacy `Redact` constructor.

The limits section can lower max_records_per_request (100,000),
max_attributes_per_record (256, applied to attribute containers),
max_total_fields_per_request (1,000,000), and max_nesting_depth (64).
These defaults are also the maximum permitted settings.

## Network and health access

Non-loopback listeners require auth_token, unless an administrator explicitly
sets allow_remote_without_auth: true. Send Authorization: Bearer <token>.
`allowed_ips` restricts literal socket peer addresses. Native IPv6 is distinct
from IPv4; IPv4-mapped IPv6 is normalized to the equivalent IPv4 address.
Forwarded headers do not override the peer. Use an entire environment reference such as
`${env:OTLP_TOKEN}` for a secret configuration value. The receiver serves plain
HTTP; remote deployments need trusted TLS termination.

Health defaults to enabled on loopback and disabled remotely. Explicit remote
`health_enabled` requires a separate `health_token`. Use the ingest token only
on OTLP paths and the health token only for probes. Set `health_allowed_ips` to
a nonempty list for independent probe sources; omitting it inherits `allowed_ips`.
Receiver counters include health requests and health successes as subsets of
the existing request totals. Status includes lifecycle,
logical budgets, RSS, receiver requests/rejections/timeouts, pipeline filtering,
processor failures, queue overflow/shutdown losses and per-destination export
counts, retry attempts and safe error categories. It excludes request bodies
and credentials. Counters reset on restart.
The receiver counts a header timeout as one rejected request, including an
accepted socket that stays idle until the deadline. An EOF before a request or
timeout does not increment the request counter.
Destinations also report sendCalls, activeSends and last/total/maxSendDurationMs.
Durations include lock waiting, attempts and backoff, not only network time;
calls include cancellations/errors, so they need not equal success plus failure
counts while work is active. These are bounded scalar aggregates, not histograms
or a separate metrics export endpoint. Budget limit/available fields accompany
used fields; derive utilization from the same snapshot rather than RSS.

`/health/live` reports HTTP 200 while the listener can answer. `/health/ready`
returns 200 only for lifecycle status ready, otherwise 503. It does not promise
capacity for every signal or destination. Both use the same health enablement,
source restrictions and token policy. `/health` retains the legacy HTTP 200
snapshot behavior; load balancers should use `/health/ready`.
Use separate HTTP connections for ingest and health probes. Optional
`health_connection_reserve` adds 1–16 bounded listener slots when health is enabled.
It defaults to zero for existing configurations. The receiver still admits at
most `max_connections` persistent ingest connections. The service-wide
connection limit counts both capacities. With the reserve enabled, a successful
probe closes its connection to return the slot. An unclassified socket can hold
a slot until the header deadline; use deployment-level isolation when probes
must remain available during connection floods.

For deployment diagnosis, `log_denied_peers: true` logs rate-limited 401/403
events with the canonical socket IP and route class. It defaults to false.
Keep these logs private; they contain network addresses.

## Queues and delivery

After peer checks and path selection, protected enabled endpoints verify
the token before method, media, encoding and body validation. Unknown paths
and disabled health endpoints still return 404. For bodies of at least 256 KiB
the receiver yields before decode and again on success before submission.
The time budget detects overruns after synchronous parsing and cannot interrupt it.

Each pipeline owns an input queue and one queue per exporter attachment.
Defaults are 64 batches / 32 MiB per queue. Matching-pipeline input admission is
atomic: any full input rejects the request with 503. A full output queue drops
that destination's copy and increments overflowDropped; healthy outputs continue.
Distinct destinations run independently. A shared destination serializes all
sends, including custom exporters, and reuses HTTP connections.

`service.delivery_policy` defaults to `best_effort`. With `reject_on_overload`,
the service atomically reserves one slot and the initial encoded packet bytes
on every attached output, including potential fallback destinations. In-flight
work and outstanding reservations count against capacity. Insufficient space
or logical memory returns 503 and rolls back admission across matching pipelines.
Reservations persist until staging, filtering, failure or shutdown. Small inputs
hold separate slots while batching, so a timeout may flush before the size limit.
Batch holds are included in each output's reservation total. Once workers have
stopped, forced cleanup counts buffered records as lost without encoding them,
releases their holds, then releases only the remaining input holds.
Expansion beyond reserved bytes, downstream failures and crashes can still lose copies.
Neither mode is durable or guarantees all destinations receive an HTTP-200 input.
Durable queues and durable at-least-once delivery remain unsupported.

Input delivered means processing completed. Output delivered means a target
accepted the response or a local append completed. Neither proves durable
storage. Successful partial OTLP responses count rejected records without retry.
Retryable HTTP codes are 429/502/503/504; transport failures also retry within
the configured attempt count. retries: 0 disables retries. Exponential backoff
includes random jitter and respects capped Retry-After seconds/HTTP dates.

OTLP `attempt_timeout_ms` defaults to 10,000 ms. `timeout_ms` is a compatibility
alias; specifying both is rejected. `total_timeout_ms` defaults to 30,000 ms and
covers mutex waiting, requests and retry sleeps. `max_retry_delay_ms` defaults
to 10,000 ms. If Retry-After or backoff cannot fit the delay/remaining-time policy,
the batch is abandoned and counted, rather than retried earlier than requested.
Total expiry releases the active client, budget and lock; waiting callers have
their own total deadline. Cancellation for shutdown follows drain/loss accounting.

Batch limits bound serialized retention. One request can exceed the batch
record threshold while remaining within its byte bound. Overflow, filter
decisions, processor errors and shutdown loss have separate counters.

## Configuration diagnostics

The default CLI's `validate` and `run` commands report a nonzero exit status and
fixed, safe reasons for recognized configuration errors. They do not echo raw
configuration values, paths, component IDs, environment variable names or plugin
messages. Missing configuration files and malformed JSON get separate generic
reasons. Library exceptions keep their detailed context for trusted callers.

## Files, plugins and shutdown

JSONL exporters default to max_bytes: 67108864 and max_files: 5, including the
current file. Rotation retains numbered archives and removes the oldest. A line
larger than the size limit is rejected before constructing the JSONL output.
The output's encoded bytes are measured before encoding and charged against the
logical budget in addition to model conversion workspace. New POSIX files use
0600 and an existing file with group or other permissions is rejected. On
Windows, use an appropriately restricted parent directory ACL. Existing configured
outputs and archives must be regular files with exactly one hard link, including
on Windows. A filesystem that cannot establish the link count is refused. Do not
use hard links as backups of active telemetry or retained archives; copy files
instead. Link count is rechecked before appending and rotating existing files.
The checks assume an administrator-controlled output directory, not a filesystem
sandbox against concurrent hostile path changes. File appends
explicitly request data synchronization. Rotation directory entries and
in-memory queues do not have a crash-persistence guarantee.
Rotation bounds files managed by that destination, not the entire disk; monitor
free space and keep output directories private.
service.file_budget_bytes defaults to 1 GiB and caps the sum of configured
max_bytes * max_files across independent file destinations (up to 2 GiB minus
one byte when explicitly configured). Shared attachments count once. Preflight
rejects existing current/archive files above their configured per-file limit
without deleting or truncating them. Unrelated files and external writers are
outside this retention contract; this is not a filesystem quota.

Preflight resolves parent paths and rejects colliding destinations/archives,
existing symlink/nonregular outputs and overlapping resolved listeners.
It cannot prevent hostile local directory changes after validation.
Configuration rejects unreferenced components before invoking custom factories.

Factories validate without I/O. Processors return independent envelopes and
must handle reuse across pipelines safely. Exporters report rejected counts
and release resources in close. Each close has a deadline; a hung plugin does
not prevent another plugin closing. Plugins are trusted code.

Outbound connection policy: configure only administrator-controlled OTLP services or a trusted gateway that independently enforces response metadata limits during reads (status line, informational responses, per-line and aggregate headers, chunk-size metadata and trailers). HTTPS authenticates a peer, not its resource behavior. The 0.1.10 candidate checks the final response metadata after the pinned HTTP client returns it, rejecting excess parsed fields/UTF-8 sizes and cookies, and checks parsed trailers after a successful body read. This does not limit the HTTP client’s pre-validation allocations. The body-byte limit and total timeout are distinct controls. See the exact profile in [COMPATIBILITY](../COMPATIBILITY.md).

For a stricter privacy starting point, use `examples/strict-security.json` and
set distinct MOONTELEMETRY_INGEST_TOKEN / MOONTELEMETRY_HEALTH_TOKEN values.
It masks every log body, removes non-allowlisted attributes and runs before all
exporters. Review the allowlist for your data. The regular example retains body
text; key redaction alone cannot remove secrets embedded in arbitrary free text.

Shutdown stops admission, flushes batches and drains within shutdown_timeout_ms
(default 30 s). The same workers retain their retry allowance, Retry-After
wait and total export deadline. A shorter drain budget cancels outstanding
work without forcing another attempt. After cleanup the CLI attempts to write
one JSON line to stderr (`event=moontelemetry.shutdown`, final `health` snapshot,
one-second write timeout). Capture stderr locally. A hard kill or blocked
stream can prevent this record. Periodic self metrics stop before drain.

For each output, `shutdownLost` counts copies abandoned locally, including
`shutdownInFlight` copies held by a worker (also during backoff or lock waits).
Do not add these counters. If a response was outstanding, the remote write
may already have succeeded. Crashes can lose volatile queues and retries
after ambiguous responses can duplicate delivery.
No exactly-once or durable at-least-once guarantee is provided. Timed shutdown
is tested. Linux CI additionally checks SIGINT/SIGTERM with a pending record
and a strong-kill/restart loss case. An attached Windows console check sends
Ctrl+Break to the Collector process group and confirms a pending record is
written. Windows services and supervisors need their own shutdown qualification.
On Windows and Linux, use the delivery evidence alongside the signal exit status.

## Conditional routing and self metrics

After processing and batching, a routing pipeline writes one selected copy per
matching destination and applies the fallback only when no rule matches. Output
queue totals count copies, so they can exceed processed input records. A
selection or re-encoding failure increments `routingFailedOutputs` and skips
that target batch.

Optional self metrics use a dedicated OTLP/HTTP destination and serialize
periodic snapshots. An opt-in final send after drain has its own 1–5000 ms
budget before exporter close. Monitor its failure statistics through `selfMetrics` in the
health response. The [configuration guide](ROUTING_AND_SELF_METRICS.md) explains
fallback, memory accounting, instance identity and the shutdown boundary.
