#Requires -RunAsAdministrator
[CmdletBinding()]
param(
    [switch]$PurgeData,
    [string]$ServiceName = "SocksDeckAgent"
)

$ErrorActionPreference = "Stop"
if ($ServiceName -notmatch "^[A-Za-z0-9_.-]{1,80}$") { throw "Service name contains unsupported characters." }
$InstallDir = Join-Path $env:ProgramFiles "SocksDeck\Agent"
$DataDir = Join-Path $env:ProgramData "SocksDeck\Agent"
$ScExe = Join-Path $env:SystemRoot "System32\sc.exe"

$service = Get-Service -Name $ServiceName -ErrorAction SilentlyContinue
if ($null -ne $service) {
    if ($service.Status -ne "Stopped") {
        Stop-Service -Name $ServiceName -Force
        $service.WaitForStatus("Stopped", [TimeSpan]::FromSeconds(30))
    }
    $service.Dispose()
    & $ScExe delete $ServiceName | Out-Null
    $remaining = $null
    for ($attempt = 0; $attempt -lt 20; $attempt++) {
        $remaining = Get-Service -Name $ServiceName -ErrorAction SilentlyContinue
        if ($null -eq $remaining) { break }
        $remaining.Dispose()
        $remaining = $null
        Start-Sleep -Milliseconds 500
    }
    if ($null -ne (Get-Service -Name $ServiceName -ErrorAction SilentlyContinue)) {
        throw "Service $ServiceName is pending deletion or still registered; binaries were not removed."
    }
}

if (Test-Path -LiteralPath $InstallDir) {
    Remove-Item -LiteralPath $InstallDir -Recurse -Force
}

if ($PurgeData) {
    if (Test-Path -LiteralPath $DataDir) {
        if ((Get-Item -LiteralPath $DataDir).Attributes -band [IO.FileAttributes]::ReparsePoint) {
            throw "Refusing to remove a symbolic-link or reparse-point agent data directory."
        }
        Remove-Item -LiteralPath $DataDir -Recurse -Force
    }
    Write-Host "SocksDeck Agent binaries, service and local node identity were removed."
    Write-Host "Revoke the node in the control panel separately if it is no longer authorized."
}
else {
    Write-Host "SocksDeck Agent binaries and service were removed."
    Write-Host "Node identity and private key were preserved at $DataDir."
    Write-Host "Use -PurgeData only when you intend to permanently remove the local agent identity."
}
