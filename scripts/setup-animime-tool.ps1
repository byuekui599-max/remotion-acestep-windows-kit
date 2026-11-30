# setup-animime-tool.ps1
# Installs portable Node.js 22 LTS + FFmpeg 8.1.3 into E:\animime_tool, wires PATH.
# Idempotent: skips parts that are already installed.

param(
    [string]$Root = 'E:\animime_tool'
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$Tmp        = Join-Path $Root '_tmp'
$NodeDir    = Join-Path $Root 'node'
$FfmpegDir  = Join-Path $Root 'ffmpeg'
$NodeMirror = 'https://npmmirror.com/mirrors/node'
$NodeOfficial = 'https://nodejs.org/dist'
$FfBase     = 'https://registry.npmmirror.com/-/binary/ffmpeg-builds'
$FfVer      = 'v8.1.3'
$FfFile     = 'ffmpeg-8.1.3-win32-x64-gpl.tar.xz'

function Write-Step($msg) { Write-Host "`n==> $msg" -ForegroundColor Cyan }
function Fail($msg) { Write-Host "FAILED: $msg" -ForegroundColor Red; exit 1 }

function Get-File($url, $out, $minBytes) {
    if ((Test-Path $out) -and ((Get-Item $out).Length -ge $minBytes)) {
        Write-Host "cached: $out ($([math]::Round((Get-Item $out).Length/1MB,1)) MB)"
        return
    }
    Write-Host "downloading: $url"
    for ($i = 1; $i -le 3; $i++) {
        try {
            Invoke-WebRequest -Uri $url -OutFile $out -UseBasicParsing -TimeoutSec 900 `
                -UserAgent 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) animime-setup/1.0'
            break
        } catch {
            Write-Host "  attempt $i failed: $($_.Exception.Message)" -ForegroundColor Yellow
            if ($i -eq 3) { Fail "download failed: $url" }
            Start-Sleep -Seconds 5
        }
    }
    $len = (Get-Item $out).Length
    if ($len -lt $minBytes) { Fail "download too small ($len bytes): $url" }
    Write-Host "got $([math]::Round($len/1MB,2)) MB -> $out"
}

function Expand-Zip($zip, $dest) {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    if (Test-Path $dest) { Remove-Item $dest -Recurse -Force }
    [System.IO.Compression.ZipFile]::ExtractToDirectory($zip, $dest)
}

New-Item -ItemType Directory -Force -Path $Root, $Tmp | Out-Null

# ---------------------------------------------------------------- Node.js ----
Write-Step 'Node.js 22 LTS'
if ((Test-Path (Join-Path $NodeDir 'node.exe')) -and (& (Join-Path $NodeDir 'node.exe') -v 2>$null) -match '^v22\.') {
    Write-Host "already installed: $(& (Join-Path $NodeDir 'node.exe') -v)"
} else {
    $nodeVer = $null; $nodeZipUrl = $null
    foreach ($base in @($NodeMirror, $NodeOfficial)) {
        try {
            $idx = Invoke-WebRequest "$base/index.json" -UseBasicParsing -TimeoutSec 60 |
                Select-Object -ExpandProperty Content | ConvertFrom-Json
            $rel = $idx | Where-Object {
                $_.version -match '^v22\.' -and ($_.files -contains 'win-x64-zip')
            } | Select-Object -First 1
            if ($rel) {
                $nodeVer = $rel.version
                $nodeZipUrl = "$base/$nodeVer/node-$nodeVer-win-x64.zip"
                Write-Host "resolved from ${base}: $nodeVer"
                break
            }
        } catch { Write-Host "index fetch failed at ${base}: $($_.Exception.Message)" -ForegroundColor Yellow }
    }
    if (-not $nodeZipUrl) { Fail 'could not resolve a Node 22 win-x64 zip' }

    $nodeZip = Join-Path $Tmp "node-$nodeVer-win-x64.zip"
    Get-File $nodeZipUrl $nodeZip 20MB
    try {
        $shas = (Invoke-WebRequest "$NodeMirror/$nodeVer/SHASUMS256.txt" -UseBasicParsing -TimeoutSec 60).Content
        $line = ($shas -split "`n") | Where-Object { $_ -match "node-$nodeVer-win-x64.zip" } | Select-Object -First 1
        if ($line) {
            $expect = ($line -split '\s+')[0].ToUpper()
            $actual = (Get-FileHash $nodeZip -Algorithm SHA256).Hash
            if ($expect -ne $actual) { Fail "Node zip checksum mismatch: $actual != $expect" }
            Write-Host "sha256 verified: $actual"
        }
    } catch { Write-Host "checksum step skipped: $($_.Exception.Message)" -ForegroundColor Yellow }

    $nodeExtract = Join-Path $Tmp 'node_extract'
    Expand-Zip $nodeZip $nodeExtract
    $inner = Get-ChildItem $nodeExtract -Directory | Select-Object -First 1
    if (-not $inner) { Fail 'unexpected node archive layout' }
    if (Test-Path $NodeDir) { Remove-Item $NodeDir -Recurse -Force }
    Move-Item $inner.FullName $NodeDir
    & (Join-Path $NodeDir 'node.exe') -v
    if ($LASTEXITCODE -ne 0) { Fail 'node.exe does not run' }
}

# ----------------------------------------------------------------- FFmpeg ----
Write-Step "FFmpeg $FfVer (npmmirror / kind_karin static build)"
if ((Test-Path (Join-Path $FfmpegDir 'bin\ffmpeg.exe'))) {
    Write-Host 'already installed'
} else {
    $ffUrl = "$FfBase/$FfVer/$FfFile"
    $ffXz  = Join-Path $Tmp $FfFile
    Get-File $ffUrl $ffXz 40MB

    try {
        $shaTxt = (Invoke-WebRequest "$FfBase/$FfVer/$FfVer.sha256.txt" -UseBasicParsing -TimeoutSec 60).Content
        $line = ($shaTxt -split "`n") | Where-Object { $_ -match [regex]::Escape($FfFile) } | Select-Object -First 1
        if ($line) {
            $expect = ($line -split '\s+')[0].ToUpper()
            $actual = (Get-FileHash $ffXz -Algorithm SHA256).Hash
            if ($expect -ne $actual) { Fail "FFmpeg archive checksum mismatch: $actual != $expect" }
            Write-Host "sha256 verified: $actual"
        }
    } catch { Write-Host "checksum step skipped: $($_.Exception.Message)" -ForegroundColor Yellow }

    $ffExtract = Join-Path $Tmp 'ffmpeg_extract'
    if (Test-Path $ffExtract) { Remove-Item $ffExtract -Recurse -Force }
    New-Item -ItemType Directory -Force -Path $ffExtract | Out-Null
    $tar = Join-Path $env:SystemRoot 'System32\tar.exe'
    if (-not (Test-Path $tar)) { Fail 'tar.exe not found (needs Windows 10 1803+)' }
    & $tar -xf $ffXz -C $ffExtract
    if ($LASTEXITCODE -ne 0) { Fail 'tar extraction failed' }

    $ffBin = Get-ChildItem $ffExtract -Recurse -Filter 'ffmpeg.exe' | Select-Object -First 1
    if (-not $ffBin) { Fail 'ffmpeg.exe not found in archive' }
    if (Test-Path $FfmpegDir) { Remove-Item $FfmpegDir -Recurse -Force }
    New-Item -ItemType Directory -Force -Path (Join-Path $FfmpegDir 'bin') | Out-Null
    Copy-Item (Join-Path $ffBin.DirectoryName '*') (Join-Path $FfmpegDir 'bin') -Recurse -Force
    $ffOut = & (Join-Path $FfmpegDir 'bin\ffmpeg.exe') -version 2>&1
    $ffCode = $LASTEXITCODE
    ($ffOut | Select-Object -First 1)
    if ($ffCode -ne 0) { Fail 'ffmpeg.exe does not run' }
}

# ------------------------------------------------------------------- PATH ----
Write-Step 'PATH wiring (user scope + helper scripts)'
$nodePath = $NodeDir
$ffPath   = Join-Path $FfmpegDir 'bin'
$userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
$parts = @()
if ($userPath) { $parts = $userPath -split ';' | Where-Object { $_ -ne '' } }
foreach ($p in @($nodePath, $ffPath)) {
    if (-not ($parts | Where-Object { $_.TrimEnd('\') -ieq $p.TrimEnd('\') })) { $parts += $p }
}
$newUserPath = ($parts -join ';')
if ($newUserPath -ne $userPath) {
    [Environment]::SetEnvironmentVariable('Path', $newUserPath, 'User')
    Write-Host 'user PATH updated'
} else { Write-Host 'user PATH already contains both entries' }
$env:PATH = "$nodePath;$ffPath;$env:PATH"

@"
@echo off
rem Add animime_tool tools to PATH for this console only
set "PATH=$nodePath;$ffPath;%PATH%"
"@ | Set-Content -Path (Join-Path $Root 'env.cmd') -Encoding ASCII

@"
# Usage:  . $Root\setup-env.ps1
`$env:PATH = '$nodePath;$ffPath;' + `$env:PATH
"@ | Set-Content -Path (Join-Path $Root 'setup-env.ps1') -Encoding UTF8

# ------------------------------------------------------------------ npmrc ----
$npmrc = Join-Path $NodeDir 'etc\npmrc'
New-Item -ItemType Directory -Force -Path (Split-Path $npmrc) | Out-Null
@"
registry=https://registry.npmmirror.com/
fund=false
audit=false
"@ | Set-Content -Path $npmrc -Encoding ASCII
Write-Host "npm registry pinned to npmmirror in $npmrc"

# --------------------------------------------------------------- README -----
@"
$Root  -- portable toolchain for the Remotion video project
(nothing here is registered system-wide except two User PATH entries)

  node\        Node.js 22 LTS portable (node.exe, npm, npx)
  ffmpeg\bin\  ffmpeg.exe, ffprobe.exe, ffplay.exe
  env.cmd      type this in cmd.exe to add tools to PATH for that console
  setup-env.ps1  dot-source in PowerShell:  . $Root\setup-env.ps1
"@ | Set-Content -Path (Join-Path $Root 'README.txt') -Encoding UTF8

# ------------------------------------------------------------- verify ------
Write-Step 'Verification'
& (Join-Path $NodeDir 'node.exe') -v
& (Join-Path $NodeDir 'npm.cmd') -v
(& (Join-Path $FfmpegDir 'bin\ffmpeg.exe') -version 2>&1 | Select-Object -First 1)
(& (Join-Path $FfmpegDir 'bin\ffprobe.exe') -version 2>&1 | Select-Object -First 1)

Remove-Item $Tmp -Recurse -Force -ErrorAction SilentlyContinue
Write-Host "`nDONE: toolchain installed under $Root" -ForegroundColor Green
