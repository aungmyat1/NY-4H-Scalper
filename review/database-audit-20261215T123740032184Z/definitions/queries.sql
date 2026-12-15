-- Read-only queries for the strategy database.
-- Run with:  sqlite3 strategy_db/strategies.db < strategy_db/queries.sql
-- or open strategies.db in any SQLite client.

-- 1. Strategy inventory
SELECT id, code, name, version, status, edge_claim
FROM strategies
ORDER BY id;

-- 2. Full rule sheet for one strategy (ordered)
SELECT step_no, rule_key, timeframe, timezone, closed_bar_required, rule_text
FROM strategy_rules
WHERE strategy_id = 'ny-4h-range-5m-reentry'
ORDER BY step_no;

-- 3. Parameters, frozen vs open
SELECT param_key, param_value, unit,
       CASE is_frozen WHEN 1 THEN 'FROZEN' ELSE 'OPEN' END AS state, notes
FROM strategy_parameters
WHERE strategy_id = 'ny-4h-range-5m-reentry'
ORDER BY is_frozen DESC, param_key;

-- 4. Direction-specific setups
SELECT setup_code, direction, condition, stop_rule, target_rule
FROM strategy_setups
WHERE strategy_id = 'ny-4h-range-5m-reentry'
ORDER BY direction;

-- 5. Evidence ledger (what is actually proven)
SELECT claim, status, evidence_type, source
FROM strategy_evidence
WHERE strategy_id = 'ny-4h-range-5m-reentry'
ORDER BY status;

-- 6. Readiness blockers: fit-check items that are not YES
SELECT item_no, question, answer, note
FROM strategy_fit_checks
WHERE strategy_id = 'ny-4h-range-5m-reentry' AND answer <> 'YES'
ORDER BY item_no;

-- 7. Open (unfrozen) decisions that must be resolved before coding
SELECT param_key, param_value, notes
FROM strategy_parameters
WHERE strategy_id = 'ny-4h-range-5m-reentry' AND is_frozen = 0
ORDER BY param_key;

-- 8. Hash-bound artifacts
SELECT kind, path, sha256, bytes
FROM strategy_artifacts
WHERE strategy_id = 'ny-4h-range-5m-reentry';

-- 9. Cross-strategy overlap map
SELECT related_id, relation, notes
FROM strategy_links
WHERE strategy_id = 'ny-4h-range-5m-reentry'
ORDER BY relation, related_id;

-- 10. Trade attribution (empty until validation runs exist)
SELECT strategy_id, symbol, direction, opened_at, closed_at, r_multiple, outcome
FROM strategy_trades
ORDER BY closed_at DESC
LIMIT 50;

-- 11. Required lifecycle features, separating recorded rules from implementation
SELECT l.strategy_id, l.phase, l.status, l.specification, l.implementation
FROM strategy_lifecycle l JOIN lifecycle_phase_types p USING(phase)
ORDER BY l.strategy_id, p.ordinal;

-- 12. Missing/unresolved lifecycle features (not a profitability verdict)
SELECT * FROM strategy_lifecycle_gaps ORDER BY strategy_id, phase;

-- 13. Immutable specification versions
SELECT version_id,strategy_id,label,snapshot_sha256,created_at
FROM research_versions ORDER BY created_at;

-- 14. All runs, including unreported/failed/cancelled runs
SELECT * FROM research_run_summary ORDER BY run_id;

-- 15. Latest evidence-backed decision per version/stage
SELECT version_id,stage,verdict,reviewer,rationale,run_id
FROM research_latest_decisions ORDER BY version_id,stage;

-- 16. Structured opportunity controls; UNKNOWN is not permission to trade
SELECT * FROM strategy_opportunity_controls;
