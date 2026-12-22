# Stage 1D — Read-only service-operation preflight

## Scope

This slice adds a read-only preflight evaluator. It does not execute `systemctl`, mutate services, create backups, authorize operators, or expose a service-management endpoint.

## Checks

- The plan must match the server-side allowlist: `SocksDeckApi`, `socksdeck-api.service`, the fixed `/usr/bin/systemctl` path, and the exact argument template for the selected operation.
- The host must be Linux, the fixed executable must exist, and the systemd runtime directory must be present.
- The allowlisted unit must exist in a standard systemd unit directory.
- The configured SocksDeck configuration file must be readable. Its exact bytes are fingerprinted with SHA-256; the contents and secrets are never returned.
- Mutating operations remain blocked until authenticated server-side approval, verified backup, rollback, and authenticated append-only audit are implemented.

## Trust boundary

The probe is a host-side dependency intended to be registered by the application host. Its observations must never be accepted from request JSON or other caller-controlled fields. The preflight validates the plan again instead of trusting a caller-created record. A future HTTP endpoint must obtain identity and approval from the server authentication/authorization pipeline, not from caller-supplied actor IDs or booleans.

## Result semantics

`ReadyForReview` means only that the read-only checks passed. It is not approval to execute. `ExecutionEnabled` is always false. A mutating operation always includes blockers for the security integrations that are not yet implemented.

## Configuration recovery snapshot

The local configuration store now supports a fixed-path recovery snapshot at `config.json.recovery`. The snapshot contains the original configuration bytes encoded in a versioned envelope with a SHA-256 digest and UTC creation time. It is written atomically using the same-directory temporary-file strategy and restrictive Linux file mode.

Restore accepts only the expected SHA-256 value; it does not accept a caller-selected file path. It validates the envelope, compares the payload digest in constant time, validates the configuration schema, preserves the current file at the fixed `config.json.pre-restore` path, and atomically replaces the active configuration. The ordinary `.bak` created by configuration saves remains unchanged for compatibility.

This is a recovery primitive, not yet an operation transaction. The preflight therefore continues to block mutations until backup creation is bound to a server-authenticated approval and plan, restore is orchestrated as rollback, and post-operation health checks and audit are integrated.

## Deferred work

1. Server-authenticated approval records bound to plan ID, target, operation and configuration fingerprint.
2. Protected configuration backup with content hash and atomic restore.
3. Append-only audit with actor identity from authenticated claims.
4. Least-privilege helper, health checks, idempotency and concurrency controls.
5. Disposable Ubuntu 24.04 integration testing and security review.

No contracted VPS, firewall, DNS, proxy listener, or legacy BAT is changed by this stage.
