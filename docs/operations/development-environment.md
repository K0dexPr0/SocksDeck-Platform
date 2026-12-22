# Development environment baseline

- **Status:** Initial repository setup
- **Date:** 2026-12-22

## Required tools

| Tool | Purpose | Baseline |
|---|---|---|
| Git | Source control | Current supported release |
| .NET SDK | Control API and Windows agent | .NET 10 SDK; selected by root `global.json` |
| PowerShell | Windows BAT and agent compatibility testing | Windows PowerShell 5.1 for legacy BAT; PowerShell 7 for cross-platform development scripts where used |
| Docker Engine / Docker Desktop | Reproducible local infrastructure | Current supported release |
| PostgreSQL | Control-plane persistence | Version will be pinned in the development compose file before API integration |
| Node.js | Dashboard toolchain, if selected | LTS release to be pinned when the dashboard framework is chosen |

Do not install production services on the developer workstation as part of the initial setup.

## SDK selection

The repository root contains `global.json` with .NET SDK baseline `10.0.100` and `rollForward: latestFeature`. Install a compatible .NET 10 SDK before running .NET commands.

Verify the environment:

```powershell
git --version
dotnet --info
dotnet --list-sdks
```

If the .NET SDK is not found, install the .NET 10 SDK and reopen the terminal. Do not remove or bypass `global.json` to conceal an SDK mismatch.

## Repository conventions

- UTF-8 text encoding.
- LF line endings for source, configuration and documentation.
- CRLF line endings for Windows `.bat`, `.cmd` and `.ps1` files.
- Do not commit credentials, local environment files, private keys, certificates or production configuration.
- Use `.env.example` only for non-secret variable names and safe placeholder values.
- Keep generated binaries, build outputs, logs and local databases out of source control.
- Use small commits with a clear scope and message.

These rules are enforced where practical by `.editorconfig`, `.gitattributes` and `.gitignore`.

## Local infrastructure policy

A local development compose file will be added when the API and persistence contracts are defined. It must:

- Pin image versions rather than use floating `latest` tags.
- Bind development-only ports to loopback by default.
- Use disposable development credentials and named volumes.
- Never contain production secrets.
- Include health checks and a documented reset procedure.

## Windows compatibility testing

The existing BAT requires Windows 10/11 and Windows PowerShell 5.1 or later. Test it on a Windows machine or a suitable Windows CI runner; a Linux shell cannot establish BAT compatibility.

Do not treat PowerShell 7 testing as a substitute for Windows PowerShell 5.1 regression testing.

## Before contributing

1. Confirm the current branch and working tree.
2. Read the architecture and security baseline.
3. Make changes on a feature branch once branch workflow is established.
4. Add or update tests with every behavior change.
5. Run the relevant tests and record the environment and results.
6. Never deploy an unreviewed development build to the production VPS.
