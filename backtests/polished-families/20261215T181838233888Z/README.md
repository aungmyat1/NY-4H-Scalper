# Polished families: execution-fix development diagnostic

These are separate simulations, not a combined portfolio. BTCUSD M5, broker dates Nov30-Dec11 inclusive, 10000USD, 0.25% dynamic equity risk, leverage1:500,100% real ticks. Dates were already used in development, so this is not unseen validation. No parameter optimization or delay simulation was configured.

The first batch at ../20261215T181453050429Z had zero trades because a successful OrderCheck code0 was incorrectly rejected. Preserve it as implementation-defect evidence, not a strategy performance baseline. The EXECFIX batch accepts successful OrderCheck code0, retains all strategy/risk parameters and logs fee/exit reason additionally. Reference: https://www.mql5.com/en/docs/trading/ordercheck

H4 range remains NY00:00-04:00; the owner has not selected an alternative. H1 trend agreement, closed M5 wick/reclaim, ATR/spread stop, actual-fill2R. Pivot follows previous broker-D1, H1 direction, rejection/retest, expiry3bars,1.5R minimum,60minute/16NY exits; exclude09:30-10:35.

Read AUDITED_COMPARISON.json and FIRST_TRADES.json; use H4_CHART.html and PIVOT_CHART.html for real event/candle alignment. The frozen source contract describes launch-time candidate status, not post-run results. Native reports are authoritative for terminal metrics; event deal costs reconcile with them. Source/protocol/binary/preset/config hashes were captured before launch. Authentication caches are excluded from this package.

Post-fill guards operate after exposure already exists. Guard exits remain real executed trades in results and can incur losses. Estimated initial stop risk is not a guarantee against slippage or broker fees. Exact-fill2R is tick-quantized. CSV accounting is joined by position identifier regardless of callback ordering; the original unjoined pivot summary is retained separately. Closed trade MAE/MFE tick export, restart recovery, rejected modification and partial-fill scenarios are not comprehensively validated by this batch. Live costs/latency remain unmeasured. No strategy is admitted to active trading and no active database entry is replaced.

After reviewing outcomes, describe ONE proposed change in plain language with an evidence-based hypothesis and a relevant source concept; freeze it separately, compare on matched inputs, then reserve unused dates for validation. Source concepts do not justify optimizing toward a positive number on this development window.
