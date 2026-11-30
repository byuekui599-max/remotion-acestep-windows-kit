param(
  [Parameter(Mandatory=$true)][string]$Url,
  [Parameter(Mandatory=$true)][Int64]$Start,
  [Parameter(Mandatory=$true)][Int64]$End,
  [Parameter(Mandatory=$true)][string]$Out
)
$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'
$log = $Out + '.log'
function Log($m) { $ts = Get-Date -Format 'HH:mm:ss'; Add-Content -Path $log -Value "[$ts] $m" -Encoding UTF8 }
Log ("chunk {0}-{1} -> {2}" -f $Start, $End, $Out)
$args = @('-sS','-L','--connect-timeout','20','--speed-limit','20480','--speed-time','60','--max-time','10800','--retry','5','--retry-delay','2','--retry-all-errors','-r',("$Start-$End"),'-o',$Out,$Url)
& curl.exe @args 2>&1 | ForEach-Object { Log $_ }
$code = $LASTEXITCODE
$size = if (Test-Path $Out) { (Get-Item $Out).Length } else { 0 }
$expect = $End - $Start + 1
Log ("end code={0} size={1} expect={2}{3}" -f $code, $size, $expect, $(if ($code -eq 0 -and $size -eq $expect) { ' OK' } else { ' MISMATCH' }))
exit $code
