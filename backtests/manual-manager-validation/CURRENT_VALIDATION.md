# Current shared manager validation — TM100 / v3.01

**19/19 native mechanical checks passed; zero failed assertions.**

[Native result](../../backtests/manual-manager-validation/shared-core-20261220T185311206286Z/RESULT.json) · [Funnel actions](../../backtests/manual-manager-validation/shared-core-20261220T185311206286Z/Scalp_AutoEntry_Funnel.csv)

This tests the one production `ea/TradeMgmt_Core.mqh` called by both wrappers. Manual fixtures start without stops and receive cash-budget protection. Auto fixtures supply the same SL/TP as an entry EA would, then the core freezes and manages them. Both modes demonstrate BE, full-volume ratchets, identical SL/TP (comparisons=2550), preview without state/broker mutation and foreign-magic exclusion. A second-symbol fixture (ETHUSD, seeded on its first tradable tick) confirms `InpOnlyCurrentSymbol=false` protects every symbol in scope through one instance. Two cutover fixtures confirm a complete legacy `MST2_*` plan is adopted with its frozen prices while an incomplete one is refused and paused without inventing a replacement risk.

Shared core SHA256: `5b4983f04dfbc9072246a80d528ddc2028f28025b63a44132db7d391499e833a`.

Tester-only fixture entries, USD10 initial price risk, 10R hard TP, diagnostic M5/14/0.25 ATR with zero ATR minimum delta to exercise ratchets, BE5 points. Production defaults remain 1.25 ATR/0.25 delta. Not strategy profitability or live chart validation.

The default 1.25 ATR attempt verified initial protection/BE/parity but did not observe a ratchet before returning to BE. Its unsuccessful result remains under `shared-core-20261220T155103075965Z`; no production parameter was tuned to claim profitable strategy results. 34 additional pure shared-policy cases cover BUY/SELL symmetry, tick rounding, +1R, BE clearance, monotonic stops and the cost-aware hard-TP overlay (`TMCostTarget`, `TMSpreadOverlayPrice`).

This is not full inherited coverage of the previous manager. Crash/restart, current-wrapper stale/error injection and default-profile ratchet coverage remain pending. A separate earlier staging record reports a v3.01 wrapper/core copy and hash check. This workspace alignment restored preview defaults and did not change terminal files or reload a chart. Current terminal-file and chart identity must be rechecked before manual cutover; it is not asserted by these tester results.

## Historical v2.02 evidence

The previous 23-case / 2,309,551-check result applies only to its frozen v2.02 sources in the 20261219 run shards. Its complete record is preserved as `legacy_v202_record` in CURRENT_VALIDATION.json. It does not validate the new v3.01/TM100 implementation. Run `tools/validate_manual_manager.py --legacy-v202` only to reproduce that frozen implementation.
