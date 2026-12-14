# BTCUSD single-session comparison preparation

Settings: comparison_settings.json.
Latest package: open the path in LATEST.txt.

Selected session: Friday 11 December 2026, 08:00-16:00 New York.
Equivalent winter broker window: 15:00-23:00 VTMarkets server time (UTC+2).
Source: https://www.vtmarkets.com/en-asia/notification/v2026102701/
The date was selected before running or inspecting strategy profitability.

Account simulation: USD100, requested leverage1:500, fixed0.1lot, M5, broker real ticks.
This is one common session with all valid trades under each EA's own constraints,
not a restriction to one trade. The NY4H reference range is still prepared earlier.
It is not the opportunity window.

## Current status
- NY4H: compiled, installed, preset/config prepared; diagnostic only, known issues remain.
- Pivot EMA RSI v1.48: imported into project, compiled, installed, preset/config prepared.
- BTCUSD Scalp Bias v3.00: local terminal baseline, compiled and prepared.
- TCG BackBurner BTC M5: externally sourced named-trader concept, independent
  project research EA, compiled and prepared as a fourth active candidate.
- FXA EMA pullback: PARKED and excluded from active packages; history retained.

## What was changed
Original NY4H, Pivot and BTC Scalp Bias sources are archived in ea/originals.
BacktestControls.mqh adds an explicit MQL_TESTER-only fixed-volume and entry-window
profile. InpBTEnable defaults FALSE. Outside the tester all controls are inactive.
The source hashes and dependency are stored in the database before compilation.
Original terminal EAs were not overwritten.

Prepared presets enable the profile, request0.1lot, cancel pending orders outside
the shared entry window and close matching positions at session end.
Each EA's native signal rules and other default management are retained:
- BTC Scalp Bias: market sweep/reclaim entries; native 2% broker-day entry-loss gate retained.
- NY4H: dry-run OFF for tester; manual NY/server shift-7 for this winter day.
- Pivot: execution timeframeM5; chart/manual management excluded.
  Its LIMIT entries, D1 dead-zone filter, partial/BE/trailing and500-point buffer
  remain enabled/default as in source. Do not call this an optimized configuration.

A shared cutoff is an explicit comparison variant: native hold durations can differ.
Fixed0.1lot does not equalize risk: different stop distances create different losses.
Leverage500 is requested in the tester; BTC instrument-specific margin can differ.
An invalid volume/margin request is rejected, never silently replaced.
No daily-loss cap is imposed by the comparison adapter.

## Run in the existing terminal
Open the latest package README for exact installed Expert and preset paths.
Use Ctrl+R, BTCUSD/M5, 2026.12.11 to 2026.12.12,
deposit100 USD, leverage1:500, Every tick based on real ticks.
Select the staged Expert under ExternalStrategies/ProjectDatabase.
Load that EA's installed ProjectDB preset. Verify the requested tester settings.
Run one EA at a time, then save report, tester journal and actual inputs.
No terminal was stopped/restarted and no test has been launched by preparation.

The generated tester.ini files also hold the exact settings. They do not include
account passwords, use local tester agents only, disable live auto-trading on
config launch and do not automatically shut down the terminal.
Do not launch /config against an already-running instance and assume it applied.

## Reproducibility
From project root:
    python strategy_db/build_db.py
    python strategy_db/prepare_backtests.py

Every new preparation gets a separate timestamped output folder. Staged code uses
a content-addressed folder under the existing terminal. Source/include, compiled
EX5, compile log, SET, INI, manifest draft and inventory are saved together.
Compile decisions and diagnostic experiments are recorded; no backtest run/result
is admitted before actual execution and the missing manifest observations.

Run manifests are DRAFT until actual MT5 build, account mode, tick size,
data coverage and cost/fill assumptions are verified. Do not import placeholders.
Use research.py after completing those observations, then attach actual reports.

## Validation remaining
Compilation is not runtime validation. Check the journal for tick coverage,
symbol-specific margin, requested leverage application, order rejects, actual lot
sizes, pending cancellations, partials and session-end closes.
NY4H's opportunity window and exact session cutoff remain UNKNOWN in the recorded
source; its incomplete-range and order-confirmation defects were fixed in this
review and now require tester confirmation.
Pivot's partial-close account compatibility and pending order behavior require
tester confirmation. One session cannot establish profitability or robustness.

## Readiness review (2026-12-14)
Full report: READINESS_REPORT.md.
All four active EAs compile with 0 errors, 0 warnings and are prepared for a
diagnostic backtest. None is runtime or performance validated.
Blocking defect fixed: VTMarkets BTCUSD reports tick size and tick value as 0.0,
which rejected every Pivot entry and made NY4H/BTC risk sizing wrong by 100x.
Also fixed: BTC Scalp Bias returned bullish when its HTF filter was disabled,
silently blocking every short; NY4H order confirmation, range completeness and
broker-offset derivation; volume-step lot precision.
Database reproducibility fixed: build_db.py now clears seed-owned tables before
re-seeding, so a rebuild reproduces the seeds instead of retaining removed rows,
and no longer duplicates SEED audit rows. Research history is preserved.

BTC replacement caveats: neutral/unavailable H1 bias can permit both directions, initial stop is ATR-based rather than guaranteed beyond the sweep, and daily equity gate is not latched. No positive performance claim has been verified.

TCG source: https://www.chartguys.com/educational-videos/backburner-trade-strategy . Public trader attribution is Dan McDermitt/TheChartGuys. Our exact impulse, confirmation, stop, target and session rules are independent research choices, not an official EA or validated trader track record.
