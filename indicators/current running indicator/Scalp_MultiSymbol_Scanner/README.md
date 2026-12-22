# AI snapshot exporter - scanner v1.27 (workspace update)

The existing scanner now exports optional per-symbol JSON context after a completed,
validated closed-M5 evaluation. `InpExportAiSnapshots=true` enables it;
`InpAiSignalDir=AI_Agent\signals` selects a relative folder under MQL5/Files.
The complete GOLD and seven-symbol bus presets include both inputs. Historical
SavedProfile/Presets files remain unchanged. Disable the input for no snapshot I/O.

`AI_SnapshotWriter.mqh` is a local include beside the scanner, like the existing
reclaim helper. Keep both headers with each source copy when compiling; this keeps
all three maintained project copies self-contained without changing the terminal's
shared Include directory. This v1.27 package has not been deployed to a terminal or
attached to a chart. Earlier deployment notes below apply to v1.26.

## Snapshot contract

- Only completed evaluations that passed the existing scanner gates are exported;
  this is not an every-bar/all-symbol feed. Gated, expired, unready or incomplete
  evaluations produce no new snapshot. No setup is required for EVALUATED context.
- Schema 1 is specifically M5 ATR14 / H1 EMA50. Nonmatching configured timeframes or
  periods skip snapshots with an initialization notice, leaving scanner behavior
  intact. Broker-symbol, OHLC, pinned H1 close/EMA and M5 ATR, current quote timestamp,
  spread, evaluation time, source and limitations are included. Commission/funding
  are null/unavailable. EVALUATED does not authorize an entry, sizing or an order.
- Files use `S_<full UTF-16 hex symbol>.json`: e.g. BTCUSD is
  `S_004200540043005500530044.json`. Exact symbol identity is reversible, without
  sanitization/hash/truncation collisions, including on case-insensitive Windows.
  Symbols over 40 UTF-16 units and unsafe/absolute/parent directory paths are rejected.
- JSON strings escape controls, quotes, backslashes and non-ASCII units; payloads
  are ASCII-compatible UTF-8. Consumers read `.json` only, not `.tmp` or `.lock`.
- A per-symbol exclusive lock serializes writers. The exporter writes a temporary
  file, checks full byte count, flush/close errors and readback, then publishes with
  FileMove. This is staged publication, not a tested OS-crash durability guarantee.
  A failed replacement must be retried by the writer; consumers retry read failures.
- Failed file publication retries from separate per-symbol telemetry state. It
  never blocks/replays the scanner's signal CSV or changes its processed-bar state.
  A newer valid evaluation supersedes an older pending snapshot. Retry timestamps
  retain the original evaluation/quote time; consumers must reject stale context.
- UTC/MMT bar times use an explicitly estimated current server/GMT difference;
  historical offsets are unverified. Unknown conversion values are null. In the
  Strategy Tester the clock relationship is simulated, not proof of broker UTC/DST.

The header adds no SymbolSelect, alerts, push or trading API calls. The existing
scanner retains its own Market Watch/CSV/alert behavior. Snapshot output is separate
from the execution-consumed Signal Bus; it is non-trading telemetry, not a new
signal producer or risk policy. No AI model is called by the exporter.

For on-demand review, load agent.md and the exact symbol's JSON; check the source,
quote/evaluation age, costs and uncertainty before analysis. Propose alert levels
only; do not create alerts or start services.

Validation: see VALIDATION.json in the current-running scanner package for current
hashes, compile results, offline fault tests and the isolated native test result.
Compilation: 0 errors / 0 warnings. Offline suite: 171 cases plus JSON round-trip checks passed.
The new isolated native probe produced zero ticks/bars after warmup retry, so it
did not validate snapshot delivery or signal equivalence at runtime.
Historical validation and rollout notes below retain their original scope.

---

# Terminal file update - 2026-12-21

Scanner v1.26 MQ5/EX5, compile log and reclaim helper are installed in both terminal indicator locations and hash-verified. The complete GOLD and seven-symbol scanner SET files are installed in the current-running scanner presets folder. Room Check v2.15 and SuperScalp v1.11 are also updated. No attached chart was reloaded, no input was changed, and no registry was copied into MQL5/Files. Earlier rollout notes below describe prior workspace-only updates.

# Unified collector update ? scanner v1.26

Every published setup now sends a complete human-readable journal record (symbol, strategy, direction, score, status, entry, SL, TP, expiry), with optional popup/push paths. Notification errors do not affect CSV publication or lock ownership. No score/status filter inputs or trading code were added. Validity is at most 90 seconds after bar close.

The companion AutoEntry shadow SET now also has InpManagementDryRun=true; manual/auto exits share TM100. See [the unified specification](../../../ea/Scalp_AutoEntry_100USD/SIGNAL_BUS.md).

The setup notes below still describe this collector. No terminal attachment or live mobile delivery test was performed.

# Current scanner package ? v1.26

Updated on 2026-12-20. This workspace folder contains the current scanner source, shared reclaim helper, compiled EX5, and compile log. This does not indicate that a running MT5 chart has been updated.

- [Scanner_GOLD_BUS.set](presets/Scanner_GOLD_BUS.set): complete scanner inputs, XAUUSD-VIP only, source tag GOLD. Use [Signal_Producers.csv](presets/Signal_Producers.csv) with the updated bus EA.
- [Scanner_7SYMBOL_BUS.set](presets/Scanner_7SYMBOL_BUS.set): complete scanner inputs for the seven-symbol watchlist, source tag MULTI_7. Use [Signal_Producers_7SYMBOL_SHADOW.csv](presets/Signal_Producers_7SYMBOL_SHADOW.csv), either renamed Signal_Producers.csv or selected through InpProducerRegistry.
- [Scalp_AutoEntry_SIGNAL_BUS_SHADOW.set](presets/Scalp_AutoEntry_SIGNAL_BUS_SHADOW.set): EA preset, InpAllowAutoTrading=false. Registry rows also enforce shadow=1. Load this in the updated EA, not in the indicator.

Use one scanner bus preset per intended producer. Both scanner presets explicitly include every v1.26 input; they do not inherit omitted inputs from previous settings. The historical Preset_* and SavedProfile_* files remain unchanged as references. The historical display presets have InpLogCsv=false and therefore do not publish signals. The saved chart preset has its original settings and is not a new deployment preset.

In MT5, put the chosen registry in that terminal's MQL5/Files. Install the updated scanner EX5 in MQL5/Indicators, remove the old duplicate scanner instances, then reattach the updated scanner and load the chosen scanner preset. For source compilation keep Scalp_Scanner_Reclaim.mqh beside the MQ5. The indicator publishes schema v2 under Signals_<tag>_<NY-date>.csv; an old EA reading the legacy scanner CSV cannot consume it. Use the updated bus EA in shadow mode.

Check Heartbeat_<tag>.csv and Scanner_Diagnostics_<tag>.csv in MQL5/Files to confirm the scanner is running and to identify data, quote, spread, tick-activity or candle-expiry gates. A signal appears only when a detector's conditions are met. Match its deterministic ID to Scalp_AutoEntry_Funnel.csv during shadow validation.

See the [full scanner change notes](../../Scalp_MultiSymbol_Scanner/README.md) for signal corrections and validation limits. Compile and regression results are recorded in [VALIDATION.json](VALIDATION.json). No live terminal files, chart attachments, or auto-trading settings were changed by this folder update.
