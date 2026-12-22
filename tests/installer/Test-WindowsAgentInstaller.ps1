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
$temp = Join-Path ([System.IO.Path]::GetTempPath()) ('socksdeck-agent-installer-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $temp | Out-Null
try {
    New-Item -ItemType File -Path (Join-Path $temp 'SocksDeck.Agent.exe') | Out-Null
    $plan = & (Join-Path $PSScriptRoot '../../deploy/installer/windows/Install-Agent.ps1') -PayloadDirectory $temp -DryRun | ConvertFrom-Json
    if ($plan.service -ne 'SocksDeckAgent' -or $plan.account -ne 'NT AUTHORITY\LocalService' -or $plan.startService -ne $false) {
        throw 'Windows installer dry-run returned an unexpected service plan.'
    }
    if ($plan.preserveData -ne $true) { throw 'Windows installer must preserve enrollment data by default.' }
}
finally {
    Remove-Item -LiteralPath $temp -Recurse -Force
}
Write-Output 'Windows agent installer syntax and dry-run tests passed.'
