<#
.SYNOPSIS
  Rebuilds the MT5 Tester-folder .set and per-run .ini files from the live presets.

.DESCRIPTION
  Background: Strategy Tester .ini files persist under
  MQL5\Profiles\Tester\ and are NOT regenerated when the EA gains new inputs or
  when a live preset changes. A stale .ini silently runs the OLD values: a new
  boolean input missing from the file falls back to its COMPILED default, and an
  existing input keeps whatever value was frozen into the file.

  This script is the single source of truth for tester configuration:
    - MQL5\Profiles\Tester\Scalp_AutoEntry_100USD_EA.set
    - MQL5\Profiles\Tester\Scalp_AutoEntry_100USD_EA.<SYM>.<TF>.<dates>.<model>.ini

  Every .ini is rebuilt by taking the matching live preset
  (ea\Scalp_AutoEntry_100USD\Scalp_AutoEntry_LIVE_<SYM>.set) and overriding only
  the values the Strategy Tester cannot honour:
    InpCsvCommonFolder       -> true   (tester agents cannot see terminal MQL5\Files)
    InpAllowAutoTrading      -> true   (placement must actually be attempted)
    InpWatermarkFutureTolSec -> 600    (replay rows are stamped ahead of tester time)
    InpMaxSignalRetries      -> 0      (no retry loop inside a replay)
    InpRetryMaxAgeSec        -> 0
    InpMaxSignalAgeSec       -> 0      (replay evaluates historical rows)

  Risk cap, spread cap, BE buffer, trail ATR multiplier, trail step and the
  daily limits are carried over from the live preset unchanged, so a tester pass
  means the live preset is executable.

  MT5 requires UTF-16 (BOM) for these files.

.EXAMPLE
  .\tools\Refresh_TesterConfigs.ps1 -WhatIf
  .\tools\Refresh_TesterConfigs.ps1
#>
[CmdletBinding(SupportsShouldProcess)]
param(
  [string]$TesterDir = "C:\Users\aungp\AppData\Roaming\MetaQuotes\Terminal\9BB124B7D418C7FB69DF2865535BA9BF\MQL5\Profiles\Tester",
  [string]$LiveDir   = "E:\4NY Sclap\ea\Scalp_AutoEntry_100USD"
)

$ErrorActionPreference = "Stop"

# Strategy Tester runs are pinned to these symbols; each maps to a live preset.
$symbolPreset = @{
  'EURUSD-VIP' = 'EURUSD'
  'GBPUSD-VIP' = 'GBPUSD'
  'USDJPY-VIP' = 'USDJPY'
  'USDCHF-VIP' = 'USDCHF'
  'XAUUSD-VIP' = 'XAUUSD'
  'BTCUSD'     = 'BTCUSD'
  'ETHUSD'     = 'ETHUSD'
}

# Inputs the tester must override, with the MT5 .set value||min||step||max||optimize form.
$testerOverrides = [ordered]@{
  'InpCsvCommonFolder'       = 'true||false||0||true||N'
  'InpAllowAutoTrading'      = 'true||false||0||true||N'
  'InpWatermarkFutureTolSec' = '600||60||1||600||N'
  'InpMaxSignalRetries'      = '0||3||1||30||N'
  'InpRetryMaxAgeSec'        = '0||90||1||900||N'
  'InpMaxSignalAgeSec'       = '0||0||1||10||N'
}

# Optimisation bounds for inputs that carry no bounds in the live preset.
$bounds = @{
  'InpUsePartialAt1R'    = 'false||false||0||true||N'
  'InpClearTpOnTrailArm' = 'false||false||0||true||N'
  'InpEnablePartial1R'   = 'true||false||0||true||N'
  'InpEnableBreakeven1R' = 'true||false||0||true||N'
  'InpEnableRunnerAtrTrail' = 'true||false||0||true||N'
  'InpTrailMinDeltaAtr'  = '0.25||0.25||0.000000||2.500000||N'
  'InpTrailMinDeltaTicks'= '5||5||0||50||N'
}

$enc = New-Object System.Text.UnicodeEncoding($false, $true)   # UTF-16 with BOM

function ConvertTo-TesterSet {
  param([string[]]$LiveLines, [hashtable]$Overrides)

  $out = New-Object System.Collections.Generic.List[string]
  $seen = @{}
  foreach ($line in $LiveLines) {
    if ($line -notmatch '^([A-Za-z_][A-Za-z0-9_]*)=(.*)$') { $out.Add($line); continue }
    $name = $Matches[1]
    $seen[$name] = $true

    if ($Overrides.ContainsKey($name))            { $out.Add("$name=$($Overrides[$name])"); continue }
    if ($bounds.ContainsKey($name))               { $out.Add("$name=$($bounds[$name])");   continue }
    if ($line -match '\|\|')                      { $out.Add($line); continue }

    # A plain "key=value" line: give it explicit optimisation bounds.
    $value = $Matches[2]
    switch -Regex ($value) {
      '^(true|false)$'  { $out.Add("$name=$value||false||0||true||N") }
      '^-?\d+$'         { $out.Add("$name=$value||$value||1||$([int]$value * 10)||N") }
      '^-?\d+\.\d+$'    { $out.Add("$name=$value||$value||0.100000||$([math]::Round([double]$value * 10, 6))||N") }
      default           { $out.Add($line) }
    }
  }
  # Append any override the live preset does not define yet.
  foreach ($k in $Overrides.Keys) { if (-not $seen.ContainsKey($k)) { $out.Add("$k=$($Overrides[$k])") } }
  return $out
}

# --- 1. the shared "last used" .set, driven by the XAUUSD live preset
$xau = Join-Path $LiveDir 'Scalp_AutoEntry_LIVE_XAUUSD.set'
$setLines = ConvertTo-TesterSet -LiveLines (Get-Content -LiteralPath $xau) -Overrides $testerOverrides
$setPath = Join-Path $TesterDir 'Scalp_AutoEntry_100USD_EA.set'
if ($PSCmdlet.ShouldProcess($setPath, 'rewrite tester .set')) {
  [IO.File]::WriteAllLines($setPath, $setLines, $enc)
  Write-Output "rewrote .set  <- LIVE_XAUUSD.set"
}

# --- 2. every existing per-run .ini, rebuilt in place
$inis = Get-ChildItem -LiteralPath $TesterDir -File -Filter 'Scalp_AutoEntry_100USD_EA.*.ini'
foreach ($ini in $inis) {
  $text  = [IO.File]::ReadAllText($ini.FullName, [Text.Encoding]::Unicode)
  $lines = $text -split "`r?`n"
  $sym   = ($lines | Where-Object { $_ -match '^Symbol=' }) -replace '^Symbol=', ''
  if ([string]::IsNullOrWhiteSpace($sym) -or -not $symbolPreset.ContainsKey($sym)) {
    Write-Warning "skip $($ini.Name): cannot map Symbol='$sym' to a live preset"
    continue
  }

  $preset = Join-Path $LiveDir "Scalp_AutoEntry_LIVE_$($symbolPreset[$sym]).set"
  if (-not (Test-Path -LiteralPath $preset)) { Write-Warning "skip $($ini.Name): missing $preset"; continue }

  # Keep the [Tester] block verbatim; its dates/model/deposit are the run's identity.
  $testerBlock = $lines[0..([array]::IndexOf($lines, '[TesterInputs]') - 1)]
  $body        = ConvertTo-TesterSet -LiveLines (Get-Content -LiteralPath $preset) -Overrides $testerOverrides
  $merged      = @($testerBlock) + $body
  if ($PSCmdlet.ShouldProcess($ini.FullName, "rebuild from $($symbolPreset[$sym]) preset")) {
    [IO.File]::WriteAllLines($ini.FullName, $merged, $enc)
    Write-Output "rewrote $($ini.Name)  <- LIVE_$($symbolPreset[$sym]).set"
  }
}

Write-Output "done: 1 .set + $($inis.Count) .ini rebuilt"
