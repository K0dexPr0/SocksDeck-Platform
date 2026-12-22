# Legacy source review and reuse policy

- **Status:** Preliminary repository-level review
- **Date:** 2026-12-22
- **Sources:**
  - https://github.com/K0dexPr0/Kodex-DLC-ADM
  - https://github.com/K0dexPr0/kodexdev

## Repository-level findings

GitHub repository metadata currently reports no detected license for either source repository (`license: null`). This does not establish that the code is public domain or that third-party components bundled, downloaded or installed by the scripts may be redistributed. A recursive scan of both current `main` trees also found no root-level `LICENSE`, `LICENCE`, `COPYING` or `NOTICE` file. This is a repository-tree check, not a file-by-file legal review.

Before copying or redistributing code, inspect the actual source files, headers, notices, downloaded components and their respective licenses. Obtain an explicit license decision for the legacy project code. Preserve attribution and notices for any code that is lawfully reused.

## Capability inventory from the preliminary source review

| Capability | Kodex-DLC-ADM | kodexdev | Platform treatment |
|---|---|---|---|
| VPS information and diagnostics | Present | Present | Reimplement as tested diagnostic services |
| BBR/sysctl tuning | Present | Some related administration | Optional, explicit, reversible operation |
| Xray management | Present | Present | Engine adapter with validated configuration |
| sing-box detection/management | Limited or absent in reviewed ADM scripts | Present | Engine adapter with version-aware support |
| VLESS link/QR export | Present in selected scripts | Present | Preserve as a tested export feature |
| Certificate management | DuckDNS/acme automation | Certificate modules and renewal | Unify behind one certificate lifecycle service |
| Firewall and open-port tools | Present | Present | Safe, auditable firewall operations |
| Logs and service status | Present | Modular status/logging functions | Preserve useful diagnostics |
| Non-interactive CLI | Limited | Present | Retain explicit automation interface |
| Web control plane | Not a complete multi-tenant platform | Not a complete multi-tenant platform | Build separately in SocksDeck Platform |
| User/device/token metering | Not established | Not established | New platform domain and telemetry work |

This table is a preliminary capability map, not a full source-code or security audit.

## Known engineering issues to resolve

### Kodex-DLC-ADM

- Some scripts assume fixed Xray configuration and certificate paths.
- One installation flow uses a placeholder domain rather than a validated user-provided domain.
- A reviewed script overwrites the Xray configuration; the platform must back up, validate and preserve existing configuration.
- A DuckDNS token is included in a request URL in a reviewed flow; secrets must not be exposed in URLs or logs.
- Some menu options are incomplete or depend on external scripts.
- An installer references a placeholder repository URL and is not production-ready.

### kodexdev

- The main script is in the repository root while the installer file list treats it as if it were under `lib/`; download paths need correction.
- A core module derives its base directory from its own location and may construct incorrect nested module paths.
- The installer assumes an x86-64 sing-box archive rather than detecting architecture.
- An interactive TUI is treated as a possible systemd service; this is not an appropriate daemon model.
- Certificate functionality is split across overlapping modules and should be consolidated after behavior comparison.
- Some modules appear to provide alternate or overlapping CLI paths and need a defined ownership model.

## Reuse and migration policy

1. Keep the original repositories unchanged while the platform migration is in progress.
2. Do not bulk-copy scripts into the new repository.
3. For each capability, record its source file, behavior, dependencies, license/notice, tests and intended replacement.
4. Preserve user-facing capabilities where useful, but do not preserve unsafe implementation details merely for compatibility.
5. Replace remote shell-script execution with pinned, verified and reviewable installation steps.
6. Never overwrite existing engine configuration without explicit backup and user-approved migration.
7. Do not install interactive menus as background daemons.
8. Make each migrated feature independently testable and reversible.
9. Keep third-party binaries and packages subject to their own upstream license and integrity requirements.

## Stage 0 legal and provenance gate

- [ ] Confirm the intended license for the user's original source code.
- [ ] Inspect repository history and file-level copyright/license notices.
- [ ] Inventory external binaries, install scripts and package dependencies.
- [ ] Record licenses and notices for redistributed components.
- [ ] Decide whether legacy source is copied, rewritten, or invoked as an optional external tool.
- [ ] Add required attribution and notices before redistribution.

Until this gate is complete, the new platform must not claim that legacy code has been relicensed or that all original capabilities are cleared for redistribution.
