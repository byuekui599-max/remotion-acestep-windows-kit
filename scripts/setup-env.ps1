# setup-env.ps1 — 只给当前 PowerShell 窗口注入 PATH，不改注册表。
#
# 用法：
#   . .\setup-env.ps1 -Root 'E:\animime_tool'

param(
    [string]$Root = 'E:\animime_tool'
)

$node   = Join-Path $Root 'node'
$ffmpeg = Join-Path $Root 'ffmpeg\bin'
$env:PATH = "$node;$ffmpeg;$env:PATH"

Write-Host "PATH += $node"
Write-Host "PATH += $ffmpeg"
& (Join-Path $node 'node.exe') -v
& (Join-Path $ffmpeg 'ffmpeg.exe') -version 2>&1 | Select-Object -First 1
