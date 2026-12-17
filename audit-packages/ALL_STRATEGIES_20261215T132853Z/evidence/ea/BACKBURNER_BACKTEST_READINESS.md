# BackBurner diagnostic preparation - 2026-12-15

## v1.01 diagnostic fix and verified cause
Latest rerun: `backtests/BACKBURNER_RUN_LATEST.txt`. Fresh compile has zero errors
and warnings. Tester H1 flags and lifecycle counters now explain exclusions.
M5 bars are consumed only after history and indicator reads succeed, allowing
transient data waits to retry within the bar. No entry thresholds were changed.
The same session evaluated 288 M5 bars and 24 H1 checks, with zero data waits,
zero qualifying contexts, zero armed setups and zero requests. Every evaluated
H1 failed breakout, EMA20>EMA50 and rising-EMA conditions. Thus zero trades on
this rerun is explained by the long-only strategy filters, not a submission error.
The retry fix did not affect this session because no data wait occurred.
Earlier execution/preparation notes below are retained as historical context.

## Execution update
The prepared one-day test has now completed. See `backtests/BACKBURNER_RUN_LATEST.txt`
for its report, journals and RESULTS.md. Confirmed 1:500, 651328 ticks, 288 bars,
reported 100% real ticks. Zero trades, USD0 profit, USD100 final balance.
No order request was logged; silent setup/guard exits prevent attribution of the
zero-trade cause. No strategy parameters changed; lifecycle remains DRAFT.
The preparation-only statements below describe the earlier preparation stage.

Current package: `backtests/BACKBURNER_LATEST.txt`.
Read its README for installed Expert/preset paths and manual MT5 steps.

- Fresh MetaEditor compile: **0 errors, 0 warnings**.
- Source/include unchanged; staged source and binary hashes verified.
- Input values match the previously reviewed BackBurner comparison preset.
- BTCUSD M5, 2026.12.11 to 2026.12.12, real ticks, visual mode, USD100,
  leverage `1:500`, fixed 0.1 lot, broker entry window 15:00-23:00.
- Intended NY window 08:00-16:00 assumes broker UTC+2 / NY UTC-5.
- Tester-only fixed volume, common cutoff close, InpAllowLive=false.
- No test launched; no database admission; lifecycle remains DRAFT.

Review observations: requires at least 250 H1/M5 bars. H1 context and M5 setup
state begin when the EA runs, rather than being replayed from warmup bars.
The strict long-only impulse/oversold/recovery sequence may not occur on this day.
Many skipped setups/guards are silent. Costs, historical specifications and
broker calculation readiness remain unresolved from the earlier diagnostics.
Do not interpret compilation or an eventual zero-trade result as validation.
