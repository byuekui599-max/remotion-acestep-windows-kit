# verify.ps1 — 一次性打印本仓库涉及的验收项（不触发任何下载）。
#
# 用法：
#   .\verify.ps1 -Root 'E:\animime_tool'

param(
    [string]$Root = 'E:\animime_tool'
)

$ErrorActionPreference = 'Continue'
$script:fail = 0

function Report([string]$tag, [string]$name, [string]$value) {
    "{0}  {1,-14} {2}" -f $tag, $name, $value
    if ($tag -eq 'FAIL') { $script:fail++ }
}

Write-Host '== 系统工具 =='
$node    = Join-Path $Root 'node\node.exe'
$npm     = Join-Path $Root 'node\npm.cmd'
$ffmpeg  = Join-Path $Root 'ffmpeg\bin\ffmpeg.exe'
$ffprobe = Join-Path $Root 'ffmpeg\bin\ffprobe.exe'
$py      = Join-Path $Root 'ace-step\.venv\Scripts\python.exe'

$v = if (Test-Path $node) { & $node -v } else { 'missing' }
if ($v -match '^v2[0-9]\.') { Report 'OK  ' 'node' $v } else { Report 'FAIL' 'node' $v }

$v = if (Test-Path $npm) { & $npm -v } else { 'missing' }
if ($v -match '^\d+\.\d+\.\d+') { Report 'OK  ' 'npm' $v } else { Report 'FAIL' 'npm' $v }

$v = if (Test-Path $ffmpeg) { (& $ffmpeg -version 2>&1) -join ' ' } else { 'missing' }
if ($v -match 'ffmpeg version') { Report 'OK  ' 'ffmpeg' $Matches[0] } else { Report 'FAIL' 'ffmpeg' $v }

$v = if (Test-Path $ffprobe) { (& $ffprobe -version 2>&1) -join ' ' } else { 'missing' }
if ($v -match 'ffprobe version') { Report 'OK  ' 'ffprobe' $Matches[0] } else { Report 'FAIL' 'ffprobe' $v }

Write-Host ''
Write-Host '== 响度滤镜 =='
$filters = if (Test-Path $ffmpeg) { (& $ffmpeg -hide_banner -filters 2>&1) -join "`n" } else { '' }
foreach ($f in @('loudnorm', 'ebur128', 'astats')) {
    if ($filters -match $f) { Report 'OK  ' $f 'present' } else { Report 'FAIL' $f 'missing' }
}

Write-Host ''
Write-Host '== Remotion =='
$app = Join-Path $Root 'remotion-app'
if (Test-Path (Join-Path $app 'package.json')) {
    $pkg = Get-Content (Join-Path $app 'package.json') -Raw | ConvertFrom-Json
    $rv = $pkg.dependencies.remotion
    if ($rv -match '^4\.') { Report 'OK  ' 'remotion' $rv } else { Report 'FAIL' 'remotion' "$rv" }
    $chrome = Join-Path $app 'node_modules\.remotion\chrome-headless-shell\win64\chrome-headless-shell-win64\chrome-headless-shell.exe'
    if (Test-Path $chrome) { Report 'OK  ' 'headless' 'present' } else { Report 'OK  ' 'headless' 'missing (downloads on first render)' }
} else {
    Report 'SKIP' 'remotion' 'remotion-app not found'
}

Write-Host ''
Write-Host '== PyTorch / CUDA =='
if (Test-Path $py) {
    $v = & $py -c "import torch;print(torch.__version__, torch.version.cuda, torch.cuda.is_available())" 2>&1
    if ("$v" -match 'cu128.*True') { Report 'OK  ' 'torch' "$v" } else { Report 'FAIL' 'torch' "$v" }
} else {
    Report 'SKIP' 'torch' 'ace-step not installed'
}

Write-Host ''
Write-Host '== 权重文件（只查大小）=='
$expect = @{
    'acestep-v15-turbo\model.safetensors'     = 4787825604
    'acestep-5Hz-lm-1.7B\model.safetensors'   = 3708521528
    'acestep-5Hz-lm-0.6B\model.safetensors'   = 1325804024
    'Qwen3-Embedding-0.6B\model.safetensors'  = 1191586416
    'vae\diffusion_pytorch_model.safetensors' = 337431388
}
$ckpt = Join-Path $Root 'ace-step\checkpoints'
foreach ($k in $expect.Keys) {
    $p = Join-Path $ckpt $k
    $len = 0
    if (Test-Path $p) { $len = (Get-Item $p).Length }
    if ($len -eq $expect[$k]) { Report 'OK  ' $k $len } else { Report 'FAIL' $k "$len != $($expect[$k])" }
}

Write-Host ''
if ($script:fail -eq 0) {
    Write-Host 'ALL CHECKS PASSED' -ForegroundColor Green
} else {
    Write-Host "$script:fail CHECK(S) FAILED" -ForegroundColor Red
    exit 1
}
