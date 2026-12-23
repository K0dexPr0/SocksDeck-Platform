[CmdletBinding()]
param(
    [switch]$SkipDotNet
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$Root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
Set-Location $Root

function Invoke-Checked([string]$Executable, [string[]]$Arguments) {
    & $Executable @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "$Executable $($Arguments -join ' ') failed with exit code $LASTEXITCODE."
    }
}

if (-not (Get-Command 'node' -ErrorAction SilentlyContinue)) {
    throw 'Required tool not found: node'
}

if (-not $SkipDotNet) {
    if (-not (Get-Command 'dotnet' -ErrorAction SilentlyContinue)) {
        throw 'Required tool not found: dotnet'
    }
    $SdkVersion = (& dotnet --version).Trim()
    if ($LASTEXITCODE -ne 0 -or $SdkVersion -notmatch '^10\.') {
        throw ".NET SDK 10 is required; detected $SdkVersion."
    }
}

Write-Host '[1/4] Parse Windows installer PowerShell files'
$PowerShellFiles = @()
$PowerShellFiles += Get-ChildItem -LiteralPath (Join-Path $Root 'deploy/installer/windows') -Filter '*.ps1' -File
$PowerShellFiles += Get-ChildItem -LiteralPath (Join-Path $Root 'tests/installer') -Filter '*.ps1' -File
foreach ($File in $PowerShellFiles) {
    $Tokens = $null
    $ParseErrors = $null
    [System.Management.Automation.Language.Parser]::ParseFile($File.FullName, [ref]$Tokens, [ref]$ParseErrors) | Out-Null
    if ($ParseErrors.Count -gt 0) {
        throw "PowerShell parse error in $($File.FullName): $($ParseErrors | Out-String)"
    }
}

Write-Host '[2/4] Run Windows installer and service tests'
$WindowsTests = @(
    'Test-WindowsResourcePreflight.ps1',
    'Test-WindowsPortPreflight.ps1',
    'Test-WindowsDependencyPreflight.ps1',
    'Test-WindowsAgentInstaller.ps1'
)
foreach ($Test in $WindowsTests) {
    & (Join-Path $Root "tests/installer/$Test")
    if ($LASTEXITCODE -ne 0) { throw "$Test failed with exit code $LASTEXITCODE." }
}

Write-Host '[3/4] Run web panel checks'
Invoke-Checked 'node' @('--check','src/SocksDeck.Api/wwwroot/auth.js')
Invoke-Checked 'node' @('--check','src/SocksDeck.Api/wwwroot/app.js')
Invoke-Checked 'node' @('tests/web/verify-web-panel.mjs')

if (-not $SkipDotNet) {
    Write-Host '[4/4] Restore, build and execute .NET test harnesses'
    Invoke-Checked 'dotnet' @('restore','SocksDeck.sln')
    Invoke-Checked 'dotnet' @('build','SocksDeck.sln','--configuration','Release','--no-restore')
    Invoke-Checked 'dotnet' @('run','--project','tests/SocksDeck.Cli.Tests/SocksDeck.Cli.Tests.csproj','--configuration','Release','--no-build')
    Invoke-Checked 'dotnet' @('run','--project','tests/SocksDeck.Api.Tests/SocksDeck.Api.Tests.csproj','--configuration','Release','--no-build')
} else {
    Write-Host '[4/4] .NET build and tests skipped by request.'
}

Write-Host 'SocksDeck Windows local validation completed successfully.'
