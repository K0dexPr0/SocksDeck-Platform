[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidatePattern('^v[0-9]+\.[0-9]+\.[0-9]+$')]
    [string]$Version,

    [string]$OutputDirectory,

    [string]$SigningKeyPath,

    [switch]$CreateGitHubRelease
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Force PATH — admin shells may inherit a different user profile
$env:Path = [System.Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' +
    [System.Environment]::GetEnvironmentVariable('Path', 'User') + ';' +
    'C:\Program Files\OpenSSL-Win64\bin;C:\Users\premier\AppData\Local\Programs\Git\cmd'

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
if ([string]::IsNullOrWhiteSpace($OutputDirectory)) {
    $OutputDirectory = Join-Path $RepoRoot (Join-Path 'artifacts\releases' $Version)
} elseif (-not [System.IO.Path]::IsPathRooted($OutputDirectory)) {
    $OutputDirectory = Join-Path $RepoRoot $OutputDirectory
}
$OutputDirectory = [System.IO.Path]::GetFullPath($OutputDirectory)
$WorkRoot = Join-Path $RepoRoot (Join-Path 'artifacts\release-work' $Version)

function Assert-ExitCode([string]$Operation) {
    if ($LASTEXITCODE -ne 0) {
        throw "$Operation failed with exit code $LASTEXITCODE."
    }
}

function Copy-RequiredFile([string]$RelativePath, [string]$Destination) {
    $Source = Join-Path $RepoRoot $RelativePath
    if (-not (Test-Path -LiteralPath $Source -PathType Leaf)) {
        throw "Required release input is missing: $RelativePath"
    }
    Copy-Item -LiteralPath $Source -Destination $Destination -Force
}

function Get-BuildProvenance {
    $Commit = 'unavailable'
    $Branch = 'unavailable'
    $Dirty = 'unknown'
    if (Get-Command git -ErrorAction SilentlyContinue) {
        $CommitResult = & git -C $RepoRoot rev-parse --verify HEAD 2>$null
        if ($LASTEXITCODE -eq 0) { $Commit = ($CommitResult | Out-String).Trim() }
        $BranchResult = & git -C $RepoRoot branch --show-current 2>$null
        if ($LASTEXITCODE -eq 0) { $Branch = ($BranchResult | Out-String).Trim() }
        $StatusResult = & git -C $RepoRoot status --porcelain 2>$null
        if ($LASTEXITCODE -eq 0) {
            $Dirty = if ([string]::IsNullOrWhiteSpace(($StatusResult | Out-String).Trim())) { 'false' } else { 'true' }
        }
    }
    return [ordered]@{
        Product = 'SocksDeck'
        Version = $Version
        SourceCommit = $Commit
        SourceBranch = $Branch
        SourceWorkingTreeDirty = $Dirty
        BuiltAtUtc = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
    }
}

function Write-BuildProvenance([string]$Destination, [System.Collections.IDictionary]$Provenance) {
    $Lines = $Provenance.GetEnumerator() | ForEach-Object { "$($_.Key)=$($_.Value)" }
    $Lines | Set-Content -LiteralPath (Join-Path $Destination 'BUILD-INFO.txt') -Encoding ASCII
}

function Publish-Project([string]$Project, [string]$Runtime, [string]$Destination) {
    if (Test-Path -LiteralPath $Destination) {
        Remove-Item -LiteralPath $Destination -Recurse -Force
    }
    New-Item -ItemType Directory -Path $Destination -Force | Out-Null
    Write-Host "Publishing $Project for $Runtime ..."
    & dotnet publish (Join-Path $RepoRoot $Project) --configuration Release --runtime $Runtime --self-contained true -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true -o $Destination
    Assert-ExitCode "dotnet publish $Project ($Runtime)"
}

function New-LinuxArchive([string]$Source, [string]$Name, [string[]]$Executables) {
    $Archive = Join-Path $OutputDirectory $Name
    $Arguments = @((Join-Path $RepoRoot 'tools/release/create-linux-tarball.py'), '--source', $Source, '--output', $Archive)
    foreach ($Executable in $Executables) {
        $Arguments += @('--executable', $Executable)
    }
    & python @Arguments
    Assert-ExitCode "Linux archive creation: $Name"
    if (-not (Test-Path -LiteralPath $Archive -PathType Leaf)) {
        throw "Linux archive was not created: $Name"
    }
}

function New-WindowsArchive([string]$Source, [string]$Name) {
    $Archive = Join-Path $OutputDirectory $Name
    Compress-Archive -Path (Join-Path $Source '*') -DestinationPath $Archive -CompressionLevel Optimal -Force
    if (-not (Test-Path -LiteralPath $Archive -PathType Leaf)) {
        throw "Windows archive was not created: $Name"
    }
}

function Copy-AgentLinuxSupport([string]$PackageRoot) {
    $Installer = Join-Path $PackageRoot 'deploy/installer/linux'
    $Systemd = Join-Path $PackageRoot 'deploy/systemd'
    New-Item -ItemType Directory -Path $Installer,$Systemd -Force | Out-Null
    Copy-RequiredFile 'deploy/installer/linux/install-agent.sh' $Installer
    Copy-RequiredFile 'deploy/installer/linux/uninstall-agent.sh' $Installer
    Copy-RequiredFile 'deploy/systemd/socksdeck-agent.service.example' $Systemd
}

function Copy-AgentWindowsSupport([string]$PackageRoot) {
    $Installer = Join-Path $PackageRoot 'deploy/installer/windows'
    New-Item -ItemType Directory -Path $Installer -Force | Out-Null
    Copy-RequiredFile 'deploy/installer/windows/Install-Agent.ps1' $Installer
    Copy-RequiredFile 'deploy/installer/windows/Uninstall-Agent.ps1' $Installer
}

function Copy-ControlPlaneSupport([string]$PackageRoot) {
    $Directories = @(
        'deploy/installer/linux',
        'deploy/systemd',
        'deploy/caddy',
        'deploy/privileged',
        'database/migrations',
        'database/provisioning'
    )
    foreach ($Directory in $Directories) {
        New-Item -ItemType Directory -Path (Join-Path $PackageRoot $Directory) -Force | Out-Null
    }

    $LinuxInstallerFiles = @(
        'install-control-plane.sh','uninstall-control-plane.sh','install-standalone.sh',
        'install-protocol-engines.sh','detect-platform.sh','check-resources.sh',
        'check-ports.sh','socksdeck-update.sh','socksdeck-adm-menu.sh','socksdeck-backup.sh',
        'install-ssh-menu.sh'
    )
    foreach ($Name in $LinuxInstallerFiles) {
        Copy-RequiredFile "deploy/installer/linux/$Name" (Join-Path $PackageRoot 'deploy/installer/linux')
    }
    New-Item -ItemType Directory -Path (Join-Path $PackageRoot 'deploy/installer/linux/lib') -Force | Out-Null
    Copy-RequiredFile 'deploy/installer/linux/lib/socksdeck-i18n.sh' (Join-Path $PackageRoot 'deploy/installer/linux/lib')
    Copy-RequiredFile 'deploy/installer/linux/lib/socksdeck-ui.sh' (Join-Path $PackageRoot 'deploy/installer/linux/lib')
    Copy-RequiredFile 'deploy/installer/linux/lib/socksdeck-ssh-login.sh' (Join-Path $PackageRoot 'deploy/installer/linux/lib')

    $AutoscriptSource = Join-Path $RepoRoot 'scripts/autoscript'
    if (Test-Path -LiteralPath $AutoscriptSource -PathType Container) {
        $AutoscriptDestination = Join-Path $PackageRoot 'scripts/autoscript'
        New-Item -ItemType Directory -Path $AutoscriptDestination -Force | Out-Null
        foreach ($AutoscriptFile in @(Get-ChildItem -LiteralPath $AutoscriptSource -File)) {
            Copy-Item -LiteralPath $AutoscriptFile.FullName -Destination $AutoscriptDestination -Force
        }
    }

    # Bundle the SocksDeck CLI and scripts.
    $ScriptsDir = Join-Path $PackageRoot 'scripts'
    New-Item -ItemType Directory -Path $ScriptsDir -Force | Out-Null
    foreach ($ScriptFile in @('common/utils.sh','install.sh','menu.sh','status.sh','update.sh','restart.sh',
                             'uninstall.sh','apply_configs.sh','socksdeck','socksdeck-profile.sh',
                             'socksdeck-completion.bash')) {
        $Src = Join-Path $RepoRoot "scripts/$ScriptFile"
        if (Test-Path -LiteralPath $Src -PathType Leaf) {
            $Dst = Join-Path $ScriptsDir $ScriptFile
            $DstDir = Split-Path $Dst -Parent
            if (-not (Test-Path -LiteralPath $DstDir)) { New-Item -ItemType Directory -Path $DstDir -Force | Out-Null }
            Copy-Item -LiteralPath $Src -Destination $Dst -Force
        }
    }

    $SystemdFiles = @(
        'socksdeck-api.service.example','socksdeck-hostctl.socket','socksdeck-hostctl@.service.example',
        'socksdeck-proxyctl.socket','socksdeck-proxyctl@.service.example','socksdeck-3proxy.service.example',
        'socksdeck-xray.service.example','socksdeck-sing-box.service.example',
        'socksdeck-protocolctl.socket','socksdeck-protocolctl@.service.example'
    )
    foreach ($Name in $SystemdFiles) {
        Copy-RequiredFile "deploy/systemd/$Name" (Join-Path $PackageRoot 'deploy/systemd')
    }

    $PrivilegedFiles = @(
        'socksdeck-hostctl-server.py','socksdeck-proxyctl-server.py',
        'socksdeck-protocolctl-server.py','managed-services.allowlist.example'
    )
    foreach ($Name in $PrivilegedFiles) {
        Copy-RequiredFile "deploy/privileged/$Name" (Join-Path $PackageRoot 'deploy/privileged')
    }

    Copy-RequiredFile 'deploy/caddy/socksdeck.Caddyfile.example' (Join-Path $PackageRoot 'deploy/caddy')

    # The repository root install.sh is the GitHub one-line downloader/verifier.
    # Inside the bundle, install.sh must be the orchestrator that runs the
    # extracted installer with the forwarded arguments (never the downloader,
    # which would recurse into itself).
    $BundleInstaller = @'
#!/usr/bin/env bash
# SocksDeck Control Plane bundle orchestrator.
# Invoked by the verified GitHub one-line installer after extraction/verification.
set -Eeuo pipefail
ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
exec bash "$ROOT_DIR/deploy/installer/linux/install-standalone.sh" "$@"
'@
    $BundleInstaller = $BundleInstaller.Replace("`r`n", "`n").TrimEnd("`n") + "`n"
    [System.IO.File]::WriteAllText(
        (Join-Path $PackageRoot 'install.sh'),
        $BundleInstaller,
        (New-Object System.Text.UTF8Encoding($false)))

    # Bundle the ADM methods package (licencia/) so install-standalone.sh can deploy /root/adm.
    $LicenseSource = Join-Path $RepoRoot 'licencia'
    if (-not (Test-Path -LiteralPath $LicenseSource -PathType Container)) {
        throw 'Missing ADM package directory: licencia'
    }
    Copy-Item -LiteralPath $LicenseSource -Destination (Join-Path $PackageRoot 'licencia') -Recurse -Force

    foreach ($Directory in @('database/migrations','database/provisioning')) {
        $SourceDirectory = Join-Path $RepoRoot $Directory
        $DestinationDirectory = Join-Path $PackageRoot $Directory
        $Files = @(Get-ChildItem -LiteralPath $SourceDirectory -File)
        if ($Files.Count -eq 0) { throw "No SQL files found in $Directory" }
        foreach ($File in $Files) {
            Copy-Item -LiteralPath $File.FullName -Destination $DestinationDirectory -Force
        }
    }

    $Documents = @(
        'docs/operations/stage-1v-control-plane-installation.md',
        'docs/operations/stage-2a-standalone-installation.md',
        'docs/operations/stage-2b-host-service-management.md',
        'docs/operations/stage-2c-3proxy-socks-http.md',
        'docs/operations/stage-2d-xray-singbox-engines.md',
        'docs/operations/adm-self-update.md',
        'docs/architecture/stage-2e-secure-agent-command-channel.md',
        'docs/security/stage-1w-node-telemetry.md',
        'docs/security/stage-2a-local-auth-bootstrap.md',
        'docs/security/stage-2a-local-auth-service.md',
        'docs/security/stage-2a-local-auth-http.md',
        'docs/security/stage-2b-host-service-management.md',
        'docs/security/stage-2c-3proxy-socks-http.md',
        'docs/security/stage-2d-xray-singbox-engines.md'
    )
    foreach ($Document in $Documents) {
        Copy-RequiredFile $Document $PackageRoot
    }
}

if (-not (Get-Command dotnet -ErrorAction SilentlyContinue)) {
    throw '.NET SDK 10 is required.'
}
$SdkVersion = (& dotnet --version).Trim()
Assert-ExitCode 'dotnet --version'
if ($SdkVersion -notmatch '^10\.') {
    throw "SocksDeck requires .NET SDK 10; detected $SdkVersion."
}
if (-not (Get-Command python -ErrorAction SilentlyContinue)) {
    throw 'Python 3 is required to create Linux tarballs with explicit executable permissions.'
}
$PythonVersion = (& python --version 2>&1 | Out-String).Trim()
if ($PythonVersion -notmatch '^Python 3\.') {
    throw "Python 3 is required; detected: $PythonVersion"
}

$BuildProvenance = Get-BuildProvenance
New-Item -ItemType Directory -Path $OutputDirectory,$WorkRoot -Force | Out-Null
$ManifestPath = Join-Path $OutputDirectory 'SHA256SUMS.txt'
$ExistingPackages = @(Get-ChildItem -LiteralPath $OutputDirectory -File -Filter 'SocksDeck-*' -ErrorAction SilentlyContinue)
if ($ExistingPackages.Count -gt 0 -or (Test-Path -LiteralPath $ManifestPath) -or (Test-Path -LiteralPath (Join-Path $OutputDirectory 'BUILD-INFO.txt'))) {
    throw "Output directory already contains release artifacts. Choose a clean directory: $OutputDirectory"
}

$Artifacts = New-Object System.Collections.Generic.List[string]

foreach ($Runtime in @('linux-x64','linux-arm64')) {
    $AgentRoot = Join-Path $WorkRoot "agent-$Runtime"
    Publish-Project 'src/SocksDeck.Agent/SocksDeck.Agent.csproj' $Runtime $AgentRoot
    if (-not (Test-Path -LiteralPath (Join-Path $AgentRoot 'SocksDeck.Agent') -PathType Leaf)) {
        throw "Published Linux agent binary is missing for $Runtime."
    }
    Copy-AgentLinuxSupport $AgentRoot
    Write-BuildProvenance $AgentRoot $BuildProvenance
    $Name = "SocksDeck-Agent-$Runtime.tar.gz"
    New-LinuxArchive $AgentRoot $Name @('SocksDeck.Agent')
    $Artifacts.Add((Join-Path $OutputDirectory $Name))
}

foreach ($Runtime in @('win-x64','win-arm64')) {
    $AgentRoot = Join-Path $WorkRoot "agent-$Runtime"
    Publish-Project 'src/SocksDeck.Agent/SocksDeck.Agent.csproj' $Runtime $AgentRoot
    if (-not (Test-Path -LiteralPath (Join-Path $AgentRoot 'SocksDeck.Agent.exe') -PathType Leaf)) {
        throw "Published Windows agent binary is missing for $Runtime."
    }
    Copy-AgentWindowsSupport $AgentRoot
    Write-BuildProvenance $AgentRoot $BuildProvenance
    $Name = "SocksDeck-Agent-$Runtime.zip"
    New-WindowsArchive $AgentRoot $Name
    $Artifacts.Add((Join-Path $OutputDirectory $Name))
}

foreach ($Runtime in @('linux-x64','linux-arm64')) {
    $ApiRoot = Join-Path $WorkRoot "control-plane-$Runtime"
    Publish-Project 'src/SocksDeck.Api/SocksDeck.Api.csproj' $Runtime $ApiRoot
    if (-not (Test-Path -LiteralPath (Join-Path $ApiRoot 'SocksDeck.Api') -PathType Leaf) -or
        -not (Test-Path -LiteralPath (Join-Path $ApiRoot 'wwwroot') -PathType Container)) {
        throw "Published control-plane payload is incomplete for $Runtime."
    }
    Copy-ControlPlaneSupport $ApiRoot
    Write-BuildProvenance $ApiRoot $BuildProvenance
    $Name = "SocksDeck-ControlPlane-$Runtime.tar.gz"
    New-LinuxArchive $ApiRoot $Name @('SocksDeck.Api', 'install.sh')
    $Artifacts.Add((Join-Path $OutputDirectory $Name))
}

$ManifestLines = foreach ($Artifact in ($Artifacts | Sort-Object)) {
    $Hash = (Get-FileHash -LiteralPath $Artifact -Algorithm SHA256).Hash.ToLowerInvariant()
    "$Hash  $([System.IO.Path]::GetFileName($Artifact))"
}
# Write manifest con LF (Unix) para que funcione en cualquier cliente Linux
$null = [System.IO.File]::WriteAllLines($ManifestPath, $ManifestLines, [System.Text.Encoding]::ASCII)

if (-not [string]::IsNullOrWhiteSpace($SigningKeyPath)) {
    $SigningKeyPath = (Resolve-Path -LiteralPath $SigningKeyPath -ErrorAction Stop).Path
    $RepoPrefix = $RepoRoot.TrimEnd([System.IO.Path]::DirectorySeparatorChar) + [System.IO.Path]::DirectorySeparatorChar
    if ($SigningKeyPath.StartsWith($RepoPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
        throw 'The release signing private key must be stored outside the repository.'
    }
    if (-not (Get-Command openssl -ErrorAction SilentlyContinue)) {
        throw 'OpenSSL is required to sign release manifests.'
    }

    $PublicKeyPath = Join-Path $OutputDirectory 'SocksDeck-Release-Public-Key.pub'
    $SignaturePath = Join-Path $OutputDirectory 'SHA256SUMS.txt.sig'
    $FingerprintPath = Join-Path $OutputDirectory 'SocksDeck-Release-Public-Key.sha256'

    & openssl pkey -in $SigningKeyPath -pubout -out $PublicKeyPath
    Assert-ExitCode 'Export Ed25519 release public key'
    & openssl pkeyutl -sign -rawin -inkey $SigningKeyPath -in $ManifestPath -out $SignaturePath
    Assert-ExitCode 'Sign SHA256SUMS.txt with Ed25519'
    & openssl pkeyutl -verify -rawin -pubin -inkey $PublicKeyPath -in $ManifestPath -sigfile $SignaturePath
    Assert-ExitCode 'Verify generated Ed25519 release signature'

    $Fingerprint = (Get-FileHash -LiteralPath $PublicKeyPath -Algorithm SHA256).Hash.ToLowerInvariant()
    Set-Content -LiteralPath $FingerprintPath -Value $Fingerprint -Encoding ASCII
    Write-Host "Ed25519 manifest signature created. Public-key SHA-256 fingerprint: $Fingerprint"
} else {
    Write-Warning 'This is an unsigned local build. It is not eligible for beta distribution or stable publication.'
}

$BuildInfoPath = Join-Path $OutputDirectory 'BUILD-INFO.txt'
Write-BuildProvenance $OutputDirectory $BuildProvenance

foreach ($Line in Get-Content -LiteralPath $ManifestPath) {
    $Parts = $Line -split '\s+', 2
    $Artifact = Join-Path $OutputDirectory $Parts[1]
    $Actual = (Get-FileHash -LiteralPath $Artifact -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($Actual -ne $Parts[0]) { throw "Checksum verification failed: $($Parts[1])" }
}

Write-Host ''
Write-Host "SocksDeck $Version release packages built and checksums verified."
Write-Host "Output: $OutputDirectory"
Get-ChildItem -LiteralPath $OutputDirectory -File | Select-Object Name,Length | Format-Table -AutoSize
Write-Host 'Build provenance:'
Get-Content -LiteralPath $BuildInfoPath

if ($CreateGitHubRelease) {
    throw @'
Stable GitHub Release publication is intentionally blocked in this builder.

The release builder can optionally sign SHA256SUMS.txt with an encrypted Ed25519
private key and locally verify the resulting detached signature. The production
public-key fingerprint is pinned in install.sh and socksdeck-update.sh, and the
clients fail closed when a downloaded key does not match that fingerprint.
Publishing assets from this script is deliberately disabled: build and sign the
artifacts locally, upload them to a GitHub Release with the GitHub REST API, and
verify the public download URLs and one-line installer afterwards.
'@
}
