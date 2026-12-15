-- Additive user-supplied rulebook profiles. Existing strategy/ledger rows remain.
CREATE TABLE IF NOT EXISTS trading_strategies (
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
CREATE TABLE IF NOT EXISTS trading_strategy_profile_meta (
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
CREATE TABLE IF NOT EXISTS trading_strategy_entry_windows (
 strategy_id TEXT NOT NULL REFERENCES trading_strategies(strategy_id) ON DELETE CASCADE,
 window_no INTEGER NOT NULL CHECK(window_no>=1),
 start_minute INTEGER NOT NULL CHECK(start_minute>=0 AND start_minute<1440),
 end_minute INTEGER NOT NULL CHECK(end_minute>start_minute AND end_minute<=1440),
 timezone TEXT NOT NULL DEFAULT 'America/New_York',
 PRIMARY KEY(strategy_id,window_no)
);
DROP VIEW IF EXISTS strategy_rulebook_four_columns;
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
