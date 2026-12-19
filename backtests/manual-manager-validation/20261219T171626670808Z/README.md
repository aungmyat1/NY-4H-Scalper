# Manual manager native backtest validation

Completed cases: 12/12. Failed assertions: 0.
All collected native reports show 100% real ticks: True.

These are controlled fixture tests of management behavior, not an entry strategy or profitability study.

| Case | Checks | Failures | Seeds | Protected | TP1 latches | Trail moves | Partials |
|---|---:|---:|---:|---:|---:|---:|---:|
| scalper_eurusd_m5_hard | 57002 | 0 | 20 | 20 | 0 | 0 | 0 |
| scalper_xauusd_m5_hard | 5881 | 0 | 20 | 20 | 0 | 0 | 0 |
| scalper_btcusd_m5_hard | 66494 | 0 | 20 | 20 | 0 | 0 | 0 |
| scalper_eurusd_m5_runner | 58819 | 0 | 20 | 20 | 2 | 7 | 0 |
| scalper_xauusd_m5_runner | 22037 | 0 | 20 | 20 | 5 | 4 | 0 |
| scalper_eurusd_m5_sell | 51446 | 0 | 20 | 20 | 0 | 0 | 0 |
| scalper_eurusd_m5_adopted | 165 | 0 | 1 | 1 | 0 | 0 | 0 |
| scalper_eurusd_m5_fallback | 22 | 0 | 1 | 1 | 0 | 0 | 0 |
| scalper_xauusd_m5_fallback | 1860 | 0 | 1 | 1 | 0 | 0 | 0 |
| scalper_eurusd_m5_partial | 58820 | 0 | 20 | 20 | 2 | 7 | 2 |
| scalper_xauusd_m5_sell | 5774 | 0 | 20 | 20 | 0 | 0 | 0 |
| scalper_xauusd_m5_adopted | 61 | 0 | 1 | 1 | 0 | 0 | 0 |

## Interpretation

- Hard-target tests check broker readback and OrderCalcProfit against original gross SL risk + USD2, with tick-size tolerance.
- This suite runs the manager on the symbols and M5 timeframe the Scalp_AutoEntry scalper trades, so the manager is exercised in the scalper context rather than on a generic chart.
- The manager is manual-magic-0 only. The scalper trades carry magic 1144985, so the manager does NOT manage scalper positions; these fixtures stand in for manual positions on the same symbols.
- XAUUSD-VIP has a daily maintenance break. Fixture entries are skipped while the symbol is closed, so XAUUSD seed counts are lower than EURUSD/BTCUSD.
- The M5 runner shows real trailing on both EURUSD-VIP and XAUUSD-VIP, unlike the H4 core-suite runners.
- Error-injection tests alter only tester wrapper calls. Calculation failure with no usable SL must leave the position unchanged; an existing-SL fallback uses 1R only and omits the extra USD2.
- Reinitialization resets volatile caches and retains emulated tester globals. This is not a power-loss, terminal-crash, or live restart test.
- Missing coverage and any assertion failure must be investigated before describing the corresponding behavior as validated.

## Dataset and execution

VTMarkets-Demo, per-case symbol and timeframe (see PROTOCOL.json cases), 2026-12-11 to 2026-12-12 exclusive, real-tick model 4, USD10,000 test deposit, 1:100 requested leverage, 0.1-lot fixture entries.
Most runs have zero configured execution delay; the separately named delay case uses 250 ms. No added spread/fee stress or untouched OOS profitability test was run.
Native reports and journals are retained per case. Journals can include preceding cases because the isolated runtime is reused; per-case CSV and JSON summaries are authoritative for assertions.
Non-local IPv4 addresses are redacted from retained journals. Private terminal account/config files remain outside the project.

## Reproduce and evidence

- `PROTOCOL.json`: frozen source, binary and dataset hashes; case definitions and isolation path.
- `RESULTS.json`: raw per-case fixture counters.
- `VALIDATION.json`: counters plus native report quality and failure events.
- `source/`: exact manager copies, test wrappers, common harness and compile logs.
- Each case folder: inputs.set, tester.ini, broker report, MST_VALIDATION.csv, MST_SUMMARY.json and journals.
- Run from project root: `python tools/validate_manual_manager.py --scalper`.
- The preceding pilot is retained separately. It initially required an H4 trailing move unconditionally and reported missing trail coverage; the main suite separates latch and movement requirements. No production strategy parameter was optimized to improve results.
