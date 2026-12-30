# Validation records

## 0.1.10 candidate (unreleased)

The candidate builds on the exact 2026-12-27 repair commit `6d493dc62826abb9baf9158369fe7204e2f27b45` (tree `e0760641167ae27300928af8d87c09a3a8ee5401`). [Native key checks](https://github.com/miik-su/MoonTelemetry/actions/runs/52116422643), [interop](https://github.com/miik-su/MoonTelemetry/actions/runs/52116422564), [macOS focused](https://github.com/miik-su/MoonTelemetry/actions/runs/52116422462), [lifecycle](https://github.com/miik-su/MoonTelemetry/actions/runs/52116422465), [TLS/deployment](https://github.com/miik-su/MoonTelemetry/actions/runs/52116422513) and [sanitizers](https://github.com/miik-su/MoonTelemetry/actions/runs/52116422483) succeeded at that prior revision; the optional full job was skipped. New candidate results must identify the new SHA. The candidate adds post-parse exporter metadata rejection (not a pre-allocation HTTP parser). [Release gates](DISTRIBUTION.md) must pass at the candidate SHA; no new remote result or registry publication is claimed here.

[0.1.7 focused checks and mixed metric types](results/0.1.7/README.md) cover admission, routing and bounded final export.

[0.1.6 release and installed package checks](results/0.1.6/README.md) include both main runs and the independent Native consumer.

## Shutdown during Retry-After (post-0.1.5 source)

At [7324253](https://github.com/miik-su/MoonTelemetry/tree/7324253c28c196bc8c1bb34d90407db6c20c2935),
the [Linux Native lifecycle job](https://github.com/miik-su/MoonTelemetry/actions/runs/49799538515/job/153427779997)
sent SIGTERM during a 2-second Retry-After wait. The loopback sink always
returned 503 and the exporter allowed one retry. Each case used one log record.

| Drain budget | HTTP requests | Observed gap | Final retryAttempts | Output shutdownLost |
| --- | ---: | ---: | ---: | ---: |
| 3,500 ms | 2 | 2,003 ms | 1 | 0 |
| 150 ms | 1 | No retry | 0 | 1 |

Both processes exited by SIGTERM (-15). The [probe](../tools/fault_checks.mbtx)
parsed the final JSON event on each run. In the first case the last 503 ended
the batch as a failed export. Zero shutdown loss does not mean delivery.
The [two-record integration tests](../tests/integration/drain_retry_test.mbt)
also cover a stalled response with retries disabled. The sink sees one request
and both records remain unconfirmed when drain expires.
The [separate process checks](https://github.com/miik-su/MoonTelemetry/actions/runs/49799538526)
use forced termination after observing queue counts and test a different path.

[0.1.5 Native checks and mixed-signal measurements](results/0.1.5/README.md)
include the accepted-peer correction and business exporter metrics.

Local 24-hour mixed-signal qualification: [2026-11-26](results/2026-11-26/README.md).
Recovery and one-hour/four-hour checks: [2026-11-25](results/2026-11-25/README.md).
Mixed signals, deployment and toolchain: [2026-11-23](results/2026-11-23/README.md).
Routing and self metrics: [2026-11-22](results/2026-11-22/README.md).
The [2026-11-19 evidence](results/2026-11-19/README.md) covers the 0.1.3 candidate.
Each report retains its actual source revision. New documentation does not
retag older measurements as current-version performance or certification.

## Historical record — 2026-11-13

Toolchain: moon 0.1.20261104 / moonc 0.10.20+65efd5b93, Native.
Local evidence uses Windows x64/MSVC; CI also exercises Ubuntu x64.
Only selected packages and necessary integration scenarios are tested. No
full-suite test command was used. Historical evidence remains separately dated.

## Focused package checks

[Implementation 118d469, both platforms passed](https://github.com/miik-su/MoonTelemetry/actions/runs/43419164652):

| Selected package | Passed tests per platform | Focus |
| --- | ---: | --- |
| core/component | 3 | Budgets and lifecycle |
| pipeline | 2 | Reservations, in-flight and fanout accounting |
| extensions/memory | 1 | Native RSS |
| core/data | 22 | Exact integers, oneofs, future enums, unknown-field loss, metric sint32/float boundaries and structural semantics |
| processor | 5 | Processing order and privacy transforms |
| config | 8 | Endpoint/auth/budget validation, export deadlines and deterministic mutations |
| exporter | 2 | Response/retry classification |
| service | 1 | Runtime contracts |
| cli | 1 | Argument boundaries |
| receiver/otlp | 2 | Decoding/admission boundaries |
| tests/integration | 27 Linux / 26 Windows | Dynamic request reservations, export deadlines, readiness, privacy, overload policy, Linux ENOSPC and existing HTTP/file/plugin cases |

These counts describe that run: 74 selected tests on Linux, 73 on Windows.
Linux's additional case executes an actual `/dev/full` write failure; it also
has an explicit single-test step in the lifecycle workflow. CI additionally
checks formatting, generated interfaces/version, 40 upstream descriptors,
dependency policy and a five-second HTTP smoke run. [Structured counts and
job provenance](results/2026-11-13/tests.json) preserve the exact source revision.

## External implementation and model matrix

The official Go Collector 0.165.0 is downloaded from its release with
repository-pinned Windows/Linux archive SHA-256 values checked before extraction.
See [helper lock](../tools/interop-lock.json) and
[both-platform CI](https://github.com/miik-su/MoonTelemetry/actions/runs/43415697256).

Six datasets × two ingress encodings × two export encodings produce 24 return
batches. Every batch must equal the normalized fixture: 20 logs, 28 metric
points and 16 spans in total. Expanded fixtures cover all five metric branches,
negative exponential-histogram offsets, exemplars, resource/scope attributes,
AnyValue forms, exact integer limits, parent/child spans, links and events.
This is fixture interoperability, not full OTLP certification.

Nine direct differential cases compare acceptance with Go. Both accept unknown
JSON fields, future enums, exact numeric int64 and unpacked histogram values;
both reject truncated protobuf and malformed JSON. Oversized bodies are rejected
with MoonTelemetry 413 versus Go 400. All-zero IDs and duplicate JSON keys are
rejected by this project's stricter profile while this Go configuration accepts
them. Ordinary protobuf relay drops unknown fields; there is no transparent
raw-forwarding contract. The 68e863d follow-up expands the differential set to
14 cases: quoted finite doubles, NaN and quoted repeated doubles are accepted;
numeric and quoted floating-point overflow are rejected by both implementations.
Three focused float regression tests passed locally. These rules follow the
[ProtoJSON floating-point representation](https://protobuf.dev/programming-guides/json/#representation-of-each-type).
Metric semantics remain structural, without repairing
histogram relationships or cross-request time-series semantics.

```sh
moon run tools/run_external_interop.mbtx --target native
```

The launcher manages helper readiness and cleanup. Raw results, sources and
limitations are indexed in [the dated evidence](results/2026-11-13/README.md).

## Mutation feedback and dependency provenance

The isolated Native fuzz worker uses real compiler coverage counter feedback.
Newly covered inputs enter the mutation corpus; each input has a time and size
bound, and crashes retain the input before failing the driver. The recorded
local run completed 1,024 iterations, observed 936 counter slots and retained
26 interesting mutations with zero crashes. This is not a coverage percentage,
ASan run or security certification.

```sh
moon build tests/fuzzcase --target native --enable-coverage
moon run tools/coverage_fuzz.mbtx --target native
moon run tools/replay_fuzz_corpus.mbtx --target native
# Replay a retained case after building the worker:
moon run tests/fuzzcase --target native -- _build/fuzz/active-case.json
moon run tools/check_dependencies.mbtx --target native
```

[Linux coverage workflow passed](https://github.com/miik-su/MoonTelemetry/actions/runs/43366262332).
The 2026-11-13 CycloneDX snapshot hashes manifests only. The newer maintenance
record verifies cached module archives and compiler/core downloads. See
[integrity scope](UPSTREAM_ADAPTERS.md#integrity-scope) for remaining limits.

## Load, faults and limits

[Dated load records](results/2026-11-13/README.md) distinguish an older one-hour
run affected by a latency-sampling race from corrected measurements. The old
run's 11 transport errors are retained. No zero-error claim applies to it.
RSS includes the load generator; concurrent work on the same host prevents
interpreting these results as isolated production capacity.
The corrected 89ed4eb baseline completed 3,600 seconds with 32 clients:
7,958,982 accepted and delivered, 7,883 HTTP 503 rejections, zero transport
errors, zero queue/shutdown loss and zero final logical/request budgets. The
verified final 10,000-sample window reports P50/P95/P99 10/24/29 ms. Sampled
whole-harness RSS peak/final is 19,124,224 / 14,741,504 bytes. This source predates
the subsequent float parsing change; its exact revision and shared-host limits
remain in the [raw record and automatic checks](results/2026-11-13/README.md).

Linux signal/crash/restart checks and the actual ENOSPC regression run in
[Native lifecycle fault checks](https://github.com/miik-su/MoonTelemetry/actions/workflows/faults.yml).
Signal checks require a pending acknowledged record to flush, beyond simply
observing process termination. Hard termination/restart demonstrates volatile
loss, not durable recovery. `/dev/full` exercises a low-level destination;
service config correctly refuses device outputs. It does not simulate a whole
deployment filesystem filling up.

Target-host deployment and sustained disk-exhaustion recovery still require
qualification for those environments. The 2026-11-26 record covers 24-hour
synthetic loopback delivery; the 2026-11-23 record covers Compose/TLS and
Windows Ctrl+Break in their test environments.

## Receiver access-control acceptance

The reported symptom was an allowed local source receiving rejection responses
on valid OTLP logs and readiness. On Windows Native, the previous implementation
rejected an IPv4 connection when the allowlist spelled the same address as
`::ffff:127.0.0.1`. This is a confirmed local reproducer; the original reviewer's
settings and connection path were unavailable.

| Scope | Evidence |
| --- | --- |
| A01–A11 | [Native access integration tests](../tests/integration/access_control_test.mbt) cover valid synthetic signals, source and token rejections, state transitions, and IPv4/IPv6 normalization. |
| A12, A15 | The same suite holds 32 admitted ingest connections and verifies that excess ingest returns 503. With one configured reserve, every concurrent readiness probe must respond within 1.5 seconds while four existing clients keep sending authenticated logs. The admission callback must observe all 65 successful requests. |
| A13–A14 | [Linux deployment check](../tools/check_deployment.mbtx) records the Docker socket peer, enables explicit lists, verifies private liveness and readiness and three-signal delivery, and confirms both health endpoints stay private at the Nginx/TLS proxy. Its Actions artifact carries the tested revision and synthetic peer. |
| Demonstration | [Secured quickstart](../examples/access-control-demo/run.mbtx) runs a separate Collector and verifies authorized JSONL delivery and rejection of swapped credentials. |

At `8fdc394`, all integration tests passed on [Windows (38) and Linux (39)](https://github.com/miik-su/MoonTelemetry/actions/runs/47343644309).
Docker, Nginx/TLS and collector shutdown passed on [the Linux deployment run](https://github.com/miik-su/MoonTelemetry/actions/runs/47343644198).
The additional probe-under-ingest and delivery assertions run on [the access-control branch](https://github.com/miik-su/MoonTelemetry/actions?query=branch%3Acodex%2Facceptance-access-control).
