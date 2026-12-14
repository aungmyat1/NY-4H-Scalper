# BackBurner diagnostic preparation - 2026-12-15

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
