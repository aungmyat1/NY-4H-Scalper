# Manual manager native backtest validation

Completed cases: 20/20. Failed assertions: 0.
All collected native reports show 100% real ticks: True.

These are controlled fixture tests of management behavior, not an entry strategy or profitability study.

| Case | Checks | Failures | Seeds | Protected | TP1 latches | Trail moves | Partials |
|---|---:|---:|---:|---:|---:|---:|---:|
| v202_hard_buy | 66494 | 0 | 20 | 20 | 0 | 0 | 0 |
| v202_hard_sell | 61153 | 0 | 20 | 20 | 0 | 0 | 0 |
| v201_runner_buy | 782056 | 0 | 20 | 20 | 6 | 0 | 0 |
| v201_runner_sell | 804569 | 0 | 20 | 20 | 10 | 0 | 0 |
| v202_runner_buy | 782056 | 0 | 20 | 20 | 6 | 0 | 0 |
| v202_runner_sell | 153241 | 0 | 20 | 20 | 10 | 0 | 0 |
| v202_preview | 399 | 0 | 1 | 0 | 0 | 0 | 0 |
| v202_disabled | 399 | 0 | 1 | 0 | 0 | 0 | 0 |
| v202_foreign_magic | 399 | 0 | 1 | 0 | 0 | 0 | 0 |
| v202_existing_excluded | 399 | 0 | 1 | 0 | 0 | 0 | 0 |
| v202_existing_adopted | 9729 | 0 | 1 | 1 | 0 | 0 | 0 |
| v202_lock_excluded | 2 | 0 | 0 | 0 | 0 | 0 | 0 |
| v202_invalid_modes | 2 | 0 | 0 | 0 | 0 | 0 | 0 |
| v202_math_fail_closed | 399 | 0 | 1 | 0 | 0 | 0 | 0 |
| v202_existing_sl_fallback | 9729 | 0 | 1 | 1 | 0 | 0 | 0 |
| v202_partial_runner | 110472 | 0 | 20 | 20 | 6 | 111 | 6 |
| v202_runner_m5 | 110472 | 0 | 20 | 20 | 6 | 111 | 0 |
| v202_reinitialize | 10428 | 0 | 2 | 2 | 0 | 0 | 0 |
| v202_stale_quote | 399 | 0 | 1 | 0 | 0 | 0 | 0 |
| v202_delay_250ms | 19352 | 0 | 5 | 5 | 0 | 0 | 0 |

## Interpretation

- Hard-target tests check broker readback and OrderCalcProfit against original gross SL risk + USD2, with tick-size tolerance.
- H4 runners can latch TP1 without moving SL during the fixture lifetime. That is not evidence that trailing moved: inspect the trail-moves column.
- The M5 runner is a separate timeframe sensitivity/coverage test, not permission to change the active chart timeframe.
- Error-injection tests alter only tester wrapper calls. Calculation failure with no usable SL must leave the position unchanged; an existing-SL fallback uses 1R only and omits the extra USD2.
- Reinitialization resets volatile caches and retains emulated tester globals. This is not a power-loss, terminal-crash, or live restart test.
- Missing coverage and any assertion failure must be investigated before describing the corresponding behavior as validated.

## Dataset and execution

VTMarkets-Demo BTCUSD, 2026-12-11 to 2026-12-12 exclusive, real-tick model 4, USD10,000 test deposit, 1:100 requested leverage, 0.1-lot fixture entries.
Most runs have zero configured execution delay; the separately named delay case uses 250 ms. No added spread/fee stress or untouched OOS profitability test was run.
Native reports and journals are retained per case. Journals can include preceding cases because the isolated runtime is reused; per-case CSV and JSON summaries are authoritative for assertions.
Non-local IPv4 addresses are redacted from retained journals. Private terminal account/config files remain outside the project.

## Reproduce and evidence

- `PROTOCOL.json`: frozen source, binary and dataset hashes; case definitions and isolation path.
- `RESULTS.json`: raw per-case fixture counters.
- `VALIDATION.json`: counters plus native report quality and failure events.
- `source/`: exact manager copies, test wrappers, common harness and compile logs.
- Each case folder: inputs.set, tester.ini, broker report, MST_VALIDATION.csv, MST_SUMMARY.json and journals.
- Run from project root: `python tools/validate_manual_manager.py`.
- The preceding pilot is retained separately. It initially required an H4 trailing move unconditionally and reported missing trail coverage; the main suite separates latch and movement requirements. No production strategy parameter was optimized to improve results.
