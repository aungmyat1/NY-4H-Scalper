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

The companion AutoEntry shadow SET now also has InpManagementDryRun=true; manual/auto exits share TM100. See [the unified specification](../../ea/Scalp_AutoEntry_100USD/SIGNAL_BUS.md).

The setup notes below still describe this collector. No terminal attachment or live mobile delivery test was performed.

# Scanner v1.26 correction and rollout

The canonical source is ../Scalp_MultiSymbol_Scanner.mq5. The shared reclaim kernel must remain beside it when compiling. Workspace packaged/current-running copies are synchronized from this source and binary. Installed terminal files were inspected but not changed; their old SHA256 starts D35362DD. The saved comparison at ../../review/scanner-installed-vs-bus.diff shows the installed strategy formulas matched the pre-fix workspace source: its differences were the previously introduced bus/writer changes. Replacing the workspace source with that installed file would have removed the v2 contract.

Corrections:

- ATR uses the last closed execution bar. ADX and H1 bias select the bar fully completed at execution-bar close. Indicator values and required history must be available before evaluation; partial warm-up is retried.
- NY reclaim replays the full session rather than a trailing ~6-hour slice. Repeated sweeps retain the worst excursion and original timeout. Expired excursions must return inside before a new sweep can arm. Both-sided sweep bars cancel; reclaim requires a close strictly inside the entire range. Wick mode explicitly permits a same-candle sweep/reclaim; default close mode requires a later reclaim.
- Bus validity ends 90 seconds after the trigger bar closes, rather than 90 seconds after a restart/write. Missing/stale quotes block publication. Bid/ask supplies actual spread.
- A failed CSV open/write/flush leaves the trigger eligible for retry. Successfully published strategy rows remain deduplicated in memory; deterministic IDs allow the EA's durable deduplication to reject rows replayed after scanner restart.
- Crypto sector classification has BTC/ETH/XBT fallbacks for brokers with missing sector metadata. NY conversion estimates broker offset from advancing server time rather than a frozen weekend last-tick clock, rounded to 15-minute steps. Tester mode uses InpNyServerShift because simulated GMT cannot identify historical broker offset; choose the correct offset for each test period. Historical broker DST regime changes still require suitably split tests/manual offsets.
- Invalid inputs, unknown symbols and indicator-handle creation failures fail initialization. A duplicate source-tag writer is blocked by its lifetime exclusive lock.

No scoring weights or EA score/status thresholds were changed. WATCH signals can still be published; the EA applies status/score filters. The spread ranker uses ATR-based reference SL; the EA applies its separate actual-stop spread-to-SL gate. A valid strategy occurrence is required: this does not force signals when conditions fail.

Choose ONE preset for a given deployment:

1. presets/Scanner_GOLD_BUS.set scans only XAUUSD-VIP as GOLD. It matches the previously supplied GOLD registry row.
2. presets/Scanner_7SYMBOL_BUS.set scans the seven requested broker symbols as MULTI_7. Use the accompanying Signal_Producers_7SYMBOL_SHADOW.csv as the registry (or configure InpProducerRegistry to that filename). Its EA row is shadow=1, risk=0.25%, magic offset=20000. The GOLD-only registry intentionally rejects non-gold symbols, so it is not the seven-symbol configuration.

Neither preset can arm the EA. Retain InpAllowAutoTrading=false. Before attaching a new compiled indicator in a test terminal, detach both old scanner instances: legacy binaries do not participate in the new source-tag writer lock. MT5 chart reattachment is necessary to load the new build and apply the chosen preset. Installing only an EX5 requires no include file; compiling from MQ5 requires Scalp_Scanner_Reclaim.mqh beside it. This workspace update does not replace a running chart instance.

Output:

- Signals_GOLD_<NY-date>.csv or Signals_MULTI_7_<NY-date>.csv: schema v2, deterministic IDs, tf=PERIOD_M5 by default.
- Heartbeat_<tag>.csv: local wall-clock epoch refreshed by the indicator timer.
- Scanner_Diagnostics_<tag>.csv: snapshot refreshed approximately once per minute, showing symbol, score, regime, status, last evaluated bar, last signal bar and reason (data/history readiness, quote freshness, spread/tick gate, expiry, spike gate, evaluation or CSV retry). Snapshot files can momentarily be unavailable during rewrite; retry reading them.

Validation performed: MetaEditor compiled the final canonical indicator with 0 errors and 0 warnings. tools/test_scanner_reclaim.ps1 ran 14 BUY/SELL/timeout/ambiguity/boundary regression cases by compiling the actual shared pure MQL transition source through mechanical C# syntax adaptation. This tests the transition kernel, not MT5 market-data or file APIs. All three workspace source, include and binary copies were hash-checked for equality. Broker-data strategy backtests, live signal arrival, chart attach/restart and forced filesystem-failure tests were not run.

To validate in MT5 shadow mode, first check diagnostics and heartbeat, wait for a fresh eligible closed M5 candle, then match its signal_id to an EA funnel outcome. Do not infer a bug solely from an empty signal file: diagnostics must distinguish no setup from stale/unavailable data or gates. Verify both duplicate old instances are removed and the EA is consuming the matching producer tag/files. Existing v1 consumers cannot read v2 output.
