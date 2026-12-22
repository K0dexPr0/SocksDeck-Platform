[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$os = Get-CimInstance -ClassName Win32_OperatingSystem
$architecture = (Get-CimInstance -ClassName Win32_OperatingSystem).OSArchitecture
$service = Get-Service -Name 'SocksDeckAgent' -ErrorAction SilentlyContinue
$dotnet = Get-Command dotnet -ErrorAction SilentlyContinue
$runtime = 'not_detected'
if ($dotnet) {
    $runtimeList = & $dotnet.Source --list-runtimes 2>$null
    if ($LASTEXITCODE -eq 0 -and ($runtimeList -match '^Microsoft\.NETCore\.App 10\.')) { $runtime = 'net10_available' }
    else { $runtime = 'dotnet_cli_present_runtime_unconfirmed' }
}
[pscustomobject]@{
    operating_system = $os.Caption
    version = $os.Version
    architecture = $architecture
    powershell = $PSVersionTable.PSVersion.ToString()
    dotnet_runtime = $runtime
    socksdeck_agent_service = if ($service) { 'present' } else { 'absent' }
    status = 'inspection_complete'
} | ConvertTo-Json -Compress
