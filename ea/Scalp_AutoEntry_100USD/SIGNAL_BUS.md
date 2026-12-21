# Unified MT5 signal bus, AutoEntry and manual management

Current workspace revisions: scanner **1.26**, H4 v1.00 signal adapter **1.01**, Scalp 3-Indicator Checker **2.15** (optional bus producer), AutoEntry **2.00**, manual wrapper **3.02**, canonical **TM100** management core. The manual wrapper now supports arbitrary logins, demo/contest/real trade modes by input, all MT5 margin modes, and account-currency cash budgets.

```mermaid
flowchart LR
 P[Signal-only scanner / adapters] --> A[Human journal / optional popup / push]
 P --> B[Per-producer Signal Bus v2 CSV]
 B --> C[Hot registry / durable dedup / gate / risk]
 C --> E[Explicitly armed AutoEntry orders]
 E --> T[Canonical TradeMgmt_Core.mqh]
 M[Manual magic-0 positions] --> W[Manual wrapper: any login / account mode]
 W --> T
 T --> I[Freeze original R / protective SL / separate hard TP]
 I --> V[Virtual TP1 at +1R]
 V --> S[BE plus buffer / 100% volume]
 S --> R[Closed-bar ATR trailing / retain hard TP]
 T --> F[Scalp_AutoEntry_Funnel.csv actions]
 C --> F
```

## The three objectives

**Collector and alerts.** [Scalp_MultiSymbol_Scanner](../../indicators/Scalp_MultiSymbol_Scanner.mq5) and [H4RangeReclaim_v1_00_SignalBus](../families_v1/H4RangeReclaim_v1_00_SignalBus.mq5) have no entry or position-management code. Every published setup logs symbol, strategy, direction, score, status, entry, SL, TP and expiry. Popup and push inputs are optional. Notification failure is logged after publication and cannot undo the CSV, release the writer lock or cause the setup to be retried. Log delivery is available without enabling popup/push; actual mobile delivery still requires MT5 configuration. H4 preview mode logs the same fields without writing a signal row.

**Third producer (optional).** [Scalp_1R_Room_Check](../../indicators/current%20running%20indicator/Scalp_1R_Room_Check/Scalp_1R_Room_Check.mq5) v2.15 can publish the same shared eligibility that drives its HUD arrow. It is off by default (`Bus_Enabled=false`); enabling it requires a unique `Bus_SourceTag`, takes the `Writer_<tag>.lock` and starts a heartbeat timer. It publishes only closed-bar setups â€” `TRIGGER_LIVE_TOUCH` is provisional and is never written to the bus. Its `score` is a mechanical composite of the gates that already passed (trigger type, room, friction, H1-bias agreement), not a probability or a performance estimate. Like the other producers it contains no entry, position-management or consumer-filter code. Room Check v2.15 now waits/retries when daily ATR/history is unavailable, rejects invalid ATR/stale quotes, and resolves the CSV timeframe to the actual chart period (for example M5). Its optional producer has functional native fixture coverage; live arrival and per-chart writer contention remain pending.

**AutoEntry.** [Scalp_AutoEntry_100USD_EA](Scalp_AutoEntry_100USD_EA.mq5) owns signal admission and market-entry execution. Status/score filters exist only in this consumer. It delegates all position management to the shared core. New entries require `InpAllowAutoTrading=true`, registry `shadow=0`, and `InpManagementDryRun=false` with an available manager scope. Default presets keep entries and management in preview. The shipped shared management fields are standardized across all 57 active SET files; entry/risk values are retained, and old tester optimization ranges are stripped from the migrated SET files. Registry rows, not old preset filenames or host charts, determine signal routing. Management preview is a separate switch: entries can stay disarmed while an explicitly enabled manager continues protecting already-owned positions.

**Manual manager.** [ManualSLTP wrapper](../../manual_trade_manager/ManualSLTP_1R_PlusCost_Trail_v2/ManualSLTP_1R_PlusCost_Trail_v2.mq5) never places entries and manages only magic 0. It defaults to any login, accepts demo/contest/real accounts when enabled, supports hedging/netting/exchange margin modes, and interprets cash inputs in account currency. It delegates to exactly the same core class and decision functions as AutoEntry. The main current-running `.set` is armed (`InpDryRun=false`, `InpEnableManagement=true`, `InpAdoptExisting=true`, `InpOnlyCurrentSymbol=false`), while the canonical source defaults to preview; loading a disarmed preset is the explicit way to stay in preview. The `ManualSLTP_v202_HardTP` workspace folder is now a compatibility deployment alias of this v3.02 wrapper, not a second execution engine.

## One canonical management implementation

The active implementation is [ea/TradeMgmt_Core.mqh](../TradeMgmt_Core.mqh). Its `CTradeMgmtCore::ProcessScope()` owns initial-plan construction, cash-to-price conversion, durable state, TP1 arming, BE, trailing, broker checks, retries and the single production `PositionModify` call. Neither target EA wrapper has a `PositionModify` or partial-close call. The old header beside the collected AutoEntry EA is only an include forwarder to this core. Prior v2.03 and ladder implementations are retained as `.mq5.txt` / `.mqh.txt` reference archives, not active compiled paths. Original family trading EAs and frozen historical backtests remain unchanged.

For direction `s` (+1 BUY / -1 SELL), freeze `R = s * (actual_entry - original_SL) > 0` before modifying the broker position. A new manual position with no SL gets a tick-aligned stop from its configured cash budget through `OrderCalcProfit`; no risk is widened merely to satisfy broker clearance. AutoEntry normally supplies an SL, so its core configuration requires that supplied stop instead of guessing a replacement. Both branches then run through the same frozen-plan and modification pipeline.

- TP1 is a **virtual** level `actual_entry + s*R`. It is not a hard broker TP and does not close any volume.
- At +1R on the executable quote (BUY bid / SELL ask), persist the armed latch. Attempt `SL = entry + s*configured_BE_buffer`; broker/freeze clearance may defer the request. Do not claim BE was secured until the broker accepts it.
- Retain a separate hard TP above +1R. The default hard-TP backstop is **2R**; the enabled cost overlay may extend a newly computed target when necessary. A valid existing TP above +1R is preserved by default; an existing hard TP at/below +1R blocks adoption instead of being silently removed.
- After arming, the same closed-bar ATR rule ratchets the stop on all volume, never loosens it, and preserves the hard TP. There is no partial-close API in the core. Broker SL/TP can still close the position normally.
- Defaults shared by both wrappers: M5 ATR(14), multiplier 1.25, BE buffer 5 points, minimum improvement max(one tick, 5 points, 0.25 ATR), configured fallback gap 150 points, fresh-quote limit 10 seconds and retry interval 3 seconds. These are explicit preset values; AutoEntry's entry spread profiles no longer secretly rescale its management rules. Identical shared settings and original position inputs produce identical management decisions.

Frozen state uses account/server/magic/position identifiers and a policy fingerprint. Preview does not freeze an unexecuted initial plan. Storage failure pauses modifications; failed requests remain retryable. Existing broker protection is reread before sending and can only be retained or tightened. Original entry/R/volume must remain recoverable; an increased/averaged position or changed policy pauses that plan. External reductions do not authorize this engine to partial-close anything further. Orphaned state is removed only after two absent-position sweeps; live state is retained.

Legacy `MST2_*` plans are adopted once, explicitly and with a journal line, so a live trade is never silently orphaned or rebased. Adoption carries only the legacy plan's own frozen prices and requires `READY=201`, a matching entry/side and a volume that did not increase; the armed latch is carried from the legacy `HIT` flag. A legacy plan that fails any of those checks pauses that position instead of being rebuilt. `SA100_*` plans are **not** migrated. Existing unseeded positions are excluded by default; explicit adoption is a separate decision. Partial-close and optional ladder modes remain retired. The newer cost-aware hard-TP overlay is retained and configured identically in both wrappers: estimated commission and capped spread may extend a computed R backstop, never tighten it; an explicitly preserved existing TP is not rewritten. Estimates are inputs, not detected fees or guaranteed net profit. Their historic preset filenames may remain for references, but the current files contain the unified full-volume profile and are disarmed. Loading an old filename is not evidence that old behavior remains active.

## Bus v2 and producer registry

Canonical ASCII-safe, unquoted comma contract:

`schema_ver,signal_id,event_time,bar_time,symbol,tf,strategy,source_tag,direction,status,score,entry,sl,tp,valid_until`

Version is 2. Server times use `YYYY.MM.DD HH:MM:SS`. Identity is exactly `symbol|strategy|integer_bar_time|BUY_or_SELL`, excluding producer and timeframe. Files are `Signals_<source_tag>_<NY-date>.csv`, local `MQL5/Files`; default `FILE_COMMON=false`. Each producer holds `Writer_<tag>.lock`; H4 additionally holds `Lock_BTC_H4RCL.lck`. Timer heartbeats are `Heartbeat_<tag>.csv`, containing local epoch seconds. A second updated writer for the same tag is rejected. Old binaries do not participate in these locks and must be detached during manual rollout.

Management is serviced on ticks and a one-second timer independently of slower CSV polling. The consumer validates the whole registry before acting: bad headers/flags/numbers, duplicate tags/offsets, invalid patterns or missing scopes block new entries. Patterns are `Signals_<source_tag>_*.csv`; lists accept semicolons. Poll and health intervals use monotonic time. Add, disable or remove rows without modifying order-execution code. Disabled/removed producer positions retain their remembered scope and shared frozen state for management.

The consumer validates completed bar time and caps validity at **bar close +90 seconds**, even if a producer requests longer. A fresh row at +89 seconds can be evaluated; at +90 it is expired. Per-producer status, score, symbol/strategy scope, risk including broker minimum volume, and spread/SL <=15% remain consumer controls. Master status/score inputs are additional restrictions. Default registry: GOLD enabled/shadow, XAUUSD-VIP, TREND_PB/NY4H_RECL, 0.50%; BTC_H4RCL disabled/shadow, BTCUSD/H4_RCL, 0.25%. A third row for the Room Check producer is **not** added by default: the indicator ships disarmed and no registry row exists for it, so it cannot place orders until an operator adds a row and arms it.

The durable `SignalBus_Seen_<account>.txt` claim is written and flushed before evaluation. It provides at-most-once admission, not transactional exactly-once execution: a crash after claim can lose a setup. Claim failures block evaluation. Rows older than 14 broker days are rejected before claiming; do not delete the ledger casually. Legacy CSV mode remains an explicit compatibility option, but uses the same new management core, not the retired partial/BE implementation.

## Ownership and logging

Default reserved bus range: **1144985?1174984**. GOLD uses offset 0 / magic 1144985; BTC_H4RCL uses 10000 / 1154985; the alternative MULTI_7 registry uses 20000 / 1164985. Registry offsets are restricted to 0?29999. Manual scopes reject every nonzero magic; auto scopes reject magic 0 and foreign/out-of-range magics. Per-scope exclusive manager locks prevent a second shared-core manager from modifying the same scope. The manual wrapper also retains the existing account-wide MM131 lock to exclude older manual managers.

On netting accounts AutoEntry blocks an entry on a symbol that already has a position, regardless of magic. This does not prevent a later foreign/manual fill from merging exposure; separate magic numbers do not create independent netting positions. For manual netting/exchange positions, the wrapper requires readable deal history showing every BUY/SELL deal has magic 0; mixed, empty, unavailable or unreadable history pauses management. This guard does not split merged exposure.

Every entry evaluation remains in `Scalp_AutoEntry_Funnel.csv`. Management uses the same CSV header with strategy `MANAGEMENT`, status `TM100`, position ID and explicit PLAN/ARM/BE/TRAIL/request/result outcomes. Every modification attempt/result and milestone is logged; repeated identical waiting states are suppressed. A failed write-ahead action log defers the modification. Price fields in management rows describe that action, not a fresh entry signal.

## Gate, clocks and retention

The optional gate is off by default. When enabled, `Gate_<symbol>=1` needs a companion `Gate_<symbol>_updated` containing the producer-written `TimeLocal()` epoch. Missing, >60-second-old, >5-second-future or changed snapshots veto. The reader samples timestamp/flag/timestamp and never writes them. [GlobalVariableTime measures accesses, including reads](https://www.mql5.com/en/docs/globals/GlobalVariableTime), so it is not used for freshness.

Heartbeats prove timer liveness, not fresh quotes or valid strategy computation. They distinguish ALIVE_NO_SIGNAL, STALLED_OR_MISSING and CLOCK_SKEW. After a 120-second timeout, a status change appears at the next 60-second health sample. BUS_TIME_HEALTH logs local/server clocks and last-tick age; entry outcomes include remaining_sec/event_age_sec. Local/server timezone differences are expected. H4 preserves its original weekday-only 04:00?16:00 NY session, so weekend heartbeat without H4 setups is expected. No OS clock settings were changed.

Use the existing `tools/ab_reset_signals.py maintenance` action. Plan-only is default; provide the exact terminal Files directory:

```powershell
python tools/ab_reset_signals.py maintenance --files-dir "C:\path\to\demo\MQL5\Files"
# Daily 03:15 local archive action, after reviewing the target and plan:
python tools/ab_reset_signals.py maintenance --files-dir "C:\path\to\demo\MQL5\Files" --apply
# Offline, with ALL consumers stopped; supply actual broker wall time:
python tools/ab_reset_signals.py maintenance --files-dir "C:\path\to\demo\MQL5\Files" --compact-ledger-offline --server-now "2026.12.20 12:00:00"
```

Retain at least 14 full bus days plus a date cushion and 21 ledger days. Archiving moves old daily files into timestamped SignalBus_Archive folders. Offline compaction backs up original bytes, flushes a replacement and atomically replaces the ledger; malformed entries are retained. The offline flag is an operator assertion, not proof. Do not schedule compaction while consumers run. No daily task has been registered because the target demo terminal Files path is still unspecified.

## Validation and rollout boundaries

- `tools/test_scanner_reclaim.ps1`: **112 production-expression cases**, including 34 shared-management policy cases and 26 SuperScalp/Room Check gate/cache cases and static checks forbidding entries/partials in the core or duplicate modifications in the wrappers.
- Scalp 3-Indicator Checker v2.15 compiles with **0 errors / 0 warnings** (MetaEditor64, X64 Regular). The [native indicator fixture](../../backtests/indicator-validation/20261221T040436550103Z/RESULT.json) passed 8 assertions and validated 32 scanner plus 2 Room Check CSV rows. It is an isolated BTC M5 day, not live arrival, full detector/symbol coverage or mobile delivery. No default Room Check registry row is installed.
- `tools/ab_reset_signals.py self-test`: four safety/contract tests, including manual-source ownership guards and isolated CSV checker/dedup fixtures.
- [Current native bus probe](../../backtests/scalp-autotentry/bus-native-probe-20261220T202026543819Z/RESULT.json): **18 checks passed**, including actual emitter/parser compatibility, 89/90-second expiry, forming-bar rejection, preview, lock contender/reopen, magic/risk attribution and durable dedup. No positions or orders were created in this transport probe.
- [Shared-management native probe](../../backtests/manual-manager-validation/shared-core-20261220T185311206286Z/RESULT.json): **19 checks passed** on simulated fixture positions, including manual initial SL/TP attachment, auto supplied-stop management, BE, ratchets, full volume, foreign-scope exclusion, multi-symbol scope through one instance, legacy `MST2_*` adoption with frozen prices, refusal of an incomplete legacy plan, and **2,550 manual/auto SL/TP comparisons**. It uses diagnostic 0.25 ATR / zero ATR delta / 10R hard TP to exercise ratchets; production defaults remain 1.25 ATR / 0.25 delta / 2R hard TP. The [default-ATR attempt](../../backtests/manual-manager-validation/shared-core-20261220T155103075965Z/RESULT.json) verified initial protection/BE/parity but did not observe a ratchet before the fixture stopped at BE; it remains recorded as unsuccessful, not relabeled.
- The old 23-case / 2,309,551-check v2.02 suite remains historical evidence for its frozen source. It is not inherited validation for v3.02/TM100. See [current manager validation](../../backtests/manual-manager-validation/CURRENT_VALIDATION.md).

All modified MQ5 variants, including workspace current-running aliases, compile with **0 errors / 0 warnings**. The current-running workspace AutoEntry copy is now aligned to the unified engine; it is no longer the optional legacy ladder variant. Its old collection manifest and the archived ladder source remain historical identity records. Workspace updates do not update attached MT5 charts.

Still pending: independent-chart contention, crash/restart release, real detector arrival in demo, live phone notification delivery, default-profile trailing coverage beyond the BE-only fixture, and a 1?2 week admitted shadow window. The Room Check v2.15 bus producer has isolated functional CSV coverage; demo arrival, a configured registry row and independent-chart contention remain pending. H4's old 8-trade PF2.68 / DD0.68% / 1:54:57 hold came from different standalone exit rules on a $10,000/1:500 development test; it is not a result for this shared core. Keep BTC_H4RCL disabled/shadow until the chart checklist and exit-model comparison pass. Never infer strategy profitability from these mechanical tests.


