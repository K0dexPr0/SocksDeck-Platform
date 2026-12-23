# Local release build and packaging

SocksDeck can be built and packaged without GitHub Actions. The supported maintainer workflow is a local Windows PowerShell session using the .NET 10 SDK and Python 3.

## Requirements

- Windows 10/11 or Windows Server with PowerShell 5.1 or later.
- .NET SDK 10.
- Python 3.
- Git, when publishing a GitHub Release.
- GitHub CLI (gh) authenticated with write access to K0dexPr0/SocksDeck-Platform, only when publishing a release.

The build cross-publishes self-contained binaries for Linux x64/ARM64 and Windows x64/ARM64 agents, plus Linux x64/ARM64 control-plane packages. Python's standard-library tar writer explicitly sets Linux executable modes so packages produced on Windows remain installable on Linux.

## Run validation locally

The repository includes direct validation runners; they do not require GitHub Actions.

On Windows PowerShell:

```powershell
Set-ExecutionPolicy -Scope Process Bypass
.\tools\validate\Validate-Windows.ps1
```

On Linux:

```bash
bash tools/validate/validate-linux.sh
```

Both runners execute the platform-specific installer tests, web-panel checks, .NET 10 restore/build and CLI/API test harnesses. The Linux runner also executes the shell and privileged-helper tests. To include PostgreSQL integration tests, set the connection string in `SOCKSDECK_TEST_POSTGRES` before running the validation command and ensure the local PostgreSQL database is prepared for the test suite.

The Windows runner validates the Windows agent installer and service inventory on the Windows host. The Linux runner validates Linux installer behavior. Run both on their native operating systems; one platform's pass does not certify the other.

## Build packages locally

Run from the repository root:

```powershell
Set-ExecutionPolicy -Scope Process Bypass
.\tools\release\Build-Release.ps1 -Version v0.2.0
```

Replace v0.2.0 with the next release version. This command does not contact GitHub or publish anything. It creates:

- SocksDeck-ControlPlane-linux-x64.tar.gz
- SocksDeck-ControlPlane-linux-arm64.tar.gz
- SocksDeck-Agent-linux-x64.tar.gz
- SocksDeck-Agent-linux-arm64.tar.gz
- SocksDeck-Agent-win-x64.zip
- SocksDeck-Agent-win-arm64.zip
- SHA256SUMS.txt
- BUILD-INFO.txt

Output is written to artifacts/releases/<version>/. Each of the six packages also contains its own BUILD-INFO.txt with the product version, source commit, source branch, working-tree dirty indicator and UTC build time. The output directory contains the same provenance record. If Git is available, commit and working-tree state are recorded; if the source was obtained without Git metadata, those fields are explicitly marked unavailable rather than guessed. The script checks required inputs, validates published binaries, creates the packages and verifies every SHA-256 checksum before reporting success. Linux tarballs are checked for executable permissions on their main binaries.

## Publish a stable GitHub Release

Only after the source is merged to main, the working tree is clean, the release has passed local tests, and the VPS installation/update rehearsal is accepted:

```powershell
gh auth login --hostname github.com
gh auth status
.\tools\release\Build-Release.ps1 -Version v0.2.0 -CreateGitHubRelease
```

The publication switch is explicit. The script refuses to publish from a branch other than main, refuses a dirty working tree, fetches origin/main and requires the local main commit to match it exactly, checks GitHub CLI authentication, and refuses to overwrite an existing release. It uploads the six packages and the consolidated checksum manifest.

## Required release acceptance

A successful package build is not equivalent to a production release. Before publication:

1. Run the local shell, PowerShell, .NET and PostgreSQL test suites.
2. Verify all six package contents and SHA-256 values.
3. Install the Linux x64 package on a disposable supported VPS.
4. Verify panel readiness, TLS, authentication, database migrations, proxy engines and the ADM menu.
5. Test update and application rollback using a disposable VPS snapshot.
6. Validate the Windows x64 agent installation, service permissions, enrollment and signed command round trip.
7. Validate Linux ARM64 and Windows ARM64 packages on native or otherwise representative hosts.

Do not use a production VPS as the first installation or rollback test. The installer must not be considered production-ready solely because the local packaging script completed.

## GitHub Actions

Repository workflows remain available as optional, manually dispatched checks. They are not required to build the release packages described above, and normal commits or pull-request updates do not trigger them.
