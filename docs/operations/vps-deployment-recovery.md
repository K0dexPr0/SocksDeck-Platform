# VPS deployment and recovery runbook (draft)

- **Status:** Draft — do not treat as an approved production procedure
- **Date:** 2026-12-22
- **Initial OS target:** Ubuntu 24.04 LTS

## 1. Scope and safety

This runbook describes the intended first controlled VPS deployment. It does not authorize changes to the user's existing VPS, DNS, firewall or proxy configuration.

Before execution, confirm the VPS provider, current OS release, CPU architecture, available memory/storage, existing services, firewall rules, public IP, domain/subdomain and backup/console recovery method.

Never run a destructive installer against a server with unknown existing state.

## 2. Target deployment separation

The first implementation should deploy a minimal control-plane test environment separately from production proxy traffic.

Preferred topology:

- Control ingress: Caddy with HTTPS on TCP 443.
- Control API/dashboard: private application listeners behind Caddy.
- Database: PostgreSQL, not exposed publicly.
- Node agent: outbound authenticated TLS to the control plane.
- Proxy listeners: only explicitly configured ports, each with authentication and access policy.

Do not expose PostgreSQL, internal agent endpoints, SSH or application debug ports to the public internet unless a reviewed access policy explicitly requires it.

A small 2-vCPU/1-GB VPS must not be assumed capable of hosting the complete commercial control plane, database and several proxy engines. Measure resource usage and separate roles if required.

## 3. Pre-deployment inventory

Record and retain:

- Provider and VPS identifier (store identifiers in the operator's secure inventory, not in this repository).
- Ubuntu release and kernel.
- CPU architecture and available CPU/RAM/disk.
- Public and private interfaces and current listening ports.
- Existing systemd services and proxy processes.
- Existing firewall provider and effective rules.
- Existing reverse proxy and TLS certificate paths.
- DNS provider for the intended subdomain.
- Backup snapshot availability and provider console access.

Do not place passwords, private keys, API tokens or certificate material in the inventory document or Git.

## 4. Change control

Before any deployment:

1. Take a provider snapshot or verified backup.
2. Export current firewall rules and service configuration.
3. Record current listening ports and running services.
4. Confirm an out-of-band recovery route through the provider console.
5. Prepare a change plan listing exact files, services and ports to be modified.
6. Define a maintenance window and rollback trigger.
7. Obtain explicit operator approval for the specific changes.

No script may overwrite an existing Xray, sing-box, Caddy, SSH or firewall configuration without a verified backup and an explicit migration decision.

## 5. Initial deployment sequence

The eventual installer should perform these steps with idempotent, logged operations:

1. Verify supported Ubuntu release and architecture.
2. Verify required disk, memory and package prerequisites.
3. Install pinned dependencies from trusted sources.
4. Create a dedicated service account with least privilege.
5. Create application directories with restrictive permissions.
6. Provision secrets outside source control and outside command-line arguments where possible.
7. Configure PostgreSQL on a private interface or local socket.
8. Configure the API and dashboard on private listeners.
9. Configure Caddy ingress and certificate issuance for the approved subdomain.
10. Install the agent service and establish outbound TLS registration.
11. Verify health endpoints, logs, restart behavior and firewall exposure.
12. Record versions, configuration revision and test results.

The installer must stop on failed preconditions and must not leave partially configured public listeners active.

## 6. DNS and TLS

- Do not change domain nameservers as part of this deployment.
- Use a dedicated subdomain after confirming the current DNS host and existing records.
- Create only the required DNS record for the control-plane endpoint.
- Verify DNS resolution before requesting a certificate.
- Protect certificate private keys and restrict filesystem permissions.
- Verify automatic renewal and renewal failure alerts.
- Never place DNS provider tokens in URLs, shell history or logs.

DNS record creation and certificate issuance require explicit approval and a separate execution plan.

## 7. Verification gates

Deployment is not complete until all applicable checks pass:

- API and dashboard are reachable over HTTPS.
- Database is not publicly reachable.
- Internal application ports are not publicly reachable.
- Agent registers using a unique identity and reconnects after a controlled interruption.
- Revoked agent identity is rejected.
- No unauthenticated proxy listener is exposed.
- Existing SSH access and recovery console remain available.
- Service restart and VPS reboot preserve the intended state.
- Logs contain no credentials or private keys.
- Backup restore procedure has been tested in a non-production environment.

## 8. Rollback procedure

Trigger rollback if a change causes unexpected public exposure, loss of management access, failed service health checks, data corruption or inability to restore the previous configuration.

1. Stop the new service or disable the newly introduced listener.
2. Restore the previous configuration files and permissions from the verified backup.
3. Restore previous firewall rules if they were changed.
4. Restart only the affected services.
5. Verify SSH/provider-console access and previously running services.
6. Confirm public listeners match the pre-change inventory.
7. Preserve logs and failed configuration for diagnosis.
8. Record the incident and do not retry until the root cause is understood.

If recovery through SSH is unavailable, use the provider console or snapshot restore procedure.

## 9. Recovery and backup policy

The production design must define and test:

- PostgreSQL backup frequency, retention and encryption.
- Off-host backup location and access controls.
- Restore tests and recovery-point objective (RPO).
- Recovery-time objective (RTO).
- Agent re-enrollment and credential revocation after compromise.
- Certificate/key rotation.
- Configuration history and rollback.
- VPS rebuild from a known-good, versioned deployment.

A backup is not considered valid until a restore has been tested.

## 10. Required approvals before execution

- [ ] Confirm VPS provider, OS, architecture and current workload inventory.
- [ ] Approve the control-plane deployment topology and resource allocation.
- [ ] Approve subdomain and DNS record changes without nameserver changes.
- [ ] Approve firewall and public listener changes.
- [ ] Confirm backup snapshot and recovery-console access.
- [ ] Approve the specific change plan and maintenance window.

This draft must be converted into an environment-specific checklist before running any deployment command on the user's VPS.
