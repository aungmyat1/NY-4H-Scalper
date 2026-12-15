# External agent review — NY4H P1/P2 multi-day experiments

Review the artifacts on branch `review/mt5-diagnostics-20261215`. This is an
evidence package for external review, not a pull request or an authorization to
trade. Start with `SUMMARY.md` in this directory and the two experiment
`RESULTS.md` files linked there.

The fixed design is BTCUSD M5 real ticks, November30–December11,2026 inclusive
broker dates, manual broker-to-NY shift−7, 00:00–04:00 NY reference range,
04:00–16:00 NY entry window, closed-outside then closed-inside setup, fixed2R,
daily16:00 cutoff, 0.25% current-equity risk and strict minimum-lot rejection.
Each track has control, H1-only, buffer-only and combined arms. Initial capital
is USD100 in DIAG-02 and USD10,000 in FILL-01. The equity/risk regime is
explicitly separate; do not pool their monetary results. Both weekend dates
remain included. P3/P4 and all other strategies remain unchanged.

Please audit the following and report findings by severity with file evidence:

1. Compare `ea/experiments/fill01/SOURCE_DIFF.patch` with the frozen December11
   source. Verify identical P1 and P2 formulas, closed-bar indexing, original
   signal state behavior, no hidden stop cap/fixed-volume fallback, no new
   fast-reclaim, partial, breakeven, trailing or target changes.
2. Check the explicit daily envelope: native three fills per NY date, first
   fully closed net winner and 2% day-start-equity entry halts, daily resets,
   daily16:00 cutoff on the first available tick. Distinguish observed branches
   from unexercised branches and verify partial NY boundary coverage.
3. Reconcile input SETs, compiled binary/source hashes, protocol hashes,
   native tick/bar/quality counts, broker specs and actual filling mode.
   Only the P1/P2 switches differ among arms, and only simulated initial
   capital/identifiers differ between tracks.
4. Recalculate signal budgets from current equity, minimum-lot risk,
   rounded volume and final actual-side `OrderCalcProfit` guard. Flag any
   sizing inefficiency separately from risk-cap violations; do not alter
   sizing or increase risk merely to create fills.
5. Reconcile native trade counts/net P/L with linked-position trades and
   attributed commission/swap/fees. Verify SL/TP/cutoff classifications,
   initial risk, signed MAE/MFE R, entry/stop slippage points, directional
   results and longest losing streak. Separate historical no-delay execution
   observations from claims about live liquidity or latency.
6. Audit all twelve NY dates, including actual weekend setup counts rather
   than assuming zero. Check daily winner halts reset on later NY dates.
   Confirm zero-fill metrics remain undefined and no exposure is not
   presented as validated execution/risk management.
7. Inspect December11 10:25 long events, including prior daily-winner/native
   cap interactions. Do not assume it was filled or blocked by H1 in the
   capital experiment merely because a prior diagnostic showed that gate.
8. Verify `BASELINE_PROTECTION.json`, `baseline-integrity.json` and SHA256 files
   preserve the prior December11 package, original protocol and old pointers.
   Review whether this development sample warrants any further research;
   do not claim profitability or recommend activation from a small sample.

Use `result.json`, `setup-audit.json`, `signals.json`, `trades.json`, raw CSVs,
native HTML/PNGs and agent/tester journals. `chart-manifest.json` identifies
each unchanged native image. Source, compiler logs, non-trading session-check
evidence and reproduction scripts are bundled. Authentication caches and
unrelated terminal journals are deliberately excluded.

Return: verified observations, concrete defects, untested assumptions and a
suggested next *separate* experiment if justified. Do not modify the baseline,
change the active database, place orders, publish a PR, or optimize this same
sample while reviewing it.
