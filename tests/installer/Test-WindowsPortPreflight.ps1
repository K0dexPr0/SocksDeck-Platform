function Get-NetTCPConnection {
    param([string]$State, [int]$LocalPort, [string]$ErrorAction)
    if ($LocalPort -eq 18080) { return [pscustomobject]@{ LocalPort = $LocalPort; State = 'Listen' } }
}
function Get-NetUDPEndpoint {
    param([int]$LocalPort, [string]$ErrorAction)
    if ($LocalPort -eq 5353) { return [pscustomobject]@{ LocalPort = $LocalPort } }
}
$scriptPath = Join-Path $PSScriptRoot '../../deploy/installer/windows/Test-PortAvailability.ps1'
$tcp = & $scriptPath -Ports @('tcp:18080') 2>&1
if ($LASTEXITCODE -ne 2 -or ($tcp -join "`n") -notmatch 'port=tcp:18080 status=in_use') { throw 'Expected TCP listener conflict was not detected.' }
$udp = & $scriptPath -Ports @('udp:5353') 2>&1
if ($LASTEXITCODE -ne 2 -or ($udp -join "`n") -notmatch 'port=udp:5353 status=in_use') { throw 'Expected UDP endpoint conflict was not detected.' }
$free = & $scriptPath -Ports @('tcp:18081')
if (($free -join "`n") -notmatch 'status=port_preflight_passed') { throw 'Expected free TCP port to pass preflight.' }
Write-Output 'Windows installer port preflight tests passed.'
