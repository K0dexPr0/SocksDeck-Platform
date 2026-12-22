# ADR 0001: Platform architecture and technology baseline

- **Status:** Accepted as initial engineering baseline; subject to validation
- **Date:** 2026-12-22
- **Stage:** 0 — Foundation

## Context

SocksDeck must support both a standalone Linux VPS and a centralized multi-user platform managing multiple Linux and Windows nodes. The existing BAT utility must remain usable during migration. The platform must not route all customer proxy traffic through its central management server.

## Decision

1. Separate the control plane from the data plane.
2. Use ASP.NET Core as the initial control API baseline and PostgreSQL for persistent state.
3. Use Caddy as the initial TLS ingress/reverse proxy.
4. Use a Windows .NET Worker Service and a Linux agent/service model for managed nodes.
5. Have agents initiate outbound authenticated TLS connections; do not require inbound home-router ports for Windows management.
6. Keep proxy engines modular behind engine-specific adapters.
7. Treat 3proxy (or a validated equivalent), Xray and sing-box as candidate engines, not interchangeable implementations.
8. Preserve the existing BAT as a legacy compatibility surface until regression tests demonstrate parity for each migrated workflow.
9. Defer billing and payment processing until identity, isolation, service lifecycle and usage measurement are reliable.

## Consequences

### Positive

- Proxy traffic remains on the node selected to serve the client.
- A node can continue its last known-good configuration during a control-plane outage.
- Engine-specific behavior can be tested and upgraded independently.
- The standalone VPS mode does not depend on the Cloud control plane.
- Legacy BAT workflows can be migrated incrementally.

### Costs and constraints

- Desired-state reconciliation, command delivery, retries and version compatibility must be engineered.
- Accurate per-user usage depends on engine-level accounting or a validated telemetry mechanism.
- Multi-tenant isolation must be enforced across API, database queries, background jobs and agent commands.
- Supporting several engines increases the integration-test matrix and operational complexity.

## Rejected alternatives

### Central proxy relay

Rejected as the default architecture because it unnecessarily routes customer data through the control plane, adds bandwidth and latency costs, and creates a central throughput bottleneck. A relay may be considered later as an explicitly designed optional feature, not as an implicit dependency.

### Inbound connections to Windows nodes

Rejected because many Windows devices are behind NAT or firewalls and should not require router port forwarding. Agents will establish outbound authenticated connections.

### One monolithic installer/manager

Rejected for the platform core. The legacy scripts can remain available, but new services must use modular components, explicit contracts, validation and rollback.

### Interactive TUI as a systemd service

Rejected. A system service must run as a non-interactive daemon with controlled lifecycle and logging.

## Validation required before production

- Agent reconnect, command replay protection and offline recovery.
- Tenant isolation and authorization tests.
- Engine authentication and listener exposure tests.
- Usage attribution accuracy tests.
- Configuration backup, validation and rollback tests.
- Resource and throughput tests on the selected VPS size.
