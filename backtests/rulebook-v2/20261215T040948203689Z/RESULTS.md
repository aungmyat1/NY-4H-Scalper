# Rulebook V2: compilation, rule checks and December11 diagnostics

Executed 2026-12-15 Asia/Rangoon. These are separately identified, tester-only
research upgrades, not revisions of old test reports or verified canonical rules.
Owner explicitly selected the new NY08:00-12:00 reference range, entries after noon.

## Primary risk-sized results

Shared settings: BTCUSD M5, broker dates 2026.12.11-2026.12.12, USD100,
confirmed leverage1:500, real ticks, local agents only, no optimization/delay,
0.25% equity planned stop risk. First-net-winner and2% equity entry halts enabled.
NY=broker-7 on this declared winter date. General entry window15:00-23:00 broker;
NY4H additionally requires current-day range completion at19:00 broker /12:00 NY.
Every completed test processed651328 ticks and288 M5 bars; native reports show
100% real ticks. Original EAs, presets, database records and reports are unchanged.

| Variant | Qualifying entry signals | Trades | Net P/L | Explanation |
|---|---:|---:|---:|---|
| NY4H V2 | 2 | 0 | USD0 | Minimum-lot stop risk exceeded USD0.25 budget twice |
| Pivot V2 | 0 | 0 | USD0 | No full directional pivot-rejection setup qualified |
| BTC Bias V2 | 0 | 0 | USD0 | No strict sweep/rejection + next-bar follow-through entry qualified |
| BackBurner V2 | 0 | 0 | USD0 | No bullish impulse context qualified |

All four retain final balanceUSD100 and zero equity drawdown because they placed
no orders. That does not validate trade management or prove profitability.

NY4H's current-day range locked at19:00 broker with48 contiguous bars:
high46990.58, low45644.51. Midpoint46317.545. An earlier00:00 broker range-lock
line belongs to NYDecember10 at17:00 local, outside the entry window; current-day
state resets at NYmidnight. It is not a pre-noon December11 entry.

The first current-day sweep was logged19:10, reclaim19:15, confirmed entry attempt
19:20 broker. Minimum-volume stop riskUSD3.02 exceededUSD0.25. The second
attempt20:10 had minimum-volume riskUSD1.67 and was also rejected. This is the
intended round-down/skip rule, rather than quietly increasing risk to minimum lot.

Pivot logged13 NYopen exclusions (09:30-10:35) and66 directional EMA/RSI blocks.
Its remaining evaluated entry-window bars produced no full pivot-rejection entry;
the log does not trace every failed subcondition of those remaining bars. BTC Bias
logged no armed setup; no claim is made that neutral bias specifically blocked its
old trade. BackBurner logged24 H1 checks, zero impulses, EMA20>EMA50 false on all24.
All strategy summaries show288 evaluated bars and zero data waits.

## Deterministic rule checks

RulebookChecks.mq5 compiled with zero errors/warnings and ran in Strategy Tester:
**29 checks, 0 failures**. The test calls the same RulebookMath.mqh helpers used
by the engine. It covers noon range timing/completeness, missing/gapped reference
bars,09:30/10:35 exclusion boundaries, strict EMA bias, next-bar timing, confirmation
expiry, minimum-volume risk, downward volume rounding, reward/risk and tick alignment.
It contains no trading calls. Native report and journal are in checks/.

## Separate NY4H execution-only check

After the primary risk-sized tests, a labelled supplementary check set
InpDiagnosticFixedLots=true and InpBTFixedLots=0.01. Signal/stop/target/time rules
were unchanged. This explicitly bypasses the0.25% sizing budget and is NOT a
primary risk-compliant result or an optimization/improvement claim.

- Short0.01 filled19:20 broker /12:20 NY at46783.25.
- Structural SL47084.89; range-midpoint TP46317.55.
- Initial modeled stop loss: (47084.89-46783.25)*0.01=USD3.0164, over theUSD0.25 budget.
-2% equity entry halt latched at19:50:06 with equityUSD97.98; it did not close the position.
- Session-cutoff exit23:00 broker /16:00 NY at46530.39; target was not reached.
- Net+USD2.53, finalUSD102.53, maximal equity DDUSD3.37 (3.35%).

This exercises OrderCalc-independent diagnostic volume, OrderCheck, filled-deal
validation, a structural stop/range target request, entry halt and cutoff closure.
It does not validate risk sizing, target-hit handling, Pivot/BTC/BackBurner order
paths, stall exits, partial closes or higher-low trailing. Those remain runtime gaps.
The compliant sizing path did exercise minimum-volume rejection twice.

## Artifacts and reuse

- [Frozen rulebook](../../../ea/upgraded/RULEBOOK.md)
- [Pre-trade checklist](../../../ea/upgraded/PRE_TRADE_CHECKLIST.md)
- comparison.json and each variant's result.json: native report metrics.
- Each folder: exact wrapper/engine/math/shared-control source, EX5, compile log,
  preset, effective INI, native HTML/PNGs, agent/tester journals and SHA256SUMS.txt.
- Each strategy's installed.json gives the installed Expert and matching preset
  in the account1144985 demo terminal. They refuse initialization outside Tester.
- nyexec/ is an explicitly labelled fixed-lot supplement; do not substitute its
  preset for the primary risk-sized ny/ preset.

Reproduce primary batch: python tools/run_rulebook_v2.py
Resume interrupted primary batch: python tools/run_rulebook_v2.py --resume
Run one supplement for that batch: python tools/run_rulebook_v2.py --ny-execution-check

Parameters were chosen after the earlier December11 results. This date is a
diagnostic rerun, not independent/OOS validation. No claim of improved expectancy,
canonical trader fidelity, fee realism, live readiness or research admission is made.
Broker calculation issues from the earlier probe remain separate; these risk-sized
tests used actual tester calculations and refused minimum-risk overshoot. The copied
SQLite database in the demo terminal was not changed or reseeded.
