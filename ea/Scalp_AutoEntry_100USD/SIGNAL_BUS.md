# Signal bus v2 rollout

```mermaid
flowchart LR
  P[Scanner GOLD / BTC H4 signal-only adapter] --> B[Per-producer CSV v2 bus]
  B --> R[Hot-reloaded producer registry]
  R --> D[Durable deterministic dedup claim]
  D --> G[Optional read-only gate]
  G --> K[Producer risk / magic / spread guards]
  K --> E[Execution or shadow rejection]
  E --> F[Scalp_AutoEntry_Funnel.csv]
```

Canonical contract (comma delimiter, UTF-8 compatible ASCII fields; no embedded commas, quotes or newlines):

`schema_ver,signal_id,event_time,bar_time,symbol,tf,strategy,source_tag,direction,status,score,entry,sl,tp,valid_until`

Version is `2`. Times use broker server time `YYYY.MM.DD HH:MM:SS`. ID is exactly `symbol|strategy|integer_bar_time|BUY_or_SELL`; timeframe and producer are deliberately excluded. Scanner uses closed M5 bar time and a 90-second validity measured from that bar's close. Files are `Signals_<source_tag>_YYYY-MM-DD.csv` using the scanner's NY date convention. Source tags must be stable filename-safe identifiers. Default GOLD replaces blank/chart-derived tags. Do not run multiple different scanners as GOLD; the exclusive lifetime writer lock rejects a second instance. A crash releases the OS file lock. Existing alternate scanner source copies are not migrated automatically.

Copy `Signal_Producers.csv` and the new shadow preset to the appropriate terminal folders manually. The bus and registry live in terminal MQL5/Files by default. No live terminal deployment was performed. Scanner writes terminal-local files; FILE_COMMON on the consumer requires an independently configured common-folder producer. Do not use that switch with this scanner.

Registry reloads every poll on an MT5 timer, even when the host symbol has no ticks. Poll and health-log intervals use monotonic time, so a local wall-clock adjustment cannot freeze the interval checks. Columns are shown in the template; producer_version is informational. Lists accept semicolons. The entire registry is validated before any row is evaluated: malformed headers, invalid numeric tokens, duplicate source tags/offsets, empty scopes and invalid enabled/shadow flags block all new entries. File patterns must be exactly `Signals_<source_tag>_*.csv`. Risk override is the actual percentage budget including minimum-lot rejection. Spread ratio must be >0 and <=15. Global status and score settings remain additional EA constraints. Registry mode ignores global symbol/strategy filters, preventing BTC from inheriting GOLD scope. Registry signals never use the legacy timestamp watermark or transient retry queue. Signals are claimed durably before filters/execution, so changes do not resurrect previously consumed signals. A crash after claim can lose a signal; this is deliberately at-most-once delivery, not a transactional exactly-once guarantee. Claims fail closed on a ledger write/flush error. Do not delete the account-specific SignalBus_Seen ledger while replay prevention is required. The consumer rejects bar IDs older than 14 broker days before claiming; maintenance retains at least 21 days of IDs. Ledger lookup still scans persisted IDs.

GOLD is enabled in shadow. BTC_H4RCL remains disabled and shadow. The new [H4RangeReclaim_v1_00_SignalBus.mq5](../families_v1/H4RangeReclaim_v1_00_SignalBus.mq5) is the signal-only adapter; the original H4RangeReclaim_v1_00 trading EA and frozen backtest evidence remain unchanged. v1_10 and the two HUD indicators are untouched. Status/score filters are never producer inputs. Compile and offline fixture success do not enable the registry row automatically.

Global `InpAllowAutoTrading=false` is the master default; row shadow=1 also blocks orders independently. Historical presets are unchanged; use the explicitly disarmed SIGNAL_BUS_SHADOW preset for review. Disabled and removed producers retain position management through account/base-magic-scoped terminal global ownership records. Preserve those records and never reuse offsets for another manager. Existing open positions continue using the EA's existing M5 trailing policy; the bus does not implement a separate H4 exit model. Netting accounts reject entries on any already-positioned symbol to avoid merging with manual/other-EA exposure. Different magic numbers alone cannot separate netted positions. ManualSLTP must itself be configured to exclude these magic numbers; this refactor does not modify that EA.

Optional gate: `InpUseExternalGate=false` by default. When enabled, terminal GV `Gate_<exact broker symbol>` must equal 1, and a companion GV `Gate_<exact broker symbol>_updated` must hold the producer-written `TimeLocal()` epoch value. The producer writes the flag first and the timestamp last on each refresh. Missing, older than 60 seconds, future-dated by more than five seconds, or other flag values veto. The consumer reads the timestamp twice around the flag and vetoes a changed snapshot. It never writes either value. A legacy flag alone is insufficient. `GlobalVariableTime()` is deliberately not used: [MetaQuotes documents that reads update access time](https://www.mql5.com/en/docs/globals/GlobalVariableTime), so it cannot measure producer refresh age. No HUD is automatically connected.

Heartbeat files contain local wall-clock epoch seconds, updated independently of market ticks. Funnel `HEARTBEAT:ALIVE_NO_SIGNAL` shows a producer timer is running even during market-closed silence. `STALLED_OR_MISSING` means the heartbeat is absent or too old, irrespective of whether trading sessions are closed; future-dated heartbeats produce `CLOCK_SKEW`. A healthy heartbeat does not prove fresh quotes or correct strategy computation, and session closure is not inferred solely from missing signals. Confirm the symbol's broker sessions/quote timestamps separately before classifying no-signal periods as market closed. Health is sampled every 60 seconds: after the 120-second timeout, the transition is visible at the next health sample, not necessarily exactly at second 120.

## Existing artifacts and adapter rules

The project-wide artifact check found the v1.00 trading source and `H4_MANIFEST.json` in `ea/families_v1`, its frozen measured source/report in `backtests/polished-families/20261215T181838233888Z`, and existing bus consumer, scanner, registry and tooling. No signal-only BTC_H4RCL producer existed. The necessary adapter and preset were added alongside the original family source; no second strategy folder or replacement baseline was created. The existing `tools/test_scanner_reclaim.ps1`, `tools/ab_reset_signals.py` and `tools/Check_Fresh_Funnel_Gate.ps1` were extended rather than duplicated.

The adapter is an EA-shaped timer/tick producer with no trading API, execution include, risk sizing or position management. It requires exact BTCUSD/BTC_H4RCL/H4_RCL identities, emits literal `M5`, uses terminal-local files, and holds both `Lock_BTC_H4RCL.lck` and the scanner-compatible `Writer_BTC_H4RCL.lock` for its lifetime. Heartbeat is exactly `Heartbeat_BTC_H4RCL.csv`, matching the consumer. Files use the NY date of the signal bar, matching scanner v1.25. CSV open/write/flush failures retry a cached setup until expiry without changing its bar ID or reference prices.

Detection preserves v1.00: four complete consecutive NY00–04 H1 bars, weekday entries 04:00–16:00, a wick beyond a boundary and same/later M5 close strictly inside, ambiguous two-sided bars cancelled, opposite excursions replacing the pending side, and no reclaim-bar timeout. H1 close must agree with the direction and EMA50 slope. Stops include the full sweep extreme, confirmation wick, `max(one tick, 0.30*closed_M5_ATR + spread)`. Reference entry is current BUY ask / SELL bid; planned TP uses the original tick-rounded 2R calculation. There is no additional commission model in the original price formula. Score is an explicitly uncalibrated rank: confirmed valid setup = 70, plus up to 30 for tighter spread. All such setups are emitted; consumer score/status/spread filters remain authoritative.

The adapter reconstructs the current session chronologically after restart, requires complete history, and reads only completed bars. Unlike the scanner's BTC weekend exemption, the adapter intentionally preserves v1.00's weekday-only rule. Default `InpAutoDstNY=false, InpNYServerShift=-7` preserves the measured winter baseline. When choosing auto NY mode in a test terminal, use the scanner's auto mode too; tester mode still requires the explicit historical broker offset. No old bar gains a fresh 90-second lifetime on restart. [Adapter inputs](../families_v1/H4RangeReclaim_v1_00_SignalBus.set) are separate from consumer inputs.

## Magic ownership check

With default base magic 1144985, reserve offsets 0–29999 for this bus (magic range 1144985–1174984); do not assign that range to another manager or independent entry EA.

| Producer | Offset | Actual magic | Default |
| --- | ---: | ---: | --- |
| GOLD | 0 | 1144985 | shadow |
| BTC_H4RCL | 10000 | 1154985 | disabled / shadow |
| MULTI_7 alternative scanner registry | 20000 | 1164985 | shadow |

Source inspection of both `ea/current running EA/ManualSLTP_1R_PlusCost_Trail_v2/ManualSLTP_1R_PlusCost_Trail_v2.mq5` and `ea/current running EA/ManualSLTP_v202_HardTP/ManualSLTP_1R_PlusCost_Trail_v2.mq5` confirms `InpMagicFilter=0`, rejection of nonzero filter settings at initialization, and an authorization check requiring `POSITION_MAGIC==0`. Both restrict active management to USD demo hedging contexts. These sources exclude the reserved bus magics without extra exclusions; they were not modified. This is source verification, not proof of the binaries or attachments currently running in MT5. The historical `supplied_v2.00.mq5.txt` permits all-magic management with -1; it must not be confused with the reviewed source. Existing-position checks on a netting account cannot prevent a later manual/foreign fill from merging exposure. Confirm deployed manager identity and account mode before arming.

The collected AutoEntry source in `ea/current running EA/Scalp_AutoEntry_100USD_EA` contains an optional `TradeMgmt_Core.mqh` ladder absent from the canonical bus EA. Preserve that intentional variant; it has not been overwritten with the bus EA. Deploy the canonical bus binary and its matching config together for this rollout, not the collected legacy binary.

## Retention schedule

Use the existing `tools/ab_reset_signals.py maintenance` action. Default execution is plan only and requires an explicit Files directory; the legacy snapshot/restore actions still affect only legacy scanner watermarks and must not be used to reset v2 claims.

```powershell
# Review the plan first. Use the selected terminal's exact Files path.
python tools/ab_reset_signals.py maintenance --files-dir "C:\path\to\terminal\MQL5\Files"
# Daily at 03:15 local time: archive old daily bus files, retain at least 14 full days plus a date cushion.
python tools/ab_reset_signals.py maintenance --files-dir "C:\path\to\terminal\MQL5\Files" --apply
# Weekly maintenance window ONLY with every consuming EA stopped. Supply actual broker wall time.
python tools/ab_reset_signals.py maintenance --files-dir "C:\path\to\terminal\MQL5\Files" --compact-ledger-offline --server-now "2026.12.20 12:00:00"
# Add --apply to the reviewed offline plan to compact; default ledger retention is 21 days.
```

Archived files and original ledgers are retained under `SignalBus_Archive/<UTC timestamp>/`; nothing is recursively deleted. Unknown ledger records are preserved. Compaction uses a backup, flushed temporary file and atomic replacement, and refuses a ledger that changed during the operation. The offline flag is an operator assertion that all consumers are stopped; it is not automatic proof. Never compact against an older consumer without the 14-day replay guard. Do not put offline compaction into an unattended task while EAs are running. The daily 03:15 archive action is suitable for Windows Task Scheduler with the workspace as its working directory, but no task was registered and no terminal retention operation was run during this change.

## H4 exit model and clock validation

The [measured native baseline](../../backtests/polished-families/20261215T181838233888Z/H4/H4_Polished.htm) reports 8 trades, PF 2.68, 0.68% equity drawdown and average hold **1:54:57**, on a $10,000, 1:500 development diagnostic. These are historical results of that trading EA and account setup, not adapter/consumer results or a $100 account prediction. Its model reconciles actual-fill TP to at least 2R and closes at NY16; the consumer's existing M5 partial/BE/ATR trailing and daily caps differ. The adapter transports entry/SL/TP only. Consumer shadow mode logs admission decisions; it does not itself simulate H4 holding times. Compare a separate virtual-trade replay or demo execution with the baseline's hold/exit reasons before considering live entry. Do not assume the old PF/DD survives the exit-policy change.

Expiry checks now use advancing broker server time (`TimeTradeServer`, falling back to `TimeCurrent`) rather than the last host tick alone. Local time is used only for heartbeat/gate timestamps; a local/server timezone offset is expected and is not by itself drift. `BUS_TIME_HEALTH` logs both clocks, last-tick age and heartbeat age. Each bus funnel outcome includes `remaining_sec` and `event_age_sec`. During demo testing, verify a row at bar-close+89 seconds remains eligible and at +90 seconds is EXPIRED, including when host ticks pause; then test latency across timer polls and confirm OS time synchronization. No clock or system time setting was changed. The 90-second default has not been widened.

Verification checklist (terminal runtime checks remain to be performed):

- Compile canonical EA, scanner and adapter. Saved compile logs report 0 errors / 0 warnings; offline tests do not replace native runtime validation.
- Start only one updated GOLD scanner. A second GOLD instance must fail initialization with Duplicate producer writer. Confirm no legacy copies are still writing the old shared CSV.
- Load the shadow preset and registry in a test terminal. Confirm heartbeat funnel rows continue while host ticks stop; detach scanner and observe STALLED_OR_MISSING after 120 seconds.
- Emit a fresh GOLD TREND_PB/NY4H_RECL row for XAUUSD-VIP. Confirm it reaches guards/disarmed outcome rather than FILTER:symbol. Test wrong symbol, status, score, and expiry separately.
- In shadow, temporarily enable a synthetic BTC_H4RCL v2 writer and its registry row. BTCUSD/H4_RCL must use its row scope, offset 10000, 0.25% budget and <=15% spread ratio. Restore disabled status afterward.
- Copy a row into a second dated file and restart EA. Search funnel outcomes for its `id=`: it must have only one evaluation. Concurrent consumers share the exclusive account ledger; failed ledger opens block consumption. Verify equal-time distinct IDs both evaluate.
- Toggle enabled and remove a row; confirm no new entries are consumed and existing positions remain managed. Malformed/missing config must not enable trading.
- Enable the optional gate only in a test terminal; test absent, 0, stale 1, and fresh 1 values.
- Verify minimum lot cannot exceed the producer risk budget, spread-to-SL rejects >15%, magic attribution is correct, and netting ownership blocks mixed positions using a demo account before any live arm.

Legacy compatibility: set InpUseProducerRegistry=false to read the original 15/16-column scanner CSV. The updated scanner emits v2 only, so an old consumer cannot read its new files. Legacy mode retains its old watermark/retry behavior. Do not mix old and new binaries during rollout. Scanner v1.25 corrections are documented in its README; the H4 adapter retains v1.00 predicates rather than substituting the scanner's reclaim rules. No new order-execution or exit policy was added for H4. Runtime test results must not be inferred from compile success.

Validation commands: `powershell -NoProfile -File tools/test_scanner_reclaim.ps1` exercises 14 scanner, 16 H4 adapter, 12 actual registry-validation and 10 explicit gate timestamp cases through mechanical C# syntax adaptation. `python tools/ab_reset_signals.py self-test` passes four test cases covering retention safety, backup/compaction, source-level manual-manager exclusions and an isolated synthetic v2 contract fixture. The fixture also runs the actual read-only funnel checker and confirms duplicate file copies count as one fresh signal. Native tester transport checks are now also recorded below. Keep BTC_H4RCL enabled=0/shadow=1 until the remaining chart/runtime checklist passes; only then consider 1–2 weeks of enabled shadow observation. No live deployment, registry enabling or automatic trading was performed.

## Adapter review and native transport probe

The range reader now requests each of the four expected H1 opens separately and verifies the returned timestamp. `ClosedH1Bias` checks `BarsCalculated`, both completed H1 timestamps, separately requested EMA values at shift and shift+1, and rechecks alignment after copying. Weekend exclusion is retained because the original v1.00 source calls its weekday gate for BTC too; a weekend heartbeat with no H4 signals is expected.

Two suggested API changes were unnecessary: [iBarShift is a native MQL5 function](https://www.mql5.com/en/docs/series/ibarshift), and [omitting both share flags gives exclusive file access](https://www.mql5.com/en/book/common/files/files_open_close). The existing exclusive flags were retained. Actual CSV output was tested instead of assuming build/locale-dependent quoting.

Run `python tools/ab_reset_signals.py native-probe` only when the local MT5 installation and project cache are available. It reuses the project's portable tester setup and creates a private runtime; it never writes live terminal Files. Its generated tester-only fixture inlines the current adapter and consumer, renames callbacks/globals, permits a test-only preview switch, and hard-codes consumer auto-trading off. A bounded second run handles the existing cold-start/zero-tick behavior; assertion failures are not retried.

The [passing native result](../../backtests/scalp-autotentry/bus-native-probe-20261220T150734727763Z/RESULT.json) contains **15 passed checks**: initialization, both exclusive lock contenders, both post-deinit reopens, preview without a signal-file write, real `EmitRow` output with 15 unquoted fields, actual consumer parsing, magic 1154985/risk 0.25 context, disarmed funnel attribution, durable duplicate rejection, and zero orders/positions. The emitted [signal CSV](../../backtests/scalp-autotentry/bus-native-probe-20261220T150734727763Z/Signals_BTC_H4RCL_2026-11-30.csv) and [funnel CSV](../../backtests/scalp-autotentry/bus-native-probe-20261220T150734727763Z/Scalp_AutoEntry_Funnel.csv) are retained as evidence. The adapter and generated fixture compile with 0 errors / 0 warnings.

This is a mechanical Strategy Tester probe using a synthetic row, not a strategy-detection backtest or a live/demo chart attachment. File contention was tested with a second handle in the same MQL program/sandbox; two independently attached charts, OS-crash release, actual producer restarts and real setup arrival remain to be tested. Earlier malformed-result-logger and zero-tick runs are retained separately without relabeling them as passes. BTC_H4RCL remains disabled/shadow in all shipped registry templates.
