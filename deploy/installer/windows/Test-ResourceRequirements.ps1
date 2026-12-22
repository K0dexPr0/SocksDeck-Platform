[CmdletBinding()]
param([ValidateSet('Agent')][string]$Role = 'Agent')
$ErrorActionPreference = 'Stop'
$operatingSystem = Get-CimInstance -ClassName Win32_OperatingSystem
$processor = Get-CimInstance -ClassName Win32_Processor | Measure-Object -Property NumberOfLogicalProcessors -Sum
$systemDrive = $env:SystemDrive
$disk = Get-CimInstance -ClassName Win32_LogicalDisk -Filter "DeviceID='$systemDrive'"
# FreePhysicalMemory is reported in KiB; total installed RAM is not a valid availability check.
$availableMemoryMb = [math]::Floor([double]$operatingSystem.FreePhysicalMemory / 1024)
$cpuCount = [int]$processor.Sum
$availableDiskMb = [math]::Floor([double]$disk.FreeSpace / 1MB)
$minimumMemoryMb = 512; $minimumCpu = 1; $minimumDiskMb = 2048
$result = [pscustomobject]@{
 role=$Role
 available_memory_mb=$availableMemoryMb
 required_memory_mb=$minimumMemoryMb
 memory_ok=($availableMemoryMb -ge $minimumMemoryMb)
 cpu_count=$cpuCount
 required_cpu=$minimumCpu
 cpu_ok=($cpuCount -ge $minimumCpu)
 system_drive=$systemDrive
 available_disk_mb=$availableDiskMb
 required_disk_mb=$minimumDiskMb
 disk_ok=($availableDiskMb -ge $minimumDiskMb)
}
$result | ConvertTo-Json -Compress
if (-not ($result.memory_ok -and $result.cpu_ok -and $result.disk_ok)) { exit 2 }
