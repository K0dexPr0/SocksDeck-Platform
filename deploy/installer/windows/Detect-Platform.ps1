[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$os = Get-CimInstance -ClassName Win32_OperatingSystem
$version = [version]$os.Version
$architecture = if ([Environment]::Is64BitOperatingSystem) { 'x64' } else { 'x86' }
$productType = [int]$os.ProductType
$edition = if ($productType -eq 1) { 'client' } else { 'server' }
$minimumClient = [version]'10.0.19045'
$minimumServer = [version]'10.0.20348'
$candidate = $false
$status = 'unsupported_windows_release'
if ($architecture -eq 'x64') {
    if ($edition -eq 'client' -and $version -ge $minimumClient) {
        $candidate = $true
        $status = 'recognized_candidate_not_yet_e2e_validated'
    }
    elseif ($edition -eq 'server' -and $version -ge $minimumServer) {
        $candidate = $true
        $status = 'recognized_candidate_not_yet_e2e_validated'
    }
}
else { $status = 'unsupported_architecture' }
[pscustomobject]@{
    platform = 'windows'
    edition = $edition
    version = $os.Version
    architecture = $architecture
    product_name = $os.Caption
    validation_candidate = $candidate
    status = $status
} | ConvertTo-Json -Compress
if (-not $candidate) { exit 2 }
