# Handoff to next reviewer

## Runtime evidence update - 2026-12-15
The three requested one-session MT5 diagnostics have now been executed.
Start at [the new external review handoff](backtests/EXTERNAL_REVIEW_20261215.md)
for reports, journals, actual settings, hashes and the error review.
The pre-execution status below is retained as historical baseline evidence.

Project: E:\4NY Sclap
Checked: 2026-12-14

## Repository status
Prepared for private GitHub review at https://github.com/aungmyat1/NY-4H-Scalper.
Verify the repository URL and commit provided with the handoff.
Source, tests and schemas are at project root. A historical database snapshot
and latest compilation evidence are exported under review/.
Read REVIEW_KNOWN_ISSUES.md before relying on the earlier readiness report.
GitHub packaging does not constitute MT5 runtime or performance validation.

## Review instruction
Independently verify the code, database and prepared packages. Do not assume the
pasted previous review's conclusions are correct. Do not launch historical tests,
place trades, attach EAs or restart MT5 during this review.

Read applicable AGENTS.md, strategy_db/README.md,
strategy_db/RESEARCH_WORKFLOW.md, backtests/README.md,
backtests/READINESS_REPORT.md and backtests/comparison_settings.json.

Expected active records (verify against database):
- ny-4h-range-5m-reentry
- pivot-ema-rsi-scalper-v148
- btc-scalp-bias-v300
- tcg-backburner-btc-m5-research

FXA EMA pullback is PARKED. TCG is an independent project adaptation of an
externally published Dan McDermitt/TheChartGuys concept, not his official EA.

## Independently observed state
- 18 Python tests pass.
- Latest package inventory links match recomputed strategy snapshots.
- Packaged EX5 hashes match inventory values.
- No runtime/performance validation established by these checks.
- All four current run-manifest.DRAFT.json files fail research.add_run admission:
  ValueError: Invalid tick_size. Admission probes were rolled back.
- NY4H auto mode derives offset from TimeCurrent()-TimeGMT(). This cannot establish
  historical broker offset in Strategy Tester: TimeGMT equals simulated server time.
  Current selected preset uses manual mode1, shift-7, avoiding that branch for the
  selected winter day. Do not claim the automatic mode is fixed.
- Previous claims that100 points on0.1lot equal USD10 require unit verification.
  With point0.01, contract1 and USD quote/account currency,100 platform points
  represent a price change1.00; simple CFD arithmetic gives USD0.10 on0.1lot.
  Use read-only OrderCalcProfit with exact open/close prices and record units.
  Do not conflate point, tick, pip and one dollar of price movement.

References:
https://www.mql5.com/en/docs/dateandtime/timegmt
https://www.mql5.com/en/docs/trading/ordercalcprofit

## Requested diagnostic profile
BTCUSD M5, USD100, requested leverage1:500, fixed0.1lot.
2026-12-11 08:00-16:00 New York; intended broker UTC+2 window15:00-23:00.
All valid trades under each EA's rules; common session-end close.
This is a diagnostic comparison, not statistically sufficient evidence of edge.

## Review priorities
1. Preserve raw observed symbol values separately from effective model fallbacks.
   Do not replace a reported zero tick size with an invented observed value just
   to satisfy admission. Record fallback provenance and verify monetary units.
2. Correct historical timezone handling; current live offset is not a historical
   DST schedule. Test boundary cases without future information.
3. Check seed-authoritative rebuilding does not silently erase unseeded strategy
   records/manual evidence or damage research history; reconcile documentation.
4. Verify immutable snapshots include relevant rules, dependencies and artifacts.
   Recompute snapshots; never use lexicographic max(version_id) as current.
5. Validate all seven strategy features and distinguish preparation/session clocks
   from actual opportunity admission, expiry, invalidation and rearming.
6. Inspect order retcodes, partial fills, broker modes, volume steps, fixed-volume
   margin checks, pending expiry and session-end liquidation.
7. Recompile changed EAs, rebuild/snapshot and regenerate packages only after fixes.
   Back up first, retain originals/history and report exact tests/evidence.
8. Separate compiled/prepared status from runtime and performance validation.

## GitHub versus local boundaries
A verified repository/commit can support source review, tests and patches.
Local Windows is required to verify installed MT5/MetaEditor, actual broker specs,
unpublished database state, compilation and staged file identity.
If no repository URL is supplied, use local project access or an owner-provided
sanitized package. Report missing access rather than inventing a repository.
