<#
  Get_ScalpBT_Cohort.ps1

  Phase 1 of a Replay study: data readiness & cohort check, BEFORE any backtest.

  Inventories every Scalp_Scanner_Signals_*.csv across the terminal MQL5\Files and
  Common\Files (deduplicated by name, newest wins - same rule as -Mode Replay), then
  reports the signal mix by ny_date / symbol / status / source_tag / strategy.

  Use the output to:
    - confirm real multi-day history exists (vs only synthetic/archive rows)
    - pick exact -TestDate / -EndDate boundaries (yyyy-MM-dd)
    - decide whether to replay all rows or filter by -Symbol / -SourceTag / -Strategy
#>
param(
  [string]$TermFiles   = "$env:APPDATA\MetaQuotes\Terminal\9BB124B7D418C7FB69DF2865535BA9BF\MQL5\Files",
  [string]$CommonFiles = "$env:APPDATA\MetaQuotes\Terminal\Common\Files"
)

$files = @()
foreach ($dir in @($TermFiles, $CommonFiles)) {
  if (Test-Path -LiteralPath $dir) {
    $files += Get-ChildItem -LiteralPath $dir -Filter "*Scalp_Scanner_Signals_*.csv" -File -ErrorAction SilentlyContinue
  }
}

$uniqueFiles = $files | Group-Object Name | ForEach-Object {
  $_.Group | Sort-Object LastWriteTime -Descending | Select-Object -First 1
} | Sort-Object Name

if (-not $uniqueFiles -or $uniqueFiles.Count -eq 0) {
  Write-Output "No Scalp_Scanner_Signals_*.csv files found in Terminal or Common Files."
  return
}

Write-Output "=== Available Scanner CSV Files ==="
$uniqueFiles | Select-Object Name, Length, LastWriteTime, Directory | Format-Table -AutoSize

$allRows = New-Object System.Collections.Generic.List[psobject]
foreach ($f in $uniqueFiles) {
  $rows = Import-Csv -LiteralPath $f.FullName -ErrorAction SilentlyContinue
  foreach ($r in $rows) {
    if ([string]::IsNullOrWhiteSpace($r.symbol)) { continue }
    $nyDate = if (-not [string]::IsNullOrWhiteSpace($r.ny_date)) {
      $r.ny_date.Trim()
    } elseif (-not [string]::IsNullOrWhiteSpace($r.server_time)) {
      ($r.server_time.Trim().Split(' ')[0]) -replace '\.', '-'
    } else {
      "UNKNOWN"
    }

    $allRows.Add([pscustomobject]@{
      file       = $f.Name
      ny_date    = $nyDate
      symbol     = $r.symbol.Trim()
      source_tag = if ($r.source_tag) { $r.source_tag.Trim() } else { "" }
      strategy   = if ($r.strategy)   { $r.strategy.Trim() }   else { "" }
      status     = if ($r.status)     { $r.status.Trim() }     else { "" }
    })
  }
}

Write-Output "Total parsed signal rows: $($allRows.Count)"
if ($allRows.Count -gt 0) {
  Write-Output "`n=== Breakdown by ny_date, symbol, status, source_tag ==="
  $allRows |
    Group-Object ny_date, symbol, status, source_tag |
    Sort-Object Name |
    Select-Object Count, Name |
    Format-Table -AutoSize

  Write-Output "=== Breakdown by symbol & strategy ==="
  $allRows |
    Group-Object symbol, strategy |
    Sort-Object Count -Descending |
    Select-Object Count, Name |
    Format-Table -AutoSize

  Write-Output "=== Readiness verdict ==="
  $dates = @($allRows | Select-Object -ExpandProperty ny_date -Unique | Sort-Object)
  # Archive files (15-col) carry no source_tag, so detect them by filename.
  $realRows = @($allRows | Where-Object { $_.file -notlike "archive_*" }).Count
  Write-Output ("ny_date range : {0} .. {1} ({2} distinct day(s))" -f $dates[0], $dates[-1], $dates.Count)
  Write-Output ("real rows     : {0}  |  archive rows: {1}" -f $realRows, ($allRows.Count - $realRows))
  foreach ($s in @($allRows | Select-Object -ExpandProperty symbol -Unique | Sort-Object)) {
    $n = @($allRows | Where-Object { $_.symbol -eq $s }).Count
    Write-Output ("  {0,-12} {1} row(s)" -f $s, $n)
  }
  if ($dates.Count -lt 3) {
    Write-Output "SPARSE - fewer than 3 distinct days; not enough for an expectancy study."
  }
}
