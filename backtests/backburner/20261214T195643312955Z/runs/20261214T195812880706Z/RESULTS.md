# BackBurner one-session diagnostic result

Executed 2026-12-15 Asia/Rangoon. BTCUSD M5, broker dates 2026.12.11 to
2026.12.12, USD100 deposit, confirmed 1:500 leverage, fixed 0.1 lot,
entry window 15:00-23:00 broker (intended 08:00-16:00 NY), build 6410.
Nonvisual local test using the previously prepared, unchanged source/binary.

| Metric | Result |
|---|---:|
| Trades | 0 |
| Net profit | USD0.00 |
| Final balance | USD100.00 |
| Maximum equity drawdown | 0.00 (0.00%) |
| Ticks / M5 bars | 651328 / 288 |
| Native reported history quality | 100% real ticks |

The tester initialized and completed without a logged EA crash or failed order
submission. H1 history was synchronized. There is no BackBurner order-request
message in the journal. The EA silently skips unavailable indicators, absent H1
context, absent/expired RSI recovery and several execution guards. Therefore the
precise reason for zero trades cannot be determined from this journal; do not
assert that all checks passed or that no signal existed. No exposure means the
zero drawdown does not validate risk management. No rules were relaxed to force
an entry. Diagnostic logging or independent bar-by-bar reconstruction would be
needed to explain the skipped session. Lifecycle remains DRAFT; no research run
has been admitted. Broker calculation/cost/specification issues remain unresolved.

[Native MT5 report](BackBurner_run_20261214T195812880706Z.htm). Inputs, effective INI, agent/tester journals,
result.json and SHA256SUMS.txt are adjacent. The parent preparation directory has
source/include, EX5 and compile log. The original open terminal was not stopped;
the isolated tester instance exited automatically after this run.
