# Four-column rulebook profiles

Applied 2026-12-15 from the user-supplied normalized schema/JSON. This is an
additive catalogue import, not an EA/preset implementation or a performance claim.

## Storage and identity

- `trading_strategies`: supplied flat fields, with risk_gates flattened into
  SQLite columns and additional positive-number/boolean checks.
- `trading_strategy_profile_meta`: stable registered-strategy mapping, source
  JSON SHA256, profile version, implementation differences and unresolved choices.
- `trading_strategy_entry_windows`: normalized NY local start/exclusive-end minutes.
- `strategy_rulebook_four_columns`: queryable Entry Window, Trigger,
  Confirmation and Trade Management view, plus strategy ID/name for identification.
- `standardized_strategies.json`: supplied input values, unchanged semantically.
- `exports/standardized_four_columns.json`: structured four-stage export with
  profile provenance, differences and unresolved requirements.

| Supplied profile ID | Existing registered strategy |
|---|---|
| ny4h_fakeout | ny-4h-range-5m-reentry |
| pivot_market_variant | pivot-ema-rsi-scalper-v148 |
| btc_bias_20bar_sweep | btc-scalp-bias-v300 |
| backburner_rsi_pullback | tcg-backburner-btc-m5-research |

The core registry still contains **five strategies**, including parked FXA.
The four profile rows are not four additional strategy identities. Existing
seven-phase lifecycle records, research versions, runs, results and evidence are
preserved. No lifecycle promotion or research-run admission occurred.

## Imported requirements versus tested code

Every profile is marked `PROPOSED_REQUIRES_ALIGNMENT`. This does not mean the
existing V2 EA now executes that profile. Exact differences are queryable in
differences_json and the export. Examples:

- NY4H: requested entry12:00-15:30 and an M5 close outside before reclaim;
  V2 uses12:00-16:00 and accepts wick-only sweeps before structure confirmation.
- Pivot: requested07:00-09:30/10:35-14:00,14:00 cutoff, daily/weekly pivots and
  H1/Pivot swing stops; V2 has different general hours, D1 pivots and5-M5-bar
  structure. Optional partial/breakeven and engulfing-only entry remain unselected.
- BTC Bias: requested03:00-16:00 plus an undefined active Asian trend. Only the
  explicit03:00-16:00 clock interval is normalized. No Asian hours are invented.
- BackBurner: requested24/7 event-driven eligibility with no clock cutoff;
  V2 remains session-gated. The requested high-volume qualifier is not the V2
  ATR-based impulse-strength test. Several threshold/scale-out choices remain open.

Supplied max_risk_pct is **0.5%**, stored as a profile cap. V2 diagnostics used
0.25% planned stop risk, which is below that cap. This import does not increase
EA risk or change fixed/risk-sized execution settings. freeze_stop_after_entry
is preserved exactly; its possible conflict with trailing is flagged, not silently
interpreted as a prohibition on tightening.

## Time handling

Entry Window combines the local clock windows and HTF/regime gate. Clock times
alone are not trade eligibility. Windows are half-open: start included, end excluded.
Use date-aware `America/New_York` and `Asia/Rangoon` conversion for actual dates.
The input EST/MMT text is preserved as a **winter UTC-5 display example**, not a
year-round fixed conversion. Verified with installed Windows time-zone rules:

- 2026-12-11 NY12:00 -> MMT23:30 same day.
- 2026-06-11 NY12:00 -> MMT22:30 same day.

BackBurner's supplied24/7 wording is normalized as[0,1440), despite the human
display00:00-23:59. Its3-hour context gate still applies. Regime-based blocked
periods are not converted into arbitrary clock windows.

## Query the four stages

```sql
SELECT strategy_name,
       entry_window AS "Entry Window",
       trigger AS "Trigger",
       confirmation AS "Confirmation",
       trade_management AS "Trade Management"
FROM strategy_rulebook_four_columns
ORDER BY strategy_name;
```

Entry Window is JSON containing clock intervals, HTF regime, blocked periods and
time-zone/display provenance. Trade Management is JSON with SL, TP, Exit,
Trailing_or_scale and risk fields. The raw normalized columns remain available.

```sql
-- Clock gate only; still requires regime/context, trigger, confirmation and risk.
SELECT strategy_id
FROM trading_strategy_entry_windows
WHERE start_minute <= :ny_minute
  AND :ny_minute < end_minute;
```

## Reproducibility and safety

```powershell
python strategy_db/import_standardized_profiles.py
python -m unittest discover -s strategy_db -p 'test_*.py' -v
```

Import backs up the database, applies schema/data atomically, upserts only the
four mapped profiles, checks integrity/FKs, and appends an audit row for each
changed profile. Repeated unchanged imports add neither duplicates nor audit rows.
It validates the declared clock mapping to prevent text/normalized-window drift.
Unrelated profiles and existing strategy/research rows remain untouched.

`build_db.py` now creates this additive schema and preserves existing imported
profiles; a fresh core build requires the explicit importer command to load them.
Do not rebuild merely to import these rows. The main builder's older seed-owned
table refresh behavior is unchanged by this work.

Both the workspace DB and the existing demo1144985 copy were migrated separately,
preserving any independent history rather than replacing the terminal DB wholesale.
Before-migration DB backups exist beside each database. No EA, report, preset,
account setting or terminal state was modified. See
`review/standardized-20261215/MIGRATION_REPORT.json` for measured preservation
counts, backups and hashes, and `strategies.snapshot.db` for a reviewer snapshot.
All27 Python database tests passed, including9 new profile tests.
