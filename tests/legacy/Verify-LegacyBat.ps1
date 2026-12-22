[CmdletBinding()]
param(
    [string]$RepositoryRoot = (Resolve-Path (Join-Path $PSScriptRoot "../..")).Path
)

$ErrorActionPreference = "Stop"
$relativePath = "legacy/socksdeck-bat/SocksDeck_4.0_Stage1.2_DualQR.bat"
$batPath = Join-Path $RepositoryRoot $relativePath
$expectedSha256 = "781bd93bc5e10a68fb97cea07a0b4f4de0d2d0080bd49bea6c491990a8083b8a"

if (-not (Test-Path -LiteralPath $batPath -PathType Leaf)) {
    throw "Legacy BAT baseline not found: $batPath"
}

$actualSha256 = (Get-FileHash -LiteralPath $batPath -Algorithm SHA256).Hash.ToLowerInvariant()
if ($actualSha256 -ne $expectedSha256) {
    throw "Legacy BAT integrity mismatch. Expected $expectedSha256; got $actualSha256"
}

$content = Get-Content -LiteralPath $batPath -Raw
$requiredMarkers = @(
    "@echo off",
    "chrome",
    "system",
    "serve",
    "check",
    "8099"
)

foreach ($marker in $requiredMarkers) {
    if ($content.IndexOf($marker, [StringComparison]::OrdinalIgnoreCase) -lt 0) {
        throw "Legacy BAT structural marker missing: $marker"
    }
}

Write-Host "PASS: archived BAT SHA-256 matches the Stage 1.2 baseline."
Write-Host "PASS: required structural markers are present."
Write-Host "NOTE: this integrity check does not execute the BAT or prove runtime compatibility."
