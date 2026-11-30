# merge_parts.ps1 — 把按字节区间下载的分块按顺序合并成原文件，并校验总字节数。
#
# 用法：
#   .\merge_parts.ps1 -Parts c1.part,c2.part,c3.part -Out model.safetensors -ExpectedSize 4787825604
#
# 设计要点：
#   * 只接受「分块大小之和 == ExpectedSize」，不做任何 "差不多" 判断
#   * 先写 .merged 临时文件，成功后再替换，避免中途失败毁掉原文件
#   * 合并后删除分块，失败时保留现场

param(
    [Parameter(Mandatory = $true)][string[]]$Parts,
    [Parameter(Mandatory = $true)][string]$Out,
    [Parameter(Mandatory = $true)][Int64]$ExpectedSize
)

$ErrorActionPreference = 'Stop'

foreach ($p in $Parts) {
    if (-not (Test-Path $p)) { throw "missing part: $p" }
}

$sum = ($Parts | ForEach-Object { (Get-Item $_).Length } | Measure-Object -Sum).Sum
Write-Host ("sum of pieces: {0} (expected {1})" -f $sum, $ExpectedSize)
if ($sum -ne $ExpectedSize) { throw "piece sizes do not add up" }

$tmp = "$Out.merged"
if (Test-Path $tmp) { Remove-Item $tmp -Force }

$dst = [System.IO.File]::Open($tmp, [System.IO.FileMode]::Create, [System.IO.FileAccess]::Write)
try {
    foreach ($p in $Parts) {
        $in = [System.IO.File]::OpenRead($p)
        try { $in.CopyTo($dst, 8MB) } finally { $in.Dispose() }
        Write-Host "appended $(Split-Path $p -Leaf)"
    }
} finally { $dst.Dispose() }

$size = (Get-Item $tmp).Length
Write-Host ("merged size: {0} (expected {1})" -f $size, $ExpectedSize)
if ($size -ne $ExpectedSize) {
    Remove-Item $tmp -Force
    throw "merged size mismatch, temp file removed"
}

Move-Item -Force $tmp $Out
foreach ($p in $Parts) { Remove-Item $p -Force }
Write-Host "merged into $Out"
