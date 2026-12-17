# Current NY4H wick-reclaim1.02

Owner-defined sequence: completed first NY00:00-04:00 range including wicks; M5 price/wick passes outside and re-enters; M5 close strictly inside confirms BUY after lower sweep or SELL after upper sweep. Same candle can trigger and confirm. Stop at least one trade tick beyond tracked extreme; TP2R from final stop. No H1 regime filter.

17 native non-trading deterministic checks passed. EA and current entrypoint compiled0 errors/0 warnings. These are rule checks, not a strategy performance backtest. No live/demo orders sent. Other project session/risk controls and limitations remain.

Open NY4H_RULE_REVIEW.html for current rules and NY4H_BUY_AND_SELL.html for historical illustrations.

## Remaining limitations
- UNVALIDATED user-supplied replacement; historical P12/legacy results do not validate this version.
- InpNyUtcOffsetHours is a server-to-NY shift, not a NY UTC offset; -7 assumes broker UTC+2 and NY UTC-5. No automatic DST handling.
- H1 range uses four completed bars with opens within the window; fractional-hour broker offsets are not validated.
- Equity halt resets its flag each NY day but remains measured from initial attach balance, not daily starting equity.
- Winner threshold uses accumulated exit-deal profit/swap/commission, not full-position net costs; entry charges/fees are not fully attributed.
- Filled count accepts PLACED without a nonzero deal and excludes DONE_PARTIAL. No explicit margin/OrderCheck or symbol filling-policy selection.
- Cutoff checks current NY hour; a gap across midnight can defer closing an old position. No tester-only initialization guard in supplied code.
- Final requested-volume risk is rechecked; fallback volume specifications and other previously documented engineering limitations remain unvalidated.
