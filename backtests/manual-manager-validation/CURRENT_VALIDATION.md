# Current manual manager validation

**23/23 cases; 2,309,551 checks; 0 failed assertions.**

All case reports show 100% real ticks: True. This is management-fixture validation, not an entry-strategy profitability result.

The current v2.02 source and both policy headers match the frozen bytes in every run shard. Earlier 20-case and 12-case suites are historical evidence for their own source snapshots.

| Case | Source run | Checks | TP1 latches | Trail moves | Partials |
|---|---|---:|---:|---:|---:|
| v202_hard_buy | [20261219T213945616355Z](20261219T213945616355Z/v202_hard_buy/v202_hard_buy.htm) | 66494 | 0 | 0 | 0 |
| v202_hard_sell | [20261219T213945616355Z](20261219T213945616355Z/v202_hard_sell/v202_hard_sell.htm) | 61153 | 0 | 0 | 0 |
| v202_runner_buy | [20261219T213945616355Z](20261219T213945616355Z/v202_runner_buy/v202_runner_buy.htm) | 782055 | 5 | 0 | 0 |
| v202_runner_sell | [20261219T213945616355Z](20261219T213945616355Z/v202_runner_sell/v202_runner_sell.htm) | 153241 | 10 | 0 | 0 |
| v202_runner_sell_dup | [20261219T213945616355Z](20261219T213945616355Z/v202_runner_sell_dup/v202_runner_sell_dup.htm) | 804569 | 10 | 0 | 0 |
| v202_preview | [20261219T213945616355Z](20261219T213945616355Z/v202_preview/v202_preview.htm) | 399 | 0 | 0 | 0 |
| v202_disabled | [20261219T213945616355Z](20261219T213945616355Z/v202_disabled/v202_disabled.htm) | 399 | 0 | 0 | 0 |
| v202_foreign_magic | [20261219T213945616355Z](20261219T213945616355Z/v202_foreign_magic/v202_foreign_magic.htm) | 399 | 0 | 0 | 0 |
| v202_existing_excluded | [20261219T213945616355Z](20261219T213945616355Z/v202_existing_excluded/v202_existing_excluded.htm) | 399 | 0 | 0 | 0 |
| v202_existing_adopted | [20261219T213945616355Z](20261219T213945616355Z/v202_existing_adopted/v202_existing_adopted.htm) | 9729 | 0 | 0 | 0 |
| v202_lock_excluded | [20261219T214311008998Z](20261219T214311008998Z/v202_lock_excluded/v202_lock_excluded.htm) | 2 | 0 | 0 | 0 |
| v202_invalid_modes | [20261219T214311008998Z](20261219T214311008998Z/v202_invalid_modes/v202_invalid_modes.htm) | 2 | 0 | 0 | 0 |
| v202_math_fail_closed | [20261219T214311008998Z](20261219T214311008998Z/v202_math_fail_closed/v202_math_fail_closed.htm) | 399 | 0 | 0 | 0 |
| v202_existing_sl_fallback | [20261219T214311008998Z](20261219T214311008998Z/v202_existing_sl_fallback/v202_existing_sl_fallback.htm) | 9728 | 0 | 0 | 0 |
| v202_partial_runner | [20261219T214311008998Z](20261219T214311008998Z/v202_partial_runner/v202_partial_runner.htm) | 122591 | 5 | 136 | 5 |
| v202_runner_m5 | [20261219T214311008998Z](20261219T214311008998Z/v202_runner_m5/v202_runner_m5.htm) | 122591 | 5 | 136 | 0 |
| v202_reinitialize | [20261219T214311008998Z](20261219T214311008998Z/v202_reinitialize/v202_reinitialize.htm) | 10428 | 0 | 0 | 0 |
| v202_stale_quote | [20261219T214311008998Z](20261219T214311008998Z/v202_stale_quote/v202_stale_quote.htm) | 399 | 0 | 0 | 0 |
| v202_delay_250ms | [20261219T214311008998Z](20261219T214311008998Z/v202_delay_250ms/v202_delay_250ms.htm) | 19352 | 0 | 0 | 0 |
| v202_preserved_sl_no_false_alarm | [20261219T214311008998Z](20261219T214311008998Z/v202_preserved_sl_no_false_alarm/v202_preserved_sl_no_false_alarm.htm) | 2212 | 0 | 0 | 0 |
| v202_spread_cap_mode1 | [20261219T214311008998Z](20261219T214311008998Z/v202_spread_cap_mode1/v202_spread_cap_mode1.htm) | 11606 | 0 | 0 | 0 |
| v202_spread_cap_mode1_gold | [20261219T214311008998Z](20261219T214311008998Z/v202_spread_cap_mode1_gold/v202_spread_cap_mode1_gold.htm) | 676 | 0 | 0 | 0 |
| v202_runner_m15 | [20261219T214311008998Z](20261219T214311008998Z/v202_runner_m15/v202_runner_m15.htm) | 130728 | 5 | 48 | 0 |

The suite was completed in shards after MT5 update interruptions. Partial/missing-result rows remain in the raw runs; this index selects only successful results and requires every manifest case exactly once.

Current source SHA-256: `2143cfbfccecce1f9e9e9f105493bca0146910b7fc02a6c3e0117f672f71c637`.

No-ATR-movement H4 cases validate latching and stop monotonicity, not a guarantee that the stop moves within every holding window. M5 and M15 movement are covered separately. Reinitialization is a controlled cache reset with retained tester globals, not a power-loss/crash test.

**Multi-symbol scope is not covered.** The MT5 Strategy Tester generates ticks only for the chart symbol, so `InpOnlyCurrentSymbol=false` cannot be exercised here; no case claims to validate it.

[Machine-readable checks and report hashes](CURRENT_VALIDATION.json).
