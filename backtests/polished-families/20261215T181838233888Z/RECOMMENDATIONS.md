# Result review before any strategy change

No entry/exit filter was tuned after seeing these outcomes. A shared implementation defect was corrected in a separately identified execution-fix batch; the original blocked batch remains in defect-evidence.

## H4 range reclaim

8trades,5wins/3losses,+121.54USD,PF2.68,maximum equity DD0.68%. BUY:5 trades,-11.01USD; SELL:3 trades,+132.55USD. Seven fills reclaimed in the same candle and one on the following candle. A three-bar expiry would not distinguish these filled examples. Do not ban buys from five observations or infer a durable short-side edge from three winners. Preserve this baseline and expand validation to an unused, verified historical window before rule tuning. The alternative range is still awaiting the owner's model selection.

## Pivot pullback/continuation

12trades,4wins/8losses,-10.94USD,PF0.91,maximum equity DD0.95%. Retest:7trades,-80.58USD. Rejection:5trades,+69.64USD,including one+76.50USD trade; excluding that single winner the remaining rejection trades total-6.86USD. These partitions share a stateful policy and are not standalone rejection-only/retest-only simulations.

Near approach:8trades,+19.33USD; actual contact:4trades,-30.27USD. This sample does not justify implementing touch-only as an assumed improvement. None of the12 trades exited at pivot TP:4SL and8EA exits. Review the time-limit/cutoff exits and target distances before changing the contact gate. Large offered R multiples do not imply those pivots are reachable inside60minutes.

Source basis: https://www.babypips.com/learn/forex/playing-the-breaks-with-pivot-points describes retests and next-pivot targets. It does not establish our60minute holding cap,0.5ATR tolerance or3bar expiry as optimal. https://www.babypips.com/learn/forex/range-trading-with-pivot-points describes sideways bounce contexts; our H1-aligned pullback is an adaptation. H4 third-party interpretation at https://note.com/parpurin/n/n421142bac6f7?hl=en differs from the owner's wick/reclaim rule and cannot validate our variant's performance.

Suggested next hypothesis, requiring a plain-language description and a new frozen experiment before running: vary only the pivot60minute time-stop while retaining the16NY cutoff, entry rules and next-pivot target; compare full-policy state paths, not post-hoc selected trades. First inspect each of the8EA exits to establish whether the time-stop is the material cause. No such change or further test has been applied.

Actual-fill guards triggered zero closure events in this batch. This does not validate failure recovery, partial fills, restart recovery or live latency/fees. No tick MAE/MFE export is supplied by this candidate layer.
