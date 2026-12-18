<#
.SYNOPSIS
  Builds the synthetic scanner CSV used to verify order placement (and the
  absence of ret=10016) for each of the 7 target symbols.

.DESCRIPTION
  Prices are anchored to real 2026-12-16 M5 bars on the VT Markets demo feed,
  so the EA evaluates valid bid/ask geometry instead of fabricated quotes.

  Stop distances are calibrated so that a 0.01-lot position risks ~$0.50,
  which sits inside both InpStrictMaxRiskUsd=1.00 and InpMaxMinLotRiskPct=5.0
  on a $100 test deposit.

  Rows are written to the Strategy Tester's shared Common\Files folder, which
  is the only path visible from inside a tester agent.
#>
param(
  [string]$TestDate = "2026-12-16",
  [string]$Symbol
)

$commonFiles = "C:\Users\aungp\AppData\Roaming\MetaQuotes\Terminal\Common\Files"
$enc = New-Object System.Text.UTF8Encoding($false)
$hdr = "server_time,ny_time,ny_date,bar_time,source_tag,symbol,strategy,direction,score,status,regime,adx,spread_to_sl_pct,entry,sl,tp"

# Anchors from real 2026-12-16 bars. SL is 50 raw points out for FX
# ($0.50 on 0.01 lot) and the equivalent dollar distance for metals/crypto.
$spec = @{
  "EURUSD-VIP" = @{ Tag="BT_FX";  SellE="1.07010"; SellSl="1.07060"; SellTp="1.06910"; BuyE="1.07030"; BuySl="1.06980"; BuyTp="1.07130"; Spr="4.80" }
  "GBPUSD-VIP" = @{ Tag="BT_FX";  SellE="1.27501"; SellSl="1.27551"; SellTp="1.27401"; BuyE="1.27520"; BuySl="1.27470"; BuyTp="1.27620"; Spr="4.90" }
  "USDJPY-VIP" = @{ Tag="BT_FX";  SellE="161.939"; SellSl="162.039"; SellTp="161.739"; BuyE="161.960"; BuySl="161.860"; BuyTp="162.160"; Spr="5.10" }
  "USDCHF-VIP" = @{ Tag="BT_FX";  SellE="0.87063"; SellSl="0.87113"; SellTp="0.86963"; BuyE="0.87080"; BuySl="0.87030"; BuyTp="0.87180"; Spr="4.70" }
  "XAUUSD-VIP" = @{ Tag="BT_GOLD";SellE="3655.44"; SellSl="3655.94"; SellTp="3654.44"; BuyE="3655.60"; BuySl="3655.10"; BuyTp="3656.60"; Spr="5.20" }
  "BTCUSD"     = @{ Tag="BT_BTC"; SellE="43961.93";SellSl="44011.93";SellTp="43861.93";BuyE="43990.00";BuySl="43940.00";BuyTp="44090.00";Spr="11.50" }
  "ETHUSD"     = @{ Tag="BT_BTC"; SellE="1374.58"; SellSl="1424.58"; SellTp="1324.58"; BuyE="1375.00"; BuySl="1325.00"; BuyTp="1425.00"; Spr="11.50" }
}

function Build-Rows {
  param([string]$Sym)

  $s = $spec[$Sym]
  if (-not $s) { throw "No price spec for '$Sym'. Known: $($spec.Keys -join ', ')" }

  # NY time is server time - 7h for this broker (fixed, DST handled upstream)
  $rows = New-Object System.Collections.Generic.List[string]

  # SELL at 14:05 server / 07:05 NY
  $rows.Add("$TestDate 14:05:00,$TestDate 07:05:00,$TestDate,$TestDate 14:00,$($s.Tag),$Sym,NY4H_RECL,SELL,90,PRIME,TREND,26.0,$($s.Spr),$($s.SellE),$($s.SellSl),$($s.SellTp)")
  # BUY at 14:10 server / 07:10 NY
  $rows.Add("$TestDate 14:10:00,$TestDate 07:10:00,$TestDate,$TestDate 14:05,$($s.Tag),$Sym,TREND_PB,BUY,91,PRIME,TREND,27.0,$($s.Spr),$($s.BuyE),$($s.BuySl),$($s.BuyTp)")

  return $rows
}

if ([string]::IsNullOrWhiteSpace($Symbol)) { throw "Pass -Symbol <one of the 7>" }

$outCsv = Join-Path $commonFiles "Scalp_Scanner_Signals_$TestDate.csv"
$rows = Build-Rows -Sym $Symbol
$body = @($hdr) + $rows
[IO.File]::WriteAllText($outCsv, (($body -join "`r`n") + "`r`n"), $enc)

Write-Output "Prepared $($rows.Count) rows for $Symbol -> $outCsv"
$rows | ForEach-Object { "  $_" }