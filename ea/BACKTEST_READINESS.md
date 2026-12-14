# Current project EA: backtest readiness review
## Executed short diagnostic — 2026-12-15 (Asia/Rangoon)
See `backtests/SHORT_RUN_LATEST.txt` for report, journals and `RESULTS.md`.
NY4H BTCUSD M5 on 2026.12.11 completed on build 6410 with 651,328 ticks,
288 bars, 100% real ticks reported, USD100 deposit and confirmed leverage 1:500.
One 0.1-lot buy closed at the session cutoff: net +USD26.60, balance USD126.60.
Maximum equity drawdown: USD56.06 (31.43%). This is one diagnostic session.
The independent portable terminal ran without visual mode; no chart inspection
was performed. Its first attempt generated zero bars and is excluded from results.
Current broker probe reported tick size 0.01, tick value zero, zero calculated
profit and failed margin calculations (4758). This does not resolve broker pricing
reliability; prior zero observations remain preserved. Research admission is pending.
Preparation scripts now use MT5 ratio-formatted leverage (`1:500`), confirmed
by the successful tester journal. Prior immutable packages are unchanged.

## Fresh short diagnostic preparation — 2026-12-14
See `backtests/SHORT_LATEST.txt` for the new isolated NY4H package and its README.
The current EA and read-only `ea/BrokerSpecProbe.mq5` freshly compiled with
0 errors and 0 warnings. Installed preset: BTCUSD M5, 2026.12.11–2026.12.12,
real ticks, visual mode, USD100, requested leverage 1:500, fixed 0.1 lot,
manual NY shift -7, entry window 15:00–23:00 broker time.
No backtest has run. Raw zero tick size and monetary units remain unresolved;
the probe captures explicit calculation inputs/results without submitting orders.
The prior fallback is an assumption, not verified broker tick-size evidence.
Opportunity/session rules remain provisional. This is a diagnostic variant only.
Earlier review evidence below is retained as historical context.

Date: 2026-12-14
Source: ea/NY_4H_Range_5M_Reentry_EA.mq5
Source SHA256: 07560536B483CFEBE22DEE60CF02538740B64399BBB00B34541387049AE2F8CB
Shared tester adapter: ea/BacktestControls.mqh
Adapter SHA256: 5D41BEC76F05C28C846363F059D1BE7511E727A4BE9FD94A301C5946E0B31EC9
Prepared package: the path in backtests/LATEST.txt
Full review: backtests/READINESS_REPORT.md

## Verified
MetaEditor: 0 errors, 0 warnings.
Installed source hash equals project source hash.
Only standard Trade/Trade.mqh dependency; built-in M5 ATR; no custom indicator,
DLL, WebRequest or external data-file dependency found in this source.
Original project source archived in ea/originals and unchanged.
No tester run has been performed. Runtime and performance are NOT validated.

## Fixed in this review
1. Time conversion no longer assumes the broker follows the US DST schedule.
   The broker server-to-UTC offset is derived from TimeCurrent() - TimeGMT(),
   rounded to 15 minutes and clamped; the configured winter offset is only a
   fallback. NY local time is then derived from the true UTC instant.
2. The 4-hour range now requires complete 00:00-04:00 NY coverage (48 M5 bars
   starting at 00:00 NY) before locking. Incomplete coverage is logged and not
   locked, instead of locking on any bars found in the window.
3. Order confirmation now requires a DONE/PLACED retcode and a nonzero deal
   ticket before the daily trade count increments. A rejected request no longer
   consumes the daily allowance.
4. Lot precision follows the symbol volume step instead of a fixed 2 decimals.
5. Tick size/value fall back to point and contract-size-derived value when the
   broker reports zero (observed on VTMarkets BTCUSD).

## To run an initial diagnostic test
Use the prepared package in backtests/LATEST.txt. Do not attach the EA to a
live chart. Use M5: OnTick silently returns for any other timeframe.
Set InpDryRun=false in Strategy Tester inputs for simulated order placement.
Use Every tick based on real ticks where broker history is available.
Verify the NY 00:00-04:00 range visually and inspect tester order rejections.
Begin testing with history available before the first measured NY session.

## Findings still affecting result reliability
1. The opportunity window and exact session cutoff are UNKNOWN in the recorded
   source. The EA's 04:00-22:00 NY signal-bar window is an implementation choice,
   not a frozen source rule. This is a specification gap, not a code defect.
2. Wide-breakout structural stop substitution is unfrozen; the ATR/swing
   fallback is an interpretation of the source description.
3. Stops/targets are rounded to digits, not explicitly to trade tick size.
   No explicit stop-distance, filling-policy or margin preflight is performed.
   Broker validation may reject orders; inspect the journal.
4. When calculated risk volume is below minimum, the EA substitutes a fixed lot
   and clamps it to broker minimum; actual risk may exceed InpRiskPercent.

Conclusion: compiled and prepared for a diagnostic backtest; not runtime
validated and not validated for trustworthy performance measurement. Resolve or
validate the above against the chosen broker/symbol before relying on results.
