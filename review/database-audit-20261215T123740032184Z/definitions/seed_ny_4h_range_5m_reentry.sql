-- Seed: 5-Minute Scalping Strategy — First 4H NY Range Breakout & 5M Re-Entry
-- Source: "The BEST 5 Minute Scalping Strategy Ever (Simple and Proven)" by Data Trader
-- Recorded: 2026-12-14
-- NOTE: recording a strategy is not an approval, not a signal, and not evidence of edge.

INSERT INTO strategies
    (id, code, name, version, status, source, source_ref, hypothesis,
     markets, timeframes, states, edge_claim)
VALUES
    ('ny-4h-range-5m-reentry',
     'NY4H_5M_REENTRY',
     'First 4H NY Range Breakout & 5M Re-Entry Scalping',
     'v1',
     'CANDIDATE',
     'Data Trader video: "The BEST 5 Minute Scalping Strategy Ever (Simple and Proven)"',
     'video timestamps 01:36-12:02 (see strategy_rules.notes)',
     'A failed breakout of the first closed 4H candle range of the New York day, confirmed by a 5M close back inside the range, reverts toward the range interior with at least 2R available.',
     'unspecified (video shows FX majors; symbol scope not frozen)',
     'H4 (range), M5 (trigger)',
     'RANGE, TURN',
     'UNVERIFIED')
ON CONFLICT(id) DO UPDATE SET
    code=excluded.code, name=excluded.name, version=excluded.version,
    status=excluded.status, source=excluded.source, source_ref=excluded.source_ref,
    hypothesis=excluded.hypothesis, markets=excluded.markets,
    timeframes=excluded.timeframes, states=excluded.states,
    edge_claim=excluded.edge_claim, updated_at=datetime('now');

INSERT OR REPLACE INTO strategy_rules
    (strategy_id, step_no, rule_key, rule_text, timeframe, timezone, closed_bar_required, is_mandatory, notes)
VALUES
    ('ny-4h-range-5m-reentry', 1, 'timezone_anchor',
     'Set the chart clock to New York time (America/New_York) so the daily 4-hour candle boundaries align with the reference session.',
     'H4', 'America/New_York', 0, 1, 'video 01:36'),

    ('ny-4h-range-5m-reentry', 2, 'wait_full_4h_close',
     'Identify the first 4-hour candle that forms on the current trading day and wait until that 4-hour candle has completely closed before drawing the range.',
     'H4', 'America/New_York', 1, 1, 'video 01:48, 02:05'),

    ('ny-4h-range-5m-reentry', 3, 'define_range',
     'Mark the high and low of that closed 4-hour candle and extend both horizontal levels through the remainder of that trading day.',
     'H4', 'America/New_York', 1, 1, 'video 01:54'),

    ('ny-4h-range-5m-reentry', 4, 'switch_to_m5',
     'Switch to the 5-minute (M5) chart and watch for a two-part price sequence within the same trading day as the marked 4-hour range.',
     'M5', 'America/New_York', 0, 1, 'video 02:46, 03:04'),

    ('ny-4h-range-5m-reentry', 5, 'breakout_close_outside',
     'A 5-minute candle must CLOSE outside the 4-hour range high or range low. Wicks alone do not count: if price pierces the level with a wick and closes back inside or stays inside, the breakout is not valid.',
     'M5', 'America/New_York', 1, 1, 'video 02:52, 02:58, 03:54'),

    ('ny-4h-range-5m-reentry', 6, 'reentry_close_inside',
     'After a valid close outside the range, wait for a later 5-minute candle to CLOSE back inside the 4-hour range.',
     'M5', 'America/New_York', 1, 1, 'video 03:04'),

    ('ny-4h-range-5m-reentry', 7, 'same_day_constraint',
     'Both the breakout close and the re-entry close must occur within the same day''s session as the marked 4H range.',
     'M5', 'America/New_York', 1, 1, 'video 03:09'),

    ('ny-4h-range-5m-reentry', 8, 'entry_direction',
     'Once a 5-minute candle closes back inside the range: failed HIGH breakout -> enter Sell; failed LOW breakout -> enter Buy.',
     'M5', 'America/New_York', 1, 1, 'video 03:16, 04:19, 05:25, 05:50'),

    ('ny-4h-range-5m-reentry', 9, 'stop_loss_default',
     'Place the stop loss at the extreme high (for shorts) or extreme low (for longs) of the breakout move.',
     'M5', 'America/New_York', 1, 1, 'video 03:22, 04:26'),

    ('ny-4h-range-5m-reentry', 10, 'stop_loss_wide_breakout',
     'When the breakout move is unusually large, place the stop loss at a nearby key structural level (nearby resistance/support level or order block) instead of taking an oversized stop.',
     'M5', 'America/New_York', 1, 1, 'video 06:54, 12:02'),

    ('ny-4h-range-5m-reentry', 11, 'take_profit',
     'Set take profit at 2x the stop-loss distance (+2R), aiming for at least a 2:1 reward-to-risk ratio.',
     'M5', 'America/New_York', 1, 1, 'video 03:29'),

    ('ny-4h-range-5m-reentry', 12, 'multiple_setups_per_day',
     'Multiple setups per day are allowed: as long as price remains within the same trading day''s 4H range, additional valid breakout-and-re-entry sequences can be traded.',
     'M5', 'America/New_York', 1, 1, 'video 04:38'),

    ('ny-4h-range-5m-reentry', 13, 'no_reentry_no_trade',
     'No re-entry = no trade: if price breaks outside the 4H range and fails to close back inside before the session ends, skip the move.',
     'M5', 'America/New_York', 1, 1, 'video 04:49, 05:44');

INSERT OR REPLACE INTO strategy_parameters
    (strategy_id, param_key, param_value, unit, is_frozen, notes)
VALUES
    ('ny-4h-range-5m-reentry', 'range_timeframe',            'H4',            'timeframe', 1, 'first candle of the NY day'),
    ('ny-4h-range-5m-reentry', 'range_window_local',         '00:00-04:00',   'NY local',  1, 'first 4H candle of the NY trading day'),
    ('ny-4h-range-5m-reentry', 'range_lock_after_local',     '04:00',         'NY local',  1, 'range is only valid after the 4H candle closes'),
    ('ny-4h-range-5m-reentry', 'trigger_timeframe',          'M5',            'timeframe', 1, 'breakout and re-entry are M5 closes'),
    ('ny-4h-range-5m-reentry', 'breakout_confirmation',      'close',         'n/a',       1, 'wicks do not count'),
    ('ny-4h-range-5m-reentry', 'reentry_confirmation',       'close',         'n/a',       1, 'close back inside the range'),
    ('ny-4h-range-5m-reentry', 'reward_to_risk',             '2.0',           'R',         1, 'video default; minimum stated 2:1'),
    ('ny-4h-range-5m-reentry', 'stop_reference',             'breakout_extreme', 'price',  1, 'high for shorts, low for longs'),
    ('ny-4h-range-5m-reentry', 'stop_reference_wide',        'nearby_structure', 'price',  0, 'used when the breakout move is unusually large'),
    ('ny-4h-range-5m-reentry', 'max_setups_per_day',         'unlimited',     'count',     0, 'bounded only by the same-day 4H range rule'),
    ('ny-4h-range-5m-reentry', 'session_end',                'NY day end',    'NY local',  0, 'exact cutoff not stated in the video'),
    ('ny-4h-range-5m-reentry', 'wide_breakout_threshold',    'undefined',     'n/a',       0, 'video gives no numeric threshold; must be frozen before coding');

INSERT OR REPLACE INTO strategy_setups
    (strategy_id, setup_code, direction, condition, entry_type, stop_rule, target_rule, management, invalidation)
VALUES
    ('ny-4h-range-5m-reentry', 'FAILED_HIGH_BREAKOUT', 'SHORT',
     'M5 candle closes above the 4H range high, then a later M5 candle closes back inside the range (same NY day).',
     'MARKET on the re-entry M5 close',
     'Extreme high of the breakout move; if the breakout is unusually wide, the nearest key structural level instead.',
     'Entry - 2 x (stop - entry).',
     'None stated in the video (single stop, single target).',
     'No M5 close back inside the range before the session ends.'),

    ('ny-4h-range-5m-reentry', 'FAILED_LOW_BREAKOUT', 'LONG',
     'M5 candle closes below the 4H range low, then a later M5 candle closes back inside the range (same NY day).',
     'MARKET on the re-entry M5 close',
     'Extreme low of the breakout move; if the breakout is unusually wide, the nearest key structural level instead.',
     'Entry + 2 x (entry - stop).',
     'None stated in the video (single stop, single target).',
     'No M5 close back inside the range before the session ends.');

INSERT OR REPLACE INTO strategy_sessions
    (strategy_id, window_key, start_local, end_local, timezone, notes)
VALUES
    ('ny-4h-range-5m-reentry', 'RANGE_FORMATION', '00:00', '04:00', 'America/New_York',
     'First 4H candle of the NY trading day; range is locked only after this window closes.'),
    ('ny-4h-range-5m-reentry', 'TRADE_WINDOW', '04:00', '24:00', 'America/New_York',
     'Remainder of the same NY trading day. Exact session cutoff is not stated in the video.');

DELETE FROM strategy_evidence
WHERE strategy_id='ny-4h-range-5m-reentry'
AND source IN ('Data Trader video', 'Data Trader video 01:36', 'Data Trader video 06:54, 12:02');

INSERT OR REPLACE INTO strategy_evidence
    (strategy_id, claim, status, evidence_type, source, notes)
VALUES
    ('ny-4h-range-5m-reentry',
     'Strategy produces positive expectancy on any symbol.',
     'UNVERIFIED', 'none', 'Data Trader video',
     'Video asserts the strategy is "proven"; no backtest, sample size, cost model or out-of-sample test is provided.'),
    ('ny-4h-range-5m-reentry',
     '2:1 reward-to-risk is achievable after spread and commission.',
     'UNVERIFIED', 'none', 'Data Trader video',
     'No cost model given; spread-to-stop ratio is not addressed in the video.'),
    ('ny-4h-range-5m-reentry',
     'The 00:00-04:00 New York window is the correct first 4H candle for all brokers.',
     'PARTIAL', 'source_video', 'Data Trader video 01:36',
     'Depends on broker server timezone and US DST handling; must be verified per broker before use.'),
    ('ny-4h-range-5m-reentry',
     'Wide-breakout stop substitution improves results.',
     'UNVERIFIED', 'none', 'Data Trader video 06:54, 12:02',
     'Discretionary rule with no numeric threshold; not reproducible as stated.');

INSERT OR REPLACE INTO strategy_fit_checks
    (strategy_id, item_no, question, answer, note)
VALUES
    ('ny-4h-range-5m-reentry', 1, 'Uses only price, spread, ATR and a market map (no volume, order book or news feed)?',
     'YES', 'Rules reference price levels and structure only.'),
    ('ny-4h-range-5m-reentry', 2, 'One stop and one target at entry, with no partials, trailing, scaling or hedging?',
     'YES', 'Video defines a single SL and a single +2R TP.'),
    ('ny-4h-range-5m-reentry', 3, 'Holds less than the project time stop?',
     'UNKNOWN', 'No time stop is stated; trades can run to the NY session end.'),
    ('ny-4h-range-5m-reentry', 4, 'Stop distance fits the project stage-6 stop limits?',
     'UNKNOWN', 'Stop is the breakout extreme, which can be arbitrarily wide; no cap is defined.'),
    ('ny-4h-range-5m-reentry', 5, 'Setup stays valid long enough for a manual confirm loop?',
     'NO', 'Entry is on the re-entry M5 close; the window is minutes. Needs an alert or automated entry.'),
    ('ny-4h-range-5m-reentry', 6, 'Setup code exists in the project ChatExec/bridge supported list?',
     'NO', 'No matching code (nearest: BREAKOUT_RETEST). A new setup code requires a ChatExec + bridge mission first.'),
    ('ny-4h-range-5m-reentry', 7, 'Does not duplicate an active card''s trade?',
     'UNKNOWN', 'Overlaps BREAKOUT_RETEST cards on the same symbol/timeframe; mutual-exclusion rule not yet defined.');

INSERT OR REPLACE INTO strategy_links
    (strategy_id, related_id, relation, related_source, related_sha256, notes)
VALUES
    ('ny-4h-range-5m-reentry', 'BREAKOUT_RETEST', 'overlaps',
     'claude/handoff/strategy-cards/REGISTRY-v4.md', NULL,
     'Both trade a failed/confirmed breakout of a reference range; mutual exclusion must be decided before both run.'),
    ('ny-4h-range-5m-reentry', 'C4-ASW5R-v1', 'overlaps',
     'claude/handoff/strategy-cards/C4-ASW5R-v1.md', NULL,
     'ASW 5R also uses a session reference range plus a sweep-and-reclaim trigger; same structural family.'),
    ('ny-4h-range-5m-reentry', 'S020', 'derived_from',
     'claude/1144985-objective-b-master-plan-v7_1.md', NULL,
     'S020 liquidity sweep + retest is the closest database entry; this card is a distinct 4H-range variant.');

INSERT OR REPLACE INTO strategy_changelog
    (strategy_id, version, change)
VALUES
    ('ny-4h-range-5m-reentry', 'v1',
     'Initial record from the Data Trader video rules (steps 1-3 plus session and repeat-trade rules).');

INSERT INTO strategy_audit_log (actor, action, strategy_id, detail)
VALUES ('AI assistant (Copilot SDK)', 'SEED', 'ny-4h-range-5m-reentry',
        'Recorded strategy rules, parameters, setups, sessions, evidence status, fit checks and links from the owner-supplied video summary.');

-- Required lifecycle distinctions: unknown source decisions stay explicit.
INSERT INTO strategy_lifecycle VALUES ('ny-4h-range-5m-reentry','trigger_preparation','DEFINED','Build NY 00:00-04:00 reference high/low from the first fully closed four-hour range. This prepares trigger levels, not an opportunity window.','EA aggregates closed M5 bars; range publication normally occurs at 04:05. Range locks only when the 00:00-04:00 window is complete (48 M5 bars starting at 00:00 NY); incomplete coverage is logged and not locked. Broker offset is derived from the terminal clock rather than assumed US DST.','Recorded seed rules; ea/STRATEGY_VALIDATION.md; EA source inspection')
ON CONFLICT(strategy_id,phase) DO UPDATE SET status=excluded.status, specification=excluded.specification, implementation=excluded.implementation, source_ref=excluded.source_ref;
INSERT INTO strategy_lifecycle VALUES ('ny-4h-range-5m-reentry','session_eligibility','UNKNOWN','Same NY day after range completion. Exact entry cutoff is not frozen; recorded session is 04:00-24:00.','EA defaults to signal-bar times 04:00-22:00; actual next-tick entry may occur at cutoff or later.','Recorded seed rules; ea/STRATEGY_VALIDATION.md; EA source inspection')
ON CONFLICT(strategy_id,phase) DO UPDATE SET status=excluded.status, specification=excluded.specification, implementation=excluded.implementation, source_ref=excluded.source_ref;
INSERT INTO strategy_lifecycle VALUES ('ny-4h-range-5m-reentry','opportunity_window','UNKNOWN','Not separately defined in recorded source. Specify market conditions that admit an opportunity, when it opens, expires, and is invalidated; do not substitute range formation or a session clock.','EA has no independent opportunity admission/expiry rule beyond session eligibility and the armed breakout/reentry state.','Recorded seed rules; ea/STRATEGY_VALIDATION.md; EA source inspection')
ON CONFLICT(strategy_id,phase) DO UPDATE SET status=excluded.status, specification=excluded.specification, implementation=excluded.implementation, source_ref=excluded.source_ref;
INSERT INTO strategy_lifecycle VALUES ('ny-4h-range-5m-reentry','armed_setup','DEFINED','M5 close strictly above range high arms SHORT; close strictly below low arms LONG. Later confirmation must belong to the same NY day.','EA tracks breakout extreme; opposite breakout replaces that side, confirmation consumes setup, daily reset clears state. No separate bar timeout.','Recorded seed rules; ea/STRATEGY_VALIDATION.md; EA source inspection')
ON CONFLICT(strategy_id,phase) DO UPDATE SET status=excluded.status, specification=excluded.specification, implementation=excluded.implementation, source_ref=excluded.source_ref;
INSERT INTO strategy_lifecycle VALUES ('ny-4h-range-5m-reentry','entry_confirmation','DEFINED','A later M5 candle closes back inside the prepared range; wick-only breakout is insufficient.','EA uses closed bars and inclusive range boundaries. No additional EMA, RSI, structure-shift or volume confirmation.','Recorded seed rules; ea/STRATEGY_VALIDATION.md; EA source inspection')
ON CONFLICT(strategy_id,phase) DO UPDATE SET status=excluded.status, specification=excluded.specification, implementation=excluded.implementation, source_ref=excluded.source_ref;
INSERT INTO strategy_lifecycle VALUES ('ny-4h-range-5m-reentry','execution','DEFINED','Market entry after confirmed reentry: failed high SELL; failed low BUY.','Next available tick; default dry-run=true. Spread, position and daily-count gates apply. Order confirmation now requires a DONE/PLACED retcode and a nonzero deal ticket before the daily count increments.','Recorded seed rules; ea/STRATEGY_VALIDATION.md; EA source inspection')
ON CONFLICT(strategy_id,phase) DO UPDATE SET status=excluded.status, specification=excluded.specification, implementation=excluded.implementation, source_ref=excluded.source_ref;
INSERT INTO strategy_lifecycle VALUES ('ny-4h-range-5m-reentry','trade_management','DEFINED','Single stop beyond breakout extreme and single 2R target. No partials, trailing or breakeven stated. Wide-breakout structural substitution remains unfrozen.','EA uses fixed SL/TP; no time/EOD exit. ATR/swing fallback enabled by default is an interpretation. Lot precision now follows the symbol volume step; tick size/value fall back to point and contract size when the broker reports zero.','Recorded seed rules; ea/STRATEGY_VALIDATION.md; EA source inspection')
ON CONFLICT(strategy_id,phase) DO UPDATE SET status=excluded.status, specification=excluded.specification, implementation=excluded.implementation, source_ref=excluded.source_ref;

INSERT INTO strategy_artifacts(strategy_id,kind,path,sha256,bytes) VALUES ('ny-4h-range-5m-reentry','ea_include','E:\4NY Sclap\ea\BacktestControls.mqh','001b38f46c9020f94b3d57bed47f5be1859af9937ed38c657f89a093772208e7',3286) ON CONFLICT(strategy_id,path) DO UPDATE SET sha256=excluded.sha256,bytes=excluded.bytes;

INSERT INTO strategy_artifacts(strategy_id,kind,path,sha256,bytes) VALUES ('ny-4h-range-5m-reentry','ea_source_original','E:\4NY Sclap\ea\originals\NY_4H_Range_5M_Reentry_EA.original.mq5','ed936f69cfc65747ea0801b87a2671e0bcee26e034e2f44154f14f83021dafe9',21173) ON CONFLICT(strategy_id,path) DO UPDATE SET sha256=excluded.sha256,bytes=excluded.bytes;

UPDATE strategies SET version=version || '+bt1' WHERE id='ny-4h-range-5m-reentry' AND version NOT LIKE '%+bt1';
UPDATE strategy_lifecycle SET implementation=
'Project tester adapter: InpBTEnable gates fixed-volume, broker-time entry window and optional first-entry limit exclusively behind MQL_TESTER. Live/demo behavior uses original rules. Original source archived.'
WHERE strategy_id='ny-4h-range-5m-reentry' AND phase='execution';
INSERT INTO strategy_changelog(strategy_id,version,change) VALUES
('ny-4h-range-5m-reentry','bt1','Added tester-only fixed 0.1 lot and explicit window/entry-count controls; original source archived.')
ON CONFLICT(strategy_id,version) DO NOTHING;

INSERT INTO strategy_changelog(strategy_id,version,change) VALUES
('ny-4h-range-5m-reentry','bt1-fixes','Corrected order confirmation (retcode+deal), complete 00:00-04:00 range coverage requirement, terminal-derived broker offset, volume-step lot precision and zero tick-metric fallback. No trading rule or parameter changed.')
ON CONFLICT(strategy_id,version) DO NOTHING;
