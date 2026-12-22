[CmdletBinding()]
param([switch]$Purge)
$ErrorActionPreference = 'Stop'
$principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { throw 'Run this uninstaller from an elevated PowerShell session.' }
$serviceName = 'SocksDeckAgent'
$service = Get-Service -Name $serviceName -ErrorAction SilentlyContinue
if ($service) {
    if ($service.Status -ne 'Stopped') { Stop-Service -Name $serviceName -Force }
    & sc.exe delete $serviceName | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Could not delete SocksDeckAgent service (exit $LASTEXITCODE)." }
}
$installPath = Join-Path $env:ProgramFiles 'SocksDeck\Agent'
if (Test-Path -LiteralPath $installPath) { Remove-Item -LiteralPath $installPath -Recurse -Force }
$dataPath = Join-Path $env:ProgramData 'SocksDeck\Agent'
if ($Purge -and (Test-Path -LiteralPath $dataPath)) { Remove-Item -LiteralPath $dataPath -Recurse -Force }
[pscustomobject]@{ status='uninstalled'; data=if ($Purge) { 'purged' } else { 'preserved' }; dataPath=$dataPath } | ConvertTo-Json -Compress
