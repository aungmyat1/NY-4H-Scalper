<#
.SYNOPSIS
  Generates the 7 disarmed live presets for Scalp_AutoEntry_100USD_EA.

.DESCRIPTION
  Risk cap is set from measured scanner behaviour rather than a round number:
  the scanner's own SL distances put the 0.01-lot minimum risk at
  ~$1.09 (BTCUSD), ~$1.76 (XAUUSD-VIP) and ~$1.95 (GBPUSD-VIP), so a $1.00 cap
  rejects every real row. $2.00 admits the realistic majority while keeping a
  single loss inside the $3.00 daily budget.

  InpMaxDailyTrades is 2 so that two full-size losses ($4.00) cannot exceed the
  $3.00 daily loss halt before it triggers.
#>
param(
  [double]$StrictRisk = 2.00,
  [double]$DailyLoss  = 3.00,
  [int]   $DailyTrades = 2
)

$outDir = "E:\4NY Sclap\ea\Scalp_AutoEntry_100USD"

# Spread caps are the intended final values; InpAutoSymbolProfile acts as a
# safety floor if a preset is edited by hand.
#
# ATR multipliers follow the 100%-trailing symbol bands:
#   major FX 1.25-1.40, gold 1.50-1.75, crypto 1.60-2.00
# The engine also floors these per class, so a hand-edited preset cannot
# trail tighter than the band minimum.
$symbols = @(
  @{ Sym='EURUSD-VIP'; Spread=25;   BE=8;   Step=8;   Atr=1.35 }
  @{ Sym='GBPUSD-VIP'; Spread=25;   BE=8;   Step=8;   Atr=1.35 }
  @{ Sym='USDJPY-VIP'; Spread=25;   BE=8;   Step=8;   Atr=1.35 }
  @{ Sym='USDCHF-VIP'; Spread=25;   BE=8;   Step=8;   Atr=1.35 }
  @{ Sym='XAUUSD-VIP'; Spread=60;   BE=20;  Step=20;  Atr=1.60 }
  @{ Sym='BTCUSD';     Spread=3000; BE=100; Step=100; Atr=1.75 }
  @{ Sym='ETHUSD';     Spread=600;  BE=100; Step=100; Atr=1.75 }
)

$inv = [Globalization.CultureInfo]::InvariantCulture

foreach ($s in $symbols) {
  $name = $s.Sym -replace '-VIP',''
  $path = Join-Path $outDir "Scalp_AutoEntry_LIVE_$name.set"

  $lines = @(
    "; Live preset for $($s.Sym) - DISARMED (InpAllowAutoTrading=false)",
    "; Scanner writes to the TERMINAL MQL5\Files folder -> InpCsvCommonFolder=false",
    "; Risk cap $($StrictRisk.ToString('0.00',$inv)) USD is derived from measured scanner SL distances,",
    "; not a round number: a 1.00 cap rejects every real row on this basket.",
    "InpCsvBaseName=Scalp_Scanner_Signals.csv",
    "InpCsvCommonFolder=false",
    "InpCsvPollSec=2",
    "InpSymbolFilter=$($s.Sym)",
    "InpStrategyFilter=",
    "InpAllowedStatus=PRIME,GOOD",
    "InpMinScore=70",
    "InpMaxSignalAgeSec=0",
    "InpFunnelLogCsv=true",
    "InpMaxSignalRetries=3",
    "InpRetryMaxAgeSec=90",
    "InpWatermarkFutureTolSec=60",
    "InpFunnelTestOnInit=false",
    "InpAccountBaselineUsd=100.0",
    "InpRiskPercent=0.50",
    "InpMaxMarginPct=30.0",
    "InpMaxMinLotRiskPct=5.0",
    "InpStrictMaxRiskUsd=$($StrictRisk.ToString('0.00',$inv))",
    "InpMaxDailyLossUsd=$($DailyLoss.ToString('0.00',$inv))",
    "InpMaxDailyTrades=$DailyTrades",
    "InpDailyLossEaOnly=true",
    "InpMagicNumber=1144985",
    "InpSlippagePoints=15",
    "InpMaxSpreadPoints=$($s.Spread)",
    "InpMaxOpenPositions=1",
    "InpMaxPositionsPerSymbol=1",
    "InpCountPendingOrders=true",
    "InpAllowAutoTrading=false",
    "InpEnablePartial1R=true",
    "InpUsePartialAt1R=false",
    "InpPartialClosePct=50.0",
    "InpEnableBreakeven1R=true",
    "InpBreakevenBufferPts=$($s.BE)",
    "InpEnableRunnerAtrTrail=true",
    "InpClearTpOnTrailArm=false",
    "InpTrailAtrPeriod=14",
    "InpTrailAtrMult=$($s.Atr)",
    "InpTrailStepPoints=$($s.Step)",
    "InpTrailMinDeltaAtr=0.25",
    "InpTrailMinDeltaTicks=5",
    "InpAutoSymbolProfile=true"
  )

  [IO.File]::WriteAllLines($path, $lines, (New-Object System.Text.UTF8Encoding($false)))
  Write-Output "wrote $name : spread=$($s.Spread) BE=$($s.BE) step=$($s.Step) atr=$($s.Atr) risk=$StrictRisk"
}