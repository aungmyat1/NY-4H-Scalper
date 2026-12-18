<#
.SYNOPSIS
  Generates the Strategy Tester .set and .ini for one symbol and prepares the
  synthetic scanner CSV, so the placement check can run one symbol at a time.
#>
param(
  [Parameter(Mandatory=$true)][string]$Symbol,
  [string]$TestDate = "2026-12-16",
  [string]$Tag       = "",          # e.g. FX, GOLD, BTC  (auto-detected when blank)
  [int]   $Leverage  = 100,
    [double]$Deposit   = 100.0,
    [double]$StrictRisk = 0.0         # 0 = use class default
)

$testerDir = "C:\Users\aungp\AppData\Roaming\MetaQuotes\Terminal\9BB124B7D418C7FB69DF2865535BA9BF\MQL5\Profiles\Tester"

if ([string]::IsNullOrWhiteSpace($Tag)) {
  $Tag = switch -Wildcard ($Symbol) {
    "XAU*"  { "GOLD" }
    "XAG*"  { "GOLD" }
    "BTC*"  { "BTC"  }
      "ETH*"  { "ETH"  }
    default { "FX"   }
  }
}

# Per-class execution guards. Values mirror the validated live presets.
  # The 0.01-lot minimum risk on gold (~$1.93) and BTC/ETH exceeds the $1.00
  # live cap, so the placement check uses a wider cap for those classes only.
switch ($Tag) {
    "GOLD"  { $spread = 60;   $beBuf = 20;  $step = 20;  $risk = 3.00 }
    "BTC"   { $spread = 3000; $beBuf = 100; $step = 100; $risk = 3.00 }
    "ETH"   { $spread = 600;  $beBuf = 100; $step = 100; $risk = 3.00 }
    default { $spread = 25;   $beBuf = 8;   $step = 8;   $risk = 1.00 }
}
  if ($StrictRisk -gt 0) { $risk = $StrictRisk }

$setName = "ScalpBT_Place_$($Symbol -replace '-VIP','').set"
$iniName = "ScalpBT_Place_$($Symbol -replace '-VIP','').ini"

# Only the parameters that matter for the placement check are written; the
# rest fall back to the compiled defaults.
$setLines = @(
  "; Placement check preset for $Symbol ($Tag class)",
  "; Signal source: synthetic CSV in Common\Files (tester-visible)",
  "InpCsvBaseName=Scalp_Scanner_Signals.csv",
  "InpCsvCommonFolder=true",
  "InpCsvPollSec=1",
  "InpSymbolFilter=$Symbol",
  "InpStrategyFilter=",
  "InpAllowedStatus=PRIME,GOOD",
  "InpMinScore=70",
  "InpMaxSignalAgeSec=0",
  "InpFunnelLogCsv=true",
  "InpMaxSignalRetries=0",
  "InpRetryMaxAgeSec=0",
  "InpWatermarkFutureTolSec=600",
  "InpFunnelTestOnInit=false",
  "InpAccountBaselineUsd=100.0",
  "InpRiskPercent=0.50",
  "InpMaxMarginPct=30.0",
  "InpMaxMinLotRiskPct=5.0",
  "InpStrictMaxRiskUsd=$($risk.ToString('0.00',[Globalization.CultureInfo]::InvariantCulture))",
  "InpMaxDailyLossUsd=3.00",
  "InpMaxDailyTrades=4",
  "InpDailyLossEaOnly=true",
  "InpMagicNumber=1144985",
  "InpSlippagePoints=15",
  "InpMaxSpreadPoints=$spread",
  "InpMaxOpenPositions=2",
  "InpMaxPositionsPerSymbol=1",
  "InpCountPendingOrders=true",
  "InpAllowAutoTrading=true",
  "InpEnablePartial1R=true",
  "InpPartialClosePct=50.0",
  "InpEnableBreakeven1R=true",
  "InpBreakevenBufferPts=$beBuf",
  "InpEnableRunnerAtrTrail=true",
  "InpTrailAtrPeriod=14",
  "InpTrailAtrMult=1.35",
  "InpTrailStepPoints=$step",
  "InpAutoSymbolProfile=true"
)

$setPath = Join-Path $testerDir $setName
$utf = New-Object System.Text.UnicodeEncoding($false, $true)
[IO.File]::WriteAllLines($setPath, $setLines, $utf)

$iniLines = @(
  "[Tester]",
  "Expert=Scalp_AutoEntry_100USD\Scalp_AutoEntry_100USD_EA.ex5",
  "Optimization=0",
  "Model=4",
  "OptimizationCriterion=0",
  "Symbol=$Symbol",
  "Period=M5",
  "FromDate=$($TestDate -replace '-','.')",
  "ToDate=$((([datetime]$TestDate).AddDays(1)).ToString('yyyy.MM.dd'))",
  "Deposit=$($Deposit.ToString('0.00',[Globalization.CultureInfo]::InvariantCulture))",
  "Currency=USD",
  "Leverage=$Leverage",
  "ProfitInPips=0",
  "ExecutionMode=0",
  "Visual=0",
  "ForwardMode=0"
)
$iniPath = Join-Path $testerDir $iniName
[IO.File]::WriteAllLines($iniPath, $iniLines, (New-Object System.Text.UnicodeEncoding($false, $true)))

# Prepare the synthetic signal CSV for this symbol
& "E:\4NY Sclap\tools\Prepare_7Symbol_Placement.ps1" -TestDate $TestDate -Symbol $Symbol

Write-Output ""
Write-Output "set: $setPath"
Write-Output "ini: $iniPath"
Write-Output "spread cap=$spread pts | BE buffer=$beBuf pts | trail step=$step pts"