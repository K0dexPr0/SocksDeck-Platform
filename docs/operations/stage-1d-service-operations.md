# Stage 1D — Safe service operation contract

## Scope

This slice defines a typed, allowlisted operation planner only. It does not execute systemctl or expose a service-management API endpoint.

## Initial allowlist

- Logical service: `SocksDeckApi`
- systemd unit: `socksdeck-api.service`

The caller cannot supply a unit name, executable path, command string or arbitrary argument list.

## Operations

- `Status`: plans a read-only `systemctl show` query.
- `Start`, `Stop`, `Restart`: plans a fixed systemctl operation but never executes it.

Mutating operations require a change reason and are marked as requiring explicit approval, a protected backup and a rollback plan. These flags are planning metadata, not proof that authorization or backup has occurred.

## Execution gate

Every plan has `ExecutionEnabled = false`. No process is started and no service state changes. A future executor must remain disabled until all of the following exist and pass review:

1. Authenticated actor identity and server-side authorization.
2. Explicit approval bound to the exact service, action, target and configuration revision.
3. Dedicated least-privilege privileged helper; the web/API process must not receive arbitrary sudo or shell access.
4. Verified backup and tested rollback for the exact service/configuration.
5. Post-operation health check and failure handling.
6. Append-only audit record with actor, approval, target, before/after state and outcome.
7. Idempotency, concurrency control, timeout, cancellation and replay protections.
8. Integration tests on disposable Ubuntu 24.04.

## Security boundary

- Fixed executable path and fixed argument templates.
- Unit name is selected only from a server-side allowlist.
- No shell, user-provided command, user-provided unit name or arbitrary process execution.
- No service operations are executed in this stage.
- No contracted VPS, firewall, DNS, proxy engine or legacy BAT changes.
