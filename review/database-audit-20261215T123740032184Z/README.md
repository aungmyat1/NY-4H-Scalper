# Strategy database review snapshot

Read-only audit and consistent SQLite export. The working database was not rebuilt or edited. Original version history, decisions, unknown fields and source fingerprints are preserved.

## Checks

- SQLite integrity: **ok**; foreign-key violations: **0**.
- Separate database fixture test command completed in this session: **29 passed, 0 failed**.
- Verified SHA-256 digests for **18 immutable version snapshots**.
- Exported snapshot integrity and all table counts match the source.
- Source database byte hash is identical before and after export.

## Catalogue

| Strategy | Version | Status | Edge |
|---|---|---|---|
| BTCUSD Scalp Bias and Liquidity Sweep | 3.00+bt1 | CANDIDATE | UNVERIFIED |
| H1/M5 EMA pullback - FX Academy inspired research variant | v1-research | PARKED | UNVERIFIED |
| First 4H NY Range Breakout & 5M Re-Entry Scalping | v1+bt1 | CANDIDATE | UNVERIFIED |
| Pivot EMA RSI Scalper v1.48 | 1.48+bt1 | CANDIDATE | UNVERIFIED |
| Dan McDermitt BackBurner-inspired BTC research EA | v1-research | DRAFT | UNVERIFIED |

The five registry entries include four standardized rulebook profiles and 35 lifecycle records. The four profiles map to existing entries; they are not four additional strategies.

## Findings requiring review

1. **5 stale artifact records across 2 changed files.** The shared BacktestControls.mqh hash is stale for four strategies; the BackBurner source hash is also stale. Current bytes are bundled separately; stored historical fingerprints have not been refreshed. This is source-version drift, not SQLite corruption.
2. **NY4H legacy lifecycle remains unresolved:** opportunity_window and session_eligibility are UNKNOWN; its opportunity-control record is also UNKNOWN. The later standardized profile supplies explicit hours, but it has not reconciled every older registry/lifecycle record.
3. **All four profiles are PROPOSED_REQUIRES_ALIGNMENT.** A database rule is not proof that a saved EA implements it. Research P12 and V2 wrappers remain separately labelled variants.
4. **research_runs=0 and research_results=0.** Saved backtests and chart evidence are in repository files, not in the governed SQL ledger. No result or admission is manufactured by this upload.

## Package

- strategies.snapshot.db: open with DB Browser for SQLite or sqlite3.
- database.sql: complete readable schema/data dump; import into a new database.
- audit.json: actual counts, findings, source/current hashes and profile records.
- schema-objects.json: tables, views, indexes and triggers.
- definitions/: schemas, seeds, importer, builder, tests and documentation.
- current-registered-files/: current source/spec/include bytes, including changed dependencies.
- SHA256SUMS.txt: file integrity manifest.

Review priorities: reconcile current source versions with new explicit snapshots; resolve lifecycle differences from owner-selected rules; import historical runs only with complete manifests and linked evidence. Do not overwrite old snapshots, erase UNKNOWN decisions, treat zero exposure as performance validation, or mark a strategy approved merely because it is registered.

Reproduce read-only export: `python tools/export_strategy_database.py`. Run the database fixture tests separately: `python -m unittest discover -s strategy_db -p "test_*.py" -v`. No terminal copy, EA setting, live/demo order or PR is part of this export.
