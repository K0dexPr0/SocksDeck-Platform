# Stage 0 — Architecture baseline

**Status:** Proposed baseline for review  
**Last updated:** 2026-12-22

## 1. Purpose

SocksDeck Platform will provide a secure management layer for proxy services running on Linux VPS nodes and managed Windows devices. It has two deployment modes:

- **Standalone VPS:** local administration and proxy services on one Linux node.
- **Cloud-managed:** a central control plane coordinates multiple independently operating nodes.

The platform must preserve the useful behavior of the existing SocksDeck BAT while replacing unsafe or non-scalable mechanisms incrementally.

## 2. Architectural boundary

### Control plane

The control plane owns identity, authorization, desired configuration, orchestration, inventory, audit records and aggregated telemetry. It does not carry ordinary customer proxy traffic.

Proposed components:

- ASP.NET Core API.
- PostgreSQL persistence.
- Responsive web dashboard.
- Authenticated agent communication endpoint using TLS and an outbound agent connection.
- Caddy as the initial reverse proxy and TLS ingress.

### Data plane

The data plane consists of proxy engines and related services on the VPS or Windows machine that handles the client connection. Traffic should flow directly to that node.

Candidate engines:

- 3proxy or another validated engine for HTTP proxy, HTTP CONNECT and SOCKS5.
- Xray and sing-box for supported protocol families and transports.
- OpenVPN as a separately managed VPN service.

An engine is not considered supported until the platform has tested installation, configuration validation, authentication, isolation, telemetry and lifecycle operations for the exact engine/version combination.

## 3. Node connectivity

Managed agents initiate outbound authenticated TLS connections to the control plane. The design must not require inbound port forwarding on a Windows device's home or office router.

Agent behavior requirements:

- Authenticate using a unique, revocable device identity.
- Reconnect with bounded exponential backoff and jitter.
- Send heartbeats and health information.
- Validate and acknowledge desired configuration revisions.
- Reject unknown, expired or unauthorized commands.
- Persist only the minimum local state required for safe operation.
- Continue running the last known-good proxy configuration during temporary control-plane outages.
- Reconcile safely after reconnect; never apply stale commands blindly.

The agent protocol and command allowlist must be versioned.

## 4. Core domain model

| Entity | Responsibility |
|---|---|
| Tenant | Customer or organizational isolation boundary |
| User | Human identity and assigned roles |
| Node | Managed VPS or Windows host |
| Device identity | Revocable identity for one agent installation |
| Proxy service | Engine instance or listener managed on a node |
| Credential | Client authentication material |
| Session | Active connection, only where observable |
| Usage record | Measured bytes and attribution metadata |
| Audit event | Record of a security-relevant action |

All tenant-owned records must carry a tenant scope or be reachable only through a tenant-scoped parent. Authorization must be enforced server-side, not by dashboard filtering.

A token, device, session and usage record are distinct concepts.

## 5. Desired-state workflow

1. An authorized user changes a setting through the API.
2. The API validates the request against tenant permissions, policy and supported engine capabilities.
3. The control plane stores a versioned desired configuration.
4. The target agent receives a narrowly scoped, authenticated instruction.
5. The agent validates the configuration locally and creates a backup.
6. The agent applies the change using an engine-specific adapter.
7. The agent performs a health check and reports the applied revision.
8. On failure, the agent restores the last known-good configuration and reports the failure.

The API must distinguish **desired**, **pending**, **applied**, **failed** and **unknown** states. A successful API request is not proof that a node applied the change.

## 6. Initial technology baseline

| Area | Baseline | Qualification |
|---|---|---|
| Control API | ASP.NET Core | Version selection during implementation |
| Persistence | PostgreSQL | Migrations and tenant isolation required |
| Agent transport | TLS + SignalR/WebSocket or versioned HTTPS polling | Select after reconnect and delivery tests |
| Linux service management | systemd | No interactive TUI process as a daemon |
| Reverse proxy | Caddy | TLS and ingress configuration |
| Windows agent | .NET Worker Service | Outbound-only management channel |
| Dashboard | Web application | Framework selection is an implementation decision |
| Proxy engines | 3proxy/equivalent, Xray, sing-box | Exact support gated by integration tests |

This is a technology baseline, not a claim that these components have been implemented.

## 7. Deployment topology

For the first Cloud deployment, keep the control plane and data plane logically separate. A single VPS may be used for a controlled development environment, but production sizing must account for database, API, dashboard, agent connections and proxy workloads independently.

The previously discussed 2-vCPU/1-GB VPS must not be assumed sufficient for the complete commercial control plane plus database and multiple proxy engines. Measure memory, CPU, connection count and throughput before consolidating roles.

DNS changes must be scoped to a dedicated subdomain and must not require changing the domain's nameservers.

## 8. Stage 0 exit criteria

- [x] Product modes and control/data-plane boundary documented.
- [x] Initial technology baseline documented.
- [x] Node connectivity and offline behavior specified.
- [x] Core domain entities and desired-state workflow specified.
- [x] Legacy BAT source and behavior captured as a regression baseline.
- [x] Windows CI integrity check passed against the original BAT SHA-256; runtime regression matrix remains pending.
- [ ] Full license and third-party dependency review completed (initial repository metadata/file-name scan documented; redistribution clearance remains unresolved).
- [x] Static Stage 0 security review and acceptance gates documented.
- [x] Threat model and security baseline accepted by project owner on 2026-12-22; implementation-level security tests remain pending.
- [x] Initial VPS deployment and recovery runbook drafted (environment-specific approval and execution remain pending).
- [x] Development toolchain and repository conventions documented; clean-machine verification remains pending.

Stage 1 repository implementation is authorized under ADR 0002. Remaining Stage 0 items—licensing/provenance, BAT runtime regression and clean-machine verification—remain tracked gates. Production deployment and public exposure remain prohibited until their applicable acceptance criteria pass.
