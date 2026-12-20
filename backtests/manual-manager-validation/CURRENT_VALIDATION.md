# Current shared manager validation — TM100 / v3.00

**15/15 native mechanical checks passed; zero failed assertions.**

[Native result](../../backtests/manual-manager-validation/shared-core-20261220T155851383207Z/RESULT.json) · [Funnel actions](../../backtests/manual-manager-validation/shared-core-20261220T155851383207Z/Scalp_AutoEntry_Funnel.csv)

This tests the one production `ea/TradeMgmt_Core.mqh` called by both wrappers. Manual fixtures start without stops and receive cash-budget protection. Auto fixtures supply the same SL/TP as an entry EA would, then the core freezes and manages them. Both modes demonstrate BE, full-volume ratchets, identical SL/TP (comparisons=2550), preview without state/broker mutation and foreign-magic exclusion.

Shared core SHA256: `205e2263dc88891364132881e1952ab19fb09b75ef54eb9c1cafee12fd7ee979`.

Tester-only fixture entries, USD10 initial price risk, 10R hard TP, diagnostic M5/14/0.25 ATR with zero ATR minimum delta to exercise ratchets, BE5 points. Production defaults remain 1.25 ATR/0.25 delta. Not strategy profitability or live chart validation.

The default 1.25 ATR attempt verified initial protection/BE/parity but did not observe a ratchet before returning to BE. Its unsuccessful result remains under `shared-core-20261220T155103075965Z`; no production parameter was tuned to claim profitable strategy results. 24 additional pure shared-policy cases cover BUY/SELL symmetry, tick rounding, +1R, BE clearance and monotonic stops.

This is not full inherited coverage of the previous manager. Multi-symbol runtime, crash/restart, current-wrapper stale/error injection and default-profile ratchet coverage remain pending. No live terminal was changed; workspace presets remain preview/disarmed.

## Historical v2.02 evidence

The previous 23-case / 2,309,551-check result applies only to its frozen v2.02 sources in the 20261219 run shards. Its complete record is preserved as `legacy_v202_record` in CURRENT_VALIDATION.json. It does not validate the new v3.00/TM100 implementation. Run `tools/validate_manual_manager.py --legacy-v202` only to reproduce that frozen implementation.
