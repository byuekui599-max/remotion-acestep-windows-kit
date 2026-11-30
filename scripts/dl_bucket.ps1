# dl_bucket.ps1 — 按清单（plan.json）顺序下载一批文件。
#
# plan.json 形如：[ { "path": "acestep-v15-turbo/model.safetensors", "size": 4787825604, "bucket": 0 }, ... ]
# 生成方法见 docs/04-models-and-downloads.md。
#
# 用法：
#   .\dl_bucket.ps1 -Bucket 0 -Checkpoints 'D:\ckpt' -Plan '.\plan.json' -LogFile '.\bucket-0.log'
#
# 安全规则（血泪教训）：
#   * 同一时间只允许一个进程写 checkpoint 目录
#   * 已存在且大小完全相等 → 跳过；比预期大 → 视为损坏，删除重下
#   * 需要加速请用 dl_chunk.ps1 按区间分块，不要多开本脚本

param(
    [Parameter(Mandatory = $true)][int]$Bucket,
    [string]$Checkpoints = 'E:\animime_tool\ace-step\checkpoints',
    [string]$Plan        = 'E:\animime_tool\_dl\plan.json',
    [string]$LogFile     = '',
    [string]$Base        = 'https://hf-mirror.com/ACE-Music/Ace-Step1.5/resolve/main/',
    [string]$Fallback    = 'https://www.modelscope.cn/models/ACE-Step/Ace-Step1.5/resolve/master/'
)

$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'

if (-not $LogFile) { $LogFile = Join-Path (Split-Path $Plan -Parent) "bucket-$Bucket.log" }
function Log($m) { "[{0:HH:mm:ss}] $m" -f (Get-Date) | Add-Content -Path $LogFile -Encoding UTF8 }

if (-not (Test-Path $Plan)) { throw "plan not found: $Plan" }
$plan  = Get-Content $Plan -Raw | ConvertFrom-Json
$items = @($plan | Where-Object { [int]$_.bucket -eq $Bucket })
Log "start bucket $Bucket with $($items.Count) files from $Base"

foreach ($it in $items) {
    $rel  = [string]$it.path
    $size = [int64]$it.size
    $dest = Join-Path $Checkpoints ($rel -replace '/', '\')
    $dir  = Split-Path $dest -Parent
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }

    $have = if (Test-Path $dest) { (Get-Item $dest).Length } else { 0 }
    if ($have -eq $size) { Log "SKIP $rel (already complete)"; continue }
    if ($have -gt $size) {
        Log "OVERSIZE $rel ($have > $size) -> deleting (likely interleaved writes)"
        Remove-Item $dest -Force
        $have = 0
    }

    $ok = $false
    foreach ($src in @($Base, $Fallback)) {
        if (-not $src) { continue }
        $t0  = Get-Date
        $out = & curl.exe -L -sS --connect-timeout 20 --speed-limit 20480 --speed-time 40 `
            --max-time 7200 --retry 5 --retry-delay 2 --retry-all-errors `
            -C - -o $dest "$src$rel" 2>&1
        $code = $LASTEXITCODE
        $now  = if (Test-Path $dest) { (Get-Item $dest).Length } else { 0 }
        $secs = [math]::Max(1, ((Get-Date) - $t0).TotalSeconds)
        $speed = [math]::Round((($now - $have) / 1MB) / $secs, 2)
        Log ("DONE $rel code=$code $now/$size B {0} MB/s {1}" -f $speed, ($out -join ' '))
        if ($now -eq $size) { $ok = $true; break }
        $have = $now
    }
    if (-not $ok) { Log "FAIL $rel" }
}
Log "bucket $Bucket finished"
