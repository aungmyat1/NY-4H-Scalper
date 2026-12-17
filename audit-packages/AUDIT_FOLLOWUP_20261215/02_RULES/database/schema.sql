CREATE TABLE strategies (
    id              TEXT PRIMARY KEY,          -- stable slug, never reused
    code            TEXT NOT NULL UNIQUE,      -- short machine code
    name            TEXT NOT NULL,
    version         TEXT NOT NULL,
    status          TEXT NOT NULL CHECK (status IN
                        ('DRAFT','CANDIDATE','TEST','VERIFIED','PARKED','RETIRED')),
    source          TEXT NOT NULL,             -- where the rules came from
    source_ref      TEXT,                      -- citation / locator inside source
    hypothesis      TEXT,
    markets         TEXT,                      -- comma-separated symbol scope
    timeframes      TEXT,                      -- comma-separated TF stack
    states          TEXT,                      -- market states the card may run in
    edge_claim      TEXT NOT NULL DEFAULT 'NONE'
                        CHECK (edge_claim IN ('NONE','UNVERIFIED','PARTIAL','VERIFIED')),
    created_at      TEXT NOT NULL DEFAULT (datetime('now')),
    updated_at      TEXT NOT NULL DEFAULT (datetime('now'))
);
CREATE TABLE strategy_rules (
    id                  INTEGER PRIMARY KEY AUTOINCREMENT,
    strategy_id         TEXT NOT NULL REFERENCES strategies(id) ON DELETE CASCADE,
    step_no             INTEGER NOT NULL,
    rule_key            TEXT NOT NULL,
    rule_text           TEXT NOT NULL,
    timeframe           TEXT,
    timezone            TEXT,
    closed_bar_required INTEGER NOT NULL DEFAULT 0 CHECK (closed_bar_required IN (0,1)),
    is_mandatory        INTEGER NOT NULL DEFAULT 1 CHECK (is_mandatory IN (0,1)),
    notes               TEXT,
    UNIQUE (strategy_id, step_no, rule_key)
);
CREATE TABLE sqlite_sequence(name,seq);
CREATE TABLE strategy_parameters (
    id            INTEGER PRIMARY KEY AUTOINCREMENT,
    strategy_id   TEXT NOT NULL REFERENCES strategies(id) ON DELETE CASCADE,
    param_key     TEXT NOT NULL,
    param_value   TEXT,
    unit          TEXT,
    is_frozen     INTEGER NOT NULL DEFAULT 0 CHECK (is_frozen IN (0,1)),
    notes         TEXT,
    UNIQUE (strategy_id, param_key)
);
CREATE TABLE strategy_setups (
    id            INTEGER PRIMARY KEY AUTOINCREMENT,
    strategy_id   TEXT NOT NULL REFERENCES strategies(id) ON DELETE CASCADE,
    setup_code    TEXT NOT NULL,
    direction     TEXT NOT NULL CHECK (direction IN ('LONG','SHORT')),
    condition     TEXT NOT NULL,
    entry_type    TEXT,
    stop_rule     TEXT,
    target_rule   TEXT,
    management    TEXT,
    invalidation  TEXT,
    UNIQUE (strategy_id, setup_code, direction)
);
CREATE TABLE strategy_evidence (
    id            INTEGER PRIMARY KEY AUTOINCREMENT,
    strategy_id   TEXT NOT NULL REFERENCES strategies(id) ON DELETE CASCADE,
    claim         TEXT NOT NULL,
    status        TEXT NOT NULL CHECK (status IN
                      ('UNVERIFIED','PARTIAL','VERIFIED','REFUTED','NOT_APPLICABLE')),
    evidence_type TEXT,                        -- backtest | forward | source_video | none
    source        TEXT,
    notes         TEXT
);
CREATE TABLE strategy_artifacts (
    id            INTEGER PRIMARY KEY AUTOINCREMENT,
    strategy_id   TEXT NOT NULL REFERENCES strategies(id) ON DELETE CASCADE,
    kind          TEXT NOT NULL,               -- ea_source | spec | source_capture | report
    path          TEXT NOT NULL,
    sha256        TEXT NOT NULL,
    bytes         INTEGER,
    UNIQUE (strategy_id, path)
);
CREATE TABLE strategy_fit_checks (
    id            INTEGER PRIMARY KEY AUTOINCREMENT,
    strategy_id   TEXT NOT NULL REFERENCES strategies(id) ON DELETE CASCADE,
    item_no       INTEGER NOT NULL,
    question      TEXT NOT NULL,
    answer        TEXT NOT NULL CHECK (answer IN ('YES','NO','PARTLY','UNKNOWN')),
    note          TEXT,
    UNIQUE (strategy_id, item_no)
);
CREATE TABLE strategy_sessions (
    id            INTEGER PRIMARY KEY AUTOINCREMENT,
    strategy_id   TEXT NOT NULL REFERENCES strategies(id) ON DELETE CASCADE,
    window_key    TEXT NOT NULL,
    start_local   TEXT NOT NULL,
    end_local     TEXT NOT NULL,
    timezone      TEXT NOT NULL,
    notes         TEXT,
    UNIQUE (strategy_id, window_key)
);
CREATE TABLE strategy_links (
    id                INTEGER PRIMARY KEY AUTOINCREMENT,
    strategy_id       TEXT NOT NULL REFERENCES strategies(id) ON DELETE CASCADE,
    related_id        TEXT NOT NULL,
    relation          TEXT NOT NULL,           -- overlaps | supersedes | derived_from | registry_ref
    related_source    TEXT,
    related_sha256    TEXT,
    notes             TEXT,
    UNIQUE (strategy_id, related_id, relation)
);
CREATE TABLE strategy_changelog (
    id            INTEGER PRIMARY KEY AUTOINCREMENT,
    strategy_id   TEXT NOT NULL REFERENCES strategies(id) ON DELETE CASCADE,
    version       TEXT NOT NULL,
    change        TEXT NOT NULL,
    changed_at    TEXT NOT NULL DEFAULT (datetime('now')),
    UNIQUE (strategy_id, version)
);
CREATE TABLE strategy_validation_runs (
    id            INTEGER PRIMARY KEY AUTOINCREMENT,
    strategy_id   TEXT NOT NULL REFERENCES strategies(id) ON DELETE CASCADE,
    run_id        TEXT NOT NULL UNIQUE,
    run_type      TEXT,                        -- backtest | forward_demo | dry_run
    symbol        TEXT,
    period_from   TEXT,
    period_to     TEXT,
    data_admission TEXT,                       -- D0 gate state at run time
    result_json   TEXT,
    created_at    TEXT NOT NULL DEFAULT (datetime('now'))
);
CREATE TABLE strategy_trades (
    id            INTEGER PRIMARY KEY AUTOINCREMENT,
    strategy_id   TEXT NOT NULL REFERENCES strategies(id) ON DELETE CASCADE,
    ticket        TEXT,
    symbol        TEXT,
    direction     TEXT CHECK (direction IN ('LONG','SHORT')),
    opened_at     TEXT,
    closed_at     TEXT,
    entry_price   REAL,
    stop_price    REAL,
    target_price  REAL,
    exit_price    REAL,
    volume        REAL,
    r_multiple    REAL,
    outcome       TEXT,                        -- TP | SL | BE | TIME_STOP | MANUAL
    notes         TEXT
);
CREATE TABLE strategy_audit_log (
    id            INTEGER PRIMARY KEY AUTOINCREMENT,
    at            TEXT NOT NULL DEFAULT (datetime('now')),
    actor         TEXT NOT NULL,
    action        TEXT NOT NULL,
    strategy_id   TEXT,
    detail        TEXT
);
CREATE INDEX ix_rules_strategy    ON strategy_rules(strategy_id, step_no);
CREATE INDEX ix_setups_strategy   ON strategy_setups(strategy_id);
CREATE INDEX ix_evidence_strategy ON strategy_evidence(strategy_id, status);
CREATE INDEX ix_trades_strategy   ON strategy_trades(strategy_id, closed_at);
CREATE TABLE lifecycle_phase_types (
    phase TEXT PRIMARY KEY,
    ordinal INTEGER NOT NULL UNIQUE
);
CREATE TABLE strategy_lifecycle (
    strategy_id TEXT NOT NULL REFERENCES strategies(id) ON DELETE CASCADE,
    phase TEXT NOT NULL REFERENCES lifecycle_phase_types(phase),
    status TEXT NOT NULL CHECK(status IN ('DEFINED','UNKNOWN','NOT_APPLICABLE')),
    specification TEXT NOT NULL CHECK(length(trim(specification)) > 0),
    implementation TEXT NOT NULL CHECK(length(trim(implementation)) > 0),
    source_ref TEXT NOT NULL CHECK(length(trim(source_ref)) > 0),
    PRIMARY KEY(strategy_id, phase)
);
CREATE TRIGGER strategy_lifecycle_initialize
AFTER INSERT ON strategies
BEGIN
    INSERT INTO strategy_lifecycle
    SELECT NEW.id, phase, 'UNKNOWN', 'Not yet specified',
           'Not yet checked', 'Not yet supplied'
    FROM lifecycle_phase_types;
END;
CREATE VIEW strategy_lifecycle_gaps AS
SELECT s.id AS strategy_id, p.phase,
       COALESCE(l.status, 'MISSING') AS status
FROM strategies s CROSS JOIN lifecycle_phase_types p
LEFT JOIN strategy_lifecycle l ON l.strategy_id=s.id AND l.phase=p.phase
WHERE l.phase IS NULL OR l.status='UNKNOWN';
CREATE TABLE research_versions (
    version_id TEXT PRIMARY KEY,
    strategy_id TEXT NOT NULL REFERENCES strategies(id) ON DELETE RESTRICT,
    label TEXT NOT NULL CHECK(length(trim(label))>0),
    snapshot_json TEXT NOT NULL CHECK(json_valid(snapshot_json)),
    snapshot_sha256 TEXT NOT NULL CHECK(length(snapshot_sha256)=64),
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    UNIQUE(strategy_id,snapshot_sha256)
);
CREATE TABLE research_experiments (
    experiment_id TEXT PRIMARY KEY,
    version_id TEXT NOT NULL REFERENCES research_versions(version_id),
    hypothesis TEXT NOT NULL CHECK(length(trim(hypothesis))>0),
    change_reason TEXT NOT NULL CHECK(length(trim(change_reason))>0),
    acceptance_json TEXT NOT NULL CHECK(json_valid(acceptance_json) AND json_type(acceptance_json)='object'),
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    UNIQUE(experiment_id,version_id)
);
CREATE TABLE research_runs (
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
CREATE TABLE research_artifacts (
    artifact_id TEXT PRIMARY KEY,
    run_id TEXT NOT NULL REFERENCES research_runs(run_id),
    kind TEXT NOT NULL CHECK(kind IN ('REPORT','JOURNAL','TRADES','OTHER')),
    path TEXT NOT NULL,
    sha256 TEXT NOT NULL CHECK(length(sha256)=64),
    bytes INTEGER NOT NULL CHECK(bytes>=0),
    UNIQUE(run_id,kind,path)
);
CREATE TABLE research_results (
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
CREATE TRIGGER results_same_run BEFORE INSERT ON research_results
WHEN NOT EXISTS (SELECT 1 FROM research_artifacts WHERE artifact_id=NEW.evidence_artifact_id AND run_id=NEW.run_id)
BEGIN SELECT RAISE(ABORT,'Result evidence must belong to its run'); END;
CREATE TABLE research_decisions (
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
CREATE TRIGGER decisions_same_version BEFORE INSERT ON research_decisions
WHEN NEW.run_id IS NOT NULL AND NOT EXISTS
 (SELECT 1 FROM research_runs WHERE run_id=NEW.run_id AND version_id=NEW.version_id)
BEGIN SELECT RAISE(ABORT,'Decision run must belong to its version'); END;
CREATE TRIGGER decisions_completed_run BEFORE INSERT ON research_decisions
WHEN NEW.verdict='PASS' AND NEW.stage IN ('BACKTEST','FORWARD') AND NOT EXISTS (
 SELECT 1 FROM research_runs r JOIN research_results s USING(run_id)
 WHERE r.run_id=NEW.run_id AND s.outcome='COMPLETED'
 AND ((NEW.stage='BACKTEST' AND r.run_type='BACKTEST')
 OR (NEW.stage='FORWARD' AND r.run_type='FORWARD_DEMO')))
BEGIN SELECT RAISE(ABORT,'PASS requires a completed run of the appropriate type'); END;
CREATE TABLE strategy_opportunity_controls (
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
CREATE TRIGGER opportunity_initialize AFTER INSERT ON strategies
BEGIN INSERT INTO strategy_opportunity_controls(strategy_id) VALUES (NEW.id); END;
CREATE VIEW research_run_summary AS
SELECT r.run_id,r.version_id,r.experiment_id,r.run_type,r.split_role,
       COALESCE(s.outcome,'NOT_REPORTED') outcome,s.trade_count,s.net_profit,
       s.currency,s.expectancy_r,s.max_drawdown_pct
FROM research_runs r LEFT JOIN research_results s USING(run_id);
CREATE VIEW research_latest_decisions AS
SELECT d.* FROM research_decisions d WHERE d.decision_id=(
 SELECT max(x.decision_id) FROM research_decisions x
 WHERE x.version_id=d.version_id AND x.stage=d.stage);
CREATE TRIGGER immutable_research_versions_update
BEFORE UPDATE ON research_versions
BEGIN SELECT RAISE(ABORT,'Research history is immutable; create a new record'); END;
CREATE TRIGGER immutable_research_versions_delete
BEFORE DELETE ON research_versions
BEGIN SELECT RAISE(ABORT,'Research history is immutable; create a new record'); END;
CREATE TRIGGER immutable_research_experiments_update
BEFORE UPDATE ON research_experiments
BEGIN SELECT RAISE(ABORT,'Research history is immutable; create a new record'); END;
CREATE TRIGGER immutable_research_experiments_delete
BEFORE DELETE ON research_experiments
BEGIN SELECT RAISE(ABORT,'Research history is immutable; create a new record'); END;
CREATE TRIGGER immutable_research_runs_update
BEFORE UPDATE ON research_runs
BEGIN SELECT RAISE(ABORT,'Research history is immutable; create a new record'); END;
CREATE TRIGGER immutable_research_runs_delete
BEFORE DELETE ON research_runs
BEGIN SELECT RAISE(ABORT,'Research history is immutable; create a new record'); END;
CREATE TRIGGER immutable_research_artifacts_update
BEFORE UPDATE ON research_artifacts
BEGIN SELECT RAISE(ABORT,'Research history is immutable; create a new record'); END;
CREATE TRIGGER immutable_research_artifacts_delete
BEFORE DELETE ON research_artifacts
BEGIN SELECT RAISE(ABORT,'Research history is immutable; create a new record'); END;
CREATE TRIGGER immutable_research_results_update
BEFORE UPDATE ON research_results
BEGIN SELECT RAISE(ABORT,'Research history is immutable; create a new record'); END;
CREATE TRIGGER immutable_research_results_delete
BEFORE DELETE ON research_results
BEGIN SELECT RAISE(ABORT,'Research history is immutable; create a new record'); END;
CREATE TRIGGER immutable_research_decisions_update
BEFORE UPDATE ON research_decisions
BEGIN SELECT RAISE(ABORT,'Research history is immutable; create a new record'); END;
CREATE TRIGGER immutable_research_decisions_delete
BEFORE DELETE ON research_decisions
BEGIN SELECT RAISE(ABORT,'Research history is immutable; create a new record'); END;
CREATE TRIGGER no_replace_research_versions
BEFORE INSERT ON research_versions
WHEN EXISTS(SELECT 1 FROM research_versions WHERE version_id=NEW.version_id OR (strategy_id=NEW.strategy_id AND snapshot_sha256=NEW.snapshot_sha256))
BEGIN SELECT RAISE(ABORT,'Existing research record cannot be replaced'); END;
CREATE TRIGGER no_replace_research_experiments
BEFORE INSERT ON research_experiments
WHEN EXISTS(SELECT 1 FROM research_experiments WHERE experiment_id=NEW.experiment_id)
BEGIN SELECT RAISE(ABORT,'Existing research record cannot be replaced'); END;
CREATE TRIGGER no_replace_research_runs
BEFORE INSERT ON research_runs
WHEN EXISTS(SELECT 1 FROM research_runs WHERE run_id=NEW.run_id)
BEGIN SELECT RAISE(ABORT,'Existing research record cannot be replaced'); END;
CREATE TRIGGER no_replace_research_artifacts
BEFORE INSERT ON research_artifacts
WHEN EXISTS(SELECT 1 FROM research_artifacts WHERE artifact_id=NEW.artifact_id OR (run_id=NEW.run_id AND kind=NEW.kind AND path=NEW.path))
BEGIN SELECT RAISE(ABORT,'Existing research record cannot be replaced'); END;
CREATE TRIGGER no_replace_research_results
BEFORE INSERT ON research_results
WHEN EXISTS(SELECT 1 FROM research_results WHERE run_id=NEW.run_id)
BEGIN SELECT RAISE(ABORT,'Existing research record cannot be replaced'); END;
CREATE TRIGGER no_replace_research_decisions
BEFORE INSERT ON research_decisions
WHEN EXISTS(SELECT 1 FROM research_decisions WHERE decision_id=NEW.decision_id)
BEGIN SELECT RAISE(ABORT,'Existing research record cannot be replaced'); END;
CREATE TABLE trading_strategies (
 strategy_id TEXT PRIMARY KEY,
 strategy_name TEXT NOT NULL,
 timeframe_base TEXT NOT NULL,
 htf_context_gate TEXT NOT NULL,
 entry_window_est TEXT NOT NULL,
 entry_window_mmt TEXT NOT NULL,
 blocked_window_est TEXT,
 blocked_window_mmt TEXT,
 session_cutoff_est TEXT,
 session_cutoff_mmt TEXT,
 trigger_rule TEXT NOT NULL,
 confirmation_rule TEXT NOT NULL,
 stop_loss_rule TEXT NOT NULL,
 take_profit_rule TEXT NOT NULL,
 trailing_or_scale_rule TEXT,
 allow_neutral_htf INTEGER NOT NULL DEFAULT 0 CHECK(allow_neutral_htf IN(0,1)),
 max_risk_pct REAL NOT NULL CHECK(max_risk_pct>0 AND max_risk_pct<=100),
 max_spread_to_sl_pct REAL NOT NULL CHECK(max_spread_to_sl_pct>0 AND max_spread_to_sl_pct<=100),
 max_impulse_age_hrs REAL CHECK(max_impulse_age_hrs IS NULL OR max_impulse_age_hrs>0),
 freeze_stop_after_entry INTEGER NOT NULL DEFAULT 1 CHECK(freeze_stop_after_entry IN(0,1))
);
CREATE TABLE trading_strategy_profile_meta (
 strategy_id TEXT PRIMARY KEY REFERENCES trading_strategies(strategy_id) ON DELETE CASCADE,
 registered_strategy_id TEXT NOT NULL REFERENCES strategies(id) ON DELETE RESTRICT,
 profile_version TEXT NOT NULL,
 implementation_status TEXT NOT NULL CHECK(implementation_status IN('PROPOSED_REQUIRES_ALIGNMENT')),
 timezone_basis TEXT NOT NULL DEFAULT 'America/New_York',
 mmt_timezone TEXT NOT NULL DEFAULT 'Asia/Rangoon',
 display_basis TEXT NOT NULL DEFAULT 'EST/MMT text is a UTC-5 winter example; derive other dates using IANA zones',
 source_sha256 TEXT NOT NULL CHECK(length(source_sha256)=64),
 differences_json TEXT NOT NULL CHECK(json_valid(differences_json) AND json_type(differences_json)='array'),
 unresolved_json TEXT NOT NULL CHECK(json_valid(unresolved_json) AND json_type(unresolved_json)='array'),
 updated_at TEXT NOT NULL DEFAULT(datetime('now'))
);
CREATE TABLE trading_strategy_entry_windows (
 strategy_id TEXT NOT NULL REFERENCES trading_strategies(strategy_id) ON DELETE CASCADE,
 window_no INTEGER NOT NULL CHECK(window_no>=1),
 start_minute INTEGER NOT NULL CHECK(start_minute>=0 AND start_minute<1440),
 end_minute INTEGER NOT NULL CHECK(end_minute>start_minute AND end_minute<=1440),
 timezone TEXT NOT NULL DEFAULT 'America/New_York',
 PRIMARY KEY(strategy_id,window_no)
);
CREATE VIEW strategy_rulebook_four_columns AS
SELECT s.strategy_id,s.strategy_name,
 json_object(
   'timezone',m.timezone_basis,'window_est',s.entry_window_est,
   'window_mmt_winter',s.entry_window_mmt,'mmt_timezone',m.mmt_timezone,
   'display_basis',m.display_basis,'htf_regime_gate',s.htf_context_gate,
   'blocked_est',s.blocked_window_est,'blocked_mmt_winter',s.blocked_window_mmt,
   'allow_neutral_htf',s.allow_neutral_htf,'max_impulse_age_hrs',s.max_impulse_age_hrs,
   'clock_windows',json((SELECT json_group_array(json_object(
       'start_minute',w.start_minute,'end_minute_exclusive',w.end_minute,'timezone',w.timezone))
       FROM (SELECT * FROM trading_strategy_entry_windows WHERE strategy_id=s.strategy_id ORDER BY window_no) w)))
 AS entry_window,
 s.trigger_rule AS trigger,
 s.confirmation_rule AS confirmation,
 json_object('SL',s.stop_loss_rule,'TP',s.take_profit_rule,
   'Exit',json_object('session_cutoff_est',s.session_cutoff_est,'session_cutoff_mmt_winter',s.session_cutoff_mmt,
      'time_stop_rule',CASE WHEN s.strategy_id='btc_bias_20bar_sweep' THEN s.trailing_or_scale_rule ELSE NULL END,
      'setup_expiry_hours',s.max_impulse_age_hrs),
   'Trailing_or_scale',s.trailing_or_scale_rule,'freeze_stop_after_entry',s.freeze_stop_after_entry,
   'max_risk_pct',s.max_risk_pct,'max_spread_to_sl_pct',s.max_spread_to_sl_pct) AS trade_management
FROM trading_strategies s JOIN trading_strategy_profile_meta m USING(strategy_id);
