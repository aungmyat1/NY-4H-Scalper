<#
  Run-ScalpAB.ps1

  Three-arm management A/B for Scalp_AutoEntry_100USD_EA (magic 1144985).

    BASELINE       InpUseExternalLadder=false                          (50% @1:1 + BE + 1.25xATR)
    VAR_A_NO_TRAIL InpUseExternalLadder=true,  InpExtEnableAtrTrail=false
    VAR_B_TRAIL    InpUseExternalLadder=true,  InpExtEnableAtrTrail=true

  Built on Run_ScalpBT_Helper.ps1, whose contract is:
    -Mode Prepare|Replay|Summarize|Restore   (no "Backup" mode; Replay backs up live state itself)
    -TestDate / -EndDate                     (not -StartDate)
    -Symbol ''                               replays every symbol

  Signal isolation: the live EA reads MQL5\Files (InpCsvCommonFolder=false); a
  Strategy Tester agent can only read the terminal-shared Common\Files. The two
  state files are therefore distinct, and this script resets only the Common one.

  InpCsvBaseName is deliberately NOT overridden. The EA's CsvPattern() builds
  '<base>_*.csv', so a custom base would not match the helper's
  Scalp_Scanner_Signals_<EndDate>.csv output and the run would see zero signals.
#>
param(
  [string]$RunTag    = ("ab_" + (Get-Date -Format "yyyyMMdd_HHmmss")),
  [string]$TestDate  = "2026-12-17",
  [string]$EndDate   = "2026-12-19",
  [string]$FromDate  = "2026.12.17",
  [string]$ToDate    = "2026.12.19",
  [string]$Symbol    = "XAUUSD-VIP",
  [string]$Period    = "M5",
  [double]$Deposit   = 10000,
  [int]$Leverage     = 100,
  [switch]$SkipReplay
)

# No Set-StrictMode here: Run_ScalpBT_Helper.ps1 is invoked in this scope and
# reads optional CSV columns (e.g. source_tag on legacy 15-column rows) that
# StrictMode would reject.
$ErrorActionPreference = "Stop"

$Root        = "E:\4NY Sclap"
$TerminalId  = "9BB124B7D418C7FB69DF2865535BA9BF"
$InstallDir  = "C:\Program Files\VT Markets (Pty) MT5 Terminal"
$TerminalDir = "$env:APPDATA\MetaQuotes\Terminal\$TerminalId"
$TesterRoot  = "$env:APPDATA\MetaQuotes\Tester\$TerminalId"
$Helper      = Join-Path $Root "tools\Run_ScalpBT_Helper.ps1"
$Reset       = Join-Path $Root "tools\ab_reset_signals.py"
$Ingest      = Join-Path $Root "tools\ingest_ab_report.py"
$BasePreset  = Join-Path $Root "ea\current running EA\Scalp_AutoEntry_100USD_EA\presets\ScalpBT_FX.set"
$DbPath      = Join-Path $Root "strategy_db\strategies.db"
$WorkDir     = Join-Path $Root "backtests\ab-runs\$RunTag"
# A portable runtime is required: launching the installed terminal64.exe without
# /portable attaches to the already-running live instance and exits with no report.
$Runtime     = Join-Path $env:LOCALAPPDATA "NY4H-Backtest\AB_$RunTag"

$Arms = @(
  @{ Name = "BASELINE";       Ladder = 0; Trail = 0 },
  @{ Name = "VAR_A_NO_TRAIL"; Ladder = 1; Trail = 0 },
  @{ Name = "VAR_B_TRAIL";    Ladder = 1; Trail = 1 }
)

function New-ArmPreset {
  param([string]$Source, [string]$Dest, [hashtable]$Overrides)
  # Source is UTF-16LE with BOM; preserve that so MT5 parses it identically.
  $lines = (Get-Content -LiteralPath $Source -Raw -Encoding Unicode) -split "\r?\n"
  $seen = @{}
  $out = New-Object System.Collections.Generic.List[string]
  foreach ($line in $lines) {
    if ($line -match '^\s*([A-Za-z0-9_]+)\s*=') {
      $k = $Matches[1]
      if ($Overrides.ContainsKey($k)) {
        $out.Add("$k=$($Overrides[$k])")
        $seen[$k] = $true
        continue
      }
    }
    $out.Add($line)
  }
  foreach ($k in $Overrides.Keys) {
    if (-not $seen.ContainsKey($k)) { $out.Add("$k=$($Overrides[$k])") }
  }
  [System.IO.File]::WriteAllText($Dest, ($out -join "`r`n"),
    (New-Object System.Text.UnicodeEncoding($false, $true)))
}

function Get-NewestAgentLog {
  # The tester picks an agent by load; never assume a fixed port.
  $logs = Get-ChildItem -Path $Runtime -Directory -Filter "Agent-*" -ErrorAction SilentlyContinue |
          ForEach-Object { Join-Path $_.FullName "logs" } |
          Where-Object { Test-Path $_ } |
          ForEach-Object { Get-ChildItem -Path $_ -Filter "*.log" -ErrorAction SilentlyContinue } |
          Sort-Object LastWriteTime -Descending
  if ($logs) { return $logs[0].FullName }
  return $null
}

if (-not (Test-Path -LiteralPath $BasePreset)) { throw "Missing base preset: $BasePreset" }
New-Item -ItemType Directory -Force -Path $WorkDir | Out-Null
Set-Location $Root

# Build an isolated portable runtime so the live terminal (and its data dir) is
# never touched. Mirrors tools/validate_manual_manager.py.
New-Item -ItemType Directory -Force -Path $Runtime, "$Runtime\config", "$Runtime\MQL5\Experts\current running EA\Scalp_AutoEntry_100USD_EA", "$Runtime\MQL5\Profiles\Tester" | Out-Null
foreach ($n in @("terminal64.exe", "metatester64.exe")) {
  Copy-Item -LiteralPath (Join-Path $InstallDir $n) -Destination (Join-Path $Runtime $n) -Force
}
foreach ($n in @("accounts.dat", "servers.dat", "common.ini")) {
  $src = Join-Path $TerminalDir "config\$n"
  if (Test-Path -LiteralPath $src) { Copy-Item -LiteralPath $src -Destination "$Runtime\config\$n" -Force }
}
# EA binary + its header must live inside the runtime's own MQL5 tree.
$eaSrc = Join-Path $Root "ea\current running EA\Scalp_AutoEntry_100USD_EA"
$eaDst = "$Runtime\MQL5\Experts\current running EA\Scalp_AutoEntry_100USD_EA"
foreach ($n in @("Scalp_AutoEntry_100USD_EA.ex5", "TradeMgmt_Core.mqh")) {
  Copy-Item -LiteralPath (Join-Path $eaSrc $n) -Destination (Join-Path $eaDst $n) -Force
}
# Symbol definitions and history come from the shared cache.
$Cache = Join-Path $env:LOCALAPPDATA "NY4H-Backtest\20261214T193020Z"
if (Test-Path -LiteralPath "$Cache\bases") {
  robocopy "$Cache\bases" "$Runtime\bases" /E /NFL /NDL /NJH /NJS /NP | Out-Null
}
$TesterProf = "$Runtime\MQL5\Profiles\Tester"

try {
  # 1. Replay combined multi-symbol rows. Replay also backs up live State/Funnel.
  if (-not $SkipReplay) {
    & $Helper -Mode Replay -TestDate $TestDate -EndDate $EndDate -Symbol ''
  }

  # 2. Snapshot the tester-visible Common\Files state + signals.
  python $Reset snapshot --tag $RunTag --folder common

  # 3. Materialize the three arm presets from the 36-param base.
  #    InpCsvBaseName must match the helper's output name. The base preset carries
  #    ScalpBT_FX.csv, whose CsvPattern() ('ScalpBT_FX_*.csv') would not match the
  #    replayed Scalp_Scanner_Signals_<EndDate>.csv and the run would see no signals.
  foreach ($arm in $Arms) {
    $dest = Join-Path $TesterProf "scalp_ab_$($arm.Name).set"
    New-ArmPreset -Source $BasePreset -Dest $dest -Overrides @{
      "InpCsvBaseName"       = "Scalp_Scanner_Signals.csv"
      "InpCsvCommonFolder"   = "true"
      "InpAllowAutoTrading"  = "true"
      "InpUseExternalLadder" = $(if ($arm.Ladder -eq 1) { "true" } else { "false" })
      "InpExtEnableAtrTrail" = $(if ($arm.Trail  -eq 1) { "true" } else { "false" })
    }
  }

  # 4. Run each arm from an identical signal/watermark state.
  $firstArm = $true
  foreach ($arm in $Arms) {
    $armName = $arm.Name
    python $Reset restore --tag $RunTag --folder common
    python $Reset status  --tag $RunTag --folder common

    $relReport = "reports\ab_${RunTag}_${armName}.htm"
    $absReport = Join-Path $Runtime $relReport
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $absReport) | Out-Null

    $iniPath = Join-Path $WorkDir "$armName.ini"
    $iniText = @"
[Tester]
Expert=current running EA\Scalp_AutoEntry_100USD_EA\Scalp_AutoEntry_100USD_EA.ex5
ExpertParameters=scalp_ab_$armName.set
Symbol=$Symbol
Period=$Period
Model=4
ExecutionMode=0
Optimization=0
FromDate=$FromDate
ToDate=$ToDate
ForwardMode=0
Deposit=$Deposit
Currency=USD
Leverage=$Leverage
Report=$relReport
ReplaceReport=1
ShutdownTerminal=1
"@
    [System.IO.File]::WriteAllText($iniPath, $iniText, (New-Object System.Text.ASCIIEncoding))

    Write-Host "=== Running $armName ($RunTag) ==="
    # ShutdownTerminal=1 makes the portable terminal exit after the test; without
    # it the process stays resident and -Wait never returns.
    $proc = Start-Process -FilePath (Join-Path $Runtime "terminal64.exe") `
                          -ArgumentList "/portable", "/config:`"$iniPath`"" -PassThru -Wait
    if ($proc.ExitCode -ne 0) { Write-Warning "$armName exited with code $($proc.ExitCode)" }
    if (-not (Test-Path -LiteralPath $absReport)) { throw "Report missing for $armName : $absReport" }

    # A cold portable runtime can report 0 bars on its first run for a symbol.
    # Detect it and re-run that arm once instead of recording a zero-trade result.
    if ($firstArm) {
      $firstArm = $false
      $probe = [System.Text.Encoding]::Unicode.GetString([System.IO.File]::ReadAllBytes($absReport))
      $barsIdx = $probe.IndexOf("Bars")
      if ($barsIdx -ge 0) {
        $barsVal = [regex]::Match($probe.Substring($barsIdx, 200), '<b>([^<]+)</b>').Groups[1].Value
        if ($barsVal -eq "0") {
          Write-Warning "$armName produced 0 bars (cold runtime); re-running once"
          Remove-Item -LiteralPath $absReport -Force
          $proc = Start-Process -FilePath (Join-Path $Runtime "terminal64.exe") `
                                -ArgumentList "/portable", "/config:`"$iniPath`"" -PassThru -Wait
          if (-not (Test-Path -LiteralPath $absReport)) { throw "Report still missing for $armName after warmup" }
        }
      }
    }

    $ingestArgs = @(
      $Ingest, "--db", $DbPath, "--report", $absReport,
      "--run-tag", $RunTag, "--arm", $armName,
      "--use-external-ladder", $arm.Ladder, "--enable-atr-trail", $arm.Trail
    )
    $log = Get-NewestAgentLog
    if ($log) { $ingestArgs += @("--log", $log) }
    python @ingestArgs
  }

  Write-Host "`n=== ab_runs scoreboard ($RunTag) ==="
  python -c @"
import sqlite3
conn = sqlite3.connect(r'$DbPath')
for r in conn.execute('''
    SELECT arm_name, use_external_ladder, enable_atr_trail, total_trades,
           ROUND(net_profit,2), ROUND(equity_dd_abs,2), ROUND(equity_dd_pct,2),
           ROUND(recovery_factor,3), ROUND(profit_factor,2), ROUND(tester_score,4)
    FROM ab_runs WHERE run_tag = ? ORDER BY tester_score DESC
''', ('$RunTag',)):
    print(r)
"@
}
finally {
  # Replay backed up live State/Funnel; always put them back.
  try { & $Helper -Mode Restore -EndDate $EndDate } catch { Write-Warning "Helper Restore failed: $($_.Exception.Message)" }
}
