# SocksDeck BAT compatibility baseline

- **Status:** Documented from the reviewed Stage 1.2 artifact; regression suite not yet executed
- **Date:** 2026-12-22
- **Artifact reviewed:** `SocksDeck_4.0_Stage1.2_DualQR.bat`
- **SHA-256:** `781bd93bc5e10a68fb97cea07a0b4f4de0d2d0080bd49bea6c491990a8083b8a`

## Compatibility objective

The BAT remains a supported legacy entry point during migration. New platform components must not silently change its behavior, storage, launch arguments or user-facing workflows. Any replacement must be introduced as an explicit versioned migration with a rollback path.

This document records the previously reviewed artifact. It does not claim that the BAT source has been committed to this repository or that automated regression tests have run.

## Observed behavior

The reviewed Stage 1.2 BAT is a self-extracting Windows launcher that uses Windows PowerShell 5.1 or later and accepts these arguments:

- `chrome`
- `system`
- `serve`
- `check`

Its embedded components include:

- A C# `Net` component for SOCKS5 upstream client operations and probes.
- A C# `Relay` component for a local loopback SOCKS4/5 relay that forwards to an upstream SOCKS5 proxy.
- A PowerShell HTTP listener for the local management panel, using port 8099 or the next available port in the configured range up to 8123.
- Local storage under `%LOCALAPPDATA%\SocksDeck\store.json`.
- DPAPI CurrentUser protection for stored secrets.

The panel exposes routes including `/api/toggle`, `/api/del`, `/api/open`, `/api/checkall` and an add operation using POST. The reviewed panel uses a shared query token pattern for access.

## Important scope boundary

The BAT manages configured upstream SOCKS5 proxies and local browser/system proxy settings. Its local relay is not an independent public SOCKS5 server implementation.

Do not describe the existing BAT as a multi-user cloud proxy server. The new platform's server-side proxy engines are a separate capability.

## Known migration and security concerns

- A shared query-string token is not an acceptable authentication design for the commercial Cloud dashboard.
- Mutating actions must use authenticated, authorized state-changing requests with CSRF protection where cookie sessions are used.
- The local panel's bind behavior and firewall exposure must be explicitly tested.
- DPAPI CurrentUser secrets are tied to the Windows user context and are not portable to a VPS or another account.
- The BAT's local JSON store is not a substitute for the Cloud platform's tenant-scoped database.
- The current local relay and upstream proxy behavior must be preserved until an equivalent implementation passes tests.
- The BAT must not be run as a public-facing multi-tenant control plane.

## Required regression matrix

Before replacing any BAT workflow, capture expected behavior and execute the following tests on a clean supported Windows environment and an upgrade environment.

| Area | Baseline test | Expected result |
|---|---|---|
| Launch | Run without arguments | Existing default behavior remains unchanged |
| Argument handling | Run each documented argument | Correct corresponding workflow starts |
| PowerShell | Verify supported PowerShell version | Clear preflight failure on unsupported environment |
| Storage | Create, reload and remove a proxy entry | Data persists without corrupting existing entries |
| Secret protection | Save and reload credentials | Secrets remain protected under the same Windows user |
| Upstream probe | Test valid and invalid SOCKS5 upstream | Accurate success/failure result; no false positive |
| Relay | Connect through local loopback relay | Traffic reaches configured upstream and failure is surfaced |
| Browser mode | Enable and disable Chrome proxy settings | Original settings can be restored |
| System mode | Enable and disable system proxy settings | Original settings can be restored |
| Panel | Start, access and stop local panel | Correct port and access policy; process exits cleanly |
| Authentication | Missing, invalid and expired token | Management actions are denied |
| Network | Test local and remote access paths | No unintended public exposure |
| Recovery | Terminate panel or relay unexpectedly | Clear status and safe restart behavior |

The matrix is a test plan. Results must be recorded with Windows version, PowerShell version, test input, expected result, actual result and pass/fail status.

## Automated integrity check

A Windows GitHub Actions workflow verifies the archived file's expected SHA-256 and required structural markers on changes. The check passed on 2026-12-22 (run [51076903766](https://github.com/K0dexPr0/SocksDeck-Platform/actions/runs/51076903766)). The archived file matches the original SHA-256 `781bd93bc5e10a68fb97cea07a0b4f4de0d2d0080bd49bea6c491990a8083b8a`. This check does **not** execute the BAT or replace the manual regression matrix.

## Migration rules

1. Preserve the original BAT artifact and its SHA-256 in the compatibility archive.
2. Develop against a copy; never overwrite the user's working BAT during platform development.
3. Capture representative configuration and test data without committing real credentials or personal information.
4. Build automated or repeatable tests for current behavior before changing it.
5. Introduce new functionality behind explicit versioned interfaces.
6. Keep a documented rollback path for each migration.
7. Do not migrate DPAPI-protected secrets to Cloud by copying ciphertext; require a deliberate re-enrollment or credential rotation flow.
8. Retire a legacy workflow only after its replacement has passed the relevant regression and security tests and the user has approved the transition.

## Outstanding evidence required

- [x] Archive the Stage 1.2 BAT source at `legacy/socksdeck-bat/SocksDeck_4.0_Stage1.2_DualQR.bat`. The archived text is sourced from the Library artifact; the original artifact SHA-256 is recorded above.
- Confirm the exact source revision currently used by the user.
- Record Windows versions and PowerShell versions supported in practice.
- [ ] Execute the regression matrix on Windows 10/11 and attach runtime test results.
- Review whether the shared-token behavior can be hardened in the legacy panel without breaking the current remote-access workflow.
