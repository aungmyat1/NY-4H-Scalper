[CmdletBinding()]
param(
  [string]$PresetDir = 'E:\4NY Sclap\ea\Scalp_AutoEntry_100USD',
  [string]$TerminalFilesDir = 'C:\Users\aungp\AppData\Roaming\MetaQuotes\Terminal\9BB124B7D418C7FB69DF2865535BA9BF\MQL5\Files',
  [string]$CommonFilesDir = 'C:\Users\aungp\AppData\Roaming\MetaQuotes\Terminal\Common\Files',
  [string]$CsvPattern = 'Scalp_Scanner_Signals_*.csv',
  [string]$CanonicalName = 'Scalp_AutoEntry_100USD_EA_7SYMBOL_DISARMED.set',
  [string[]]$ExpectedBasket = @('EURUSD-VIP','GBPUSD-VIP','USDJPY-VIP','USDCHF-VIP','XAUUSD-VIP','BTCUSD','ETHUSD')
)

$ErrorActionPreference = 'Stop'
function Read-MqlSetFile([string]$Path) {
  $map = @{}
  foreach ($line in Get-Content -LiteralPath $Path) {
    $t = $line.Trim()
    if (!$t -or $t.StartsWith(';') -or $t.StartsWith('#') -or $t.StartsWith('[')) { continue }
    $i = $t.IndexOf('='); if ($i -lt 1) { continue }
    $map[$t.Substring(0,$i).Trim()] = $t.Substring($i+1).Trim()
  }
  return $map
}

$canonicalPath = Join-Path $PresetDir $CanonicalName
if (!(Test-Path -LiteralPath $canonicalPath)) { throw "Canonical preset not found: $canonicalPath" }
$base = Read-MqlSetFile $canonicalPath
$filter = $base['InpSymbolFilter']
$basket = @($filter -split '[,;|]' | Where-Object { $_ })
$missing = if ([string]::IsNullOrWhiteSpace($filter)) { @() } else { @($ExpectedBasket | Where-Object { $_ -notin $basket }) }
Write-Host "Canonical preset: $CanonicalName"
Write-Host "Symbol filter: '$($base['InpSymbolFilter'])' (empty means accept all CSV symbols)"
Write-Host "Armed: $($base['InpAllowAutoTrading']); risk cap: $($base['InpStrictMaxRiskUsd']); daily trades: $($base['InpMaxDailyTrades'])"
if ($missing.Count) { Write-Warning "Basket list is missing: $($missing -join ', ')" }

Write-Host "`n=== Other LIVE preset drift from canonical ==="
Get-ChildItem -LiteralPath $PresetDir -Filter 'Scalp_AutoEntry_LIVE_*.set' | Sort-Object Name | ForEach-Object {
  $cur = Read-MqlSetFile $_.FullName
  $keys = @($base.Keys) + @($cur.Keys) | Sort-Object -Unique
  $diff = @($keys | Where-Object { $base[$_] -ne $cur[$_] })
  [pscustomobject]@{Preset=$_.Name;SymbolFilter=$cur['InpSymbolFilter'];Armed=$cur['InpAllowAutoTrading'];RiskCap=$cur['InpStrictMaxRiskUsd'];DailyTrades=$cur['InpMaxDailyTrades'];DiffCount=$diff.Count;DiffKeys=($diff -join ',')}
} | Format-Table -AutoSize -Wrap

Write-Host "`n=== Scanner CSV parity ==="
$common = @(Get-ChildItem -LiteralPath $CommonFilesDir -Filter 'Scalp_Scanner_Signals*.csv' -ErrorAction SilentlyContinue)
Write-Host "Common\\Files stray CSV count: $($common.Count)"
if ($common) { $common | Select-Object Name,Length,LastWriteTime | Format-Table -AutoSize }
if (!(Test-Path -LiteralPath $TerminalFilesDir)) { throw "Terminal Files directory not found: $TerminalFilesDir" }
$files = @(Get-ChildItem -LiteralPath $TerminalFilesDir -Filter $CsvPattern -File | Sort-Object Name -Descending)
Write-Host "Terminal NY CSV count: $($files.Count); EA reads newest two by filename."
$files | Select-Object -First 2 | ForEach-Object {
  $rows = @(Import-Csv -LiteralPath $_.FullName)
  $syms = @($rows | Select-Object -ExpandProperty symbol -Unique)
  [pscustomobject]@{File=$_.Name;Bytes=$_.Length;LastWriteTime=$_.LastWriteTime;RowCount=$rows.Count;Symbols=($syms -join ',');Hash=(Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.Substring(0,16)}
} | Format-List

$funnel = Join-Path $TerminalFilesDir 'Scalp_AutoEntry_Funnel.csv'
if (Test-Path -LiteralPath $funnel) {
  Write-Host "`n=== Funnel outcome counts by symbol (existing log) ==="
  Import-Csv -LiteralPath $funnel | Group-Object symbol,outcome | ForEach-Object {
    [pscustomobject]@{Symbol=$_.Group[0].symbol;Outcome=$_.Group[0].outcome;Count=$_.Count}
  } | Sort-Object Symbol,Outcome | Format-Table -AutoSize
}

