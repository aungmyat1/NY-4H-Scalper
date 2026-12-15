# EXP-NY4H-P12-DIAG-02 — matched multi-day P1/P2 test

BTCUSD M5, broker dates November 30–December 11, 2026 inclusive; initial USD 100; 0.25% of current equity. Ten weekdays and both weekend dates included. Same compiled binary in all arms. Prior December 11 artifacts remain unchanged.

| Arm | Setups | Fills | Net USD | PF | Equity DD | SL / TP / cutoff | Mean MAE / MFE (R) |
|---|---:|---:|---:|---:|---|---|---|
| A_control | 45 | 0 | +0.00 | N/A | 0.00 (0.00%) | 0 / 0 / 0 | N/A |
| B_regime | 45 | 0 | +0.00 | N/A | 0.00 (0.00%) | 0 / 0 / 0 | N/A |
| C_buffer | 45 | 0 | +0.00 | N/A | 0.00 (0.00%) | 0 / 0 / 0 | N/A |
| D_combined | 45 | 0 | +0.00 | N/A | 0.00 (0.00%) | 0 / 0 / 0 | N/A |

## Gate funnel

| Arm | Native cap/position | Daily halt/session | H1 | Spread | Risk | Margin | Order reject |
|---|---:|---:|---:|---:|---:|---:|---:|
| A_control | 0 | 0 | 0 | 4 | 41 | 0 | 0 |
| B_regime | 0 | 0 | 27 | 2 | 16 | 0 | 0 |
| C_buffer | 0 | 0 | 0 | 1 | 44 | 0 | 0 |
| D_combined | 0 | 0 | 27 | 0 | 18 | 0 | 0 |

## Daily lifecycle

| NY date | Arm | M5 observations | Setups | Fills | Net USD | Winner halt | Equity halt |
|---|---|---:|---:|---:|---:|---|---|
| 2026.11.30 | A_control | 288 | 4 | 0 | +0.00 | False | False |
| 2026.12.01 | A_control | 288 | 5 | 0 | +0.00 | False | False |
| 2026.12.02 | A_control | 288 | 7 | 0 | +0.00 | False | False |
| 2026.12.03 | A_control | 288 | 1 | 0 | +0.00 | False | False |
| 2026.12.04 | A_control | 288 | 0 | 0 | +0.00 | False | False |
| 2026.12.05 | A_control | 288 | 3 | 0 | +0.00 | False | False |
| 2026.12.06 | A_control | 288 | 0 | 0 | +0.00 | False | False |
| 2026.12.07 | A_control | 288 | 6 | 0 | +0.00 | False | False |
| 2026.12.08 | A_control | 288 | 2 | 0 | +0.00 | False | False |
| 2026.12.09 | A_control | 288 | 3 | 0 | +0.00 | False | False |
| 2026.12.10 | A_control | 288 | 8 | 0 | +0.00 | False | False |
| 2026.12.11 | A_control | 204 | 6 | 0 | +0.00 | False | False |
| 2026.11.30 | B_regime | 288 | 4 | 0 | +0.00 | False | False |
| 2026.12.01 | B_regime | 288 | 5 | 0 | +0.00 | False | False |
| 2026.12.02 | B_regime | 288 | 7 | 0 | +0.00 | False | False |
| 2026.12.03 | B_regime | 288 | 1 | 0 | +0.00 | False | False |
| 2026.12.04 | B_regime | 288 | 0 | 0 | +0.00 | False | False |
| 2026.12.05 | B_regime | 288 | 3 | 0 | +0.00 | False | False |
| 2026.12.06 | B_regime | 288 | 0 | 0 | +0.00 | False | False |
| 2026.12.07 | B_regime | 288 | 6 | 0 | +0.00 | False | False |
| 2026.12.08 | B_regime | 288 | 2 | 0 | +0.00 | False | False |
| 2026.12.09 | B_regime | 288 | 3 | 0 | +0.00 | False | False |
| 2026.12.10 | B_regime | 288 | 8 | 0 | +0.00 | False | False |
| 2026.12.11 | B_regime | 204 | 6 | 0 | +0.00 | False | False |
| 2026.11.30 | C_buffer | 288 | 4 | 0 | +0.00 | False | False |
| 2026.12.01 | C_buffer | 288 | 5 | 0 | +0.00 | False | False |
| 2026.12.02 | C_buffer | 288 | 7 | 0 | +0.00 | False | False |
| 2026.12.03 | C_buffer | 288 | 1 | 0 | +0.00 | False | False |
| 2026.12.04 | C_buffer | 288 | 0 | 0 | +0.00 | False | False |
| 2026.12.05 | C_buffer | 288 | 3 | 0 | +0.00 | False | False |
| 2026.12.06 | C_buffer | 288 | 0 | 0 | +0.00 | False | False |
| 2026.12.07 | C_buffer | 288 | 6 | 0 | +0.00 | False | False |
| 2026.12.08 | C_buffer | 288 | 2 | 0 | +0.00 | False | False |
| 2026.12.09 | C_buffer | 288 | 3 | 0 | +0.00 | False | False |
| 2026.12.10 | C_buffer | 288 | 8 | 0 | +0.00 | False | False |
| 2026.12.11 | C_buffer | 204 | 6 | 0 | +0.00 | False | False |
| 2026.11.30 | D_combined | 288 | 4 | 0 | +0.00 | False | False |
| 2026.12.01 | D_combined | 288 | 5 | 0 | +0.00 | False | False |
| 2026.12.02 | D_combined | 288 | 7 | 0 | +0.00 | False | False |
| 2026.12.03 | D_combined | 288 | 1 | 0 | +0.00 | False | False |
| 2026.12.04 | D_combined | 288 | 0 | 0 | +0.00 | False | False |
| 2026.12.05 | D_combined | 288 | 3 | 0 | +0.00 | False | False |
| 2026.12.06 | D_combined | 288 | 0 | 0 | +0.00 | False | False |
| 2026.12.07 | D_combined | 288 | 6 | 0 | +0.00 | False | False |
| 2026.12.08 | D_combined | 288 | 2 | 0 | +0.00 | False | False |
| 2026.12.09 | D_combined | 288 | 3 | 0 | +0.00 | False | False |
| 2026.12.10 | D_combined | 288 | 8 | 0 | +0.00 | False | False |
| 2026.12.11 | D_combined | 204 | 6 | 0 | +0.00 | False | False |

## Interpretation and limits

These are development diagnostics, not a holdout or evidence of a durable edge. No P3 fast reclaim, structure-shift gate, P4 partials, breakeven or trailing changes were added. A lower spread/SL ratio from a wider stop is not proof of improved entries.

Native reports and linked-position CSVs agree on trade counts and net P/L. Signal budgets equal 0.25% of mark-to-market equity; size floors to the broker volume step, with minimum-volume overshoots rejected. Planned stop risk is not a guaranteed loss cap after gaps, fees or slippage. Zero-fill PF, expectancy and excursions are undefined.

Per-day entry halts reset at the first tick of each new NY date. The native three-fill counter resets through the original NY-date range synchronization. The 16:00 cutoff is executed on the first available tick at/after the scheduled entry-date cutoff. Lifecycle rows sample observed M5 bars; their reset/cutoff timestamps are observed timestamps, not invented ticks. The broker-date interval also supplies a partial November 29 NY warm-up evening and ends December 11 at17:00 NY; all twelve requested entry sessions are covered.

MAE is signed adverse liquidation-price movement (negative or zero), MFE is positive or zero, both divided by actual initial entry-to-stop price risk. Exit fills are included, so stop slippage can push MAE below −1R. Realized R uses linked-deal net P/L including attributed commission/swap/fees divided by modeled initial cash stop loss. Native PF uses native report accounting.

Raw broker filling flags are stored in specs.csv; actual request filling modes are observed only in filled runs. Entry and stop-fill slippage in points, per-direction P/L/win rate, streaks, daily observations and budget sequences are in result.json and trades.json. The zero-fill diagnostic does not establish execution quality. A strategy never entering may have gate telemetry only.

The December 11 10:25 long is audited by timestamp in each result.json. Its availability can change with earlier daily winners or the daily fill cap, so this batch does not force that counterfactual trade or infer regime-filter value from one signal.

Reproduce: `python tools/run_ny4h_multiday.py --checks-only`, then `python tools/run_ny4h_multiday.py`; analyze: `python tools/audit_ny4h_multiday.py`. New invocations use new isolated directories and do not overwrite the original baseline. No terminal account caches are exported and no live/demo orders are sent.
