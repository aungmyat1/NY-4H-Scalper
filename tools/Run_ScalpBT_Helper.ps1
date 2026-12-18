<#
  Run_ScalpBT_Helper.ps1

  Strategy Tester harness for Scalp_AutoEntry_100USD_EA (CSV-driven EA).

  Modes
    Prepare   - back up live State/Funnel, generate anchored test rows for
                EURUSD-VIP / XAUUSD-VIP / BTCUSD into the shared Common\Files
    Replay    - filter real historical Scalp_Scanner_Signals_*.csv rows for a
                symbol/date range into one combined Common\Files file
    Summarize - group the tester agent's funnel CSV by outcome / tag / symbol
    Restore   - delete the test CSV + agent artifacts and put live State/Funnel back

  Why Common\Files: Strategy Tester agents are isolated - each has its own
  MQL5\Files - so an EA in the tester can only see the terminal-shared folder.
  See backtests/scalp-autotentry/README.md.
#>
param(
  [ValidateSet("Prepare","Replay","Summarize","Restore")]
  [string]$Mode = "Prepare",
  [string]$TestDate = "2026-12-11",
  [string]$EndDate = "",
  [string]$Symbol = "EURUSD-VIP",
  [string]$SourceTag = "",
  [string]$Strategy = "",
  [hashtable]$PriceMap = @{},
  [switch]$Force
)

$termRoot    = "C:\Users\aungp\AppData\Roaming\MetaQuotes\Terminal\9BB124B7D418C7FB69DF2865535BA9BF"
$termFiles   = "$termRoot\MQL5\Files"
$commonFiles = "C:\Users\aungp\AppData\Roaming\MetaQuotes\Terminal\Common\Files"
$testerRoot  = "C:\Users\aungp\AppData\Roaming\MetaQuotes\Tester\9BB124B7D418C7FB69DF2865535BA9BF"
$backupDir   = "E:\4NY Sclap\backtests\scalp-autotentry\live_state_backup"

$enc = New-Object System.Text.UTF8Encoding($false)
$hdr = "server_time,ny_time,ny_date,bar_time,source_tag,symbol,strategy,direction,score,status,regime,adx,spread_to_sl_pct,entry,sl,tp"

if ([string]::IsNullOrWhiteSpace($EndDate)) { $EndDate = $TestDate }

function Backup-LiveStateAndFunnel {
  New-Item -ItemType Directory -Path $backupDir -Force | Out-Null
  foreach ($f in @("Scalp_AutoEntry_State.csv","Scalp_AutoEntry_Funnel.csv")) {
    $src = Join-Path $termFiles $f
    if (Test-Path $src) {
      Copy-Item -LiteralPath $src -Destination (Join-Path $backupDir "State_Funnel_$f") -Force
    }
  }
  Write-Output "Backed up live State/Funnel CSVs -> $backupDir"
}

function Get-DayPriceSpec {
  param(
    [string]$DayStr,
    [string]$Sym,
    [hashtable]$CustomMap
  )

  # Format per day: "e1,sl1,tp1;e2,sl2,tp2"
  # Row 1 (wide SL) runs first while no position is open to exercise SIZE_REJECTED.
  # Row 2 (tight SL) runs second to test eligible entry -> 1:1 BE -> ATR runner trail.
  if ($CustomMap -and $CustomMap.ContainsKey($DayStr) -and -not [string]::IsNullOrWhiteSpace($CustomMap[$DayStr])) {
    return $CustomMap[$DayStr]
  }

  switch ($Sym) {
    "XAUUSD-VIP" {
      # Wide SL (~$4.14 on 0.01 lot) then tight SL (~$0.80 on 0.01 lot)
      return "3719.27,3723.41,3710.99;3719.27,3718.47,3721.67"
    }
    "BTCUSD" {
      # BTCUSD-VIP: 0.01 lot = 0.01 BTC, so $1 of price move = $0.01.
      # Margin is NOT the constraint here (~$0.91 at 46,700); min-lot RISK is.
      # Wide SL 150 pts (~$1.50 risk) then tight SL 50 pts (~$0.50 risk).
      return "46700.00,46850.00,46400.00;46700.00,46650.00,46800.00"
    }
    default {
      # EURUSD-VIP (and FX fallback): wide SL (~$2.00 on 0.01 lot) then tight SL (~$0.70 on 0.01 lot)
      return "1.08194,1.08394,1.07994;1.08173,1.08133,1.08253"
    }
  }
}

if ($Mode -eq "Prepare") {
  Backup-LiveStateAndFunnel

  $startDt = [datetime]::ParseExact($TestDate, "yyyy-MM-dd", $null)
  $endDt   = [datetime]::ParseExact($EndDate,  "yyyy-MM-dd", $null)
  if ($endDt -lt $startDt) {
    throw "EndDate ($EndDate) cannot be earlier than TestDate ($TestDate)."
  }

  $combinedRows = New-Object System.Collections.Generic.List[string]
  $combinedRows.Add($hdr)

  $tag = switch ($Symbol) {
    "XAUUSD-VIP" { "BT_GOLD" }
    "BTCUSD"     { "BT_BTC" }
    default      { "BT_FX" }
  }

  for ($dt = $startDt; $dt -le $endDt; $dt = $dt.AddDays(1)) {
    $dayStr  = $dt.ToString("yyyy-MM-dd")
    $dateDot = $dt.ToString("yyyy.MM.dd")
    $spec    = Get-DayPriceSpec -DayStr $dayStr -Sym $Symbol -CustomMap $PriceMap
    $parts   = $spec.Split(';')
    if ($parts.Count -lt 2) {
      throw "Invalid price spec for $dayStr ($Symbol): '$spec'. Expected 'e1,sl1,tp1;e2,sl2,tp2'."
    }

    $r1 = $parts[0].Split(',')
    $r2 = $parts[1].Split(',')
    if ($r1.Count -lt 3 -or $r2.Count -lt 3) {
      throw "Invalid price tuple for $dayStr ($Symbol): '$spec'."
    }

    $e1, $sl1, $tp1 = $r1[0].Trim(), $r1[1].Trim(), $r1[2].Trim()
    $e2, $sl2, $tp2 = $r2[0].Trim(), $r2[1].Trim(), $r2[2].Trim()

    # 1) Wide-SL SELL evaluated first while flat -> exercises SIZE_REJECTED under strict dollar caps
    $combinedRows.Add("$dateDot 15:05:00,$dateDot 08:05:00,$dayStr,$dateDot 15:00,$tag,$Symbol,NY4H_RECL,SELL,84,GOOD,TREND,24.0,6.50,$e1,$sl1,$tp1")
    # 2) Tight-SL BUY evaluated after wide-SL check -> exercises entry, 1:1 BE, and ATR runner trail
    $combinedRows.Add("$dateDot 15:15:00,$dateDot 08:15:00,$dayStr,$dateDot 15:10,$tag,$Symbol,TREND_PB,BUY,88,PRIME,TREND,26.0,4.80,$e2,$sl2,$tp2")
    # 3) WATCH / low-score row -> exercises funnel filter rejection
    $combinedRows.Add("$dateDot 15:25:00,$dateDot 08:25:00,$dayStr,$dateDot 15:20,$tag,$Symbol,NY4H_RECL,BUY,58,WATCH,LOW,14.5,6.00,$e2,$sl2,$tp2")  }

  # Write single combined file named with EndDate so CollectCsvFiles(files, 2) never drops earlier days
  $outCsv = Join-Path $commonFiles "Scalp_Scanner_Signals_$EndDate.csv"
  [IO.File]::WriteAllText($outCsv, (($combinedRows -join "`r`n") + "`r`n"), $enc)

  Write-Output "Prepared $($combinedRows.Count - 1) row(s) [$Symbol | $TestDate .. $EndDate] -> $outCsv"
  Write-Output "Run MT5 Strategy Tester with InpCsvCommonFolder=true, then run: .\Run_ScalpBT_Helper.ps1 -Mode Summarize"
}
elseif ($Mode -eq "Replay") {
  Backup-LiveStateAndFunnel

  $startDt = [datetime]::ParseExact($TestDate, "yyyy-MM-dd", $null)
  $endDt   = [datetime]::ParseExact($EndDate,  "yyyy-MM-dd", $null)
  if ($endDt -lt $startDt) {
    throw "EndDate ($EndDate) cannot be earlier than TestDate ($TestDate)."
  }

  $candidates = @()
  foreach ($dir in @($termFiles, $commonFiles)) {
    if (Test-Path $dir) {
      $candidates += Get-ChildItem -LiteralPath $dir -Filter "*Scalp_Scanner_Signals_*.csv" -File -ErrorAction SilentlyContinue
    }
  }
  if ($candidates.Count -eq 0) {
    throw "No historical Scalp_Scanner_Signals_*.csv files found in $termFiles or $commonFiles."
  }

  $byName = @{}
  foreach ($f in $candidates) {
    if (-not $byName.ContainsKey($f.Name)) { $byName[$f.Name] = $f.FullName }
  }

  $matchedRows = New-Object System.Collections.Generic.List[string]
  $seenKeys = @{}

  foreach ($path in ($byName.Values | Sort-Object)) {
    $rows = Import-Csv -LiteralPath $path -ErrorAction SilentlyContinue
    foreach ($r in $rows) {
      if ([string]::IsNullOrWhiteSpace($r.server_time) -or [string]::IsNullOrWhiteSpace($r.symbol)) { continue }

      $rowDateStr = if (-not [string]::IsNullOrWhiteSpace($r.ny_date)) {
        $r.ny_date.Trim()
      } else {
        ($r.server_time.Trim().Split(' ')[0]) -replace '\.', '-'
      }

      $rowDt = [datetime]::MinValue
      if (-not [datetime]::TryParseExact($rowDateStr, "yyyy-MM-dd", $null, [System.Globalization.DateTimeStyles]::None, [ref]$rowDt)) {
        continue
      }

      if ($rowDt -lt $startDt -or $rowDt -gt $endDt) { continue }
      if (-not [string]::IsNullOrWhiteSpace($Symbol) -and ($r.symbol.Trim() -ne $Symbol)) { continue }
      if (-not [string]::IsNullOrWhiteSpace($SourceTag) -and ($r.source_tag.Trim() -ne $SourceTag)) { continue }
      if (-not [string]::IsNullOrWhiteSpace($Strategy) -and ($r.strategy.Trim() -ne $Strategy)) { continue }

      $dedupKey = "$($r.server_time)|$($r.symbol)|$($r.strategy)|$($r.direction)|$($r.entry)"
      if ($seenKeys.ContainsKey($dedupKey)) { continue }
      $seenKeys[$dedupKey] = $true

      # Older 15-column rows carry no source_tag; synthesise one so the funnel can
      # still group them and the row stays parseable by the EA.
      $rowTag = if ([string]::IsNullOrWhiteSpace($r.source_tag)) { "REPLAY" } else { $r.source_tag.Trim() }

      $line = @(
        $r.server_time.Trim(),
        $r.ny_time.Trim(),
        $r.ny_date.Trim(),
        $r.bar_time.Trim(),
        $rowTag,
        $r.symbol.Trim(),
        $r.strategy.Trim(),
        $r.direction.Trim(),
        $r.score.Trim(),
        $r.status.Trim(),
        $r.regime.Trim(),
        $r.adx.Trim(),
        $r.spread_to_sl_pct.Trim(),
        $r.entry.Trim(),
        $r.sl.Trim(),
        $r.tp.Trim()
      ) -join ","

      $matchedRows.Add($line)
    }
  }

  if ($matchedRows.Count -eq 0) {
    Write-Output "No rows matched [$Symbol | $TestDate .. $EndDate]. Nothing written."
    return
  }

  $sortedRows = $matchedRows | Sort-Object { ($_ -split ',')[0] }
  $outCsv = Join-Path $commonFiles "Scalp_Scanner_Signals_$EndDate.csv"
  $allLines = @($hdr) + $sortedRows
  [IO.File]::WriteAllText($outCsv, (($allLines -join "`r`n") + "`r`n"), $enc)

  Write-Output "Replayed $($sortedRows.Count) historical row(s) [$Symbol | $TestDate .. $EndDate] -> $outCsv"
}
elseif ($Mode -eq "Summarize") {
  $funnelPaths = @()
  if (Test-Path $testerRoot) {
    Get-ChildItem -LiteralPath $testerRoot -Directory -Filter "Agent-*" -ErrorAction SilentlyContinue | ForEach-Object {
      $fp = Join-Path $_.FullName "MQL5\Files\Scalp_AutoEntry_Funnel.csv"
      if (Test-Path $fp) { $funnelPaths += $fp }
    }
  }
  if ($funnelPaths.Count -eq 0) {
    Write-Output "No tester agent Scalp_AutoEntry_Funnel.csv found."
    return
  }

  $latestFunnel = $funnelPaths | Sort-Object { (Get-Item $_).LastWriteTime } -Descending | Select-Object -First 1
  Write-Output "=== Summarizing: $latestFunnel ==="
  $data = Import-Csv -LiteralPath $latestFunnel
  if (-not $data -or $data.Count -eq 0) {
    Write-Output "Funnel CSV has header only (0 rows)."
    return
  }

  Write-Output "`n--- By Outcome ---"
  $data | Group-Object outcome | Sort-Object Count -Descending | Select-Object Count, Name | Format-Table -AutoSize

  Write-Output "--- By Source Tag, Symbol & Outcome ---"
  $data | Group-Object source_tag, symbol, outcome | Sort-Object Count -Descending | Select-Object Count, Name | Format-Table -AutoSize
}
elseif ($Mode -eq "Restore") {
  $testCsv = Join-Path $commonFiles "Scalp_Scanner_Signals_$EndDate.csv"
  if (Test-Path $testCsv) {
    Remove-Item -LiteralPath $testCsv -Force
    Write-Output "Removed test/replay CSV: $testCsv"
  }

  foreach ($f in @("Scalp_AutoEntry_State.csv","Scalp_AutoEntry_Funnel.csv")) {
    $bak  = Join-Path $backupDir "State_Funnel_$f"
    $dest = Join-Path $termFiles $f
    if (Test-Path $bak) {
      if ((Test-Path $dest) -and (-not $Force)) {
        $bakTime  = (Get-Item -LiteralPath $bak).LastWriteTime
        $destTime = (Get-Item -LiteralPath $dest).LastWriteTime
        if ($destTime -gt $bakTime) {
          Write-Output "Skipped $f - live file is newer than backup (EA is running); use -Force to override."
          continue
        }
      }
      Copy-Item -LiteralPath $bak -Destination $dest -Force
      Write-Output "Restored $f from backup."
    }
  }

  if (Test-Path $testerRoot) {
    Get-ChildItem -LiteralPath $testerRoot -Directory -Filter "Agent-*" -ErrorAction SilentlyContinue | ForEach-Object {
      $af = Join-Path $_.FullName "MQL5\Files"
      if (Test-Path $af) {
        Get-ChildItem -LiteralPath $af -Filter "Scalp_AutoEntry_*.csv" -File -ErrorAction SilentlyContinue | Remove-Item -Force
      }
    }
    Write-Output "Cleaned tester agent Scalp_AutoEntry_*.csv files."
  }
}
