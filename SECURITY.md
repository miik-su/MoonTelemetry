# Security policy

MoonTelemetry is experimental infrastructure. The current main branch and the
latest 0.1.x patch are the maintenance targets; older snapshots do not receive
separate backports. No response-time or production-security guarantee is made.

## Automated review

[Native safety CI](.github/workflows/native-safety.yml) exercises the two
original POSIX C shims with AddressSanitizer and UndefinedBehaviorSanitizer
on Ubuntu. It also queries public GitHub repository advisories for the pinned
Mooncakes dependencies on Mondays, relevant changes and manual dispatch.
A published advisory or incomplete lookup fails the check for human review.
Compare affected versions and the actual runtime path before taking action.
This cannot establish absence of CVEs, cover all transitive or platform
dependencies, or replace independent review of the Collector.

## Reporting

Use GitHub's **Report a vulnerability** for this repository when private reporting
is available. Otherwise open a minimal issue requesting a private contact
channel, without exploit instructions, payloads, credentials or affected user
data. Arrange private reproduction with the maintainer before sharing details.
Do not disclose an unpatched exploitable issue in a public issue or pull request.

Reports should include the revision/toolchain/platform, minimal synthetic input,
expected and actual behavior, resource impact and safe reproduction steps.
Maintainers will triage, reproduce, develop regression tests and coordinate a
patch/advisory. Publication timing and attribution should be agreed with the
reporter. This policy does not authorize testing other people's deployments.

## Trust boundaries

- Receiver bodies and HTTP peers are untrusted. Size, complexity, deadline and
  shared logical-resource limits apply before admission.
- Outbound OTLP endpoints must be administrator-controlled services, or reached through a trusted gateway that bounds response status/header lines, header totals/counts, informational responses, chunk-size lines and trailers before forwarding. The pinned async HTTP client materializes metadata before MoonTelemetry can inspect it. Post-parse metadata rejection and bounded response body reads do not cap those allocations; TLS authenticates the peer but does not impose resource limits.
- Configurations, plugins, environment variables and output directories are
  trusted administrative inputs. Endpoints can reach private services: do not
  accept tenant-supplied configs. Endpoint syntax checking is not an SSRF sandbox.
- Non-loopback receivers require a Bearer token unless an administrator explicitly
  enables unauthenticated remote access. Plain HTTP exposes tokens and telemetry;
  terminate TLS at a trusted reverse proxy before remote deployment.
- Health is disabled by default outside loopback; remote health requires its own
  token. An omitted health source list inherits the ingest list. Source-IP
  allowlists use socket peers; forwarded headers are not trusted.
- Optional denial diagnostics contain socket addresses but exclude credentials
  and telemetry. Limit access to the resulting operational logs.
- Keep output directories private. Preflight rejects file/rotation collisions and
  existing symlink outputs (including dangling links) and existing multiply linked
  outputs or rotation archives. Link count is rechecked on the opened regular file
  before writes and on existing archives before rotation. These checks cannot
  prevent a hostile local user replacing directories after validation. It is not a filesystem sandbox.
  POSIX telemetry files are created with mode 0600, and files with group or
  other permissions are refused. Windows uses the parent directory's ACL.
- Redaction must run before detailed debug/file/remote exporters. Masking selected
  keys does not guarantee arbitrary free-text bodies contain no secrets.
- Logical budgets are not RSS limits. Observe RSS and set deployment-level memory,
  CPU and disk limits. Memory queues are volatile and retries can duplicate data.

Supported protocol boundaries and operational safeguards are documented in
COMPATIBILITY.md and docs/OPERATIONS.md. Safety tests are regression evidence,
not an independent penetration test or certification.
The maintained threat/control/test mapping is in docs/THREAT_MODEL.md;
deployment templates and unverified environment assumptions are in
docs/DEPLOYMENT.md. License/protocol/operational guarantees are distinguished
in docs/CONTRACTS.md. Package checks run without registry publication.
