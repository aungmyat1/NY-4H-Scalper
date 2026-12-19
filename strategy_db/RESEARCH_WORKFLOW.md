# Research database workflow

The editable strategy register describes the current idea. The research ledger
preserves historical specifications, experiments, manifests, results and decisions.

## Tables
- research_versions: content-addressed immutable snapshots of strategy identity,
  rules, parameters, setups, sessions, lifecycle, opportunity controls and artifacts.
- research_experiments: hypothesis, change reason and predeclared acceptance criteria.
- research_runs: experiment/version identity, run type, split role and hashed manifest.
- research_artifacts: report/journal/trade-file paths, sizes and SHA256 evidence.
- research_results: completed/failed/cancelled outcome and structured metrics.
- research_decisions: append-only PASS/FAIL/BLOCKED reviews for COMPILE, RULES,
  BACKTEST and FORWARD stages, with local evidence-file hashes.
- strategy_opportunity_controls: separate admission, opening, expiry, invalidation,
  consumption and rearm rules. DEFINED requires every control plus a source.

Lifecycle prose is retained. Structured opportunity rules remain UNKNOWN for NY4H;
the migration does not invent missing rules or change the EA.

## Build and snapshot
From the project root:
    python strategy_db/build_db.py

The builder backs up an existing database using SQLite backup, applies both
schemas and all seeds in one transaction, checks integrity and captures snapshots.
Same content yields the same version ID; changed content yields a new version.
Mutable seed-owned definitions are refreshed from seed SQL. Update the seed when
changing those definitions, otherwise rebuilding restores the seed definition.
Only strategy IDs actually represented by the supplied seed files have their
seed-owned child rows refreshed. Unseeded/manual strategies and their definitions
survive a rebuild; seed-covered manual edits must first be promoted into seeds.
The read-only CI regression checks both seed repeatability and unseeded preservation.
Current source paths are local to this machine; relocating them changes snapshots.

For an explicit snapshot after recording a deliberate change:
    python strategy_db/research.py snapshot ny-4h-range-5m-reentry

No snapshot is an approval or proof of edge.

## Register an experiment and run
Copy examples/*.json.example into working .json files and replace ALL placeholders
with actual observations. Null numeric fields intentionally prevent running an
unfinished template. No example records are automatically imported.

    python strategy_db/research.py experiment path/to/experiment.json
    python strategy_db/research.py run path/to/run.json

A run requires exact symbol specs, broker/server/build, account settings, dates
with UTC offsets, tick/data identity and coverage, historical timezone schedule,
cost/fill assumptions, dataset split/selection policy and risk limits.
It hashes the actual source, EX5 and SET files at import. Source must match a
source artifact in its specification snapshot. Hashes identify supplied files;
they do not prove that EX5 was compiled from that source. Retain the compile log.

Use TRAIN, VALIDATION, HOLDOUT, FORWARD or DIAGNOSTIC split roles explicitly.
A declared HOLDOUT is a label, not technical access control. Record all tried
experiments, including failures; do not silently select only winners.

This command registers a manifest; it does not launch or verify an MT5 test.
Record actual execution outcomes separately. No account credentials belong here.

## Import observed results
    python strategy_db/research.py result path/to/result.json

Use actual tester report/journal output; this tool does not parse MT5 reports.
Attach evidence files and supply metrics. Costs are in account currency:
commission is nonnegative cost; swap_net is signed P&L. Define other net-cost
treatment and whether slippage/spread are already reflected in notes.
Use additional metrics for profit factor, exposure, MAE/MFE, robustness and
confidence estimates where available. Missing measures must not be fabricated.

## Record validation decisions
    python strategy_db/research.py decision path/to/decision.json
    python strategy_db/research.py summary

Backtest/forward PASS requires a completed matching run and evidence.
A human-reviewed PASS does not automatically calculate acceptance criteria,
prove statistical significance, or promote the strategy to live trading.
Earlier decisions remain stored; latest decisions are exposed by a view.
No decisions or performance results are invented by migration.

## Preservation and limitations
Research records reject UPDATE and DELETE through schema triggers; correct errors
with a new record/experiment/run/decision. Do not use INSERT OR REPLACE on ledger
tables. Keep backups and original report/input/code files: hashing records identity,
not permanent file storage. File paths can later disappear or content can change.
SQLite owners can alter schema; this is research history protection, not tamper-proof
storage or access control.

Legacy strategy_validation_runs and strategy_trades remain intact. They are not
automatically treated as reproducible research records because missing metadata
must be supplied before import. Trade/fill reconciliation and automatic report
ingestion are not implemented yet.

## Verification
    python -m unittest discover -s strategy_db -p "test_*.py" -v
