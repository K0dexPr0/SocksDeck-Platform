[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidatePattern('^v[0-9]+\.[0-9]+\.[0-9]+$')]
    [string]$Version,

    [string]$ReleaseDirectory,

    [string]$SigningKeyPath = (Join-Path $env:USERPROFILE '.socksdeck-release\adm-release'),

    [string]$PublishDirectory,

    [switch]$Publish,

    [string]$DeployHost = '207.246.117.82',

    [string]$DeployUser = 'root',

    [string]$SshKeyPath = (Join-Path $env:USERPROFILE '.ssh\vps_socksdeck'),

    [string]$RemoteBasePath = '/opt/socksdeck-licencia'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
if ([string]::IsNullOrWhiteSpace($ReleaseDirectory)) {
    $ReleaseDirectory = Join-Path $RepoRoot (Join-Path 'artifacts\releases' $Version)
} elseif (-not [System.IO.Path]::IsPathRooted($ReleaseDirectory)) {
    $ReleaseDirectory = Join-Path $RepoRoot $ReleaseDirectory
}
$ReleaseDirectory = [System.IO.Path]::GetFullPath($ReleaseDirectory)
if (-not (Test-Path -LiteralPath $ReleaseDirectory -PathType Container)) {
    throw "Release directory not found: $ReleaseDirectory"
}

if ([string]::IsNullOrWhiteSpace($PublishDirectory)) {
    $PublishDirectory = Join-Path $RepoRoot (Join-Path 'artifacts\adm-release' $Version)
} elseif (-not [System.IO.Path]::IsPathRooted($PublishDirectory)) {
    $PublishDirectory = Join-Path $RepoRoot $PublishDirectory
}
$PublishDirectory = [System.IO.Path]::GetFullPath($PublishDirectory)
if (-not $PublishDirectory.StartsWith($RepoRoot, [System.StringComparison]::OrdinalIgnoreCase)) {
    throw 'PublishDirectory must stay inside the repository artifacts tree.'
}
$RepoPrefix = $RepoRoot.TrimEnd([System.IO.Path]::DirectorySeparatorChar) + [System.IO.Path]::DirectorySeparatorChar
if (-not $SigningKeyPath) { throw 'SigningKeyPath is required.' }
$SigningKeyPath = (Resolve-Path -LiteralPath $SigningKeyPath -ErrorAction Stop).Path
if ($SigningKeyPath.StartsWith($RepoPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
    throw 'The release signing private key must remain outside the repository.'
}

function Find-SshKeygen {
    # Prefer Git for Windows ssh-keygen (handles OpenSSH private keys correctly)
    $Preferred = @(
        (Join-Path $env:LOCALAPPDATA 'Programs\Git\usr\bin\ssh-keygen.exe'),
        'C:\Program Files\Git\usr\bin\ssh-keygen.exe'
    )
    foreach ($Candidate in $Preferred) {
        if ($Candidate -and (Test-Path -LiteralPath $Candidate -PathType Leaf)) { return $Candidate }
    }
    # Fallback to Windows built-in
    $Candidates = @($env:SSH_KEYGEN_PATH, (Join-Path $env:SystemRoot 'System32\OpenSSH\ssh-keygen.exe'))
    $Command = Get-Command ssh-keygen -ErrorAction SilentlyContinue
    if ($Command) { $Candidates += $Command.Source }
    foreach ($Candidate in $Candidates) {
        if ($Candidate -and (Test-Path -LiteralPath $Candidate -PathType Leaf)) { return $Candidate }
    }
    throw 'ssh-keygen is required. Install Git for Windows or OpenSSH Client.'
}

function Invoke-Process {
    param(
        [string]$FilePath,
        [string[]]$Arguments,
        [string]$StdInPath,
        [switch]$AllowFailure
    )
    $Start = @{
        FilePath = $FilePath
        ArgumentList = $Arguments
        NoNewWindow = $true
        PassThru = $true
        Wait = $true
    }
    if ($StdInPath) { $Start.RedirectStandardInput = $StdInPath }
    $Process = Start-Process @Start
    if (-not $AllowFailure -and $Process.ExitCode -ne 0) {
        $Quoted = ($Arguments | ForEach-Object {
            if ($_ -match '[\s"]') { '"' + ($_ -replace '"', '\"') + '"' } else { $_ }
        }) -join ' '
        throw "Command failed ($($Process.ExitCode)): $FilePath $Quoted"
    }
    return $Process.ExitCode
}

$SshKeygen = Find-SshKeygen
$AdmSigner = 'adm-release@socksdeck-jdlc.online'
$AdmNamespace = 'adm-release'
$Architectures = @(
    [ordered]@{ Arch = 'linux-x64'; SourceFile = 'SocksDeck-ControlPlane-linux-x64.tar.gz'; StoreFile = 'SocksDeck-ControlPlane-linux-x64.tgz' },
    [ordered]@{ Arch = 'linux-arm64'; SourceFile = 'SocksDeck-ControlPlane-linux-arm64.tar.gz'; StoreFile = 'SocksDeck-ControlPlane-linux-arm64.tgz' }
)

$Manifest = [ordered]@{
    schemaVersion = 1
    product = 'SocksDeck'
    channel = 'stable'
    releaseVersion = $Version
    publishedAt = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
}

$BuildInfo = Join-Path $ReleaseDirectory 'BUILD-INFO.txt'
if (Test-Path -LiteralPath $BuildInfo -PathType Leaf) {
    foreach ($Line in Get-Content -LiteralPath $BuildInfo) {
        if ($Line -match '^SourceCommit=(.+)$') { $Manifest['sourceCommit'] = $Matches[1].Trim() }
    }
}

$ChecksumLines = @()
foreach ($Item in $Architectures) {
    $Path = Join-Path $ReleaseDirectory $Item.SourceFile
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "Missing control-plane artifact: $Path"
    }
    $Hash = (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
    $Size = (Get-Item -LiteralPath $Path).Length
    $ChecksumLines += ("{0}  {1}" -f $Hash, $Item.SourceFile)
    $Manifest[$Item.Arch] = [ordered]@{
        file = $Item.StoreFile
        sha256 = $Hash
        size = $Size
    }
}

$ExpectedChecksumPath = Join-Path $ReleaseDirectory 'SHA256SUMS.txt'
if (Test-Path -LiteralPath $ExpectedChecksumPath -PathType Leaf) {
    $Existing = Get-Content -LiteralPath $ExpectedChecksumPath
    foreach ($Line in $ChecksumLines) {
        if ($Existing -notcontains $Line) {
            throw "Control-plane artifact differs from $ExpectedChecksumPath. Rebuild the release first: $Line"
        }
    }
}

New-Item -ItemType Directory -Path $PublishDirectory -Force | Out-Null
$ManifestPath = Join-Path $PublishDirectory 'manifest'
$SignaturePath = Join-Path $PublishDirectory 'manifest.sig'
Remove-Item -LiteralPath $SignaturePath -Force -ErrorAction SilentlyContinue

$Json = $Manifest | ConvertTo-Json -Compress -Depth 6
if ($Json -match "[\r\n]") { throw 'Manifest JSON must be a single line.' }
[System.IO.File]::WriteAllText($ManifestPath, $Json, (New-Object System.Text.UTF8Encoding($false)))

Invoke-Process -FilePath $SshKeygen -Arguments @(
    '-Y', 'sign', '-f', $SigningKeyPath, '-n', $AdmNamespace, $ManifestPath
) | Out-Null
if (-not (Test-Path -LiteralPath $SignaturePath -PathType Leaf)) {
    throw "ssh-keygen did not produce the detached signature: $SignaturePath"
}

# Verify the exact detached signature with the pinned public key from the repository.
$PinnedPath = Join-Path $RepoRoot 'licencia\keys\allowed_signers'
$PinnedPattern = "^$([regex]::Escape($AdmSigner))\s+(ssh-ed25519\s+\S+)"
$PinnedLine = Get-Content -LiteralPath $PinnedPath |
    Where-Object { $_ -match $PinnedPattern } |
    Select-Object -First 1
if (-not $PinnedLine -or $PinnedLine -notmatch $PinnedPattern) {
    throw "Pinned signer not found in $PinnedPath"
}
$PinnedKey = $Matches[1]
$AllowedPath = Join-Path $PublishDirectory 'allowed_signers.verify'
Set-Content -LiteralPath $AllowedPath -Value "$AdmSigner $PinnedKey" -Encoding ASCII
Invoke-Process -FilePath $SshKeygen -Arguments @(
    '-Y', 'verify', '-f', $AllowedPath, '-I', $AdmSigner, '-n', $AdmNamespace,
    '-s', $SignaturePath
) -StdInPath $ManifestPath | Out-Null
Remove-Item -LiteralPath $AllowedPath -Force

$DerivedParts = ((& $SshKeygen -y -f $SigningKeyPath) -join ' ').Trim() -split '\s+'
if ($DerivedParts.Count -lt 2) { throw 'Could not derive the public key from the signing key.' }
$DerivedPub = "$($DerivedParts[0]) $($DerivedParts[1])"
$PinnedParts = $PinnedKey -split '\s+'
$PinnedPub = "$($PinnedParts[0]) $($PinnedParts[1])"
if ($DerivedPub -ne $PinnedPub) {
    throw 'Signing key does not match the pinned key in licencia/keys/allowed_signers.'
}

foreach ($Item in $Architectures) {
    Copy-Item -LiteralPath (Join-Path $ReleaseDirectory $Item.SourceFile) -Destination (Join-Path $PublishDirectory $Item.StoreFile) -Force
}

Write-Host "ADM release manifest prepared: $ManifestPath"
Write-Host "Signature verified with pinned signer: $AdmSigner"
Write-Host "Publish directory: $PublishDirectory"

if (-not $Publish) {
    Write-Host 'Local publication bundle created. Re-run with -Publish to upload it to the license office.'
    return
}

if (-not (Test-Path -LiteralPath $SshKeyPath -PathType Leaf)) {
    throw "SSH private key not found: $SshKeyPath"
}
$Ssh = Get-Command ssh -ErrorAction Stop
$Scp = Get-Command scp -ErrorAction Stop
$Remote = "${DeployUser}@${DeployHost}"
$RemoteTmp = "/tmp/socksdeck-adm-publish-$Version"
$SshOptions = @('-i', $SshKeyPath, '-o', 'BatchMode=yes', '-o', 'StrictHostKeyChecking=accept-new')

& $Ssh.Source @SshOptions $Remote "rm -rf '$RemoteTmp' && install -d -m 0755 '$RemoteTmp'"
if ($LASTEXITCODE -ne 0) { throw 'Could not prepare remote publication directory.' }

$Uploads = @(
    (Join-Path $PublishDirectory 'SocksDeck-ControlPlane-linux-x64.tgz'),
    (Join-Path $PublishDirectory 'SocksDeck-ControlPlane-linux-arm64.tgz'),
    (Join-Path $RepoRoot 'licencia\server\public\index.php'),
    (Join-Path $RepoRoot 'licencia\server\bootstrap.sh'),
    (Join-Path $RepoRoot 'licencia\keys\allowed_signers'),
    $ManifestPath,
    $SignaturePath
)
& $Scp.Source @SshOptions @Uploads "${Remote}:${RemoteTmp}/"
if ($LASTEXITCODE -ne 0) { throw 'Could not upload ADM release files.' }

$RemoteScript = @'
set -Eeuo pipefail
BASE='__BASE__'
TMP='__TMP__'
STORE="$BASE/server/store"
install -d -o www-data -g www-data -m 0755 "$STORE"
# Upload blobs and server code first; publish the signed manifest last.
install -o www-data -g www-data -m 0644 "$TMP/SocksDeck-ControlPlane-linux-x64.tgz" "$STORE/SocksDeck-ControlPlane-linux-x64.tgz"
install -o www-data -g www-data -m 0644 "$TMP/SocksDeck-ControlPlane-linux-arm64.tgz" "$STORE/SocksDeck-ControlPlane-linux-arm64.tgz"
install -o www-data -g www-data -m 0644 "$TMP/index.php" "$BASE/server/public/index.php"
install -o www-data -g www-data -m 0644 "$TMP/bootstrap.sh" "$BASE/server/bootstrap.sh"
install -o www-data -g www-data -m 0644 "$TMP/allowed_signers" "$BASE/keys/allowed_signers"
install -o www-data -g www-data -m 0644 "$TMP/manifest" "$STORE/manifest"
install -o www-data -g www-data -m 0644 "$TMP/manifest.sig" "$STORE/manifest.sig"
rm -rf "$TMP"
if command -v systemctl >/dev/null 2>&1; then
  systemctl reload php8.4-fpm >/dev/null 2>&1 || true
fi
'@
$RemoteScript = $RemoteScript.Replace('__BASE__', $RemoteBasePath).Replace('__TMP__', $RemoteTmp)
$RemoteBytes = [System.Text.Encoding]::UTF8.GetBytes($RemoteScript)
$RemoteEncoded = [Convert]::ToBase64String($RemoteBytes)
& $Ssh.Source @SshOptions $Remote "printf '%s' '$RemoteEncoded' | base64 -d | bash"
if ($LASTEXITCODE -ne 0) { throw 'Remote ADM release publication failed.' }

Write-Host "Published $Version to ${Remote}:${RemoteBasePath}/server/store"
