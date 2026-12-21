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
