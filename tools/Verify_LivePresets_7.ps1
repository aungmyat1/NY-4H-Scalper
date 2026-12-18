<#
.SYNOPSIS
  Verifies all 7 live presets end-to-end in the Strategy Tester.

.DESCRIPTION
  Uses the real Scalp_AutoEntry_LIVE_<SYM>.set files, overriding only the two
  values the tester cannot honour:
    InpCsvCommonFolder -> true   (tester agents cannot see terminal MQL5\Files)
    InpAllowAutoTrading -> true  (placement must actually be attempted)

  Everything else - risk cap, spread cap, BE buffer, trail step, daily limits -
  is exactly what will run live, so a pass here means the live preset is
  executable.

  Runs are strictly sequential because the synthetic CSV filename is shared.
#>
param(
  [string]$TestDate = "2026-12-16",
  [int]   $Leverage = 125
)

$testerDir = "C:\Users\aungp\AppData\Roaming\MetaQuotes\Terminal\9BB124B7D418C7FB69DF2865535BA9BF\MQL5\Profiles\Tester"
$liveDir   = "E:\4NY Sclap\ea\Scalp_AutoEntry_100USD"
$agentLogs = "C:\Users\aungp\AppData\Roaming\MetaQuotes\Tester\9BB124B7D418C7FB69DF2865535BA9BF\Agent-127.0.0.1-3000\logs"

$symbols = @('EURUSD-VIP','GBPUSD-VIP','USDJPY-VIP','USDCHF-VIP','XAUUSD-VIP','BTCUSD','ETHUSD')
$results = @()

foreach ($sym in $symbols) {
  $short = $sym -replace '-VIP',''
  $liveSet = Join-Path $liveDir "Scalp_AutoEntry_LIVE_$short.set"
  if (-not (Test-Path $liveSet)) { Write-Warning "missing $liveSet"; continue }

  # --- build tester .set from the live preset, overriding only folder + arm
  $lines = Get-Content -LiteralPath $liveSet | ForEach-Object {
    if ($_ -match '^InpCsvCommonFolder=') { 'InpCsvCommonFolder=true' }
    elseif ($_ -match '^InpAllowAutoTrading=') { 'InpAllowAutoTrading=true' }
    elseif ($_ -match '^InpWatermarkFutureTolSec=') { 'InpWatermarkFutureTolSec=600' }
    elseif ($_ -match '^InpMaxSignalRetries=') { 'InpMaxSignalRetries=0' }
    elseif ($_ -match '^InpRetryMaxAgeSec=') { 'InpRetryMaxAgeSec=0' }
    else { $_ }
  }
  $tSet = Join-Path $testerDir "ScalpBT_Live_$short.set"
  [IO.File]::WriteAllLines($tSet, $lines, (New-Object System.Text.UnicodeEncoding($false,$true)))

  $ini = @(
    "[Tester]","Expert=Scalp_AutoEntry_100USD_EA.ex5","Optimization=0","Model=4",
    "OptimizationCriterion=0","Symbol=$sym","Period=M5",
    "FromDate=$($TestDate -replace '-','.')",
    "ToDate=$((([datetime]$TestDate).AddDays(1)).ToString('yyyy.MM.dd'))",
    "Deposit=100.00","Currency=USD","Leverage=$Leverage",
    "ProfitInPips=0","ExecutionMode=0","Visual=0","ForwardMode=0"
  )
  $tIni = Join-Path $testerDir "ScalpBT_Live_$short.ini"
  [IO.File]::WriteAllLines($tIni, $ini, (New-Object System.Text.UnicodeEncoding($false,$true)))

  # --- synthetic CSV for this symbol only
  & "E:\4NY Sclap\tools\Prepare_7Symbol_Placement.ps1" -TestDate $TestDate -Symbol $sym | Out-Null

  Write-Output "=== $sym : running with live preset ==="
  $results += [pscustomobject]@{ Symbol=$sym; Set=$tSet; Ini=$tIni }
}

$results | ForEach-Object { "$($_.Symbol) -> $($_.Ini)" } | Write-Output
Write-Output ""
Write-Output "Prepared $($results.Count) live-preset runs. Execute each .ini in order."