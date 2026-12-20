# MT5 strategy database review

Private research project for independent source/database review.
Four active EAs: NY4H Reentry, Pivot EMA RSI v1.48, BTC Scalp Bias v3.00,
and TCG BackBurner-inspired BTC M5. FXA EMA pullback is parked.

Start with REVIEWER_HANDOFF.md and REVIEW_KNOWN_ISSUES.md.
Read strategy_db/RESEARCH_WORKFLOW.md for the database workflow.

For folder roles, storage inventory, and the verified log compression cleanup,
see [project storage audit](review/project-storage-audit/README.md).

Live account observations: [account 29353600 history inspection, 2026-12-20](review/live-account-29353600-20261220.md).

## Source review and tests
Python3.11+; standard library only:
    python -m unittest discover -s strategy_db -p "test_*.py" -v

Build a fresh local database:
    python strategy_db/build_db.py

The seed loader resolves original E:\4NY Sclap paths against your checkout.
Rebuilding creates mutable register data and new local snapshots; it does not
replace the separately exported historical review snapshot.

## Evidence
- review/database/strategies.snapshot.db: SQLite backup of the current local DB.
- review/package/: latest prepared package, compile logs and inputs.
- review/MANIFEST.sha256: hashes of exported review evidence.
- review/EXPORT.json: export identity and local preparation identity.

Windows paths inside historical evidence describe the original machine.
Compiled artifacts are for identity inspection; do not attach them to live charts.
No historical backtest or verified profitability is represented by compilation.

## Remaining verification
Tests and compile logs are not runtime or performance validation.
Review known timezone, tick-metric and manifest-admission issues before testing.
GitHub cannot establish the current broker state or compile with the owner's
installed terminal. Local MetaEditor and broker-specific checks remain necessary.

## Provenance
TCG BackBurner is an independent project adaptation of a published trader concept,
not official trader code. Other EAs include owner-provided terminal code.
Source links and adaptation choices are recorded in the database/specifications.
