$ErrorActionPreference = 'Stop'
# Execute the shared production policy expressions with .NET doubles.
# This tests arithmetic invariants, not MT5 order handling or terminal state.
$header = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'MST2_Policy.mqh') -Raw
$start = $header.IndexOf('// Stops round')
$end = $header.IndexOf('#ifndef __cplusplus', $start)
$body = $header.Substring($start, $end-$start)
$body = $body -replace '\bceil\(', 'System.Math.Ceiling('
$body = $body -replace '\bfloor\(', 'System.Math.Floor('
$body = $body -replace '(?m)^(double|bool|int) (MST2\w+\()', 'public static $1 $2'
Add-Type -TypeDefinition ("public static class MST2Policy {`n"+$body+"`n}")
$script:checks = 0
function Check([bool]$condition,[string]$message) {
    $script:checks++
    if (!$condition) { throw "Policy invariant failed: $message" }
}
foreach($tick in @(0.00001,0.01,0.05,0.25,1.0)) {
    foreach($side in @(1,-1)) {
        for($i=1;$i -le 250;$i++) {
            $price = 100.0+$i*0.0137
            $stop = [MST2Policy]::MST2StopRound($side,$price,$tick)
            $target = [MST2Policy]::MST2TargetRound($side,$price,$tick)
            $trail = [MST2Policy]::MST2TrailRound($side,$price,$tick)
            Check (($stop-$price)*$side -ge -1e-8) 'stop rounding must not widen cash risk'
            Check (($target-$price)*$side -ge -1e-8) 'target rounds away from entry'
            Check (($trail-$price)*$side -le 1e-8) 'trail rounds away from executable quote'
            Check ([Math]::Abs($stop/$tick-[Math]::Round($stop/$tick)) -lt 1e-6) 'stop tick alignment'
            Check ([Math]::Abs($stop-$price) -lt $tick+1e-8) 'rounding bounded by one tick'
        }
    }
}
Check (![MST2Policy]::MST2StopValid(1,99,100,101,1)) 'buy boundary equality rejects'
Check ([MST2Policy]::MST2StopValid(1,98.9,100,101,1)) 'buy valid clearance'
Check (![MST2Policy]::MST2StopValid(-1,102,100,101,1)) 'sell boundary equality rejects'
Check ([MST2Policy]::MST2StopValid(-1,102.1,100,101,1)) 'sell valid clearance'
Check (![MST2Policy]::MST2StopValid(1,98,101,100,1)) 'crossed quotes reject'
Check (![MST2Policy]::MST2Tightens(1,99,98,0)) 'buy cannot loosen'
Check (![MST2Policy]::MST2Tightens(-1,101,102,0)) 'sell cannot loosen'
Check (![MST2Policy]::MST2Tightens(0,0,100,0)) 'invalid side rejects'
Check ([MST2Policy]::MST2Count($true,$true,0) -eq 1) 'first distinct quote'
Check ([MST2Policy]::MST2Count($true,$false,1) -eq 1) 'repeated quote cannot confirm'
Check ([MST2Policy]::MST2Count($true,$true,1) -eq 2) 'second distinct quote confirms'
Check ([MST2Policy]::MST2Count($false,$true,1) -eq 0) 'retracement resets consecutive count'
Check ([MST2Policy]::MST2Count($false,$false,1) -eq 0) 'same-millisecond retracement also resets count'
Check ([Math]::Abs([MST2Policy]::MST2OneR(-1,47190.14,47290.04)-47090.24) -lt 1e-7) 'sell original 1R'
Check ([Math]::Abs([MST2Policy]::MST2OneR(1,47176.03,47076.05)-47276.01) -lt 1e-7) 'buy original 1R'
Check ([MST2Policy]::MST2OneR(1,100,101) -eq 0) 'buy profitable SL cannot invent original R'
Check ([MST2Policy]::MST2OneR(-1,100,99) -eq 0) 'sell profitable SL cannot invent original R'
Check ([MST2Policy]::MST2OneR(1,100,0) -eq 0) 'missing SL rejects 1R fallback'
Check ([Math]::Abs([MST2Policy]::MST2TargetCash(9.99,2)-11.99) -lt 1e-9) 'cash extra is per position'
Check ([MST2Policy]::MST2TargetCash(10,0) -eq 10) 'zero extra retains 1R'
Check ([MST2Policy]::MST2TargetCash(10,-2) -eq 0) 'negative extra rejects'
Check ([MST2Policy]::MST2TargetCash(0,2) -eq 0) 'unknown risk cannot invent cash target'
Write-Output "PASS: $script:checks policy invariant checks (.NET harness; not an MT5 runtime test)."
