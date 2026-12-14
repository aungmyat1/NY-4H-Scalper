# MT5 diagnostic-backtest readiness report

Date: 2026-12-14
Scope: every active strategy in `strategy_db/strategies.db`, prepared for one shared
BTCUSD M5 diagnostic session. No live/demo trade was placed, no EA was attached to a
chart, the running terminal was not stopped or restarted, and no historical test was
launched during this review.

Prepared package: the path in `backtests/LATEST.txt`
(`backtests/prepared/20261214T121035070797Z`).

## Status vocabulary

| Term | Meaning |
| --- | --- |
| Compiled | MetaEditor produced an EX5 from the staged source with 0 errors, 0 warnings. |
| Prepared for diagnostic backtest | Compiled EX5, preset, tester.ini and manifest exist and are hash-linked to the current database version. |
| Runtime validated | The EA has actually run in the Strategy Tester and its journal/orders were inspected. **Not reached for any strategy.** |
| Performance validated | Results were admitted through `research.py` with a completed run and evidence. **Not reached for any strategy.** |

Nothing in this report is runtime or performance validated. `research_runs` and
`research_results` are both empty.

## Active strategies

Active = `status NOT IN ('PARKED','RETIRED')`. Verified from the database, not assumed:
NY4H, Pivot EMA RSI v1.48, BTC Scalp Bias v3.00 and TCG BackBurner-inspired BTC M5.
`fxa-ema8-21-m5-pullback` is PARKED and excluded from testing; its history is retained.

| Strategy | Provenance | Rule consistency | Compilation | Package validation | Remaining blockers | Verdict |
| --- | --- | --- | --- | --- | --- | --- |
| `ny-4h-range-5m-reentry` | Externally published trader rules (Data Trader video), recorded as a summary; project EA is a local implementation | 5 of 7 lifecycle phases DEFINED; `opportunity_window` and `session_eligibility` remain UNKNOWN in the recorded source | 0 errors, 0 warnings | EX5/preset/ini/manifest hash-linked to `@4eccdffb…` | Opportunity window and exact session cutoff are not defined by the source; wide-breakout structural stop substitution is unfrozen | Prepared for diagnostic backtest; **not** runtime validated |
| `pivot-ema-rsi-scalper-v148` | Owner-provided MT5 terminal EA; source inspected, historical performance comments unverified | All 7 phases DEFINED | 0 errors, 0 warnings | EX5/preset/ini/manifest hash-linked to `@74b6952b…` | GTC limit orders have no time expiry; 500-point BE buffer is a source default, not validated; no independent daily-loss halt; partial-close compatibility with the account mode unverified | Prepared for diagnostic backtest; **not** runtime validated |
| `btc-scalp-bias-v300` | Owner MT5 terminal source copied into the project; tester-only shared controls added | All 7 phases DEFINED | 0 errors, 0 warnings | EX5/preset/ini/manifest hash-linked to `@0ca78e37…` | Neutral/unavailable HTF bias admits both directions by design; daily loss gate is an entry gate only and is not latched; ATR stop is not the sweep extreme | Prepared for diagnostic backtest; **not** runtime validated |
| `tcg-backburner-btc-m5-research` | Externally published trader method (Dan McDermitt / The Chart Guys). The project EA is an **independent mechanical research adaptation, not official trader code** | All 7 phases DEFINED, each labelled PROJECT | 0 errors, 0 warnings | EX5/preset/ini/manifest hash-linked to `@5dd9b49a…` | Numeric filters, confirmation and exits are project proposals, not trader-prescribed; no news filter; edge unvalidated | Prepared for diagnostic backtest; **not** runtime validated |

## Comparison settings verified

| Setting | Requested | Verified |
| --- | --- | --- |
| Symbol / timeframe | BTCUSD, M5 | `Symbol=BTCUSD`, `Period=M5` in all four `tester.ini` |
| Deposit | USD 100 | `Deposit=100`, `Currency=USD` |
| Leverage | 1:500 | `Leverage=500`; instrument margin rules still apply |
| Fixed volume | 0.1 lot | `InpBTFixedLots=0.1`; snapped to the 0.01 volume step, never increased |
| Session | 2026-12-11 08:00–16:00 America/New_York | `InpBTWindowStart=2026.12.11 15:00:00`, `InpBTWindowEnd=2026.12.11 23:00:00` |
| Broker window | 15:00–23:00 UTC+2 | Confirmed: terminal server time 13:51 vs UTC 11:51 → UTC+2. 2026-12-11 is a Friday; NY EST is UTC−5, so 08:00–16:00 NY = 13:00–21:00 UTC = 15:00–23:00 UTC+2 |
| All qualifying trades | not first-trade-only | `InpBTMaxEntries=0` |
| Session-end handling | cancel pending, close positions | `InpBTCloseAtEnd=true`; `BTCancelBlockedPending` + `BTCloseAtWindowEnd` |
| Tick model | every tick based on real ticks | `Model=4` |
| Terminal safety | no live trading, no shutdown | `AllowLiveTrading=0`, `ShutdownTerminal=0` |

All comparison overrides are gated by `BTEnabled()`, which requires
`InpBTEnable && MQLInfoInteger(MQL_TESTER)`. Outside the Strategy Tester every
override is inactive and the original EA rules apply.

## What changed in this review

### Blocking defect found and fixed

VTMarkets BTCUSD reports `SYMBOL_TRADE_TICK_SIZE = 0.0` and
`SYMBOL_TRADE_TICK_VALUE = 0.0`. Verified empirically: 0.1 lot over a 100-point move
is −10.00 USD, so 1 point = 1.00 USD per lot and contract size is 1.0.

- Pivot's `EvaluateRiskAndSize` rejected **every** entry when `tickSize<=0 || tickValue<=0`.
- NY4H and BTC fell back to `_Point` for both, which is wrong by a factor of 100.

Fixes: `BTTickSize()`/`BTTickValue()` in `BacktestControls.mqh` fall back to point and
to contract-size-derived tick value; Pivot's fixed-volume branch now resolves before
the tick-metric gate.

### Other implementation defects fixed

- **BTC Scalp Bias** — `GetHtfBias()` returned `+1` (bullish) when the HTF filter was
  disabled or its handle invalid, silently blocking every short. Now returns `0`
  (neutral), which admits both directions.
- **NY4H** — order confirmation now requires a DONE/PLACED retcode and a nonzero deal
  ticket before the daily count increments; the 00:00–04:00 range now requires complete
  coverage (48 M5 bars) before locking; the broker offset is derived from the terminal
  clock instead of assuming the broker follows US DST; lot precision follows the volume step.
- **BTC Scalp Bias** — partial-close volume uses volume-step precision; order retcode
  and deal are logged.
- **Pivot** — fixed-volume resolution moved ahead of the tick-metric gate.
- **TCG** — tick-size fallback for stop alignment.

No trading rule or parameter was changed. Every change is recorded in the relevant
`strategy_db/seed_*.sql` changelog.

### Database reproducibility defects found and fixed

`build_db.py` was additive: it applied schema and seeds but never cleared seed-owned
tables. Two consequences were confirmed against a fresh build:

1. A row removed from a seed persisted in the live database. A stale NY4H
   `strategy_opportunity_controls` row marked DEFINED survived after the seed no longer
   defined it, which would have overstated readiness.
2. `strategy_audit_log` accumulated a duplicate SEED row on every rebuild (13 copies).

`build_db.py` now clears seed-owned tables inside the same atomic transaction before
re-seeding, re-establishes the UNKNOWN opportunity-control default, and removes only
`action='SEED'` audit rows. Research ledger tables (versions, experiments, runs,
results, decisions, artifacts) and manual audit history are never cleared.

Verified: the live database is now content-identical to a fresh build across all
seed-owned tables, and research history is preserved.

### Tests

`python -m unittest discover -s strategy_db -p "test_*.py"` → **18 tests, OK**
(16 pre-existing plus 2 added). The two added tests fail without the `build_db` fix
and pass with it, so they cover the defect this change introduces a fix for.

## Evidence paths

| Item | Path |
| --- | --- |
| Prepared packages | `backtests/prepared/20261214T121035070797Z/` |
| Package inventory | `backtests/prepared/20261214T121035070797Z/inventory.json` |
| Compile logs | `backtests/prepared/20261214T121035070797Z/<strategy-id>/compile.log` |
| Tester configs | `backtests/prepared/20261214T121035070797Z/<strategy-id>/tester.ini` |
| Presets | `backtests/prepared/20261214T121035070797Z/<strategy-id>/comparison.set` |
| Run manifests (draft) | `backtests/prepared/20261214T121035070797Z/<strategy-id>/run-manifest.DRAFT.json` |
| Comparison settings | `backtests/comparison_settings.json` |
| Database | `strategy_db/strategies.db` |
| Database backups | `strategy_db/strategies.backup-*.db` |

Source hashes (SHA256):

| Artifact | Hash |
| --- | --- |
| `ea/BacktestControls.mqh` | `5d41bec76f05c28c846363f059d1be7511e727a4be9fd94a301c5946e0b31ec9` |
| `ea/NY_4H_Range_5M_Reentry_EA.mq5` | `07560536b483cfebe22dee60cf02538740b64399bbb00b34541387049ae2f8cb` |
| `ea/BTCUSD_Scalp_Bias_EA.mq5` | `eda79f1adc9dfcb4079cdf1c0c5830f6ad541c8aa83e9dfbb5aa69ad46a4bf76` |
| `ea/PivotEmaRsiScalper_v148.mq5` | `f2c5e770e235673df019a35fcd27a6ab65048ad3eadf1291f132e1a88e1d6745` |
| `ea/TCG_BackBurner_BTC_M5_Research.mq5` | `b7ee6f00c751ac31f01e8036bb04aeb8c59495b9c841e86f847dd89be4bf1325` |

## What still prevents testing

These are unresolved and are **not** cleared by compilation or packaging.

1. **NY4H opportunity window and session eligibility are UNKNOWN.** The recorded source
   does not define when an opportunity opens, expires or is invalidated, nor the exact
   session cutoff. The EA's 04:00–22:00 NY signal-bar window is an implementation choice.
   This is a genuine specification gap, not a code defect, and it is reported rather
   than papered over.
2. **NY4H wide-breakout structural stop substitution is unfrozen.** The source describes
   substituting a nearby structural level for an oversized stop; the EA's ATR/swing
   fallback is an interpretation.
3. **Pivot GTC limit orders have no time expiry.** Whether an unfilled limit survives to
   the shared session-end cancellation must be observed in the tester.
4. **Pivot's 500-point BE buffer and partial-close behavior** are source defaults that
   have not been validated against this account's hedging mode and volume step.
5. **Pivot has no independent daily-loss halt.**
6. **BTC Scalp Bias neutral/unavailable HTF bias admits both directions by design**, and
   its daily loss gate is an entry gate only — it is not latched and can resume if equity
   recovers.
7. **TCG numeric filters, confirmation timeout and exits are project proposals**, not
   trader-prescribed rules, and no news filter is implemented.
8. **Runtime behavior is unobserved for all four EAs.** Actual fills, retcodes, partial
   exits, breakeven/trailing behavior and session-end handling require an actual tester run.
9. **The `tester.ini` `Report=` path has no file extension.** Whether the terminal accepts
   it is unverified.

## Remaining runtime checks (not performed here)

Launching historical tests was out of scope for this review. When they are run:

1. Confirm the terminal accepts the `Report=` path, or set an explicit extension.
2. Inspect each EA's tester journal for order retcodes, rejected orders and missing history.
3. Confirm the requested 0.1 lot was used, or that a rejection was explicit.
4. Confirm pending orders are cancelled and positions closed at 23:00 server.
5. Confirm the NY4H range is built from a complete 00:00–04:00 NY window.
6. Record actual results through `research.py` before any performance claim.
