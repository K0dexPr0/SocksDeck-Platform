# Stage 1 — VPS core implementation plan

- **Status:** Authorized; implementation not yet validated
- **Date:** 2026-12-22
- **Branch:** `stage-1/vps-core-foundation`
- **Scope:** Non-production VPS core foundation

## Objective

Build a modular, testable Linux VPS administration core without changing the existing VPS, opening network listeners or installing proxy engines during the initial development slice.

The first deliverable is a read-only CLI and diagnostics foundation. Privileged service changes, installers, firewall changes and public proxy listeners are explicitly out of scope for this first slice.

## Stage 1A — Read-only CLI foundation

1. Create a .NET 10 solution with a CLI entry point and separately testable core library.
2. Define command parsing and stable exit-code conventions.
3. Implement `version` and `doctor` commands.
4. Make diagnostics read-only: report OS/runtime information and the availability of required host utilities without modifying the machine.
5. Ensure diagnostics redact environment values and never print secrets.
6. Add automated tests for command parsing, output contracts, exit codes and redaction.
7. Add CI build and test jobs on Linux and Windows.

### Initial command contract

| Command | Behavior | Side effects |
|---|---|---|
| `socksdeck version` | Prints product and build version | None |
| `socksdeck doctor` | Reports OS/runtime and required-tool availability | Read-only |
| `socksdeck help` | Prints supported commands | None |

Unknown commands and invalid arguments must return a documented non-zero exit code without executing host commands.

## Stage 1B — Safe local state

After Stage 1A passes:

- Define a versioned configuration schema.
- Store non-secret application state under an OS-appropriate application directory.
- Keep secrets out of the initial configuration format.
- Add schema validation and migration tests.
- Add atomic write behavior and restrictive file permissions.
- Add backup/restore primitives with integrity verification and path-traversal protection.

## Stage 1C — Service inventory (read-only)

- Detect supported systemd services without starting, stopping or modifying them.
- Inspect process/service status using fixed executable paths and argument arrays.
- Never construct shell command strings from user input.
- Add fixtures and tests for missing tools, permission errors and malformed output.

## Stage 1D — Controlled service lifecycle

This phase requires a separate security review before implementation:

- Explicit allowlist of supported service identifiers and operations.
- No arbitrary service name or command execution from untrusted input.
- Preflight checks and configuration validation.
- Backup before change; health check after change; rollback on failure.
- Audit log for every privileged operation.
- Least-privilege service account and narrowly scoped privileged helper, if required.

## Explicit non-goals for Stage 1A

- No production deployment or VPS mutation.
- No public HTTP/API/dashboard endpoint.
- No public proxy listener or open proxy.
- No firewall, DNS, nameserver or TLS certificate changes.
- No Xray, sing-box, 3proxy or OpenVPN installation.
- No arbitrary shell or remote command execution.
- No customer accounts, multi-tenancy, billing or payment processing.
- No reuse of unlicensed legacy source code.

## Acceptance criteria

Stage 1A is complete only when:

- [ ] .NET solution builds from a clean checkout with the pinned SDK.
- [ ] Automated tests pass on Linux and Windows.
- [ ] `version`, `doctor` and `help` match their documented contracts.
- [ ] Diagnostics are demonstrably read-only.
- [ ] No secret values are emitted in normal, verbose or error output.
- [ ] Invalid input cannot invoke arbitrary host commands.
- [ ] CI artifacts and test results are available from GitHub Actions.
- [ ] Documentation distinguishes implemented behavior from planned behavior.

## Rollback

Stage 1A is repository-only. Revert the feature branch or its pull request; no host rollback is required because no host changes are permitted.

## Outstanding gates

- Legacy source licensing and provenance review.
- Manual BAT runtime regression on supported Windows versions.
- Selection of production authentication, agent identity and secret-management mechanisms before their respective implementation stages.
- Capacity validation before any combined production deployment.
