[CmdletBinding()]
param([Parameter(Mandatory=$true)][string[]]$Ports)
$ErrorActionPreference = 'Stop'
if ($Ports.Count -eq 0) { throw 'At least one port specification is required.' }
$seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
$conflicts = 0
foreach ($spec in $Ports) {
    if ($spec -notmatch '^(tcp|udp):([1-9][0-9]{0,4})$') { throw "Invalid port specification: $spec (expected tcp:PORT or udp:PORT)" }
    $protocol = $Matches[1].ToLowerInvariant()
    $port = [int]$Matches[2]
    if ($port -lt 1 -or $port -gt 65535) { throw "Port out of range: $spec" }
    $key = '{0}:{1}' -f $protocol, $port
    if (-not $seen.Add($key)) { throw "Duplicate port specification: $key" }
    if ($protocol -eq 'tcp') { $listeners = @(Get-NetTCPConnection -State Listen -LocalPort $port -ErrorAction SilentlyContinue) }
    else { $listeners = @(Get-NetUDPEndpoint -LocalPort $port -ErrorAction SilentlyContinue) }
    if ($listeners.Count -gt 0) { Write-Output "port=$key status=in_use"; $conflicts++ }
    else { Write-Output "port=$key status=available" }
}
if ($conflicts -gt 0) { Write-Output 'status=port_conflict'; exit 2 }
Write-Output 'status=port_preflight_passed'
