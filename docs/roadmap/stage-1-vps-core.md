# Stage 1 — VPS core foundation

**Status:** Approved scope; implementation in progress  
**Target:** Ubuntu 24.04 LTS, x86-64 initially  
**Deployment class:** Local development and isolated non-production prototype

## Objective

Establish a small, testable VPS management core without modifying the contracted VPS or exposing a public service. Stage 1 creates the foundation for future node administration; it does not yet install or operate proxy engines.

## Deliverables

1. .NET 10 solution and ASP.NET Core API skeleton.
2. Loopback-only HTTP binding by default.
3. Liveness endpoint with no dependency claims.
4. Structured configuration and safe startup behavior.
5. Unit/integration test harness and CI build.
6. Linux host inventory and read-only diagnostics design.
7. Versioned, typed operation contracts (no arbitrary shell).
8. Backup/restore and configuration validation design.
9. Installation package and systemd unit only after the local prototype and security review pass.

## Explicitly out of scope

- Public API ingress or public proxy listeners.
- Tenant/customer authentication and account registration.
- Xray, sing-box, SOCKS5 or HTTP proxy installation/configuration.
- Remote agent commands or arbitrary shell.
- Billing, quotas and usage attribution.
- DNS, nameserver, firewall, Caddy, TLS certificate or VPS changes.
- Replacing or editing the legacy BAT.

## Work sequence

| Step | Work | Acceptance |
|---|---|---|
| 1.1 | Create solution and API skeleton | Clean .NET 10 build |
| 1.2 | Add health and diagnostics contracts | Local-only endpoints; no secrets in output |
| 1.3 | Add automated tests and CI | Build/test green on Linux and Windows runners |
| 1.4 | Define typed host operations | Allow-list and schema tests; no shell passthrough |
| 1.5 | Design safe config lifecycle | Backup, validate, apply, verify and rollback documented |
| 1.6 | Review deployment package | Non-production install/uninstall and recovery tests |

## Exit criteria

Stage 1 is complete only when builds and tests pass, the API is demonstrably loopback-only by default, diagnostics are read-only, no secret material is emitted, and install/rollback behavior is tested on a disposable Ubuntu 24.04 environment. Production deployment requires a separate approval.
