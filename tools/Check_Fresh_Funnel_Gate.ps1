[CmdletBinding()]
param(
  [string]$TerminalFilesDir='C:\Users\aungp\AppData\Roaming\MetaQuotes\Terminal\9BB124B7D418C7FB69DF2865535BA9BF\MQL5\Files',
  [string]$CommonFilesDir='C:\Users\aungp\AppData\Roaming\MetaQuotes\Terminal\Common\Files',
  [string]$ArchiveDir='E:\4NY Sclap\backtests\scalp-autotentry\common_files_archive',
  [datetime]$Since=(Get-Date).AddHours(-6),
  [switch]$ArchiveCommonStrays,
  [string]$ProducerRegistry='Signal_Producers.csv',
  [string[]]$Basket=@('EURUSD-VIP','GBPUSD-VIP','USDJPY-VIP','USDCHF-VIP','XAUUSD-VIP','BTCUSD','ETHUSD')
)
$ErrorActionPreference='Stop'

$strays=@(Get-ChildItem -LiteralPath $CommonFilesDir -Filter 'Scalp_Scanner_Signals*' -ErrorAction SilentlyContinue)
if($strays.Count -and $ArchiveCommonStrays){
  New-Item -ItemType Directory -Path $ArchiveDir -Force | Out-Null
  foreach($f in $strays){
    $dest=Join-Path $ArchiveDir $f.Name
    if(Test-Path -LiteralPath $dest){$dest=Join-Path $ArchiveDir ((Get-Date -Format 'yyyyMMdd_HHmmss')+'_'+$f.Name)}
    Move-Item -LiteralPath $f.FullName -Destination $dest
  }
  $strays=@(Get-ChildItem -LiteralPath $CommonFilesDir -Filter 'Scalp_Scanner_Signals*' -ErrorAction SilentlyContinue)
}
Write-Host "Common\\Files stray scanner files: $($strays.Count)"

$summary=foreach($sym in $Basket){
  [pscustomobject]@{Symbol=$sym;FreshCsvRows=0;EXECUTED=0;SIZE_REJECTED=0;SYMBOL_UNAVAILABLE=0;STALE=0;Err10016=0;OrderFailed=0;Gate='NO-DATA'}
}
$registryPath=Join-Path $TerminalFilesDir $ProducerRegistry
$busV2=Test-Path -LiteralPath $registryPath
$latest=@()
if($busV2){
  foreach($producer in (Import-Csv -LiteralPath $registryPath | Where-Object {$_.enabled -eq '1'})){
    $latest+=@(Get-ChildItem -LiteralPath $TerminalFilesDir -Filter $producer.file_pattern -File -ErrorAction SilentlyContinue | Sort-Object Name -Descending | Select-Object -First 2)
  }
  Write-Host 'Signal Bus v2 registry detected. -Since must use broker server wall time.'
} else {
  $latest=@(Get-ChildItem -LiteralPath $TerminalFilesDir -Filter 'Scalp_Scanner_Signals_*.csv' -File -ErrorAction SilentlyContinue | Sort-Object Name -Descending | Select-Object -First 2)
}
$seen=New-Object 'System.Collections.Generic.HashSet[string]'
foreach($file in $latest){
  foreach($row in (Import-Csv -LiteralPath $file.FullName)){
    if($busV2){
      if($row.schema_ver -ne '2' -or !$row.signal_id -or !$seen.Add([string]$row.signal_id)){continue}
      $signalTime=[string]$row.event_time
    } else { $signalTime=[string]$row.server_time }
    $idx=[array]::IndexOf($Basket,[string]$row.symbol)
    $rowStamp=[datetime]::MinValue
    if($idx -ge 0 -and [datetime]::TryParse($signalTime,[ref]$rowStamp) -and $rowStamp -ge $Since){$summary[$idx].FreshCsvRows++}
  }
}

$funnel=Join-Path $TerminalFilesDir 'Scalp_AutoEntry_Funnel.csv'
if(Test-Path -LiteralPath $funnel){
  foreach($row in (Import-Csv -LiteralPath $funnel)){
    $stamp=[datetime]::MinValue
    if(![datetime]::TryParse($row.eval_server_time,[ref]$stamp) -or $stamp -lt $Since){continue}
    $idx=[array]::IndexOf($Basket,[string]$row.symbol); if($idx -lt 0){continue}
    $out=[string]$row.outcome
    if($out -match '^EXECUTED(?:\s|$)'){$summary[$idx].EXECUTED++}
    if($out -match 'SIZE_REJECTED'){$summary[$idx].SIZE_REJECTED++}
    if($out -match 'SYMBOL_UNAVAILABLE'){$summary[$idx].SYMBOL_UNAVAILABLE++}
    if($out -match '^STALE'){$summary[$idx].STALE++}
    if($out -match '10016|INVALID_STOPS'){$summary[$idx].Err10016++}
    if($out -match '^ORDER_FAILED'){$summary[$idx].OrderFailed++}
  }
}
foreach($s in $summary){
  if($s.SYMBOL_UNAVAILABLE -or $s.Err10016 -or $s.OrderFailed){$s.Gate='NO-GO (ERR)'}
  elseif($s.FreshCsvRows -eq 0){$s.Gate='NO-DATA'}
  elseif($s.STALE){$s.Gate='HOLD (STALE)'}
  elseif($s.EXECUTED){$s.Gate='PASS (EXEC)'}
  elseif($s.SIZE_REJECTED){$s.Gate='REVIEW (SIZE)'}
  else{$s.Gate='HOLD (SHADOW)'}
}
$summary | Format-Table -AutoSize
$block=($strays.Count -gt 0) -or (@($summary|Where-Object {$_.Gate -notin @('PASS (EXEC)','REVIEW (SIZE)')}).Count -gt 0)
if($block){Write-Host 'OVERALL GATE: NO-GO (keep InpAllowAutoTrading=false)' -ForegroundColor Red; exit 2}
Write-Host 'OVERALL GATE: REVIEW/PASS - verify quotes and terminal permissions before arming' -ForegroundColor Cyan
