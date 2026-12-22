$ErrorActionPreference = 'Stop'
$scriptPath = Join-Path $PSScriptRoot '../../deploy/installer/windows/Test-Dependencies.ps1'
$tokens = $null
$errors = $null
[System.Management.Automation.Language.Parser]::ParseFile((Resolve-Path $scriptPath), [ref]$tokens, [ref]$errors) | Out-Null
if ($errors.Count -gt 0) { throw ($errors | Out-String) }
$result = & $scriptPath | ConvertFrom-Json
if ([string]::IsNullOrWhiteSpace($result.operating_system)) { throw 'Operating system detection returned no value.' }
if ([string]::IsNullOrWhiteSpace($result.architecture)) { throw 'Architecture detection returned no value.' }
if ($result.status -ne 'inspection_complete') { throw 'Dependency preflight did not complete.' }
Write-Output 'Windows installer dependency preflight tests passed.'
