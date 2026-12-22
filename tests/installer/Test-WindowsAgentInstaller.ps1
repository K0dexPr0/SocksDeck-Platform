$ErrorActionPreference = 'Stop'
$files = @(
    '../../deploy/installer/windows/Install-Agent.ps1',
    '../../deploy/installer/windows/Uninstall-Agent.ps1'
)
foreach ($relative in $files) {
    $path = Join-Path $PSScriptRoot $relative
    $tokens = $null
    $errors = $null
    [System.Management.Automation.Language.Parser]::ParseFile((Resolve-Path $path), [ref]$tokens, [ref]$errors) | Out-Null
    if ($errors.Count -gt 0) { throw ($errors | Out-String) }
}
Write-Output 'Windows agent installer syntax tests passed.'
