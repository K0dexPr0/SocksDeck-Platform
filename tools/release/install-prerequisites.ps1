<#
.SYNOPSIS
    Installs OpenSSL 3.x and .NET SDK 10 for SocksDeck release pipeline.
    Run as Administrator.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$TmpDir = Join-Path $env:TEMP 'socksdeck-prereqs'
New-Item -ItemType Directory -Path $TmpDir -Force | Out-Null

# Detect admin
$IsAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $IsAdmin) {
    Write-Host "ERROR: Este script necesita ejecutarse como ADMINISTRADOR." -ForegroundColor Red
    Write-Host "Cierra PowerShell y abrelo con 'Ejecutar como administrador'." -ForegroundColor Yellow
    exit 1
}

Write-Host "=== SOCKSDECK - Instalacion de prerequisitos ===" -ForegroundColor Cyan
Write-Host "OpenSSL 3.x + .NET SDK 10" -ForegroundColor Cyan
Write-Host ""

# ═══════════════════════════════════════
# PARTE 1: OPENSSL
# ═══════════════════════════════════════
Write-Host "--- 1. OpenSSL 3.x ---" -ForegroundColor Green

$OpenSslInstalled = $false
$env:Path = [System.Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' + [System.Environment]::GetEnvironmentVariable('Path', 'User')

$existing = Get-Command openssl -ErrorAction SilentlyContinue
if ($existing) {
    $ver = & $existing.Source version 2>&1
    Write-Host "  OpenSSL ya instalado: $ver" -ForegroundColor Green
    $OpenSslInstalled = $true
} else {
    $candidates = @(
        'C:\Program Files\OpenSSL-Win64\bin\openssl.exe',
        'C:\Program Files\OpenSSL\bin\openssl.exe',
        "${env:ProgramFiles}\OpenSSL-Win64\bin\openssl.exe",
        "${env:ProgramFiles}\OpenSSL\bin\openssl.exe",
        "${env:ProgramFiles(x86)}\OpenSSL-Win64\bin\openssl.exe"
    )
    foreach ($c in $candidates) {
        if (Test-Path $c) {
            $env:Path = "$(Split-Path $c -Parent);$env:Path"
            $ver = & $c version 2>&1
            Write-Host "  OpenSSL encontrado: $c" -ForegroundColor Green
            Write-Host "  $ver" -ForegroundColor Green
            $OpenSslInstalled = $true
            break
        }
    }
}

if (-not $OpenSslInstalled) {
    Write-Host "  Descargando OpenSSL..." -ForegroundColor Yellow
    $msiPath = Join-Path $TmpDir 'Win64OpenSSL.msi'
    $urls = @(
        'https://slproweb.com/download/Win64OpenSSL-3_4_1.msi',
        'https://slproweb.com/download/Win64OpenSSL-3_4_0.msi',
        'https://slproweb.com/download/Win64OpenSSL-3_3_2.msi',
        'https://slproweb.com/download/Win64OpenSSL-3_3_1.msi'
    )
    $downloaded = $false
    foreach ($url in $urls) {
        try {
            Write-Host "  Probando: $url" -ForegroundColor Gray
            $wc = New-Object System.Net.WebClient
            $wc.DownloadFile($url, $msiPath)
            if ((Get-Item $msiPath).Length -gt 1MB) {
                Write-Host "  Descargado: $url" -ForegroundColor Green
                $downloaded = $true
                break
            }
        } catch {
            Write-Host "  No disponible: $url" -ForegroundColor DarkYellow
        }
    }
    if ($downloaded) {
        Write-Host "  Instalando OpenSSL..." -ForegroundColor Yellow
        $logFile = Join-Path $TmpDir 'openssl-install.log'
        $proc = Start-Process msiexec.exe -ArgumentList "/i `"$msiPath`" /qn /norestart /log `"$logFile`"" -Wait -PassThru
        if ($proc.ExitCode -eq 0 -or $proc.ExitCode -eq 3010) {
            Write-Host "  OpenSSL instalado correctamente" -ForegroundColor Green
            $env:Path = "C:\Program Files\OpenSSL-Win64\bin;$env:Path"
            $OpenSslInstalled = $true
        } else {
            Write-Host "  Error instalando OpenSSL (codigo: $($proc.ExitCode))" -ForegroundColor Red
            Write-Host "  Revisa: $logFile" -ForegroundColor Red
        }
    } else {
        Write-Host "  No se pudo descargar OpenSSL automaticamente." -ForegroundColor Red
        Write-Host "  Descarga manual desde: https://slproweb.com/products/Win32OpenSSL.html" -ForegroundColor Yellow
        Write-Host "  Busca 'Win64 OpenSSL v3.x.x MSI' e instalalo." -ForegroundColor Yellow
    }
}

# Fingerprint substitution
if ($OpenSslInstalled) {
    $pubKeyPath = "$env:USERPROFILE\.socksdeck-release\adm-release.pub"
    if (Test-Path $pubKeyPath) {
        $fingerprint = (Get-FileHash $pubKeyPath -Algorithm SHA256).Hash.ToLower()
        Write-Host "  Fingerprint de release key: $fingerprint" -ForegroundColor Cyan
        Write-Host "  Sustituyendo __PIN_RELEASE_KEY_SHA256__ ..." -ForegroundColor Yellow
        $repo = "C:\Users\premier\Desktop\SocksDeck\SocksDeck-Platform"
        $files = @(
            "$repo\install-vps.sh",
            "$repo\deploy\installer\linux\socksdeck-update.sh"
        )
        foreach ($f in $files) {
            if (Test-Path $f) {
                $c = Get-Content $f -Raw
                $c = $c -replace '__PIN_RELEASE_KEY_SHA256__', $fingerprint
                Set-Content $f -Value $c -NoNewline -Encoding ASCII
                Write-Host "  OK: $f" -ForegroundColor Green
            }
        }
    } else {
        Write-Host "  AVISO: No se encontro release key en $pubKeyPath" -ForegroundColor Yellow
    }
}

Write-Host ""

# ═══════════════════════════════════════
# PARTE 2: .NET SDK 10
# ═══════════════════════════════════════
Write-Host "--- 2. .NET SDK 10 ---" -ForegroundColor Blue

$DotnetInstalled = $false
$existingDotnet = Get-Command dotnet -ErrorAction SilentlyContinue
if ($existingDotnet) {
    $ver = & $existingDotnet.Source --version 2>&1
    if ($ver -match '^10\.') {
        Write-Host "  .NET SDK 10 ya instalado: $ver" -ForegroundColor Green
        $DotnetInstalled = $true
    } else {
        Write-Host "  .NET SDK detectado pero version $ver (necesario 10.x)" -ForegroundColor Yellow
    }
}

if (-not $DotnetInstalled) {
    Write-Host "  Descargando .NET SDK 10 installer..." -ForegroundColor Yellow
    try {
        $installScript = Join-Path $TmpDir 'dotnet-install.ps1'
        $wc = New-Object System.Net.WebClient
        $wc.DownloadFile('https://dot.net/v1/dotnet-install.ps1', $installScript)
        Write-Host "  dotnet-install.ps1 descargado" -ForegroundColor Green
        Write-Host "  Instalando .NET SDK 10 (puede tomar varios minutos)..." -ForegroundColor Yellow
        $installLog = Join-Path $TmpDir 'dotnet-install.log'
        & powershell -ExecutionPolicy Bypass -File $installScript -Channel 10.0 -InstallDir "$env:ProgramFiles\dotnet" -Verbose 2>&1 | Tee-Object -FilePath $installLog
        $dotnetDir = "$env:ProgramFiles\dotnet"
        if (Test-Path (Join-Path $dotnetDir 'dotnet.exe')) {
            $currentPath = [System.Environment]::GetEnvironmentVariable('Path', 'Machine')
            if ($currentPath -notlike "*$dotnetDir*") {
                [System.Environment]::SetEnvironmentVariable('Path', "$dotnetDir;$currentPath", 'Machine')
            }
            $env:Path = "$dotnetDir;$env:Path"
            $ver = & dotnet --version 2>&1
            if ($ver -match '^10\.') {
                Write-Host "  .NET SDK 10 instalado: $ver" -ForegroundColor Green
                $DotnetInstalled = $true
            }
        } else {
            Write-Host "  Error: dotnet.exe no encontrado tras instalacion" -ForegroundColor Red
            Write-Host "  Revisa: $installLog" -ForegroundColor Red
        }
    } catch {
        Write-Host "  Error: $_" -ForegroundColor Red
        Write-Host "  Alternativa: https://dotnet.microsoft.com/es-es/download/dotnet/10.0" -ForegroundColor Yellow
    }
}

Write-Host ""

# ═══════════════════════════════════════
# VERIFICACION FINAL
# ═══════════════════════════════════════
Write-Host "=== VERIFICACION FINAL ===" -ForegroundColor Magenta

$opensslOk = Get-Command openssl -ErrorAction SilentlyContinue
if ($opensslOk) {
    Write-Host "  OpenSSL: $(& $opensslOk.Source version)" -ForegroundColor Green
} else {
    Write-Host "  OpenSSL: NO INSTALADO" -ForegroundColor Red
}

$dotnetOk = Get-Command dotnet -ErrorAction SilentlyContinue
if ($dotnetOk) {
    Write-Host "  .NET SDK: $(& $dotnetOk.Source --version)" -ForegroundColor Green
} else {
    Write-Host "  .NET SDK: NO INSTALADO" -ForegroundColor Red
}

$sshKeygen = Get-Command ssh-keygen -ErrorAction SilentlyContinue
if ($sshKeygen) {
    Write-Host "  ssh-keygen: $($sshKeygen.Source)" -ForegroundColor Green
} else {
    Write-Host "  ssh-keygen: NO INSTALADO (Git for Windows necesario)" -ForegroundColor Red
}

$keyExists = Test-Path "$env:USERPROFILE\.socksdeck-release\adm-release"
if ($keyExists) {
    Write-Host "  Release key: OK" -ForegroundColor Green
} else {
    Write-Host "  Release key: NO ENCONTRADA" -ForegroundColor Yellow
}

Write-Host ""

if ($opensslOk -and $dotnetOk) {
    Write-Host "TODO LISTO! Para hacer release v0.2.8:" -ForegroundColor Cyan
    Write-Host "  1. cd C:\Users\premier\Desktop\SocksDeck\SocksDeck-Platform" -ForegroundColor White
    Write-Host "  2. .\tools\release\do-release.ps1 -Version v0.2.8" -ForegroundColor White
    Write-Host ""
    Write-Host "Para publicar en VPS maestra (agrega -Publish):" -ForegroundColor Cyan
    Write-Host "  .\tools\release\do-release.ps1 -Version v0.2.8 -Publish" -ForegroundColor White
} else {
    Write-Host "Faltan prerequisitos. Revisa los errores arriba." -ForegroundColor Yellow
}

Write-Host ""
Write-Host "Presiona Enter para salir..."
$null = Read-Host