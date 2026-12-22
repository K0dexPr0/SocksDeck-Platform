# Stage 1D — Authenticated approval and audit contracts

## Scope

This slice introduces a fail-closed authorization service and storage contracts. It does not add HTTP endpoints, authentication providers, persistent grant storage, persistent audit storage, or service execution.

## Approval trust boundary

- The actor subject is read only from the authenticated `ClaimsPrincipal` using `ClaimTypes.NameIdentifier`.
- The principal must carry the explicit `socksdeck:permission=operations.approve` permission claim.
- Caller-supplied actor IDs, permission booleans, and approval flags are not accepted as inputs.
- A grant is bound to one approval ID, plan ID, service, operation, configuration SHA-256 and authenticated approver subject.
- `IOperationApprovalStore.TryConsumeAsync` has an atomic single-use contract and must enforce expiry and exact binding comparison in its durable implementation.
- The service accepts only mutating plans that remain non-executable and requires a valid SHA-256 configuration fingerprint.

## Audit contract

A successful grant consumption is followed by an audit append containing the authenticated subject, approval ID, plan ID, target service, operation, configuration fingerprint and UTC timestamp. No configuration contents or secrets are recorded.

The service fails closed if audit append fails: it returns no approved result. The production sink must provide durable append-only storage, restrictive write permissions, integrity protection and retention controls. The interface alone does not make storage immutable.

## Explicit limitations

- No production authentication scheme, login, MFA or role/permission issuance is wired yet.
- No durable approval store or durable append-only audit sink is implemented yet.
- No endpoint exposes this service.
- No privileged helper or service operation is executed.
- The existing preflight blockers remain in place until production stores, transaction binding, backup/rollback orchestration, health verification, concurrency controls and security tests are complete.

## Tests

Contract tests cover authenticated identity extraction, explicit permission, exact plan/configuration binding, rejection of unauthenticated and unprivileged principals, malformed fingerprints, read-only plans, mismatched grants and audit append on successful consumption.

No contracted VPS, firewall, DNS, proxy listener or legacy BAT is changed.
