<#
  Check_ScalpBT_Agent.ps1

  Pre-flight check before starting a new Strategy Tester run.

  An MCP timeout does NOT mean the tester failed - the agent often finishes right
  after the call times out. Check this first instead of launching a second job over
  an active one, and avoid killing metatester64 unless the agent is truly stalled.

  Reads: agent process state, latest agent log age + lifecycle lines, funnel rows.
#>
param(
  [string]$AgentDir = "$env:APPDATA\MetaQuotes\Tester\9BB124B7D418C7FB69DF2865535BA9BF\Agent-127.0.0.1-3000"
)

$funnel = Join-Path $AgentDir "MQL5\Files\Scalp_AutoEntry_Funnel.csv"
$logDir = Join-Path $AgentDir "logs"

# 1. Tester agent process state
$proc = Get-Process -Name "metatester64" -ErrorAction SilentlyContinue
if ($proc) {
  $proc | Select-Object Id, ProcessName, StartTime, CPU | Format-Table -AutoSize
} else {
  Write-Output "metatester64: not running (idle)"
}

# 2. Latest agent log age + completion / lifecycle lines
$latestLog = Get-ChildItem -LiteralPath $logDir -File -ErrorAction SilentlyContinue |
  Sort-Object LastWriteTime -Descending | Select-Object -First 1

if ($latestLog) {
  $ageSec = [math]::Round(((Get-Date) - $latestLog.LastWriteTime).TotalSeconds, 1)
  Write-Output "=== Latest Agent Log: $($latestLog.Name) | LastWriteTime: $($latestLog.LastWriteTime) (${ageSec}s ago) ==="
  Select-String -LiteralPath $latestLog.FullName -Pattern 'test pass|thread finished|ENTRY |SKIP |PARTIAL_1R|BE_1R|TRAIL_1R|ORDER FAILED|10016' -ErrorAction SilentlyContinue |
    Select-Object -Last 10 |
    ForEach-Object { ($_.Line -split "`t")[-1].Trim() }
} else {
  Write-Output "No agent logs found in $logDir"
}

# 3. Funnel CSV output rows
if (Test-Path -LiteralPath $funnel) {
  $fItem = Get-Item -LiteralPath $funnel
  $rowCount = (Get-Content -LiteralPath $funnel -ErrorAction SilentlyContinue).Count
  Write-Output "`n=== Funnel CSV: $rowCount line(s) | LastWriteTime: $($fItem.LastWriteTime) ==="
  Get-Content -LiteralPath $funnel -Tail 8
} else {
  Write-Output "`nNo Funnel CSV yet at $funnel"
}

# Verdict
Write-Output "`n--- Verdict ---"
$logFresh = $latestLog -and (((Get-Date) - $latestLog.LastWriteTime).TotalSeconds -lt 15)

# A resident metatester64 stays alive between runs, so process presence alone does
# not mean a run is active. Compare the last "started" vs last "thread finished".
$completed = $false
if ($latestLog) {
  $lines = Get-Content -LiteralPath $latestLog.FullName -ErrorAction SilentlyContinue
  $lastStart = ($lines | Select-String -Pattern 'started with inputs' | Select-Object -Last 1).LineNumber
  $lastDone  = ($lines | Select-String -Pattern 'thread finished'    | Select-Object -Last 1).LineNumber
  $completed = ($lastDone -and ((-not $lastStart) -or ($lastDone -gt $lastStart)))
}

if ($logFresh) {
  Write-Output "STILL PROGRESSING - log updated <15s ago. Wait, do not start another run."
} elseif ($completed) {
  Write-Output "IDLE / COMPLETED - last run finished. Safe to start a new run, or run -Mode Summarize if the funnel has rows."
} elseif ($proc) {
  Write-Output "STALLED MID-RUN - no completion marker and log is stale. Check for a dialog/lock before killing metatester64, then run -Mode Restore."
} else {
  Write-Output "IDLE - safe to start a new run."
}
