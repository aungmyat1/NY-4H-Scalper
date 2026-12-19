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
# Spread overlay: cash cap must bind identically across differing tick economics.
# Cash for a price offset = (price/tickSize)*tickValue*volume.
# EURUSD-VIP: tick 0.00001, tickValue $1.00/lot. 0.6 pip = 0.00006 price.
Check ([Math]::Abs([MST2Policy]::MST2SpreadOverlayPrice(0.00006,0.00001,1.0,0.01,1.50)-0.00006) -lt 1e-12) 'FX micro spread below cap passes through'
# XAUUSD-VIP: tick 0.01, tickValue $1.00/lot. $0.60 spread = 0.60 price.
Check ([Math]::Abs([MST2Policy]::MST2SpreadOverlayPrice(0.60,0.01,1.0,0.01,1.50)-0.60) -lt 1e-12) 'gold micro spread below cap passes through'
# Cap binds: $300 spread cash against a $1.50 cap yields exactly $1.50 of offset.
Check ([Math]::Abs([MST2Policy]::MST2SpreadOverlayPrice(3.00,0.01,1.0,1.0,1.50)-0.015) -lt 1e-12) 'cash cap binds and scales price offset'
# The real invariant: two symbols with 10x different price offsets both cap to
# the same cash friction, which a raw-point cap could never achieve.
$fxOffset = [MST2Policy]::MST2SpreadOverlayPrice(0.00100,0.00001,1.0,1.0,1.50)
$auOffset = [MST2Policy]::MST2SpreadOverlayPrice(10.00,0.01,1.0,1.0,1.50)
$fxCash = $fxOffset/0.00001*1.0*1.0
$auCash = $auOffset/0.01*1.0*1.0
Check ([Math]::Abs($fxCash-1.50) -lt 1e-9) 'FX capped overlay equals cap in cash'
Check ([Math]::Abs($auCash-1.50) -lt 1e-9) 'gold capped overlay equals cap in cash'
Check ([Math]::Abs($fxOffset-$auOffset) -gt 1e-6) 'equal cash cap yields unequal price offsets'
Check ([MST2Policy]::MST2SpreadOverlayPrice(0.60,0.01,1.0,1.0,0.0) -eq 0) 'zero cap suppresses overlay'
Check ([MST2Policy]::MST2SpreadOverlayPrice(-1,0.01,1.0,1.0,1.5) -eq 0) 'negative spread rejects'
Check ([MST2Policy]::MST2SpreadOverlayPrice(0.60,0,1.0,1.0,1.5) -eq 0) 'zero tick size rejects'
Check ([MST2Policy]::MST2SpreadOverlayPrice(0.60,0.01,0,1.0,1.5) -eq 0) 'zero tick value rejects'
Check ([MST2Policy]::MST2SpreadOverlayPrice(0.60,0.01,1.0,0,1.5) -eq 0) 'zero volume rejects'
Check ([MST2Policy]::MST2SpreadOverlayPrice(0.60,0.01,1.0,1.0,-1) -eq 0) 'negative cap rejects'
Write-Output "PASS: $script:checks policy invariant checks (.NET harness; not an MT5 runtime test)."
