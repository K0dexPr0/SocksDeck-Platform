<#
.SYNOPSIS
    SocksDeck - Build and sign a release locally; publish assets to GitHub Releases separately.
.DESCRIPTION
    Usage:   .\do-release.ps1 -Version v0.3.1 [-SkipBuild] [-SkipPublish]

    Prerequisites:
      - .NET SDK 10 (for building)
      - OpenSSL 3.x (for signing)
      - Release key at C:\Users\premier\.socksdeck-release\adm-release

    This script never uploads anything and never contacts the legacy license
    office VPS. It builds and signs the packages via Build-Release.ps1, verifies
    the signing-key fingerprint against the pinned value in install.sh and
    deploy/installer/linux/socksdeck-update.sh, and leaves the assets in
    artifacts/releases/<Version> ready to attach to a GitHub Release.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidatePattern('^v[0-9]+\.[0-9]+\.[0-9]+$')]
    [string]$Version,

    [switch]$SkipBuild,
    [switch]$SkipPublish
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$env:Path = [System.Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' +
    [System.Environment]::GetEnvironmentVariable('Path', 'User') + ';' +
    'C:\Program Files\OpenSSL-Win64\bin;C:\Users\premier\AppData\Local\Programs\Git\cmd;C:\Program Files\dotnet'

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$KeyDir = 'C:\Users\premier\.socksdeck-release'
if (-not (Test-Path -LiteralPath $KeyDir)) { $KeyDir = Join-Path $env:USERPROFILE '.socksdeck-release' }
$PrivateKey = Join-Path $KeyDir 'adm-release'
$ReleaseDir = Join-Path $RepoRoot (Join-Path 'artifacts\releases' $Version)
$PublicKey = Join-Path $ReleaseDir 'SocksDeck-Release-Public-Key.pub'
$FingerprintFile = Join-Path $ReleaseDir 'SocksDeck-Release-Public-Key.sha256'
$SignatureFile = Join-Path $ReleaseDir 'SHA256SUMS.txt.sig'
$ManifestFile = Join-Path $ReleaseDir 'SHA256SUMS.txt'

function Assert-ExitCode([string]$Operation) {
    if ($LASTEXITCODE -ne 0) { throw "$Operation failed with exit code $LASTEXITCODE." }
}

if (-not $SkipBuild) {
    if (-not (Test-Path -LiteralPath $PrivateKey -PathType Leaf)) {
        throw "Release key not found: $PrivateKey. Run tools/release/New-ReleaseSigningKey.ps1 first."
    }
    Write-Host "[1/2] Building and signing SocksDeck $Version ..." -ForegroundColor Cyan
    & (Join-Path $PSScriptRoot 'Build-Release.ps1') -Version $Version -SigningKeyPath $PrivateKey
    Assert-ExitCode 'Build-Release.ps1'
} else {
    Write-Host "[1/2] Build skipped (-SkipBuild)." -ForegroundColor Yellow
}

Write-Host "[2/2] Verifying signed artifacts and pinned fingerprint ..." -ForegroundColor Cyan
foreach ($Required in @($ManifestFile, $SignatureFile, $PublicKey, $FingerprintFile)) {
    if (-not (Test-Path -LiteralPath $Required -PathType Leaf)) {
        throw "Required signed release artifact is missing: $Required"
    }
}
$Fingerprint = (Get-Content -LiteralPath $FingerprintFile -Raw).Trim().ToLowerInvariant()
if ($Fingerprint -notmatch '^[0-9a-f]{64}$') { throw "Invalid public-key fingerprint file: $FingerprintFile" }

foreach ($Client in @('install.sh', 'deploy/installer/linux/socksdeck-update.sh')) {
    $ClientPath = Join-Path $RepoRoot $Client
    $Content = Get-Content -LiteralPath $ClientPath -Raw
    $Pinned = "PINNED_RELEASE_PUBLIC_KEY_SHA256=`"$Fingerprint`""
    if (-not $Content.Contains($Pinned)) {
        throw "$Client does not pin the release public-key fingerprint $Fingerprint."
    }
}

& openssl pkeyutl -verify -rawin -pubin -inkey $PublicKey -in $ManifestFile -sigfile $SignatureFile
Assert-ExitCode 'Verify Ed25519 release signature'

Write-Host ''
Write-Host "SocksDeck $Version is built, signed and verified locally." -ForegroundColor Green
Write-Host "  Output:      $ReleaseDir"
Write-Host "  Fingerprint: $Fingerprint"
Write-Host "Publish manually by creating a GitHub Release for tag $Version and uploading"
Write-Host "all files in the output directory (including SHA256SUMS.txt, SHA256SUMS.txt.sig,"
Write-Host "SocksDeck-Release-Public-Key.pub and SocksDeck-Release-Public-Key.sha256)."
Write-Host 'No files were uploaded by this script; the legacy license-office VPS is not used.'
