# Current project EA: backtest readiness review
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
