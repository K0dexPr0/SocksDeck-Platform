# SocksDeck Platform — System architecture

**Status:** Accepted architectural direction; implementation staged and gated
**Last updated:** 2026-12-22

## 1. Product purpose

SocksDeck is a **VPS Administration Manager (ADM)** with a web control panel. It is intended to be installed on a management VPS and used to administer one or many VPS servers, their proxy services, protocols, credentials, users, devices and operational health.

Two complementary deployment modes are required:

- **SocksDeck VPS (standalone):** installed on a Linux VPS to manage that server locally, including proxy engines, protocols, users and credentials, certificates, firewall integration, monitoring and service lifecycle.
- **SocksDeck Cloud (multi-node):** a central installation with a web dashboard to register and administer multiple Linux VPS nodes and Windows devices, including nodes running their own proxy services.

A single VPS may initially host both the management/control plane and proxy data-plane workloads, subject to resource limits and security boundaries. As deployment grows, these roles can be separated. SocksDeck must never require all client proxy traffic to pass through the central management VPS.

The existing SocksDeck BAT remains a compatibility requirement and must continue to work during migration.

## 2. Control plane — management system

The installed control plane provides:

- Responsive web dashboard and ASP.NET Core API.
- Authentication, roles, permissions and tenant isolation.
- VPS/node registration, inventory, health and connectivity status.
- Proxy service and protocol lifecycle management.
- User, credential/token, device and access-policy management.
- Configuration templates, validation, versioning, backup and rollback.
- Monitoring, logs, usage metrics, audit trail and operational alerts.
- Agent enrollment, secure command delivery and desired-state reconciliation.

Initial technology baseline: ASP.NET Core, PostgreSQL, responsive web dashboard, Caddy HTTPS ingress, and authenticated agent communication.

## 3. Data plane — proxy execution

The data plane runs on the VPS or Windows node that serves the client connection. Client traffic flows directly through the selected node and proxy engine. The control plane configures and monitors these services but is not a mandatory traffic relay.

Candidate engine families:

- 3proxy or validated equivalent for HTTP proxy, HTTP CONNECT/HTTPS proxy and SOCKS5.
- Xray for supported proxy protocols and transports, including VLESS, VMess and Trojan configurations where validated.
- sing-box for supported proxy protocols and transports.
- OpenVPN as a separately managed VPN service.

A protocol is not supported until installation, configuration, authentication, isolation, telemetry and lifecycle tests pass for the exact engine/version. HTTPS proxy (HTTP over TLS / CONNECT) is not synonymous with a separate TLS-based proxy protocol.

## 4. Node topology

A managed node may be the same Linux VPS hosting standalone SocksDeck, a separate Linux VPS administered by the central panel, or a Windows machine managed through an agent.

Linux and Windows agents initiate authenticated outbound TLS connections to the control plane. Windows management must not require inbound port forwarding on a home or office router. Managed Linux VPS nodes expose only explicitly required management/agent and proxy ports according to their role and firewall policy.

Agents use unique, revocable identities, reconnect with bounded backoff, report health, validate versioned instructions and reject unknown, expired or unauthorized operations. During a control-plane outage, proxy services continue with the last known-good configuration and reconcile safely after reconnect.

## 5. Management model and workflow

Core entities: Tenant, User, Node, Agent identity, Proxy service, Protocol, Credential/token, Device, Session, Usage record and Audit event. These are distinct objects; tenant scope is enforced server-side.

For a change, the panel validates permissions and engine capability, stores a versioned desired configuration and audit event, then sends a narrowly scoped instruction. The node validates it, backs up current configuration, applies it through an engine adapter, runs health/exposure checks and reports the applied revision. Failure triggers rollback to the last known-good configuration.

The panel distinguishes desired, pending, applied, failed and unknown states. No arbitrary shell commands are exposed; operations use typed, versioned, allow-listed contracts with validation, expiry, idempotency, replay protection and audit.

## 6. Deployment and access

The deployable product runs as managed Linux services (systemd and/or a validated container deployment). A typical management VPS installation includes API, dashboard, PostgreSQL, HTTPS reverse proxy and node-management services. Installation, upgrades and removal must be versioned, repeatable, backed up and recoverable.

The production web panel is remotely reachable through a dedicated hostname and HTTPS. The API prototype in Stage 1 is deliberately bound to loopback for local development only. This is a temporary development safeguard, not the final deployment topology.

A managed VPS may run both management and proxy workloads in a small standalone deployment. The previously discussed 2-vCPU/1-GB VPS must be measured before assigning it the complete commercial control plane, database and multiple proxy engines. Capacity limits must be explicit. The control plane must not become a bandwidth relay.

DNS changes must be scoped to a dedicated subdomain and must not require changing the domain's nameservers.

## 7. Security gates

- No unauthenticated public proxy listener.
- Tenant isolation enforced in API and persistence.
- Unique node identity, enrollment, rotation and revocation.
- No secrets in source, logs, URLs or diagnostics.
- No arbitrary remote shell; only allow-listed operations.
- Secure web sessions, CSRF protections where applicable, rate limits and audit.
- Configuration validation, backup, health checks and rollback.
- Explicit least-privilege firewall policy.
- No billing until engine-level usage accounting is proven accurate.

## 8. Stage boundaries

Repository work and local prototypes are permitted before touching the contracted VPS. This does not mean SocksDeck is intended to remain local-only. The intended end state is an installable VPS administration service with a remotely accessible web panel.

Installation on the contracted VPS is a planned deployment milestone. It will occur after the installer, service account, ports, authentication, backups, rollback, capacity and recovery procedure have been validated and the exact deployment change is approved.

Production exposure and customer workloads remain gated by security and integration acceptance tests.
