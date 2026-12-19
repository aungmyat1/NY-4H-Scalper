# Entry indicators and automated-entry system selection

Reviewed 2026-12-19. Recommendations concern functional fit, not profitability.

## Recommendation

For a compact manual M5 workstation, use **Scalp_1R_Room_Check v2.13** as the
entry/setup display and **Scalp_MultiSymbol_Scanner v1.24** as the watchlist and
market-condition dashboard. These have different jobs. Do not require their
independent entry arrows to coincide or assume one reads the other.

For automation, there are two distinct existing paths:

1. **Existing connected system:** MultiSymbol Scanner -> dated CSV ->
   Scalp_AutoEntry_100USD_EA v1.10. This is the project's direct indicator-to-EA
   integration. It does not trade Room_Check arrows or the opening-range overlay.
2. **Closest standalone EA to the requested H1 EMA50 + M5 EMA21/55/100 + RSI
   pivot approach:** PivotEmaRsiScalper_v148. Prefer this as the development base
   if those specific rules are the goal. It computes entries internally; it
   does not read Room_Check signals, and its defaults differ from that indicator.

Neither path currently implements all five required hard gates or has adequate
verified untouched holdout evidence to justify an unattended-live recommendation.
The existing connected path is the simpler integration choice; the Pivot EA is
the closer strategy match. Choose one entry authority per symbol/strategy.

## What was checked

- Inventoried **130 MQ5 paths / 59 distinct byte versions** throughout the
  workspace, including archived copies; see [source-inventory.json](source-inventory.json).
- Reviewed the working indicator families, active EA entry/management paths,
  relevant shared headers, saved presets, and earlier diagnostic evidence.
  Historical snapshots were fingerprinted and classified, not independently
  revalidated line-by-line or rerun as separate strategies.
- Compiled **24 representative working programs in isolated temporary copies**:
  23 compiled; one failed because of a missing include. One otherwise successful
  reference indicator has a conversion warning. Logs and summaries are retained
  here; existing workspace/deployed EX5 files were not replaced by these builds.
- No chart attachment, trade, backtest, or terminal restart was performed.
  Compiling source does not prove that an older installed EX5 has identical logic.
- Proprietary binary-only products and historical template references cannot be
  source-audited from the available project code.

## All working indicator families

| Indicator | What it does | Selection |
|---|---|---|
| Scalp_1R_Room_Check v2.13 | Closed H1 EMA21/55/100 direction, daily pivots, closed-chart RSI/pivot confirmation, room/friction diagnostics, observed arrows. | Primary manual setup display. On M5, enable Room_Role=GATE for blocking room/friction. Does not implement the exact requested H1 EMA50 + M5 stack. |
| Scalp_MultiSymbol_Scanner v1.24 | Multi-symbol score, spread/ATR/tick activity/ADX; four strategy detectors; CSV export. | Watchlist/context dashboard; required signal producer for Scalp_AutoEntry EA. Current forming ATR/ADX and missing fee/quality gates need work. |
| NY4H_M5_RangeSetupMonitor v1.11 | Specific NY range sweep/reclaim scanner with spread/actual-risk check and optional H1 bias. | Alternative for a dedicated NY-range strategy; not a general five-gate dashboard or interchangeable CSV producer. |
| NY4H_M5_RangeVisual v1.00 | NY 00:00â€“04:00 reference range and closed M5 reclaim markers. | Optional chart context for the range strategy; object-only, no automatic connection to the chosen EA. |
| D1_H4_M15_RangeOverlay v2.00 | Two automatic higher-timeframe opening ranges; previous D1; no entry verdict. | Optional replacement context display. Do not count touching a range as a standalone trade signal. Broker day differs from NY-range day. |
| Pivot_Points_Scalp_Pro v2.02 | Pivot levels and level crossing/sweep alerts. | Redundant on a compact Room_Check chart because Room_Check already supplies pivot context. Alerts alone omit the combined gates. |
| BTC_Scalp_Readiness_Sample v1.10 | Closed H4/H1/M15 EMA20/50 alignment, M5 confirmed swing break, speed/tick activity. | Demonstration/context only; source explicitly disclaims entry/readiness approval. No cost/room gate. |
| SuperScalp_Pro_Mode1_Signals v1.10 | Supertrend-based alternate strategy, EMA50/200, default D1 EMA200, RSI and ATR stops/targets. | Separate strategy, not another confirmation layer for the pivot strategy. Has buy/sell/SL/TP buffers, but no project EA is connected to them. Source describes an independent approximation, not verified parity with the commercial EA. |
| NY_0004_HighLow_Auto v1.00 | NY opening high/low reference visualization. | Legacy context; unnecessary alongside a chosen range display. |
| NY_4H_Reference_Strict v1.00 | NY-aligned M5-built range/reference export with history checks. | Context/audit tool; source compiles with one long-to-datetime conversion warning at line 42. Not an entry system. |

Duplicate root, named-folder, and current-running copies are grouped by source
hash. More copies or overlapping indicators do not provide independent evidence.
AddNY4HMultiScanner is a helper script, not another signal indicator.

## How to apply the two recommended indicators

1. Open an **M5** chart for each symbol you actually intend to evaluate.
   Attach Room_Check on the entry chart. Use its closed-bar sweep/confluence
   mode; avoid provisional LIVE_TOUCH if the decision must be locked to a close.
2. Treat Room_Check as the sole displayed entry setup authority. Its H1 stack,
   pivot confirmation, RSI, and room are the indicators to inspect. A long
   requires the indicator's long chain; a short requires its short chain.
   Let a failed gate mean no candidate. Do not turn an opposite scanner strategy
   arrow into an override of that chain.
3. The saved chart05 preset currently has **Room_Role=0 / INFO**. A proposed
   research profile should use **Room_Role=1 / GATE**, Min_Target_R>=1, and the
   intended spread threshold. This recommendation was not applied to the terminal.
   Commission and full quote quality still require additional validation/code.
4. Attach one MultiSymbol Scanner on a separate dashboard chart. Match its
   broker symbol names exactly, use execution TF M5, and use it to shortlist
   symbols and inspect costs/activity. Its GOOD/PRIME labels currently represent
   the scanner score, not a certified five-green approval.
5. Read actual spread/fees, quote quality, and room against the planned entry
   and stop before accepting a candidate. Do not claim all five pass while a
   required metric is unimplemented or unknown. The preceding audit gives the
   implementation gaps: [five-gate review](../market-condition-gates/README.md).

This keeps two indicators in the workflow: one entry chart tool and one
watchlist tool. The new opening-range overlay is optional visual context if
preferred instead of the scanner; that replacement loses scanner diagnostics.
No recommendation depends on a particular profitable threshold being proven.

## EA selection across the project

| EA / location | Entries and integration | Assessment |
|---|---|---|
| `ea/Scalp_AutoEntry_100USD/Scalp_AutoEntry_100USD_EA.mq5` v1.10 | Reads MultiSymbol Scanner CSV; sizes trades and manages partial/BE/trail. Multi-symbol polling. | **Use as the executor for the existing scanner pipeline**, after gate hardening and demo validation. Default and reviewed disarmed presets have auto trading off. |
| `ea/current running EA/Scalp_AutoEntry_100USD_EA/` | Organized snapshot of that same EA. | Same source bytes at the prior audit, not a separate strategy. Do not run both copies as competing entry engines. |
| `ea/PivotEmaRsiScalper_v148.mq5` | Internal closed-bar pivot sweep/confluence, H1 EMA50 by default, execution-TF EMA21/55/100 + RSI, percentage risk, market/limit entry, partial/BE/trail. | **Best standalone strategy match** to the requested EMA/pivot rules when execution TF=M5. Needs five-gate work and Room_Check parity before claiming identical manual/auto signals. AutoEntry defaults true; limit orders are default, so chart arrow price is not necessarily a fill. |
| `ea/BTCUSD_Scalp_Bias_EA.mq5` v3.00 | H1 EMA50 bias plus execution-chart liquidity sweep/reclaim; own sizing/management. | Alternative BTC strategy. Does not read the scanner or Room_Check. Neutral bias can admit trades; it is not the requested strict H1/M5/RSI confluence. Tick-value fallbacks require exact broker/account validation. |
| `ea/First4H_RangeReclaim_EA.mq5` v1.02 | NY opening range; closed-M5 sweep/reclaim; own execution/risk controls. | Dedicated session strategy, not clock-independent general scalping. Fixed NY/server offset and minimum-lot cash cap must suit the actual account. |
| `ea/NY_4H_Range_5M_Reentry_EA.mq5` | Includes First4H_RangeReclaim_EA.mq5. | Alias/wrapper for the preceding engine, not an independent second strategy. |
| `ea/H4RangeReclaim_v1_10/` | Configurable NY range/reclaim, H1 regime, shared execution/audit header. | Compiles. Research family, tester-only by default. Possible range-strategy development candidate; not equivalent to broker-day overlay levels. |
| `ea/families_v1/H4RangeReclaim_v1_10.mq5` | Different v1.10 source copy. | **Does not compile:** its local Shared_NY_Risk_Execution_v1_10.mqh is missing. Use the complete dedicated folder for evaluation; do not pick by version string alone. |
| `ea/families_v1/H4RangeReclaim_v1_00.mq5` | Earlier H4 reclaim with shared risk/audit. | Tester-only default; historical/research baseline rather than preferred integration base. |
| `ea/families_v1/PivotReactionContinuation_v1_00.mq5` | Pivot reaction/continuation with retest state and session exclusions. | Separate tester-only research family. Not the v1.48 pivot scalper. |
| `ea/TCG_BackBurner_BTC_M5_Research.mq5` v1.00 | BTC long-side BackBurner-inspired research with its own context/RSI/entry. | Research-only by default (InpAllowLive=false), not a general multi-symbol signal executor. |
| ManualManager v1.31 / v1.32 | Existing-position stop protection, BE and trailing; account/ownership restrictions. | **No auto entry.** v1.32 never opens positions, closes volume, or executes Room_Check arrows. Keep ownership excluded from automated EA magic numbers. |
| First4H_RangeReclaim_Checks | Tester-only logic checks. | Test program, not a trading EA. |

Earlier `originals/`, `review/`, `research/`, `backtests/`, and `audit-packages/`
sources are historical evidence, not automatic deployment candidates.
An additional research header under `ea/experiments/resources/` also has an
unresolved local core include; see [missing-dependencies.json](missing-dependencies.json).

## Existing scanner automation: exact boundaries

```text
MultiSymbol Scanner (closed M5 triggers + current market metrics)
  -> MQL5/Files/Scalp_Scanner_Signals_YYYY-MM-DD.csv
  -> Scalp_AutoEntry_100USD_EA filters and risk/execution guards
  -> orders -> its own stop/BE/trailing management
```

- Match CsvBaseName, source folder, broker symbol spelling, and chosen strategy.
  Live terminal use currently expects CsvCommonFolder=false. Tester agents need
  prepared/replayed common-folder inputs; use the existing documented harness.
- Room_Check, pivot objects, and opening-range objects are not inputs to this
  chain. Attaching them beside the EA does not add their gates.
- The scanner emits four distinct families (TREND_PB, RNG_FADE, NY4H_RECL,
  BRK_EXP). Do not mix them indiscriminately if evaluating one entry model.
  Use a strategy filter to isolate the family being validated. The reviewed
  disarmed preset has a blank strategy filter and signal age limit 0, so these
  are not adequate defaults for assuming a fresh, single-strategy live workflow.
- Before automated use, resolve forming-input timing, actual-risk friction with
  fees, hard ATR bounds, structural room, stale quotes, and signal age. Retain
  reject/fill diagnostics. After the EA widens/normalizes a stop or sees a new
  entry price, gates need re-evaluation against the resulting geometry.
- Do not attach both auto-entry systems on the same symbol merely to obtain
  more entries. Separate magic numbers alone do not prevent correlated exposure
  or competing stop management on a netting account.

## Evidence and next decision

The existing H4/PIVOT family comparison explicitly says
`DEVELOPMENT_DIAGNOSTIC_NOT_HOLDOUT`. It contains only 8 H4 and 12 PIVOT trades.
Those PIVOT results belong to PivotReactionContinuation, not PivotEmaRsi v1.48.
The small H4 sample cannot establish superiority or be transferred to a $100
account, a different symbol, or a different current source version.

For an unattended system, first choose **scanner CSV execution** or **standalone
pivot execution**, then implement one shared five-gate decision contract and
match its indicator/EA outputs on identical timestamps/data. Freeze inputs and
untouched holdout windows; use real ticks, costs, and execution-delay stress,
followed by demo observation. Do not infer profitability from passing compilation.

External references checked:
[MT5 testing modes and execution delay](https://www.metatrader5.com/en/terminal/help/algotrading/testing),
[indicator handle/buffer integration](https://www.mql5.com/en/book/applications/indicators_use/indicators_copybuffer).
Objects on a chart are not automatically a signal API; a shared calculation
module or explicit versioned signal buffer/record is required for parity.

Compile details: [compile-results.json](compile-results.json). All 24 compile
logs are stored alongside this report. These checks did not enable any EA.
