#Requires -RunAsAdministrator
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$BundlePath,
    [string]$ServiceName = "SocksDeckAgent"
)

$ErrorActionPreference = "Stop"
if ($ServiceName -notmatch "^[A-Za-z0-9_.-]{1,80}$") { throw "Service name contains unsupported characters." }
$InstallDir = Join-Path $env:ProgramFiles "SocksDeck\Agent"
$DataDir = Join-Path $env:ProgramData "SocksDeck\Agent"
$AgentExe = Join-Path $InstallDir "SocksDeck.Agent.exe"
$ScExe = Join-Path $env:SystemRoot "System32\sc.exe"
$IcaclsExe = Join-Path $env:SystemRoot "System32\icacls.exe"
$ServiceAccount = "NT AUTHORITY\LocalService"
$ServiceCreated = $false
$InstallCreated = $false
$DataCreated = $false
$Success = $false

function Invoke-Sc {
    param([string[]]$Arguments)
    & $ScExe @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "Service Control Manager command failed with exit code $LASTEXITCODE."
    }
}

try {
    if (-not [Environment]::Is64BitOperatingSystem -or
        ($env:PROCESSOR_ARCHITECTURE -ne "AMD64" -and $env:PROCESSOR_ARCHITEW6432 -ne "AMD64")) {
        throw "This installer package is validated for Windows x64. ARM64 packaging is pending its CI matrix."
    }

    $resolvedBundle = (Resolve-Path -LiteralPath $BundlePath).Path
    if (-not (Test-Path -LiteralPath $resolvedBundle -PathType Container)) {
        throw "Bundle path must be a directory."
    }
    if ((Get-Item -LiteralPath $resolvedBundle).Attributes -band [IO.FileAttributes]::ReparsePoint) {
        throw "Bundle directory cannot be a reparse point."
    }
    $bundleExe = Join-Path $resolvedBundle "SocksDeck.Agent.exe"
    if (-not (Test-Path -LiteralPath $bundleExe -PathType Leaf)) {
        throw "Bundle must contain a self-contained SocksDeck.Agent.exe."
    }
    if ((Get-Item -LiteralPath $bundleExe).Attributes -band [IO.FileAttributes]::ReparsePoint) {
        throw "Agent executable cannot be a reparse point."
    }

    if (Get-Service -Name $ServiceName -ErrorAction SilentlyContinue) {
        throw "Service $ServiceName already exists. Use the upgrade workflow when it is available."
    }
    if (Test-Path -LiteralPath $InstallDir) {
        throw "Install directory already exists: $InstallDir"
    }

    New-Item -ItemType Directory -Path $InstallDir -Force | Out-Null
    $InstallCreated = $true
    Get-ChildItem -LiteralPath $resolvedBundle -Force | Copy-Item -Destination $InstallDir -Recurse -Force

    if (-not (Test-Path -LiteralPath $DataDir)) {
        New-Item -ItemType Directory -Path $DataDir -Force | Out-Null
        $DataCreated = $true
    }
    if ((Get-Item -LiteralPath $DataDir).Attributes -band [IO.FileAttributes]::ReparsePoint) {
        throw "Agent data directory cannot be a reparse point."
    }
    foreach ($stateName in @("agent-key.p8", "agent.json")) {
        $statePath = Join-Path $DataDir $stateName
        if (Test-Path -LiteralPath $statePath) {
            $stateItem = Get-Item -LiteralPath $statePath -Force
            if (($stateItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $stateItem.PSIsContainer) {
                throw "Agent key/state path must be a regular file: $statePath"
            }
        }
    }

    & $IcaclsExe $DataDir /reset /T /C
    if ($LASTEXITCODE -ne 0) { throw "Could not reset the dedicated agent data ACL." }
    & $IcaclsExe $DataDir /inheritance:r /T /C
    if ($LASTEXITCODE -ne 0) { throw "Could not protect the agent data directory ACL." }
    $aclArguments = @(
        $DataDir, "/grant:r",
        "*S-1-5-18:(OI)(CI)F",
        "*S-1-5-32-544:(OI)(CI)F",
        "*S-1-5-19:(OI)(CI)RX",
        "/T", "/C"
    )
    & $IcaclsExe @aclArguments
    if ($LASTEXITCODE -ne 0) { throw "Could not grant the Windows service account read access to agent data." }

    $binaryPath = '"' + $AgentExe + '" run'
    Invoke-Sc @(
        "create", $ServiceName,
        "binPath=", $binaryPath,
        "start=", "demand",
        "obj=", $ServiceAccount,
        "DisplayName=", "SocksDeck Agent"
    )
    $ServiceCreated = $true
    Invoke-Sc @("description", $ServiceName, "SocksDeck node agent. Signed heartbeat runtime.")
    $Success = $true

    Write-Host "SocksDeck Agent installed."
    Write-Host "Binary: $AgentExe"
    Write-Host "Data: $DataDir"
    Write-Host "Service: $ServiceName (LocalService; start type Manual)"
    Write-Host ""
    Write-Host "Next steps:"
    Write-Host ('  "' + $AgentExe + '" enroll https://YOUR-CONTROL-PLANE node-name')
    Write-Host ('  Set-Service -Name ' + $ServiceName + ' -StartupType Automatic')
    Write-Host ('  Start-Service -Name ' + $ServiceName)
    Write-Host ""
    Write-Host "The installer did not enroll or start the service."
}
catch {
    if (-not $Success) {
        [Console]::Error.WriteLine($_.Exception.Message)
        if ($ServiceCreated) {
            & $ScExe delete $ServiceName | Out-Null
        }
        if ($InstallCreated -and (Test-Path -LiteralPath $InstallDir)) {
            Remove-Item -LiteralPath $InstallDir -Recurse -Force
        }
        if ($DataCreated -and (Test-Path -LiteralPath $DataDir)) {
            Remove-Item -LiteralPath $DataDir -Recurse -Force
        }
        throw
    }
}
