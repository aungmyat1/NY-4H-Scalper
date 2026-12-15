# External agent handoff: completed MT5 diagnostics

Read this first for the new runtime evidence. The repository's earlier review/
export and original handoff describe a pre-execution baseline and remain historical.

## Requested independent review

Inspect the saved evidence and code. Verify report/journal metrics, source parity,
SHA-256 manifests, actual presets, entry-window assumptions, fills and risk sizing.
Identify defects and distinguish measured behavior from untested interpretations.
Review only: do not place trades, restart MT5 or launch new tests without a new
user instruction. Do not infer profitability from this single session.

## Start here

- [NY4H isolated priorities1/2 test](ny4h-p12/20261215T050623888171Z/runs/20261215T051000372952Z/RESULTS.md):
  closed-H1 trend/range gate and0.3 M5 ATR+spread sweep stop tested in a four-arm
  December11 comparison, with existing2R/cutoff management unchanged.16 helper
  checks pass; both EAs compile cleanly. All four USD100/0.25%-risk arms place
  zero orders due to monetary/spread/regime gates. This establishes gate behavior,
  not positive expectancy. External performance benchmark was dropped by owner.

- [Current NY4H first4H database correction](../review/ny4h-first4h-20261215/README.md):
  owner restored00:00-04:00 NY reference,04:00-16:00 eligibility, outside-close /
  subsequent inside-close confirmation, sweep-tip SL and fixed2R/session cutoff.
  Only the NY profile changed in both DBs; other profiles/history preserved.
 29 database tests pass. This does not change the V2 noon-range EA or old results.

- [Standardized database profiles](../strategy_db/STANDARDIZED_PROFILES.md):
  four supplied normalized rulebooks imported additively into workspace/demo-copy
  databases, with four-column JSON view/export and stable mappings. Existing five
  strategies and research history preserved. Profiles are proposed requirements;
  V2 implementation differences remain explicit. Reviewer snapshot/report:
  `review/standardized-20261215/`.27 database tests pass; no EA/preset changes.

- [V2 four-EA rulebook upgrades](rulebook-v2/20261215T040948203689Z/RESULTS.md):
  user selected NY08:00-12:00, entries after noon. Versioned tester-only variants
  implement structural stops, directional filters, explicit exits and0.25% risk.
  All compile cleanly;29 shared-rule checks pass. Four primary USD100 tests place
  no trades; NY minimum-lot risk exceeds budget. A clearly separate0.01-lot NY
  execution-only supplement nets+USD2.53 but breaches the primary risk budget.
  Old source/results and the terminal database copy remain unchanged.

- [Four-strategy first-net-winner profiles](first-net-win/20261215T033538191188Z/RESULTS.md):
  user selected valid entries with a first fully closed net winner entry halt.
  New tester-only controls also latch a 2% initial-equity loss entry halt; existing
  positions retain native management. This is not a maximum-loss guarantee and
  does not guarantee a winning trade. Pivot uses the prior market-entry variant.
  Baseline packages and earlier comparisons remain preserved.

- [BackBurner v1.01 diagnostic fix and rerun](backburner/20261214T200121182002Z/runs/20261214T200148678749Z/RESULTS.md):
  added H1/lifecycle diagnostics and deferred M5 bar consumption until data reads
  succeed. Entry thresholds unchanged. 24 H1 checks produced zero contexts:
  breakout, EMA alignment and rising EMA all failed. Zero data waits and requests;
  zero trades, USD100 unchanged. This explains the rerun's no-entry result.

- [BackBurner completed diagnostic](backburner/20261214T195643312955Z/runs/20261214T195812880706Z/RESULTS.md):
  zero trades on the same session, USD100 unchanged; 651328 ticks / 288 bars.
  No order request logged. Exact skipped-condition cause is unproven because the
  source does not trace all context/setup/guard exits. DRAFT status retained.

- [Pivot session execution variant and rerun](pivot-session/20261214T194947849901Z/RESULTS.md):
  user subsequently requested Pivot to execute in the same NY session. Native
  market mode with the original 15% spread cap filled one short, net -USD13.49.
  This is separate from the original three-strategy comparison. The preliminary
  30% limit-mode experiment accepted then immediately cancelled its pending order;
  both attempts are retained in `pivot-session/`. Signal rules/source unchanged.

- [Three-strategy comparison](comparisons/20261214T193549684251Z/COMPARISON.md)
- [Error review](ERROR_REVIEW_20261215.md)
- [NY4H run notes](short/20261214T151417049070Z/runs/20261214T193020Z/RESULTS.md)
- [Machine-readable comparison](comparisons/20261214T193549684251Z/comparison.json)

## Run inventory

| Strategy | Evidence directory | Net P/L | Trades | Max equity DD |
|---|---|---:|---:|---:|
| NY4H | short/20261214T151417049070Z/runs/20261214T193020Z | +26.60 | 1 | 31.43% |
| Pivot EMA RSI | comparisons/20261214T193549684251Z/pivot-ema-rsi-scalper-v148 | 0.00 | 0 | 0.00% |
| BTC Scalp Bias | comparisons/20261214T193549684251Z/btc-scalp-bias-v300 | -19.02 | 1 | 28.05% |

Each evidence directory contains a native MT5 HTML report, input SET, effective
INI, tester/agent journals and SHA256SUMS.txt. The source, include and compiled
binary for NY4H are in its parent preparation directory; the other two store them
in their evidence directories. NY4H's journal includes the excluded first attempt;
the later 1:500, 651328-tick run is the reported result. No TCG/FXA run is claimed.

Shared conditions: BTCUSD M5, 2026.12.11-2026.12.12 broker date boundaries,
USD100, confirmed 1:500, fixed 0.1 lot, entry window 15:00-23:00 broker,
intended 08:00-16:00 NY, common session-end close. Tester build 6410;
651328 ticks / 288 bars each; native reports show 100% real ticks. Nonvisual.
The NY4H baseline was run first; the two other EAs were then freshly compiled
and run serially in the same isolated portable terminal with synchronized history.

## Issues to resolve

1. Fixed lots did not equalize stop risk. NY4H had about USD60.29 initial stop
   exposure; BTC Bias about USD18.56. Percentage risk inputs were bypassed.
2. Pivot's logged spread rejection explains its observed rejected setup, but
   silent filters and all position-management branches remain unvalidated.
3. Broker probe output is inconclusive: tick size 0.01, tick value zero,
   zero calculated P/L and margin error 4758. Read the error review before
   attributing this to the broker; readiness/timing was not established.
4. NY4H opportunity/session specification and historical timezone assumptions
   remain provisional. Research admission has not occurred.
5. All reported commissions/swaps were zero; independently assess cost realism.

Tools: tools/prepare_short_backtest.py, tools/run_short_comparison.py,
ea/BrokerSpecProbe.mq5. Runtime paths and timestamps are provenance, not portable
launch instructions. Host-generated UTC folder names differ from the user-facing
execution date 2026-12-15 Asia/Rangoon. Private terminal account caches, broker
passwords, downloaded tick databases and portable terminal executables are not
included in this evidence upload.
