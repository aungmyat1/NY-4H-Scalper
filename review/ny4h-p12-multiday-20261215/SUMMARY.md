# NY4H P1/P2 ? multi-day review handoff

Both experiments completed on December15,2026 (Asia/Rangoon). All eight runs report 8,242,129 ticks, 3,456 M5 bars, 100% real ticks, leverage1:500 and build6410. The research EA and non-trading session-check EA compiled with zero errors/warnings; eight new clock checks passed. Frozen P12 helper bytes match the earlier sixteen-check helper.

## USD100 sizing diagnostic

`EXP-NY4H-P12-DIAG-02`: all four arms had45 setups, zero fills, zero P/L and no exposure. Current-equity risk budget stayed USD0.25. Minimum-volume modeled risk across observed control attempts started atUSD1.02; buffered attempts started atUSD1.62. This sample supplies no naturally admissible fill under the unchanged cap. It does not prove that every possible future setup is inadmissible.

| Arm | H1 blocks | Spread blocks | Risk blocks |
|---|---:|---:|---:|
| A_control | 0 | 4 | 41 |
| B_regime | 27 | 2 | 16 |
| C_buffer | 0 | 1 | 44 |
| D_combined | 27 | 0 | 18 |

## USD10,000 execution experiment

`EXP-NY4H-P12-FILL-01`: initial risk budgetUSD25, recalculated at0.25% of current equity.

| Arm | Trades | Net USD | PF | Max equity DD | SL / TP / cutoff | Mean MAE / MFE R | Longest losing streak |
|---|---:|---:|---:|---|---|---|---:|
| A_control | 17 | -143.70 | 0.45 | 204.63 (2.05%) | 11 / 2 / 4 | -0.842 / 0.726 | 5 |
| B_regime | 10 | -116.77 | 0.31 | 177.70 (1.78%) | 7 / 1 / 2 | -0.871 / 0.757 | 7 |
| C_buffer | 16 | -135.58 | 0.46 | 230.29 (2.29%) | 10 / 2 / 4 | -0.836 / 0.719 | 5 |
| D_combined | 9 | -86.45 | 0.38 | 181.41 (1.81%) | 5 / 1 / 3 | -0.844 / 0.808 | 6 |

All arms lost money. Combined P1/P2 reduced the net loss versus control byUSD57.25, but had only9 trades and PF0.38. H1-only reduced exposure but lowered PF and increased the losing streak. Buffer-only had a slightly smaller net loss but larger maximum equity drawdown. These results do not establish an edge or justify activation. Keep this NY4H derivative in research and obtain an external audit before designing another separate test; P3/P4, Pivot and the canonical database remain unchanged.

## Execution and lifecycle evidence

Native trade counts and net P/L reconcile with linked-deal telemetry in all eight runs. All actual fills used IOC, with zero observed entry slippage in this native no-configured-delay model. Stop-fill adverse slippage is retained separately; signed MAE can exceed?1R. These historical observations do not establish live liquidity or latency behavior. Accepted initial modeled stop risk did not exceed the request budget in any arm; later gap/fee loss is not guaranteed by that planned-risk test.

All twelve requested NY dates have observations. December5 had3 setups and December6 had0; all45 setup counts agree across arms. The USD10,000 control actually traded December5 once and lostUSD13.29. Zero setup/fill days are explicit, with no weekend suppression. Reset snapshots clear daily fill counts and both halt flags, no day exceeds3 fills, and no new trade enters after a same-day fully closed net winner. The 2% equity halt never triggered; its trigger path and missing-tick cutoff fallback remain unexercised. Aggregate run drawdown exceeding2% does not imply breach of a per-day equity halt.

The December11 10:25 long was blocked by an earlier same-day net winner in every USD10,000 arm. The corresponding H1 veto is observable in the USD100 diagnostic, which had no prior fills, but cannot be treated as an executed counterfactual in the capital run. Policy totals are not paired trade attribution: positions, first-winner halts and fill caps alter later eligibility.

## Sizing detail for the reviewer

At December7 07:20NY, the control minimum-lot modeled loss wasUSD1.44, within theUSD24.539075 budget, but the final requested-volume calculation modeledUSD24.57 and rejected it. Scaling a rounded minimum-lot cash result can lose precision. The final actual-side guard protected the cap; the event is labelled `risk_rounding_or_calculation`, not `min_lot_risk`. Do not silently alter sizing in this frozen batch. A sizing-efficiency correction, if independently confirmed, requires a new separate experiment.

## Review artifacts

- [USD100 full results](../../backtests/ny4h-p12-diag-02/20261215T053347422987Z/RESULTS.md)
- [USD10,000 full results](../../backtests/ny4h-p12-fill-01/20261215T053347422987Z/RESULTS.md)
- [External-agent prompt](REVIEW_PROMPT.md)
- [Research source and exact diff](../../ea/experiments/fill01/README.md)
- [Machine-readable comparison](summary.json)

Each arm includes actual SET/INI, native HTML and unchanged PNGs, agent/tester journals, signal/lifecycle/spec/trade CSVs, setup-audit JSON, excursion/exit JSON and SHA256 manifests. The tracks have distinct pointers and namespaces. `baseline-integrity.json` confirms the protected December11 package, original protocol and old pointers are unchanged. No PR, active database update or live/demo trading is part of this work.
