$ErrorActionPreference = 'Stop'
$scriptPath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../deploy/installer/windows/Test-PortAvailability.ps1'))
$engineName = if ($PSVersionTable.PSEdition -eq 'Desktop') { 'powershell.exe' } else { 'pwsh.exe' }
$enginePath = Join-Path $PSHOME $engineName
if (-not (Test-Path -LiteralPath $enginePath -PathType Leaf)) { throw "Current PowerShell host executable was not found: $enginePath" }
$temp = Join-Path ([IO.Path]::GetTempPath()) ("socksdeck-port-test-" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $temp | Out-Null
try {
    $listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
    $listener.Start()
    $tcpPort = ([System.Net.IPEndPoint]$listener.LocalEndpoint).Port
    $tcpOut = Join-Path $temp 'tcp.txt'
    $tcpArgs = @('-NoProfile','-File', ('"{0}"' -f $scriptPath), '-Ports', "tcp:$tcpPort")
    $tcpProcess = Start-Process -FilePath $enginePath -ArgumentList $tcpArgs -Wait -PassThru -NoNewWindow -RedirectStandardOutput $tcpOut
    $listener.Stop()
    if ($tcpProcess.ExitCode -ne 2 -or (Get-Content $tcpOut -Raw) -notmatch "port=tcp:$tcpPort status=in_use") {
        throw 'Expected TCP listener conflict was not detected.'
    }

    $udp = [System.Net.Sockets.UdpClient]::new(0)
    $udpPort = ([System.Net.IPEndPoint]$udp.Client.LocalEndPoint).Port
    $udpOut = Join-Path $temp 'udp.txt'
    $udpArgs = @('-NoProfile','-File', ('"{0}"' -f $scriptPath), '-Ports', "udp:$udpPort")
    $udpProcess = Start-Process -FilePath $enginePath -ArgumentList $udpArgs -Wait -PassThru -NoNewWindow -RedirectStandardOutput $udpOut
    $udp.Dispose()
    if ($udpProcess.ExitCode -ne 2 -or (Get-Content $udpOut -Raw) -notmatch "port=udp:$udpPort status=in_use") {
        throw 'Expected UDP endpoint conflict was not detected.'
    }
    Write-Output 'Windows installer port preflight tests passed.'
}
finally {
    if ($listener) { $listener.Stop() }
    if ($udp) { $udp.Dispose() }
    Remove-Item -Path $temp -Recurse -Force -ErrorAction SilentlyContinue
}
