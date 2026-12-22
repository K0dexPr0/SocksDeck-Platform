function Get-CimInstance {
    param([string]$ClassName, [string]$Filter)
    switch ($ClassName) {
        'Win32_OperatingSystem' {
            # 1 GiB available, despite 8 GiB total installed memory.
            return [pscustomobject]@{ FreePhysicalMemory = 1048576 }
        }
        'Win32_Processor' {
            return [pscustomobject]@{ NumberOfLogicalProcessors = 4 }
        }
        'Win32_LogicalDisk' {
            return [pscustomobject]@{ FreeSpace = 10GB }
        }
        default { throw "Unexpected CIM class: $ClassName" }
    }
}
$scriptPath = Join-Path $PSScriptRoot '../../deploy/installer/windows/Test-ResourceRequirements.ps1'
$result = & $scriptPath | ConvertFrom-Json
if ($result.available_memory_mb -ne 1024) {
    throw "Expected available memory to use FreePhysicalMemory (1024 MiB); got $($result.available_memory_mb)."
}
if (-not ($result.memory_ok -and $result.cpu_ok -and $result.disk_ok)) {
    throw 'Mocked Windows agent resource preflight should pass.'
}
Write-Output 'Windows installer resource preflight tests passed.'
