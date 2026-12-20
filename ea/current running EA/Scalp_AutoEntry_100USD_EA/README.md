# Current workspace AutoEntry ? unified v2.00

This workspace source/binary is now aligned to the canonical bus consumer and [single TM100 core](../../TradeMgmt_Core.mqh). TradeMgmt_Core.mqh beside this EA is only an include forwarder. The prior optional ladder source/header are retained as .mq5.txt/.mqh.txt reference archives and are not compiled. The original manifest.csv records the old collection, not the hashes of this new build.

Every current SET file has InpAllowAutoTrading=false, InpManagementDryRun=true and InpUseProducerRegistry=true. Enabling entries requires both explicit entry arming and management readiness, plus shadow=0 for the producer. [Unified specification](../../Scalp_AutoEntry_100USD/SIGNAL_BUS.md).

This update affects workspace files only; it does not replace any attached terminal EA. The notes below describe the earlier collected snapshot.

## Historical collection reference

# Current backtest EA

Signal Bus v2 rollout uses the [canonical bus EA and instructions](../../Scalp_AutoEntry_100USD/SIGNAL_BUS.md).
This collected EA has its own optional `TradeMgmt_Core.mqh` ladder and still uses the legacy signal reader;
it has deliberately not been overwritten with the canonical bus variant. Its collected binary and
manifest do not certify the bus build. Use the canonical bus binary, matching registry and disarmed
shadow preset together for demo validation. BTC_H4RCL remains disabled in that registry.

Collected on 2026-12-19 from the terminal selected by this workspace.
The saved terminal.ini Tester selection is Scalp_AutoEntry_100USD_EA,
XAUUSD-VIP, M5. Live tester state was not inspected.

- MQ5 and EX5: exact copies of the installed terminal files, without recompilation.
- presets/: saved tester SET files, preserving their existing input values.
- presets/live_reference/: workspace live presets for reference, separate from tester presets.
- tester_configs/: existing ScalpBT and Scalp_AutoEntry INI configurations.
- manifest.csv: original paths and SHA256 hashes of terminal files collected.

Also installed at:
`MQL5/Experts/current running EA/Scalp_AutoEntry_100USD_EA/`

Refresh MT5 Navigator > Expert Advisors and expand current running EA.
Select the EA in Strategy Tester. Use Inputs > Load to browse to presets/.
Presets and INI files are not displayed in Navigator.

Original terminal files, tester configurations, and workspace source folders
remain in place because existing scripts and saved selections depend on them.
The collected INI files retain their original Expert paths and SET references;
they still target the original installed EA. They are preserved configurations,
not rewritten launch configurations for the new folder.

No test was started, no EA was attached, and no input values were changed.
Future edits are not automatically synchronized with these collected copies.
