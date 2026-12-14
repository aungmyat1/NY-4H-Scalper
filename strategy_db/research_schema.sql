-- Research records are separate from the editable strategy register.
CREATE TABLE IF NOT EXISTS research_versions (
    version_id TEXT PRIMARY KEY,
    strategy_id TEXT NOT NULL REFERENCES strategies(id) ON DELETE RESTRICT,
    label TEXT NOT NULL CHECK(length(trim(label))>0),
    snapshot_json TEXT NOT NULL CHECK(json_valid(snapshot_json)),
    snapshot_sha256 TEXT NOT NULL CHECK(length(snapshot_sha256)=64),
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    UNIQUE(strategy_id,snapshot_sha256)
);
CREATE TABLE IF NOT EXISTS research_experiments (
    experiment_id TEXT PRIMARY KEY,
    version_id TEXT NOT NULL REFERENCES research_versions(version_id),
    hypothesis TEXT NOT NULL CHECK(length(trim(hypothesis))>0),
    change_reason TEXT NOT NULL CHECK(length(trim(change_reason))>0),
    acceptance_json TEXT NOT NULL CHECK(json_valid(acceptance_json) AND json_type(acceptance_json)='object'),
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    UNIQUE(experiment_id,version_id)
);
CREATE TABLE IF NOT EXISTS research_runs (
    run_id TEXT PRIMARY KEY,
    experiment_id TEXT NOT NULL,
    version_id TEXT NOT NULL,
    run_type TEXT NOT NULL CHECK(run_type IN ('BACKTEST','FORWARD_DEMO','LIVE_RECONCILIATION','DRY_RUN')),
    split_role TEXT NOT NULL CHECK(split_role IN ('TRAIN','VALIDATION','HOLDOUT','FORWARD','DIAGNOSTIC')),
    manifest_json TEXT NOT NULL CHECK(json_valid(manifest_json) AND json_type(manifest_json)='object'),
    manifest_sha256 TEXT NOT NULL CHECK(length(manifest_sha256)=64),
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    FOREIGN KEY(experiment_id,version_id) REFERENCES research_experiments(experiment_id,version_id)
);
CREATE TABLE IF NOT EXISTS research_artifacts (
    artifact_id TEXT PRIMARY KEY,
    run_id TEXT NOT NULL REFERENCES research_runs(run_id),
    kind TEXT NOT NULL CHECK(kind IN ('REPORT','JOURNAL','TRADES','OTHER')),
    path TEXT NOT NULL,
    sha256 TEXT NOT NULL CHECK(length(sha256)=64),
    bytes INTEGER NOT NULL CHECK(bytes>=0),
    UNIQUE(run_id,kind,path)
);
CREATE TABLE IF NOT EXISTS research_results (
    run_id TEXT PRIMARY KEY REFERENCES research_runs(run_id),
    outcome TEXT NOT NULL CHECK(outcome IN ('COMPLETED','FAILED','CANCELLED')),
    trade_count INTEGER NOT NULL CHECK(trade_count>=0),
    net_profit REAL,
    currency TEXT,
    expectancy_r REAL,
    max_drawdown_pct REAL CHECK(max_drawdown_pct BETWEEN 0 AND 100),
    commission REAL CHECK(commission>=0),
    swap_net REAL,
    rejection_count INTEGER CHECK(rejection_count>=0),
    metrics_json TEXT NOT NULL CHECK(json_valid(metrics_json) AND json_type(metrics_json)='object'),
    evidence_artifact_id TEXT NOT NULL REFERENCES research_artifacts(artifact_id),
    notes TEXT NOT NULL,
    created_at TEXT NOT NULL DEFAULT (datetime('now'))
);
CREATE TRIGGER IF NOT EXISTS results_same_run BEFORE INSERT ON research_results
WHEN NOT EXISTS (SELECT 1 FROM research_artifacts WHERE artifact_id=NEW.evidence_artifact_id AND run_id=NEW.run_id)
BEGIN SELECT RAISE(ABORT,'Result evidence must belong to its run'); END;

CREATE TABLE IF NOT EXISTS research_decisions (
    decision_id INTEGER PRIMARY KEY,
    version_id TEXT NOT NULL REFERENCES research_versions(version_id),
    stage TEXT NOT NULL CHECK(stage IN ('COMPILE','RULES','BACKTEST','FORWARD')),
    verdict TEXT NOT NULL CHECK(verdict IN ('PASS','FAIL','BLOCKED')),
    reviewer TEXT NOT NULL CHECK(length(trim(reviewer))>0),
    rationale TEXT NOT NULL CHECK(length(trim(rationale))>0),
    evidence_path TEXT NOT NULL,
    evidence_sha256 TEXT NOT NULL CHECK(length(evidence_sha256)=64),
    run_id TEXT REFERENCES research_runs(run_id),
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    CHECK(verdict<>'PASS' OR stage NOT IN ('BACKTEST','FORWARD') OR run_id IS NOT NULL)
);
CREATE TRIGGER IF NOT EXISTS decisions_same_version BEFORE INSERT ON research_decisions
WHEN NEW.run_id IS NOT NULL AND NOT EXISTS
 (SELECT 1 FROM research_runs WHERE run_id=NEW.run_id AND version_id=NEW.version_id)
BEGIN SELECT RAISE(ABORT,'Decision run must belong to its version'); END;
CREATE TRIGGER IF NOT EXISTS decisions_completed_run BEFORE INSERT ON research_decisions
WHEN NEW.verdict='PASS' AND NEW.stage IN ('BACKTEST','FORWARD') AND NOT EXISTS (
 SELECT 1 FROM research_runs r JOIN research_results s USING(run_id)
 WHERE r.run_id=NEW.run_id AND s.outcome='COMPLETED'
 AND ((NEW.stage='BACKTEST' AND r.run_type='BACKTEST')
 OR (NEW.stage='FORWARD' AND r.run_type='FORWARD_DEMO')))
BEGIN SELECT RAISE(ABORT,'PASS requires a completed run of the appropriate type'); END;

CREATE TABLE IF NOT EXISTS strategy_opportunity_controls (
    strategy_id TEXT PRIMARY KEY REFERENCES strategies(id) ON DELETE CASCADE,
    status TEXT NOT NULL DEFAULT 'UNKNOWN' CHECK(status IN ('DEFINED','UNKNOWN','NOT_APPLICABLE')),
    admission_condition TEXT,
    opening_event TEXT,
    expiry_rule TEXT,
    invalidation_rule TEXT,
    consumption_rule TEXT,
    rearm_rule TEXT,
    source_ref TEXT,
    CHECK(status<>'DEFINED' OR (
      length(trim(coalesce(admission_condition,'')))>0 AND
      length(trim(coalesce(opening_event,'')))>0 AND
      length(trim(coalesce(expiry_rule,'')))>0 AND
      length(trim(coalesce(invalidation_rule,'')))>0 AND
      length(trim(coalesce(consumption_rule,'')))>0 AND
      length(trim(coalesce(rearm_rule,'')))>0 AND
      length(trim(coalesce(source_ref,'')))>0)),
    CHECK(status<>'NOT_APPLICABLE' OR length(trim(coalesce(source_ref,'')))>0)
);
CREATE TRIGGER IF NOT EXISTS opportunity_initialize AFTER INSERT ON strategies
BEGIN INSERT INTO strategy_opportunity_controls(strategy_id) VALUES (NEW.id); END;
INSERT OR IGNORE INTO strategy_opportunity_controls(strategy_id) SELECT id FROM strategies;

CREATE VIEW IF NOT EXISTS research_run_summary AS
SELECT r.run_id,r.version_id,r.experiment_id,r.run_type,r.split_role,
       COALESCE(s.outcome,'NOT_REPORTED') outcome,s.trade_count,s.net_profit,
       s.currency,s.expectancy_r,s.max_drawdown_pct
FROM research_runs r LEFT JOIN research_results s USING(run_id);

CREATE VIEW IF NOT EXISTS research_latest_decisions AS
SELECT d.* FROM research_decisions d WHERE d.decision_id=(
 SELECT max(x.decision_id) FROM research_decisions x
 WHERE x.version_id=d.version_id AND x.stage=d.stage);

CREATE TRIGGER IF NOT EXISTS immutable_research_versions_update
BEFORE UPDATE ON research_versions
BEGIN SELECT RAISE(ABORT,'Research history is immutable; create a new record'); END;

CREATE TRIGGER IF NOT EXISTS immutable_research_versions_delete
BEFORE DELETE ON research_versions
BEGIN SELECT RAISE(ABORT,'Research history is immutable; create a new record'); END;

CREATE TRIGGER IF NOT EXISTS immutable_research_experiments_update
BEFORE UPDATE ON research_experiments
BEGIN SELECT RAISE(ABORT,'Research history is immutable; create a new record'); END;

CREATE TRIGGER IF NOT EXISTS immutable_research_experiments_delete
BEFORE DELETE ON research_experiments
BEGIN SELECT RAISE(ABORT,'Research history is immutable; create a new record'); END;

CREATE TRIGGER IF NOT EXISTS immutable_research_runs_update
BEFORE UPDATE ON research_runs
BEGIN SELECT RAISE(ABORT,'Research history is immutable; create a new record'); END;

CREATE TRIGGER IF NOT EXISTS immutable_research_runs_delete
BEFORE DELETE ON research_runs
BEGIN SELECT RAISE(ABORT,'Research history is immutable; create a new record'); END;

CREATE TRIGGER IF NOT EXISTS immutable_research_artifacts_update
BEFORE UPDATE ON research_artifacts
BEGIN SELECT RAISE(ABORT,'Research history is immutable; create a new record'); END;

CREATE TRIGGER IF NOT EXISTS immutable_research_artifacts_delete
BEFORE DELETE ON research_artifacts
BEGIN SELECT RAISE(ABORT,'Research history is immutable; create a new record'); END;

CREATE TRIGGER IF NOT EXISTS immutable_research_results_update
BEFORE UPDATE ON research_results
BEGIN SELECT RAISE(ABORT,'Research history is immutable; create a new record'); END;

CREATE TRIGGER IF NOT EXISTS immutable_research_results_delete
BEFORE DELETE ON research_results
BEGIN SELECT RAISE(ABORT,'Research history is immutable; create a new record'); END;

CREATE TRIGGER IF NOT EXISTS immutable_research_decisions_update
BEFORE UPDATE ON research_decisions
BEGIN SELECT RAISE(ABORT,'Research history is immutable; create a new record'); END;

CREATE TRIGGER IF NOT EXISTS immutable_research_decisions_delete
BEFORE DELETE ON research_decisions
BEGIN SELECT RAISE(ABORT,'Research history is immutable; create a new record'); END;

CREATE TRIGGER IF NOT EXISTS no_replace_research_versions
BEFORE INSERT ON research_versions
WHEN EXISTS(SELECT 1 FROM research_versions WHERE version_id=NEW.version_id OR (strategy_id=NEW.strategy_id AND snapshot_sha256=NEW.snapshot_sha256))
BEGIN SELECT RAISE(ABORT,'Existing research record cannot be replaced'); END;

CREATE TRIGGER IF NOT EXISTS no_replace_research_experiments
BEFORE INSERT ON research_experiments
WHEN EXISTS(SELECT 1 FROM research_experiments WHERE experiment_id=NEW.experiment_id)
BEGIN SELECT RAISE(ABORT,'Existing research record cannot be replaced'); END;

CREATE TRIGGER IF NOT EXISTS no_replace_research_runs
BEFORE INSERT ON research_runs
WHEN EXISTS(SELECT 1 FROM research_runs WHERE run_id=NEW.run_id)
BEGIN SELECT RAISE(ABORT,'Existing research record cannot be replaced'); END;

CREATE TRIGGER IF NOT EXISTS no_replace_research_artifacts
BEFORE INSERT ON research_artifacts
WHEN EXISTS(SELECT 1 FROM research_artifacts WHERE artifact_id=NEW.artifact_id OR (run_id=NEW.run_id AND kind=NEW.kind AND path=NEW.path))
BEGIN SELECT RAISE(ABORT,'Existing research record cannot be replaced'); END;

CREATE TRIGGER IF NOT EXISTS no_replace_research_results
BEFORE INSERT ON research_results
WHEN EXISTS(SELECT 1 FROM research_results WHERE run_id=NEW.run_id)
BEGIN SELECT RAISE(ABORT,'Existing research record cannot be replaced'); END;

CREATE TRIGGER IF NOT EXISTS no_replace_research_decisions
BEFORE INSERT ON research_decisions
WHEN EXISTS(SELECT 1 FROM research_decisions WHERE decision_id=NEW.decision_id)
BEGIN SELECT RAISE(ABORT,'Existing research record cannot be replaced'); END;
