<#
.SYNOPSIS
    Generates a new Ed25519 release signing key pair for SocksDeck ADM.
    Stores the private key OUTSIDE the repository ($env:USERPROFILE\.socksdeck-release).
    Updates the pinned public key in the repository (licencia/keys/allowed_signers).
    This should be run ONCE when setting up the release pipeline.

    The private key is the crown jewel of your release pipeline:
    - Keep it safe, never commit it, never share it
    - Anyone with access to it can sign fake releases
#>
[CmdletBinding()]
param(
    [switch]$Force
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$KeyDir = "$env:USERPROFILE\.socksdeck-release"
$PrivateKey = Join-Path $KeyDir 'adm-release'
$PublicKey = Join-Path $KeyDir 'adm-release.pub'
$AllowedSigners = Join-Path $RepoRoot 'licencia\keys\allowed_signers'
$SignerEmail = 'adm-release@socksdeck-jdlc.online'

# Find ssh-keygen
$sshKeygen = Get-Command ssh-keygen -ErrorAction SilentlyContinue
if (-not $sshKeygen) {
    $candidates = @(
        "$env:LOCALAPPDATA\Programs\Git\usr\bin\ssh-keygen.exe",
        'C:\Program Files\Git\usr\bin\ssh-keygen.exe',
        "$env:SystemRoot\System32\OpenSSH\ssh-keygen.exe"
    )
    foreach ($c in $candidates) { if (Test-Path $c) { $sshKeygen = $c; break } }
}
if (-not $sshKeygen) { throw 'ssh-keygen is required (install Git for Windows or OpenSSH Client).' }

# Check if key already exists
if ((Test-Path $PrivateKey) -and -not $Force) {
    Write-Host "⚠  Release key already exists at:" -ForegroundColor Yellow
    Write-Host "   $PrivateKey" -ForegroundColor White
    Write-Host "   Use -Force to regenerate (this will break existing signed releases)." -ForegroundColor Yellow
    exit 1
}

Write-Host "=== GENERATING NEW Ed25519 RELEASE SIGNING KEY ===" -ForegroundColor Cyan
Write-Host ""

# Create key directory
New-Item -ItemType Directory -Path $KeyDir -Force | Out-Null

# Backup old key if regenerating
if (Test-Path $PrivateKey) {
    $BackupKey = "$PrivateKey.backup-$(Get-Date -Format 'yyyyMMddTHHmmss')"
    Move-Item $PrivateKey $BackupKey
    Move-Item "$PrivateKey.pub" "$BackupKey.pub" -ErrorAction SilentlyContinue
    Write-Host "  Old key backed up: $BackupKey" -ForegroundColor Yellow
}

# Generate Ed25519 key pair
Write-Host "Generating Ed25519 key pair..."
& $sshKeygen.Source -t ed25519 -f $PrivateKey -N '""' -C $SignerEmail 2>&1 | Out-Host
if ($LASTEXITCODE -ne 0) { throw 'ssh-keygen failed' }

# Verify the key
Write-Host "`n=== NEW PUBLIC KEY ===" -ForegroundColor Green
Get-Content $PublicKey
Write-Host ""

# Read the public key
$PubContent = (Get-Content $PublicKey).Trim()

# Update allowed_signers
Write-Host "Updating pinned public key in repository..." -ForegroundColor Cyan
$SignerLine = "$SignerEmail $PubContent"
if (-not (Test-Path (Split-Path $AllowedSigners -Parent))) {
    New-Item -ItemType Directory -Path (Split-Path $AllowedSigners -Parent) -Force | Out-Null
}
Set-Content $AllowedSigners -Value $SignerLine -Encoding ASCII
Write-Host "  ✅ Updated: $AllowedSigners" -ForegroundColor Green

# Update bootstrap-adm.sh embedded key
$BootstrapAdm = Join-Path $RepoRoot 'deploy/installer/linux/bootstrap-adm.sh'
if (Test-Path $BootstrapAdm) {
    $Content = Get-Content $BootstrapAdm -Raw
    $oldKey = [regex]::Match($Content, "ADM_PUBKEY='([^']+)'").Groups[1].Value
    if ($oldKey) {
        $newKey = ($PubContent -split '\s+')[0..1] -join ' '
        $Content = $Content -replace [regex]::Escape($oldKey), $newKey
        Set-Content $BootstrapAdm -Value $Content -Encoding ASCII
        Write-Host "  ✅ Updated: $BootstrapAdm" -ForegroundColor Green
    }
}

# Compute SHA-256 fingerprint for __PIN_RELEASE_KEY_SHA256__
if (Get-Command openssl -ErrorAction SilentlyContinue) {
    $Fingerprint = (Get-FileHash $PublicKey -Algorithm SHA256).Hash.ToLowerInvariant()
    Write-Host "`n=== FINGERPRINT SHA-256 (para __PIN_RELEASE_KEY_SHA256__) ===" -ForegroundColor Cyan
    Write-Host $Fingerprint -ForegroundColor White
    Write-Host "`nDebes sustituir este valor en:" -ForegroundColor Yellow
    Write-Host "  - install-vps.sh (línea 13)" -ForegroundColor Yellow
    Write-Host "  - deploy/installer/linux/socksdeck-update.sh (línea 11)" -ForegroundColor Yellow
} else {
    Write-Host "`n⚠  OpenSSL no disponible. Para obtener el fingerprint:" -ForegroundColor Yellow
    Write-Host "   openssl pkey -in $PrivateKey -pubout | openssl dgst -sha256" -ForegroundColor Yellow
}

Write-Host "`n=== KEY GENERATION COMPLETE ===" -ForegroundColor Green
Write-Host "Private key: $PrivateKey (NEVER commit this!)" -ForegroundColor White
Write-Host "Public key:  $PublicKey" -ForegroundColor White
Write-Host "Signer:      $SignerEmail" -ForegroundColor White