# Current shared manager validation â€” TM100 / v3.02

**23/23 native mechanical checks passed; zero failed assertions.**

[Native result](../../backtests/manual-manager-validation/shared-core-20261221T104123650270Z/RESULT.json) Â· [Funnel actions](../../backtests/manual-manager-validation/shared-core-20261221T104123650270Z/Scalp_AutoEntry_Funnel.csv)

This tests the one production `ea/TradeMgmt_Core.mqh` called by both wrappers. Manual fixtures start without stops and receive cash-budget protection. Auto fixtures supply the same SL/TP as an entry EA would, then the core freezes and manages them. Both modes demonstrate BE, full-volume ratchets, identical SL/TP (comparisons=2550), preview without state/broker mutation and foreign-magic exclusion. A second-symbol fixture (ETHUSD, seeded on its first tradable tick) confirms `InpOnlyCurrentSymbol=false` protects every symbol in scope through one instance. Two cutover fixtures confirm a complete legacy `MST2_*` plan is adopted with its frozen prices while an incomplete one is refused and paused without inventing a replacement risk.

Shared core SHA256: `4bf8c501b8f9bfa3a7ff5a049ff5181cb1934ed77dba58be946aa792c304b018`.

Tester-only fixture entries, USD10 initial price risk, 10R hard TP, diagnostic M5/14/0.25 ATR with zero ATR minimum delta to exercise ratchets, BE5 points. Production defaults remain 1.25 ATR/0.25 delta. Not strategy profitability or live chart validation.

The default 1.25 ATR attempt verified initial protection/BE/parity but did not observe a ratchet before returning to BE. Its unsuccessful result remains under `shared-core-20261220T155103075965Z`; no production parameter was tuned to claim profitable strategy results. 58 additional pure shared-policy cases cover BUY/SELL symmetry, tick rounding, +1R, BE clearance, monotonic stops and the cost-aware hard-TP overlay (`TMCostTarget`, `TMSpreadOverlayPrice`).

This is not full inherited coverage of the previous manager. Crash/restart, current-wrapper stale/error injection and default-profile ratchet coverage remain pending. This fixture does not deploy files or reload charts. v3.02 account policy is tested natively; the netting-history walk additionally has nine mock-history production-function cases. Native broker-netting and non-USD account execution remain unverified.

## Historical v2.02 evidence

The previous 23-case / 2,309,551-check result applies only to its frozen v2.02 sources in the 20261219 run shards. Its complete record is preserved as `legacy_v202_record` in CURRENT_VALIDATION.json. It does not validate the new v3.02/TM100 implementation. Run `tools/validate_manual_manager.py --legacy-v202` only to reproduce that frozen implementation.

