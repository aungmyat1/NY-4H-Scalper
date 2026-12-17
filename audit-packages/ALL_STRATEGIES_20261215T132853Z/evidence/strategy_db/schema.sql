-- Strategy database schema (SQLite)
-- Workspace: E:\4NY Sclap
-- Purpose: store strategy definitions, deterministic rules, parameters, setups,
--          evidence status, artifacts (hash-bound) and future trade attribution.
-- Governance: a row in this database is a RECORD, not an approval, not a signal,
--             and not evidence of edge. Evidence status is explicit per claim.

PRAGMA foreign_keys = ON;

-- ---------------------------------------------------------------------------
-- Core strategy record
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS strategies (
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

-- ---------------------------------------------------------------------------
-- Ordered, deterministic rule steps
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS strategy_rules (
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

-- ---------------------------------------------------------------------------
-- Tunable / frozen parameters
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS strategy_parameters (
    id            INTEGER PRIMARY KEY AUTOINCREMENT,
    strategy_id   TEXT NOT NULL REFERENCES strategies(id) ON DELETE CASCADE,
    param_key     TEXT NOT NULL,
    param_value   TEXT,
    unit          TEXT,
    is_frozen     INTEGER NOT NULL DEFAULT 0 CHECK (is_frozen IN (0,1)),
    notes         TEXT,
    UNIQUE (strategy_id, param_key)
);

-- ---------------------------------------------------------------------------
-- Concrete setups (direction-specific trade construction)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS strategy_setups (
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

-- ---------------------------------------------------------------------------
-- Evidence ledger: every performance claim carries its own status
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS strategy_evidence (
    id            INTEGER PRIMARY KEY AUTOINCREMENT,
    strategy_id   TEXT NOT NULL REFERENCES strategies(id) ON DELETE CASCADE,
    claim         TEXT NOT NULL,
    status        TEXT NOT NULL CHECK (status IN
                      ('UNVERIFIED','PARTIAL','VERIFIED','REFUTED','NOT_APPLICABLE')),
    evidence_type TEXT,                        -- backtest | forward | source_video | none
    source        TEXT,
    notes         TEXT
);

-- ---------------------------------------------------------------------------
-- Hash-bound artifacts
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS strategy_artifacts (
    id            INTEGER PRIMARY KEY AUTOINCREMENT,
    strategy_id   TEXT NOT NULL REFERENCES strategies(id) ON DELETE CASCADE,
    kind          TEXT NOT NULL,               -- ea_source | spec | source_capture | report
    path          TEXT NOT NULL,
    sha256        TEXT NOT NULL,
    bytes         INTEGER,
    UNIQUE (strategy_id, path)
);

-- ---------------------------------------------------------------------------
-- Fit / readiness checks (mirrors the project card fit-check pattern)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS strategy_fit_checks (
    id            INTEGER PRIMARY KEY AUTOINCREMENT,
    strategy_id   TEXT NOT NULL REFERENCES strategies(id) ON DELETE CASCADE,
    item_no       INTEGER NOT NULL,
    question      TEXT NOT NULL,
    answer        TEXT NOT NULL CHECK (answer IN ('YES','NO','PARTLY','UNKNOWN')),
    note          TEXT,
    UNIQUE (strategy_id, item_no)
);

-- ---------------------------------------------------------------------------
-- Session / time windows the strategy is allowed to trade
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS strategy_sessions (
    id            INTEGER PRIMARY KEY AUTOINCREMENT,
    strategy_id   TEXT NOT NULL REFERENCES strategies(id) ON DELETE CASCADE,
    window_key    TEXT NOT NULL,
    start_local   TEXT NOT NULL,
    end_local     TEXT NOT NULL,
    timezone      TEXT NOT NULL,
    notes         TEXT,
    UNIQUE (strategy_id, window_key)
);

-- ---------------------------------------------------------------------------
-- Cross-references to other strategies / external registries
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS strategy_links (
    id                INTEGER PRIMARY KEY AUTOINCREMENT,
    strategy_id       TEXT NOT NULL REFERENCES strategies(id) ON DELETE CASCADE,
    related_id        TEXT NOT NULL,
    relation          TEXT NOT NULL,           -- overlaps | supersedes | derived_from | registry_ref
    related_source    TEXT,
    related_sha256    TEXT,
    notes             TEXT,
    UNIQUE (strategy_id, related_id, relation)
);

-- ---------------------------------------------------------------------------
-- Version history
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS strategy_changelog (
    id            INTEGER PRIMARY KEY AUTOINCREMENT,
    strategy_id   TEXT NOT NULL REFERENCES strategies(id) ON DELETE CASCADE,
    version       TEXT NOT NULL,
    change        TEXT NOT NULL,
    changed_at    TEXT NOT NULL DEFAULT (datetime('now')),
    UNIQUE (strategy_id, version)
);

-- ---------------------------------------------------------------------------
-- Future: validation runs and trade attribution (empty at seed time)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS strategy_validation_runs (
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

CREATE TABLE IF NOT EXISTS strategy_trades (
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

-- ---------------------------------------------------------------------------
-- Audit trail for every write to this database
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS strategy_audit_log (
    id            INTEGER PRIMARY KEY AUTOINCREMENT,
    at            TEXT NOT NULL DEFAULT (datetime('now')),
    actor         TEXT NOT NULL,
    action        TEXT NOT NULL,
    strategy_id   TEXT,
    detail        TEXT
);

CREATE INDEX IF NOT EXISTS ix_rules_strategy    ON strategy_rules(strategy_id, step_no);
CREATE INDEX IF NOT EXISTS ix_setups_strategy   ON strategy_setups(strategy_id);
CREATE INDEX IF NOT EXISTS ix_evidence_strategy ON strategy_evidence(strategy_id, status);
CREATE INDEX IF NOT EXISTS ix_trades_strategy   ON strategy_trades(strategy_id, closed_at);


-- Mandatory lifecycle record for every strategy. UNKNOWN is explicit, not a rule.
CREATE TABLE IF NOT EXISTS lifecycle_phase_types (
    phase TEXT PRIMARY KEY,
    ordinal INTEGER NOT NULL UNIQUE
);
INSERT OR IGNORE INTO lifecycle_phase_types VALUES
('trigger_preparation', 1),
('session_eligibility', 2),
('opportunity_window', 3),
('armed_setup', 4),
('entry_confirmation', 5),
('execution', 6),
('trade_management', 7);

CREATE TABLE IF NOT EXISTS strategy_lifecycle (
    strategy_id TEXT NOT NULL REFERENCES strategies(id) ON DELETE CASCADE,
    phase TEXT NOT NULL REFERENCES lifecycle_phase_types(phase),
    status TEXT NOT NULL CHECK(status IN ('DEFINED','UNKNOWN','NOT_APPLICABLE')),
    specification TEXT NOT NULL CHECK(length(trim(specification)) > 0),
    implementation TEXT NOT NULL CHECK(length(trim(implementation)) > 0),
    source_ref TEXT NOT NULL CHECK(length(trim(source_ref)) > 0),
    PRIMARY KEY(strategy_id, phase)
);
CREATE TRIGGER IF NOT EXISTS strategy_lifecycle_initialize
AFTER INSERT ON strategies
BEGIN
    INSERT INTO strategy_lifecycle
    SELECT NEW.id, phase, 'UNKNOWN', 'Not yet specified',
           'Not yet checked', 'Not yet supplied'
    FROM lifecycle_phase_types;
END;
-- Migration for strategies already present before the trigger was installed.
INSERT OR IGNORE INTO strategy_lifecycle
SELECT s.id, p.phase, 'UNKNOWN', 'Not yet specified', 'Not yet checked',
       'Not yet supplied'
FROM strategies s CROSS JOIN lifecycle_phase_types p;

CREATE VIEW IF NOT EXISTS strategy_lifecycle_gaps AS
SELECT s.id AS strategy_id, p.phase,
       COALESCE(l.status, 'MISSING') AS status
FROM strategies s CROSS JOIN lifecycle_phase_types p
LEFT JOIN strategy_lifecycle l ON l.strategy_id=s.id AND l.phase=p.phase
WHERE l.phase IS NULL OR l.status='UNKNOWN';
