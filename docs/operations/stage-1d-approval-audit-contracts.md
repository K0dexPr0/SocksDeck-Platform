# Stage 1D — Approval and audit security contracts

## Scope

This change adds server-side policy primitives and persistence contracts for a future service-operation approval workflow. It does not add authentication middleware, an HTTP approval endpoint, a durable store adapter, an audit sink, or an executor.

## Identity and permissions

- Actor identity comes only from an authenticated principal's stable sub or NameIdentifier claim.
- Approval and execution require separate server-granted claims.
- Caller-supplied actor IDs, approval booleans and permission flags are not accepted by these policy methods.
- Anonymous identities and authenticated identities without a stable subject are rejected.

## Approval binding

The binding fingerprint covers plan ID, allowlisted logical service, systemd unit, operation, fixed executable, exact argument template and exact configuration SHA-256 fingerprint. A changed plan or configuration produces a different binding.

The approval record includes unique approval ID, plan ID, target, operation, configuration and binding fingerprints, authenticated approver identity, creation time and expiry.

## Persistence requirements

A production approval store must provide durable create-if-absent semantics, atomic one-time consumption bound to the expected fingerprint, expiry enforcement using trusted server time, and concurrency/replay protection across API instances.

A production audit writer must append tamper-evident events and expose no update/delete operation. It must record actor, plan, approval, target, operation, configuration/binding fingerprints, timestamp and outcome. A hash chain alone is tamper-evident, not immutable against a privileged host administrator; production hardening requires restricted storage permissions and preferably remote/WORM retention.

No in-memory or file-only implementation is presented as production-grade persistence in this slice.

## Execution gate

All operations remain non-executable. Preflight continues to block mutations until durable approval, transaction-bound recovery backup, rollback orchestration, post-operation health verification and production audit persistence are implemented and tested.

## Deferred work

1. Implement and test a durable approval store with atomic single-use consumption.
2. Implement tamper-evident audit persistence and retention controls.
3. Integrate authentication/authorization middleware and tenant-scoped operator permissions.
4. Bind approval, backup, execution and rollback into one idempotent transaction.
5. Add least-privilege helper and disposable-VM integration/security tests.
