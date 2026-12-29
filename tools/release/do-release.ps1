<#
.SYNOPSIS
    SocksDeck — Build, sign, and publish a complete ADM release in one command.
.DESCRIPTION
    Usage:   .\do-release.ps1 -Version v0.2.8 [-SkipBuild] [-SkipPublish]

    Prerequisites:
      - .NET SDK 10 (for building)
      - OpenSSL 3.x (for signing)
      - ssh-keygen from Git for Windows or OpenSSH (for ADM manifest signing)
      - Release key at $env:USERPROFILE\.socksdeck-release\adm-release

    Without -SkipPublish, the script also:
      - Substitutes __PIN_RELEASE_KEY_SHA256__ in bootstrap/updater files
      - Uploads the signed manifest and blobs to the license office VPS
      - Pushes the updated bootstrap/updater files to GitHub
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

# Force PATH — admin shells may inherit a different user profile
$env:Path = [System.Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' +
    [System.Environment]::GetEnvironmentVariable('Path', 'User') + ';' +
    'C:\Program Files\OpenSSL-Win64\bin;C:\Users\premier\AppData\Local\Programs\Git\cmd'

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
# Use the actual known path (override USERPROFILE which may point to a different user in admin shells)
$KeyDir = "C:\Users\premier\.socksdeck-release"
if (-not (Test-Path $KeyDir)) { $KeyDir = "$env:USERPROFILE\.socksdeck-release" }
$PrivateKey = Join-Path $KeyDir 'adm-release'
$PublicKey = Join-Path $KeyDir 'adm-release.pub'
$ReleaseDir = Join-Path $RepoRoot (Join-Path 'artifacts\releases' $Version)
$SandboxDir = Join-Path $RepoRoot 'artifacts\release-work'

function Assert-ExitCode([string]$Op) { if ($LASTEXITCODE -ne 0) { throw "$Op failed (exit $LASTEXITCODE)" } }

# ── Step 0: Prerequisites ──
Write-Host "[0/5] Verificando prerequisitos..." -ForegroundColor Cyan

if (-not (Test-Path $PrivateKey)) { throw "Release key not found: $PrivateKey. Run generate-release-key.ps1 first." }
if (-not (Get-Command dotnet -ErrorAction SilentlyContinue)) { throw '.NET SDK 10 is required.' }
$SdkVer = (& dotnet --version).Trim()
if ($SdkVer -notmatch '^10\.') { throw "SocksDeck requires .NET SDK 10; detected $SdkVer." }

$sshKeygen = 'C:\Users\premier\AppData\Local\Programs\Git\usr\bin\ssh-keygen.exe'
if (-not (Test-Path $sshKeygen)) { $sshKeygen = Get-Command ssh-keygen -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source }
if (-not $sshKeygen) { throw 'ssh-keygen is required (Git for Windows or OpenSSH Client).' }
$env:SSH_KEYGEN_PATH = $sshKeygen

$openssl = Get-Command openssl -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source
if (-not $openssl) { throw 'OpenSSL is required for SHA-256 fingerprinting and Ed25519 signing.' }

# ── Step 1: Build packages ──
if (-not $SkipBuild) {
    Write-Host "[1/5] Construyendo paquetes de release..." -ForegroundColor Cyan
    & dotnet build $RepoRoot --configuration Release --no-restore 2>&1 | Out-Host
    Assert-ExitCode 'dotnet build'
    
    Push-Location $RepoRoot
    try {
        & powershell -ExecutionPolicy Bypass -File tools/release/Build-Release.ps1 -Version $Version -SigningKeyPath $PrivateKey
        Assert-ExitCode 'Build-Release.ps1'
    } finally { Pop-Location }
} else {
    Write-Host "[1/5] Build saltado (--SkipBuild)" -ForegroundColor Yellow
}

# ── Step 2: Compute SHA-256 fingerprint of release public key ──
Write-Host "[2/5] Calculando fingerprint de la clave pública..." -ForegroundColor Cyan
$PubFingerprint = (Get-FileHash $PublicKey -Algorithm SHA256).Hash.ToLowerInvariant()
Write-Host "  Fingerprint: $PubFingerprint" -ForegroundColor Green

# ── Step 3: Create signed ADM release manifest ──
Write-Host "[3/5] Creando manifiesto ADM firmado..." -ForegroundColor Cyan
Push-Location $RepoRoot
try {
    & $PSScriptRoot\Publish-AdmRelease.ps1 -Version $Version -SigningKeyPath $PrivateKey -PublishDirectory (Join-Path $ReleaseDir '..\adm-latest')
    Assert-ExitCode 'Publish-AdmRelease.ps1'
} finally { Pop-Location }

# ── Step 4: Substitute fingerprint in bootstrap/updater ──
Write-Host "[4/5] Sustituyendo __PIN_RELEASE_KEY_SHA256__..." -ForegroundColor Cyan
$FilesToPatch = @(
    (Join-Path $RepoRoot 'install-vps.sh'),
    (Join-Path $RepoRoot 'deploy/installer/linux/socksdeck-update.sh')
)
foreach ($File in $FilesToPatch) {
    if (-not (Test-Path $File)) { Write-Host "  ⚠ Saltando: $File (no existe)" -ForegroundColor Yellow; continue }
    $Content = Get-Content $File -Raw
    $Content = $Content -replace '__PIN_RELEASE_KEY_SHA256__', $PubFingerprint
    Set-Content $File -Value $Content -NoNewline -Encoding ASCII
    Write-Host "  ✅ $File" -ForegroundColor Green
}

# Publish the patched files to GitHub
Write-Host "[5/5] Subiendo cambios a GitHub..." -ForegroundColor Cyan
Push-Location $RepoRoot
try {
    & git add install-vps.sh deploy/installer/linux/socksdeck-update.sh
    & git commit -m "release($Version): pin public-key fingerprint $($PubFingerprint.Substring(0,16))..."
    & git push origin main
    Assert-ExitCode 'git push'
    Write-Host "  ✅ Fingerprint comprometido y subido" -ForegroundColor Green
} finally { Pop-Location }

# ── Step 5 (optional): Publish to license office VPS ──
if (-not $SkipPublish) {
    Write-Host "[opcional] Publicando en VPS maestra..." -ForegroundColor Cyan
    Push-Location $RepoRoot
    try {
        & $PSScriptRoot\Publish-AdmRelease.ps1 -Version $Version -SigningKeyPath $PrivateKey -Publish
        Assert-ExitCode 'Publish-AdmRelease.ps1 -Publish'
        Write-Host "  ✅ Release publicado en license office VPS" -ForegroundColor Green
    } finally { Pop-Location }
}

Write-Host ""
Write-Host "═══════════════════════════════════════════" -ForegroundColor Cyan
Write-Host "  Release $Version completado" -ForegroundColor Green
Write-Host "  Fingerprint: $PubFingerprint" -ForegroundColor White
Write-Host "  Release dir: $ReleaseDir" -ForegroundColor White
Write-Host "═══════════════════════════════════════════" -ForegroundColor Cyan