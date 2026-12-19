# Independent reviewer findings — NY-4H Scalper

Date: 2026-12-14
Baseline: `main` at `d6997563bab659764de9ddc3ff6edecff58bace0`
Repository: `aungmyat1/NY-4H-Scalper`
Review branch: `review/db-preservation-20261214`
Scope: code/database/export integrity and diagnostic backtest preparation only. **No Strategy Tester runs, terminal actions or orders.**

## Authority and evidence boundaries

- No `AGENTS.md` exists anywhere in the uploaded 92-entry Git tree. The available project-specific starting points are `REVIEWER_HANDOFF.md`, `REVIEW_KNOWN_ISSUES.md`, `strategy_db/README.md`, `strategy_db/RESEARCH_WORKFLOW.md` and `backtests/` documentation.
- The GitHub repository API reports visibility **public**, despite the handoff calling it a private reviewer repository. Review the intended disclosure setting.
- The historical baseline is immutable in `main`; corrections are proposed only on the named review branch. The GitHub export is not the current Windows terminal state.
- All seven lifecycle phases are present as records for every included strategy; a present row or DEFINED prose does not prove correctly implemented runtime transitions.
- Historical tester compilation logs describe the packaged baseline, not freshly compiled review-branch EA changes. No MQL5 source was changed in this review branch.

## Independent CI verification

GitHub Actions run: https://github.com/aungmyat1/NY-4H-Scalper/actions/runs/49289221245

- Python 3.13 database tests: **19 passed**, including a new regression that keeps manual/unseeded strategy child rows and audit evidence when registered seeds are rebuilt.
- Read-only `tools/verify_review_export.py` checked **33 SHA-256 artifacts** from `review/MANIFEST.sha256`, SQLite `integrity_check`, `foreign_key_check`, actual strategy statuses, seven lifecycle rows per strategy, referenced research version IDs, empty `research_runs` and `research_results`, packaged source/include equality, historical MetaEditor log success strings, and the captured M5 presets.
- These checks validate the supplied export, **not** current broker symbol specifications, completeness of historical real ticks, fresh MetaEditor compilation, or live/runtime EA behavior.
- Original `main` GitHub Actions run failed 3 database tests due to incorrect Windows path normalization on Linux. The review branch corrects that defect.

## Active strategy inventory and differentiated verdict

Active-selection SQL used by the preparation tool is `status NOT IN ('PARKED','RETIRED')`. This includes `DRAFT`; diagnostic inclusion does not mean approved or strategy-complete.

| Strategy | Snapshot status | Provenance | Seven-phase consistency | Captured compilation and export | Admission / overall verdict |
|---|---|---|---|---|---|
| NY4H Reentry | CANDIDATE | Published Data Trader rules, independent project EA implementation | 7 rows; **opportunity_window and session_eligibility UNKNOWN**; wide-breakout structural stop not frozen | EX5 / source / include / preset / compile log present and hashes pass | **BLOCKED**: rule admission and raw tick_size=0 |
| Pivot EMA RSI v1.48 | CANDIDATE | Owner terminal source + project tester adapter | 7 DEFINED rows; runtime checks still missing | Captured compile 0 errors, 0 warnings; hash/metadata parity pass | **BLOCKED**: raw tick_size=0; GTC pending expiry, 500-point BE buffer, hedging partial, daily-loss policy unverified |
| BTC Scalp Bias v3.00 | CANDIDATE | Owner terminal source + project tester adapter | 7 DEFINED rows; code semantics require checker assessment | Captured compile 0 errors, 0 warnings; hash/metadata parity pass | **BLOCKED**: raw tick_size=0; unavailable H1 bias acts neutral, daily loss is not latched, stop is ATR-based not necessarily sweep-extreme |
| TCG BackBurner-inspired BTC M5 | DRAFT | **Independent research adaptation** of published Dan McDermitt / The Chart Guys concept; **not official trader EA** | 7 DEFINED project-proposed phases, not external rule certification | Captured compile 0 errors, 0 warnings; hash/metadata parity pass | **BLOCKED**: raw tick_size=0; unverified project rules and order/confirmation behavior |

FXA EMA pullback is `PARKED`, excluded from the four exported packages; its record and history are retained.

## Cross-cutting blockers / corrective actions

1. **Run-manifest admission**: all four `review/package/*/run-manifest.DRAFT.json` files contain raw `symbol_spec.tick_size=0.0`. `research.add_run` requires a strictly positive tick size; rejection is correct. Preserve the observed zero separately from any **independently verified effective** broker price increment and P&L calculation. Never relabel an invented fallback as a broker observation.
2. **Monetary units**: the earlier baseline report's `0.1 lot × 100 points = USD 10` assertion is not supported by its stated `point=0.01` and `contract_size=1`. A 100-point change is a price move of 1.00. A simple USD-quoted linear CFD would imply 0.10 USD gross at 0.1 lot, not 10 USD. Actual monetary behavior remains **UNVERIFIED** until read-only `OrderCalcProfit` with named prices, direction and contract currency is captured. The current comparison configuration now records this distinction; frozen historical package content has not been rewritten.
3. **NY4H historical clocks**: `ServerToNewYorkTime()` derives an automatic broker offset from `TimeCurrent()-TimeGMT()`. In Strategy Tester, this is not an authoritative historical broker UTC offset. The captured selected winter preset is manual `InpNYTimeMode=1`, `InpManualNYShiftHours=-7`. This is a date-specific workaround, **not a repaired automatic DST algorithm**.
4. **NY4H opportunity rules**: range completion, indicator warmup and trading-hours eligibility are not substitutes for admission, opening event, expiry, invalidation, consumption and rearming. Source-side exact cutoff and wide-breakout structural substitution remain unspecified. Do not silently redefine them as verified.
5. **Execution and management**: read-only source inspection found shared tester-only `InpBTEnable && MQL_TESTER` gating, 0.1-lot override, pre-entry margin calculation, and session-end close requests. This does **not** establish that actual fills, partial fills, broker filling modes, stop constraints, pending cancellations, break-even/trailing transitions or closes occurred. CTrade boolean returns are not a substitute for confirmed server retcodes and deal/position reconciliation.
6. **Data quality / costs**: historical HCC/TKC file presence and M5 bars do not prove real-tick coverage or a validated broker offset throughout the interval. Commission, financing, spread realization and broker-specific leverage/margin behavior remain unresolved.
7. **Database build**: the prior global seed-owned-table refresh could remove unseeded/manual strategy child records. The review branch now identifies seeded strategy IDs via an isolated in-memory seed admission and scopes refresh/audit-SEED cleanup to those IDs. CI verifies seeded repeatability, rollback, preservation and history. The actual Windows database has **not** been migrated by this GitHub-only review.
8. **Snapshot portability**: current research snapshot payloads include absolute file paths, so moving checkouts changes snapshot identity. Treat this as a documented reproducibility limitation. No existing historical version has been rewritten.
9. **Preparation semantics**: `review/package/inventory.json` labels four records `PREPARED_FOR_DIAGNOSTIC`, but the drafts are not admitted and important runtime conditions remain unknown. Interpret this as **captured compiled/staged package evidence only**, not permission or readiness to launch.

## Comparison profile

Selected New York Friday 2026-12-11 08:00–16:00 EST = 13:00–21:00 UTC = 15:00–23:00 **if broker UTC+2**. The captured presets request BTCUSD M5, USD 100, leverage 1:500, fixed 0.1 lot, all qualifying entries (`InpBTMaxEntries=0`), `Model=4`, tester-only end-of-session liquidation. The actual broker historical offset, effective volume/margin, stop distances and terminal acceptance of `Report=` still need local verification.

## What changed on this branch

- `strategy_db/build_db.py`: seed-ID-scoped mutable-table refresh and seed audit cleanup; full Windows path normalization for Linux CI.
- `strategy_db/test_research.py`: regression test for preserving manually added unseeded strategies and related rows.
- `strategy_db/RESEARCH_WORKFLOW.md`: documented ownership/preservation semantics.
- `backtests/comparison_settings.json`: preserved raw zero broker observations, made effective tick metrics explicitly pending, corrected unsupported point/P&L statement, updated four-candidate notes and real-tick coverage caveat.
- `tools/verify_review_export.py` and `.github/workflows/review-tests.yml`: automated read-only snapshot/hash/package verification.

Original EA source and historic compiled EX5 artifacts are **unchanged**. Exported packages were not regenerated; altered comparison metadata is not yet reflected in the frozen package. No Strategy Tester was launched.

## Delivery states

| Level | Verdict |
|---|---|
| Captured MetaEditor compilation | **PASS as historical evidence for all four baseline EAs; no fresh local compile** |
| Frozen package structural integrity | **PASS** (source/include/log/preset hashes and DB linkage) |
| Research manifest admission | **BLOCKED** (observed zero tick size, missing validated effective specification) |
| Strategy rules / opportunity completeness | **BLOCKED for NY4H; independent Checker acceptance not established for the others** |
| Runtime validated | **NOT RUN** |
| Performance validated | **NOT RUN** |

**Final review verdict: SOURCE/EXPORT VERIFIED; DIAGNOSTIC ADMISSION BLOCKED.** Do not equate a successful Python CI run, prior MetaEditor compilation, or staged package with strategy validation.
