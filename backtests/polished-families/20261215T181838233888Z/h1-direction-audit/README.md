# Native H1 direction correctness audit

PASS: all100 H4 signals match the frozen rule.70blocked by H1 direction;30allowed by H1 direction. The30 recorded pivot confirmations also agree.130native evaluation timestamps checked, with zero decision mismatches. No trades were placed by this diagnostic; native report confirms0trades and8242129ticks.

## Exact rule checked

BUY requires the latest completed H1 close above its EMA50 and that EMA50 above the preceding completed H1 EMA50. SELL is the mirror. The forming H1 candle is excluded. Native series indexing was cross-checked against an ordinary array's physical order, and EMA50 recurrence was verified numerically.

## Concrete examples (NY time)

Nov30 at04:20: use H1 candle03:00-04:00. Close59549.20 < EMA59818.02374192, and EMA fell from59828.99613955. Therefore bearish: a lower-range BUY reclaim is correctly blocked.

Dec1 at09:40: use H1 candle08:00-09:00. Close60646.40 > EMA59966.87218518, and EMA rose from59939.13635600. Therefore bullish: BUY direction correctly passes. Other risk/position/session admission remains separate.

## Important interpretation

This is directional agreement, not an independent strength or sideways-market detector. For EMA50, E1=(2/51)*C1+(49/51)*E2. Thus close-above-EMA and a rising one-bar EMA are mathematically redundant apart from floating-point/equality edge cases; below/falling is analogous. Do not claim these are two independent confirmations or that they guarantee higher-high/higher-low structure or strong momentum.

The audit proves implementation agreement on these recorded evaluations, not the profitability of the filter. It does not establish that blocked setups would lose. Pivot scope covers its30recorded confirmations, not every discarded pivot candidate or every intra-hour bias transition. H4 raw reclaim decisions are covered in full for this batch. No strategy code, risk settings, entries or historical trading results were changed.

Official semantics: https://www.mql5.com/en/docs/series/copybuffer and https://www.mql5.com/en/docs/array/arraysetasseries . Shift0 is forming/current; shift1 is completed. CopyBuffer physical ordering and series-index ordering are separately handled in the diagnostic.
