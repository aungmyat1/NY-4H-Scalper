# Current indicator collection

## Signal indicator correctness update

| Indicator | Internal calculations (defaults) | Actual output |
|---|---|---|
| Scalp_MultiSymbol_Scanner v1.27 (workspace; terminal update not performed) | Closed M5 ATR14 and EMA20, completed M15 ADX14, completed H1 EMA50, tick activity and spread | Four closed-bar detectors: TREND_PB, RNG_FADE, NY4H_RECL, BRK_EXP. Score 0â€“100 and PRIME/GOOD/WATCH/SKIP dashboard labels. Signal Bus v2 CSV `Signals_<source_tag>_<NYdate>.csv`, journal, optional popup/push. Optional per-symbol closed-evaluation JSON under `AI_Agent/signals` via AI_SnapshotWriter.mqh; independent of the signal bus. `InpCsvFileName` is retained for compatibility and does not select the v2 filename. |
| SuperScalp_Pro_Mode1_Signals v1.11 | Separate Supertrend ATR14 x1.0 and SL/TP ATR14 (1.5x/6x), chart EMA50/200, completed D1 EMA200, chart RSI14; default minimum HTF distance 20 ATR | Buy/sell arrow buffers plus carried SL/TP line buffers, signal journal and optional popup. Closed-bar mode is default. No CSV/bus connection or orders. Live mode is explicitly provisional. |
| Scalp_1R_Room_Check v2.15 | Closed H1 EMA21/55/100, chart ATR14 and RSI14 (M5 on an M5 chart), prior-D1 pivots and D1 ATR14/range gate | HUD, H1 EMA lines, observed setup arrow objects, optional setup popup/sound; optional Signal Bus v2 producer is off by default. Room/friction are informational unless `Room_Role=1`. No orders. |

SuperScalp fixes: its Supertrend period now drives a separate ATR handle; price-array indexing is explicit; warmup values cannot create arrows; missing/invalid HTF values block signals; the HTF EMA is selected from the bar completed at the signal decision time instead of using a future completed value from the signal's still-forming D1 candle. Signal logging works independently of the popup toggle. These corrections can change historical arrows; parity with the proprietary Market EA is not asserted.

Room Check fixes: missing D1 ATR/history blocks the mandatory daily gate and retries without caching a false pass; `EMPTY_VALUE` ATR cannot become a stop distance; one atomic symbol quote with a default 10-second age limit controls setup eligibility. Its CSV now resolves `PERIOD_CURRENT` to the actual chart timeframe (for example `M5`), so the consumer does not reject an unresolved `CURRENT` label. The existing `presets/Scalp_1R_Room_Check.set` now supplies all 74 current input names, with setup popups enabled and bus publishing disabled. It retains the existing strategy thresholds and INFO role. The `SavedProfile_*` files remain historical snapshots.

Validation: `tools/test_scanner_reclaim.ps1` runs 112 production-expression checks, including 26 SuperScalp/Room filter and actual daily-cache routine cases. All three current indicators compile with zero errors and zero warnings. `tools/validate_signal_indicators.py` creates an isolated, order-free MT5 tester run and saves its sources, protocol, logs, CSVs and result under `backtests/indicator-validation/`. A native run must report `passed=true` before it is treated as passing; failed runs remain evidence. This does not establish strategy profitability or live notification delivery.

Attach the scanner once on a dashboard chart and load its complete seven-symbol preset for the seven-symbol basket. Attach SuperScalp or Room Check to each desired M5 entry chart; they are separate strategies and do not consume one another's arrows. For popup signals, use `InpPopupAlert=true` on the scanner, `InpEnableAlerts=true` on SuperScalp, or `Enable_Alerts=true` plus `Alert_Popup=true` on Room Check. Mobile delivery additionally needs configured MT5 notification settings. CSV publishing alone does not prove delivery to a phone.

Final native result: [8/8 assertions and scanner/Room CSV validation passed](../../backtests/indicator-validation/20261221T040436550103Z/RESULT.json). The one-day run sampled 288 M5 bars, observed 32 scanner rows (TREND_PB and NY4H_RECL on BTCUSD) and two Room Check rows, verified SuperScalp ATR SL/TP and different Supertrend-period bands, rejected forming-bar arrows in closed mode, and created no orders/positions. CSV checks include concrete M5 timeframes, price direction, deterministic IDs, duplicate rejection, score bounds and close-based expiry. Scanner callbacks ran inside an EA fixture with a 60-second timer; SuperScalp and Room ran through native iCustom handles. SuperScalp counts in the raw result overlap historical windows and are not counts of new signals. RNG_FADE, BRK_EXP, full seven-symbol natural-signal coverage and live popup/mobile delivery remain unverified. Earlier runs are preserved, including the missing input-group argument in the initial period-change fixture and the older CSV check that did not reject CURRENT.

Terminal files are now updated in both MQL5/Indicators and MQL5/Indicators/current running indicator. All 23 deployed source/binary/log/helper/preset files were SHA256-verified against the workspace. The previous installed files are preserved in terminal-root indicator-update-backup-20261221T041349168038Z.zip. No chart reload, chart-input edit or AutoEntry consumer change was performed. Reattach the updated EX5 to load the new build and load the intended SET explicitly.

## Original collection record

Custom indicators collected from the terminal files referenced by the saved
`P1144985_live` profile on 2026-12-19. Each indicator has its own folder,
containing the available MQ5 source, EX5 binary, and compile log.

See [profile_inventory.csv](profile_inventory.csv) for chart references,
original terminal paths, file availability, and collection status.
This is evidence from saved charts; live attachment status was not verified.

Market indicators are listed in the inventory and remain in their original
terminal locations. Use MT5 Market to install licensed products.

Terminal originals and existing workspace indicator paths were retained so
saved charts and scripts continue resolving their existing paths. These folders
are organized copies; subsequent edits are not automatically synchronized.

Each indicator now has a `presets/` folder here and in the terminal's
`MQL5/Indicators/current running indicator/` collection. Six matching existing presets
were moved from terminal `MQL5/Presets` and copied here. Seven additional
`SavedProfile_P1144985_live_chartXX.set` files export the inputs from the saved
chart profile; these represent saved settings, not verified live settings.
Workspace top-level scanner presets remain for script compatibility.

To load a preset, open the indicator's Inputs tab, click Load, and browse to
its `current running indicator/<indicator>/presets/` folder. SET files do not appear in
Navigator. Loading a preset changes that indicator's inputs.

The new overlay is included in its own subfolder:
[D1_H4_M15_RangeOverlay](D1_H4_M15_RangeOverlay/README.md).

## D1_H4_M15_RangeOverlay v2.20 rules

Visual-only chart-window overlay (0 buffers, 0 plots, no trading calls). It always draws the current NY 00:00-04:00 first-H4 range on every chart timeframe, then optionally selects two higher-timeframe context ranges from M1 > M5 > M15 > H1 > H4 > D1 > W1 > MN1.

| Chart | First (aqua) | Second (gold) |
|---|---|---|
| M1 | M5 | M15 |
| M5 | M15 | H1 |
| M15 / M30 | H1 | H4 |
| H1 / H2 / H3 | H4 | D1 |
| H4 | D1 | W1 |
| D1 | W1 | MN1 |

Range sources:

| Slot | Source |
|---|---|
| H4 | New York 00:00-04:00 opening range, built from the four completed H1 candles |
| H1 | Previous completed H1 candle |
| D1 | Previous completed D1 candle |
| W1 / MN1 | Previous completed period |
| M5 / M15 | Today's first candle opening exactly at the broker D1 open |

- The dedicated NY4H box marks 00:00-04:00 NY on every timeframe; its high/low/EQ lines extend to NY midnight. It appears only after the current day range closes and does not substitute a previous day. It is visual only; M5 reclaim alerts are separate.
- On a NY weekend (Sat/Sun NY clock) the H4 slot keeps the most recent
  completed NY 00:00-04:00 range, so the last Friday range stays visible.
  Outside the weekend, the same last-completed fallback is drawn while today's
  NY range is pending, and the status text reports both states.
- The H1 slot always uses the previous completed H1 candle, including weekends.
- New York time is derived from the broker server clock with the same EST/EDT
  boundaries and rounded offset measurement as the H4RangeReclaim signal
  adapter. `InpNyServerShift` (default -7) is the fixed broker-to-NY offset;
  `InpAutoDstNY` enables the measured EST/EDT offset instead.
- High/low lines extend across today and forward by `InpProjectionBars` chart
  bars. Optional source-candle boxes, EQ midpoints and price labels are
  available. Each instance owns its own objects and removes them on detach.

## Scanner v1.25 workspace update

[Scalp_MultiSymbol_Scanner](Scalp_MultiSymbol_Scanner/README.md) now includes the v1.25 source, helper, compiled binary, complete GOLD/seven-symbol bus presets, and shadow EA registry settings. Historical collected presets remain unchanged. This workspace update does not confirm deployment to the running terminal.

