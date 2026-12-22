[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$PayloadDirectory,
    [switch]$DryRun
)
$ErrorActionPreference = 'Stop'
$payload = (Resolve-Path -LiteralPath $PayloadDirectory).Path
$binary = Join-Path $payload 'SocksDeck.Agent.exe'
if (-not (Test-Path -LiteralPath $binary -PathType Leaf)) { throw 'Published SocksDeck.Agent.exe is missing from payload.' }
$installPath = Join-Path $env:ProgramFiles 'SocksDeck\Agent'
$serviceName = 'SocksDeckAgent'
if ($DryRun) {
    [pscustomobject]@{ plan='install'; binary=$binary; destination=$installPath; service=$serviceName; account='NT AUTHORITY\LocalService'; startService=$false; preserveData=$true } | ConvertTo-Json -Compress
    return
}
$principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { throw 'Run this installer from an elevated PowerShell session.' }
$existing = Get-Service -Name $serviceName -ErrorAction SilentlyContinue
if ($existing) { throw 'SocksDeckAgent service already exists. Use the dedicated upgrade workflow; refusing to overwrite it.' }
if (Test-Path -LiteralPath $installPath) { throw 'Installation directory already exists. Refusing to overwrite it.' }
New-Item -ItemType Directory -Path $installPath -Force | Out-Null
try {
    Copy-Item -LiteralPath $binary -Destination (Join-Path $installPath 'SocksDeck.Agent.exe')
    $binaryPath = '"' + (Join-Path $installPath 'SocksDeck.Agent.exe') + '" run'
    & sc.exe create $serviceName binPath= $binaryPath start= demand obj= 'NT AUTHORITY\LocalService' DisplayName= 'SocksDeck Agent' | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Windows Service Control Manager failed to create SocksDeckAgent (exit $LASTEXITCODE)." }
    & sc.exe description $serviceName 'Authenticated SocksDeck node heartbeat agent.' | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'Could not set SocksDeck Agent service description.' }
    [pscustomobject]@{ status='installed'; service=$serviceName; started=$false; dataPath=(Join-Path $env:ProgramData 'SocksDeck\Agent') } | ConvertTo-Json -Compress
}
catch {
    & sc.exe delete $serviceName 2>$null | Out-Null
    Remove-Item -LiteralPath $installPath -Recurse -Force -ErrorAction SilentlyContinue
    throw
}
