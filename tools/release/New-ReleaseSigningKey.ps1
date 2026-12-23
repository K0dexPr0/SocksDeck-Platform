[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$OutputDirectory
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$OpenSsl = Get-Command openssl -ErrorAction SilentlyContinue
if (-not $OpenSsl) {
    throw 'OpenSSL is required. Install a trusted OpenSSL 3.x build and reopen PowerShell.'
}

$OutputDirectory = [System.IO.Path]::GetFullPath($OutputDirectory)
New-Item -ItemType Directory -Path $OutputDirectory -Force | Out-Null
$OutputDirectory = (Resolve-Path -LiteralPath $OutputDirectory).Path
$RepoRoot = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot (Join-Path '..' '..')))
$RepoPrefix = $RepoRoot.TrimEnd([System.IO.Path]::DirectorySeparatorChar) + [System.IO.Path]::DirectorySeparatorChar
if ($OutputDirectory.Equals($RepoRoot, [System.StringComparison]::OrdinalIgnoreCase) -or
    $OutputDirectory.StartsWith($RepoPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
    throw 'Store release signing keys outside the repository, preferably on encrypted offline media.'
}

$PrivateKeyPath = Join-Path $OutputDirectory 'socksdeck-release-ed25519-private.pem'
$PublicKeyPath = Join-Path $OutputDirectory 'socksdeck-release-ed25519-public.pub'
$FingerprintPath = Join-Path $OutputDirectory 'socksdeck-release-ed25519-public.sha256'

foreach ($Path in @($PrivateKeyPath, $PublicKeyPath, $FingerprintPath)) {
    if (Test-Path -LiteralPath $Path) {
        throw "Refusing to overwrite an existing key artifact: $Path"
    }
}

Write-Host 'Generating an encrypted Ed25519 private key. OpenSSL will prompt for a strong passphrase.'
& $OpenSsl.Source genpkey -algorithm ED25519 -aes-256-cbc -out $PrivateKeyPath
if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $PrivateKeyPath -PathType Leaf)) {
    Remove-Item -LiteralPath $PrivateKeyPath -Force -ErrorAction SilentlyContinue
    throw 'Ed25519 private-key generation failed.'
}

try {
    & $OpenSsl.Source pkey -in $PrivateKeyPath -pubout -out $PublicKeyPath
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $PublicKeyPath -PathType Leaf)) {
        throw 'Ed25519 public-key derivation failed.'
    }

    $Identity = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
    & icacls.exe $PrivateKeyPath /inheritance:r /grant:r "${Identity}:(F)" | Out-Null
    if ($LASTEXITCODE -ne 0) {
        throw 'Could not restrict private-key file permissions to the current Windows identity.'
    }

    $Fingerprint = (Get-FileHash -LiteralPath $PublicKeyPath -Algorithm SHA256).Hash.ToLowerInvariant()
    Set-Content -LiteralPath $FingerprintPath -Value $Fingerprint -Encoding ASCII

    Write-Host ''
    Write-Host 'Ed25519 key pair generated.'
    Write-Host "Private key (keep offline; never commit or upload): $PrivateKeyPath"
    Write-Host "Public key (safe to share): $PublicKeyPath"
    Write-Host "Public-key SHA-256 fingerprint: $Fingerprint"
    Write-Host ''
    Write-Warning 'Back up the encrypted private key securely. Do not send it to ChatGPT, GitHub, or a VPS.'
    Write-Host 'Only the public .pub file and its fingerprint may be provided for pinning.'
}
catch {
    Remove-Item -LiteralPath $PrivateKeyPath, $PublicKeyPath, $FingerprintPath -Force -ErrorAction SilentlyContinue
    throw
}
