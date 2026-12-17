# Two scalping families ? v1.00 candidate contract

Status: IMPLEMENTED CANDIDATES; initial execution-fix development diagnostics completed. No holdout validation or active admission. Earlier research results do not represent these candidates. Existing active database and legacy EAs are unchanged. Defaults refuse attachment outside Strategy Tester.

## Plain-language rules

### Family 1: H4 range reclaim, H1 direction, M5 execution
Mark the highest and lowest wicks of the four completed hourly candles from 00:00 to 04:00 New York. Trade weekdays 04:00?16:00. A completed H1 close above a rising EMA50 allows buys; a close below a falling EMA50 allows sells. Neutral/conflicting conditions block entries.

A lower-boundary wick followed by an M5 close strictly inside confirms a buy; an upper-boundary wick followed by an interior close confirms a sell. One candle may do both the sweep and reclaim. Boundary equality is not an interior close. Track the extreme through confirmation. A candle sweeping both bounds cancels the setup. A later opposite-side excursion replaces the old sweep. No fast-reclaim expiry is imposed in this family. Bars opening before 04:00 cannot create entries.

Enter after the confirmation closes. Stop beyond the sweep extreme plus max(one trade tick, 0.3 ? completed M5 ATR + current spread). Attach a protective planned stop/target to the request. After execution, recompute TP from the actual volume-weighted position fill and unchanged SL; round TP away from entry to provide at least 2R, with less than one tick excess. If modifying TP fails, request closure and retry. No software can guarantee modification/closure during market outages or gaps. Exit at the first tick at/after 16:00; if no cutoff tick exists, close on the next available tick, including a new day.

Example BUY: range 100000?101000; bullish H1; M5 low 99900 and close 100050 confirms. Example SELL: bearish H1; M5 high 101100 and close 100950 confirms. These numbers illustrate rules, not real trades.

### Family 2: pivot rejection and breakout-retest
Calculate unrounded PP, S1, S2, R1, R2 from the previous completed broker D1 candle. Refresh when its timestamp changes, clearing pending retests. PP=(H+L+C)/3; R1=2PP?L; S1=2PP?H; R2=PP+(H?L); S2=PP?(H?L).

Trade weekdays 08:00?16:00 NY; block 09:30?10:35. The completed signal bar must also open inside an allowed interval. Thus the first post-exclusion confirmation candle opens at 10:35 and closes at 10:40. Same H1 EMA50 directional gate as Family 1.

Breakout: previous M5 close on/before a pivot and current close strictly through it in H1 direction. Choose the crossed level nearest the current close if several cross. This arms a retest, never an immediate entry. A later directional M5 candle must return within 0.5 ATR of the pivot and close on the breakout side. Only the three subsequent M5 candles qualify. Cancel on direction change/neutral, a close at/across the pivot, blocked hours, broker D1 refresh, or NY day change. Track the breakout and subsequent-bar extreme. A valid retest is checked first; a new true cross can otherwise replace an existing arm.

Rejection: previous M5 close already above support (BUY) or below resistance (SELL); current wick is within 0.5 ATR of that level and the candle closes on that same side with a directional body. Touch/penetration is not mandatory: near approaches qualify. Choose the closest wick-to-level candidate. True cross has priority over rejection so a candle cannot take both paths. No rejection while a retest remains armed.

BUY example: bullish H1, previous close below R1, current close above R1 arms; a later bullish retest closing above R1 confirms. SELL example: bearish H1, previous close below PP, M5 tests PP and closes bearish below it, confirming a rejection.

Stop beyond both pivot and tracked extreme with the shared buffer. Target the nearest pivot ahead of the current request quote; skip if none or tick-rounded target offers under 1.5R. Close at 60 minutes from actual POSITION_TIME or NY16 cutoff, whichever occurs first. No partials, breakeven or trailing.

## Shared admission/accounting

- Risk 0.25% of current account equity, estimated using OrderCalcProfit in ACCOUNT CURRENCY. USD35 minimum-volume exposure cap presumes a USD account; candidates reject non-USD accounts.
- Use broker minimum/step/max volume; round volume down and check final volume risk again. Never substitute an oversized minimum lot. Risk is estimated stop exposure, excluding unpredictable execution gaps and future fees.
- Spread must not exceed 15% of request-to-SL distance. Round SL outward to trade tick; TP toward entry to avoid overstating offered reward. OrderCalcMargin and OrderCheck precede submission; choose symbol-supported filling.
- Maximum three confirmed entry orders per NY day, counting distinct order IDs with executed entry deals (partial executions of one order count once). Daily history is rebuilt each evaluation. One owned position per symbol/magic. Separate family instances can each hold a position on hedging accounts; netting accounts are rejected to avoid shared-symbol position merging.
- Equity halt: latch at 2% below NY day-start observed equity; blocks new entries, does not force an immediate liquidation. Snapshot at the first available tick of a continuously observed new NY day, including floating equity. No winner halt in this baseline.
- Snapshot/halt persist across terminal restarts outside tester, scoped by account/magic/symbol/day. A first attach after the first minute without a saved snapshot fails closed until the next NY day. Initial midnight snapshots are first-observed-tick equity, not an invented exact-midnight valuation. Tester runs never reuse other runs' global snapshots.
- On restart, positions retain time exits and daily fill history; pending sweep/retest states restart empty. Tick-perfect restart equivalence for pending signals is not claimed.
- Server-to-NY offset is explicit (default ?7 winter). No automatic DST: split windows or supply a verified offset schedule before tests spanning offset changes.
- Journal audit records confirmations, selected rejection reasons, request result codes and actual executed deals/costs. This is initial execution telemetry, not the previous complete MAE/MFE export harness. Some data-unavailable paths do not emit a separate rejection record.

## Polished baseline additions

The machine-readable H4_MANIFEST.json and PIVOT_MANIFEST.json plus .set files freeze the defaults. This is an adapted project strategy, not a reproduction of the source publisher's EA.

H4: log trigger time, bars-to-reclaim (0 means same candle), pre-confirmation extreme (0 means no prior bar), extreme including confirmation, boundary, both H4 range lines, buffer and final SL. No expiry was added.

Pivot: parameterize retest bars (3), minimum R:R (1.5), maximum hold (60 minutes), exclusion window (true). Contact type is TOUCH_OR_SWEEP when low<=pivot<=high; otherwise eligible near approaches are NEAR_APPROACH_WITHIN_ATR. Both remain admitted by default; InpTouchOnly enables a separately labelled future experiment. Rejection still requires the relevant wick within 0.5ATR, so a deep sweep outside tolerance does not qualify.

The breakout-bar extreme and post-breakout retest-sequence extreme are now distinct. Default SL retains the wider combined geometry. InpUseRetestSwingStop enables the alternative excluding the breakout bar; changing it defines a separate experiment, not an automatic improvement.

Post-fill pivot R:R uses actual average entry and actual unchanged SL against the original pivot target. Under 1.5R requests closure; no farther target is substituted. Actual cash stop risk over the request budget also requests closure. These are already-filled violations, never pre-fill rejections. Close failures are retried on subsequent ticks; realized losses may exceed planned risk. A restart cannot recover the original request-budget snapshot and this limit is logged/documented rather than invented. Partial fills recompute average-entry accounting when position volume changes; native behavior remains untested.

UTF-8 CSV logs are written inside MT5's active tester-agent MQL5/Files directory. Each executed deal has a separate audit row; SIGNAL, PLANNED_ORDER and ACTUAL_FILL_ACCOUNTING events expose chart context. Import these CSVs into RULE_REVIEW.html. It includes saved historical candles and no colored risk zones. With no imported events, it shows price context only, not fabricated fills. Matching historical timestamps are required; a different backtest window needs its matching candle export.

## Validation and next step

Compilation is required with zero errors/warnings. No terminal/tester is launched by compilation. Native broker execution, partial fills, post-fill 2R adjustment/violation closure behavior, restart scenarios and historical performance remain unvalidated. Review these written rules before any isolated backtest; describe the exact symbol/date/capital/offset first. Do not interpret existing result tables as tests of this baseline.

## Execution correction recorded December 16, 2026

The initial native test exposed an implementation defect: a successful OrderCheck returned code 0, while the helper required TRADE_RETCODE_DONE. That blocked otherwise admissible requests. Corrected policy requires OrderCheck=true and retcode either 0 or TRADE_RETCODE_DONE. Submission and executed deals remain separately verified. This is an execution correction, not a strategy filter change. The original zero-fill batch is preserved separately as defect evidence. A separately identified EXECFIX diagnostic uses unchanged rules and risk settings.

Latest native batch: backtests/polished-families/20261215T181838233888Z. H4:8 trades,+121.54USD,PF2.68. Pivot:12 trades,-10.94USD,PF0.91. These are small development samples, not proven strategy edges. Native execution-fix, frozen-source and initial defect evidence are separate.
