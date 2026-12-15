# Strategy database (`E:\4NY Sclap\strategy_db`)

## Latest database audit — 2026-12-15

The read-only [audit and review snapshot](../review/database-audit-20261215T123740032184Z/README.md)
confirms SQLite integrity and foreign keys are healthy. The registry has five
strategies, four standardized profiles, 35 lifecycle records, 18 version
snapshots, 36 experiment definitions and 37 decisions. All 29 database fixture
tests passed. No working database data was changed by the export.

Five artifact records have stale fingerprints across two changed files: the
shared BacktestControls.mqh and the BackBurner EA source. Two legacy NY4H
lifecycle phases and its opportunity-control record remain UNKNOWN. All four
standardized profiles still require implementation alignment. Saved backtests
exist under `backtests/`, but `research_runs` and `research_results` each contain
zero rows; uploading a snapshot does not import or admit those results.

## Standardized rulebook profiles - 2026-12-15
Four supplied normalized profiles are now stored in `trading_strategies`, mapped
to existing strategy IDs. Query `strategy_rulebook_four_columns` for Entry Window,
Trigger, Confirmation and Trade Management. The core registry remains five rows.
Read [STANDARDIZED_PROFILES.md](STANDARDIZED_PROFILES.md) before using them:
the imported requirements differ from V2 code and are marked proposed, not implemented.
Input: `standardized_strategies.json`; structured export:
`exports/standardized_four_columns.json`. No EA parameters changed on import.
NY4H's latest profile correction is00:00-04:00 NY reference,04:00-16:00 entry,
outside-close then inside-close confirmation, sweep-tip SL and fixed2R target.
The V2 EA remains a separately tested noon-range variant until explicitly aligned.

SQLite store for strategy definitions, deterministic rules, parameters, setups,
evidence status, hash-bound artifacts and future trade attribution.

## Files

| File | Purpose |
|---|---|
| `schema.sql` | Table definitions (idempotent, `CREATE ... IF NOT EXISTS`) |
| `seed_*.sql` | One file per recorded strategy (`INSERT OR REPLACE`) |
| `build_db.py` | Applies schema + all seeds, hashes the EA source, prints verification |
| `strategies.db` | The database (generated) |
| `queries.sql` | Read-only inspection queries |

## Rebuild

```powershell
Set-Location "E:\4NY Sclap\strategy_db"
python build_db.py
```

Idempotent: re-running refreshes seeds and the artifact hash without duplicating rows.

## Recorded strategies

| id | code | version | status | edge |
|---|---|---|---|---|
| `ny-4h-range-5m-reentry` | `NY4H_5M_REENTRY` | v1+bt1 | CANDIDATE | UNVERIFIED |
| fxa-ema8-21-m5-pullback | FXA_EMA821_M5 | v1-research | PARKED | UNVERIFIED |
| pivot-ema-rsi-scalper-v148 | PIVOT_EMA_RSI_V148 | 1.48+bt1 | CANDIDATE | UNVERIFIED |
| btc-scalp-bias-v300 | BTC_SCALP_BIAS_V300 | 3.00+bt1 | CANDIDATE | UNVERIFIED |
| tcg-backburner-btc-m5-research | TCG_BACKBURNER_BTC_M5 | v1-research | DRAFT | UNVERIFIED |

## Governance note

A row in this database is a **record**, not an approval, not a signal, and not
evidence of edge. `strategy_evidence` carries the status of every performance
claim; `strategy_fit_checks` carries readiness blockers; `strategy_parameters`
marks which values are frozen versus still open.

Adding a strategy to the governed `mt5-1144985` card registry
(`claude/handoff/strategy-cards/REGISTRY-v*.md`) is a separate step that requires
a named, owner-approved mission under that repository's `AGENTS.md`. This
database does not grant that authority.

## Required lifecycle features for every new strategy

Every strategy must explicitly describe:
1. Trigger preparation: reference levels, data and prerequisites.
2. Session eligibility: permitted clock times and timezone.
3. Opportunity window: market admission conditions, opening, expiry and invalidation.
4. Armed setup: what arms the setup and what cancels or expires it.
5. Entry confirmation: exact evidence required before entry.
6. Execution: order timing/type, direction, gates and fill handling.
7. Trade management: risk sizing, SL/TP, ongoing management and exit policy.

Range formation is trigger preparation, not an opportunity window.
Use lifecycle_template.sql.example when writing a new seed. Store source rules
in specification and actual code behavior separately in implementation.
Each phase has status DEFINED, UNKNOWN or NOT_APPLICABLE (with a reason).
Do not invent missing rules; UNKNOWN remains an explicit unresolved decision.

A database trigger creates all seven UNKNOWN records for every new strategy,
including direct SQL inserts. The builder checks phase coverage and reports
unresolved phases. strategy_lifecycle_gaps exposes missing or UNKNOWN records.
Presence of a record is not backtest readiness: resolve UNKNOWN decisions and
validate the implementation before relying on results.

The NY4H record leaves opportunity_window and the exact session cutoff UNKNOWN.
Its EA behavior is recorded separately. The lifecycle update also corrects the
written long/short target formula signs. No EA behavior was changed.

## Research ledger upgrade

See RESEARCH_WORKFLOW.md for immutable strategy snapshots, experiment tracking,
reproducible run manifests, structured results, evidence-backed decisions and
structured opportunity controls. research_schema.sql is applied automatically by
build_db.py. Use research.py to record actual research; JSON templates are in examples/.
The builder now backs up the database and applies migration/seeds atomically.
No historical backtest or performance evidence is created by the upgrade.

The FXA candidate specification is specs/FXA_EMA821_M5_v1_research.md. It distinguishes published rules from assistant-proposed research definitions. It has no EA or performance results.

## Prepared MT5 comparison
Pivot v1.48 source is now copied into the project. Original sources are archived
under ea/originals. Both implemented EAs have a tester-only adapter; see
../backtests/README.md. Preparation does not start MT5 or execute trades.
Run python strategy_db/prepare_backtests.py after a database rebuild to regenerate
compiled packages and presets. FXA is parked; BTCUSD Scalp Bias v3.00 replaces it in active comparison.

External named-trader candidate: Dan McDermitt/TheChartGuys BackBurner. See specs/TCG_BACKBURNER_BTC_M5_v1_research.md. The EA is our independent numerical adaptation, not official/proprietary trader code.
