# All-strategy external audit package

Open viewer/viewer.html in a browser. It works offline with M5/H1/H4 tabs.

Suggested review uploads (small files first):
1. viewer/viewer.html (layout, no inline Plotly or data)
2. viewer/viewer.js (complete viewer logic)
3. viewer/data.json (all candle, trade, phase and rule evidence)
4. database/tables.json and database/schema.sql, or the SQLite snapshot
5. Relevant evidence/backtests folders, EA sources, actual inputs.set and profiles.

viewer/vendor/plotly.min.js is a separate offline rendering dependency. Skip it when
uploading files for code/rule review. data.js duplicates data.json only to allow
opening the viewer directly from disk without a web server; upload data.json once.
Do not omit data.js/vendor when using the offline viewer locally.

Coverage: all four strategies; 55 actual saved fills (53 NY4H across five variants,
1 Pivot, 1 BTC Bias). BackBurner has zero contexts/entries and explicit empty views.
NY4H P12 USD10,000 multi-day runs and legacy USD100 fixed0.1-lot December11 runs
are distinct cohorts. Do not pool their results. Trigger/confirmation candle
identities are reconstructed from frozen source rules, not recorded intrabar
wick timestamps. Higher timeframes aggregate complete M5 bars. Daily pivots use
previous completed broker D1 OHLC, not current-day future values.

Evidence retains native HTML reports, PNGs, source/includes, actual parameters,
profiles, CSV/JSON telemetry, compiler logs and tester journals. Some legacy
MAE/MFE data was never captured: missing values must not be manufactured.
Intended/proposed rule profiles and historical snapshots are under evidence/review
and evidence/strategy_db; source/rulebook variants are under evidence/ea.
PROPOSED_REQUIRES_ALIGNMENT profiles are proposed rules, not proof that old EAs
implemented them. Compare each run to its exact frozen source/SET before comparing
it with the current database.

The database/current snapshot is a consistent read-only SQLite backup from this
workspace at package creation. Historical committed database snapshots are also
included and labelled in their original review directories. These may differ.
No database, EA, old report or working branch was modified to create the package.
No authentication caches, terminal executables or live-account credentials included.

Start the external agent with AUDIT_PROMPT.md. SHA256SUMS.txt covers package files.
