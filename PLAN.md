# Delivery plan

The goal is independent, private DNS resolution with reproducible operations.
Versions are targets, not published releases. Hardening is a design constraint
and a release gate from the first version. See [hardening](docs/HARDENING.md)
and [TODO](TODO.md) for acceptance and prioritized work.

| Milestone | Scope | Acceptance gate |
| --- | --- | --- |
| 0.1.0 | Debian slim, recursive Unbound, DNSSEC, non-root, bounded resources/logs, basic telemetry, GHCR and supply-chain security | Native arm64/amd64 tests; private listeners; persistent trust anchor and tested backup/restore; reviewed dependency pins, CVE gate, SBOM, signature/provenance; host preflight and safe rollback |
| 0.2.0 | Extended monitoring and operational tooling | Telegraf/Grafana, bounded data retention, alerts, counter/reset handling and recovery tests |
| 0.3.0 | Optional PowerDNS dnsdist frontend | Private backend; verified source identity; bounded per-IP/protocol aggregation; rate limits and reversible blocking tests |
| 0.4.0 | Authenticated DoH/DoT | Client compatibility matrix, rotation, fail-closed auth, TLS and HTTP publication checks; no public classic DNS |
| 1.0.0 | Full production qualification | Complete runbook, recovery exercise, separate failure domains, measured resources, approved compliance and security review for supported profiles |

## Decisions

- Prefer a small Unbound-only core; PowerDNS dnsdist is the candidate optional
  frontend. Review security before adding each component, not after release.
- Use official Debian packages; compare Debian security tracker and upstream
  advisories. Do not assume Debian always patches faster than Alpine.
- GHCR pull-based delivery. No server names, SSH credentials or private
  configuration in GitHub; each server independently approves and pulls a digest.
- Logs bounded and query logging disabled by default. Design source-IP metrics
  without unbounded InfluxDB series cardinality or sensitive query history.
- Prefer the existing monitoring, secrets, administrative and TLS infrastructure.
  No replacement stack without a justified requirement and approval.
- Development snapshots may be built and published for isolated testing; neither
  a green development workflow nor a mutable tag is a production authorization.
- Prefer a stats-only file handoff to Telegraf over sharing Unbound's
  administrative control socket. Keep timestamp/retention and failure alerts
  explicit; collect client-level data only in a later bounded frontend.
- Digest updates are initiated by the operator on each host. The operator helper
  verifies signatures/attestations using Cosign without GitHub CLI, records a local journal, backs up DNSSEC
  and tests before accepting; configuration/state migrations require review.

- Keep named-volume compatibility; prefer a dedicated bind directory where host
  backup integration is required. Confirmed purge destroys the active trust anchor in both modes; in bind mode it deletes only root.key, never the directory or unrelated files. Validate
  both state profiles and migrations before release.

## Next development snapshots

- dev13: operator reports monitoring CI, manual re-scan and macOS Grafana
  visualization successful; retain reports and verify scheduled execution.
- dev14: interactive lab, bounded synthetic load and resource reporting,
  native ACL smoke tests; M1 tests passed except benchmark initialization.
- dev14.1: remove host port publication, use a separate internal client,
  qualify the revised load path on macOS and native CI; review current HIGH CVEs.
  local run completed, but IP limiting accounted for all failed attempts;
  both CI runners failed before load due to the disabled fixture healthcheck.
- dev14.2: functional fixture healthcheck, paced and separated load profiles,
  persistent TCP, diagnostic retention and post-run Grafana import. Qualify
  live smoke and the opt-in profiles; retain reports and review current CVEs.
  DNSSEC-negative fixture, longer soak and production-like host audit remain open.
- dev15: production-like deployment, state migration and release-gate review.
- 0.1.0-rc.1 / 0.1.0: only after explicit acceptance; snapshot numbers are not
  stable release promises.

- Treat 10,000 q/s as an isolated synthetic performance target, not a record or
  Internet recursion guarantee. Prioritize stability, recovery, actual alerts
  and release security gates; leave exploratory higher-rate tests optional.

## dev16 release preparation

Follow [the candidate evidence checklist](docs/RELEASE-CHECKLIST.md).
The 10,000 q/s synthetic target is sufficient; prioritize complete resource
coverage, 24-hour stability, actual monitoring qualification and security
review over higher exploratory load. No tag until the remaining gates are
reviewed and approved.

## dev16.1 correction

Retain the 99% generator gate, repeat only the independent 10k phase before
the 24-hour test, and review its skip diagnostics. Do not repeat the already
qualified 60-minute phase solely because the second phase was under-driven.
The corrected dev16 monitoring operations passed; external notifications,
daily storage and host/security evidence remain pending.


## dev17 security-first freeze

Keep official Debian Unbound and LDNS, unchanged runtime configuration and CVE
policy. Record supplied dev16.1 native performance and scan evidence, review
25 HIGH IDs against actual package/file/runtime evidence, qualify isolated
DNSSEC rejection before publication, and keep remaining host/notification/day
acceptance gates explicit. See docs/CURRENT-SECURITY-REVIEW.md and
 docs/RELEASE-CHECKLIST.md. No production deployment or release approval.


## dev18 operational finishing

The dev17 day benchmark passed, and the 49-hour monitoring exercise showed
physical retention and bounded storage over the observed period. Keep the
resolver, image recipe and existing security gate unchanged. Add local-only
measurement/watch/CSV/resource commands, retain strict Telegraf environment
handling and document transient errors rather than investigating or altering
the collection path. Review the real command smoke test, updated CVE scan,
notification delivery and representative Linux acceptance before RC approval.
No long-run repetition is planned unless a relevant component changes.


## dev19 network portability correction

Keep a dedicated IPv4 bridge with automatic Docker IPAM, render a gateway-only
ACL at startup, refuse other sources and test actual host UDP/TCP and peer
refusal on two simultaneous bridges and an internal network. Preserve immutable
base, state and monitoring interfaces; use no additional runtime packages.
Qualify source/NAT/firewall and explicit configuration migration/rollback.
Host Docker engine maintenance is a separate operator-approved audit, not a
prerequisite to prepare this snapshot; do not claim safe port publication on
legacy engines without independent evidence.
