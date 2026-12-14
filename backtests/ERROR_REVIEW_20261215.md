# Backtest error review - 2026-12-15

Scope: the completed NY4H, Pivot EMA RSI and BTC Scalp Bias tests on BTCUSD M5,
2026.12.11, plus preceding launch attempts and the separate read-only broker probe.
This review changes no trading rules and does not establish performance reliability.

## Completed tests

All three completed with MT5/tester build 6410, USD100, confirmed leverage 1:500,
651,328 ticks and 288 bars. No crash, initialization failure, invalid-stop rejection,
insufficient-margin order rejection or failed order submission appears in the saved
completed-run journals. Evidence hashes were rechecked successfully.

- NY4H: one filled buy and a successful session-cutoff close, +USD26.60.
- Pivot: no orders. Its 17:30 broker setup was rejected by its own spread gate:
  spread 17.07 = 25.3% of proposed stop distance, above the configured 15%.
  This is an intentional filter decision; other silent filters are not fully traced.
- BTC Bias: one filled short, stop triggered at 47021.77, filled at 47026.41,
  losing USD19.02. The price difference beyond the stop is adverse execution,
  not an order-submission failure. No partial close occurred.

## Actual setup errors and exclusions

1. Initial launch could not parse a configuration filename containing spaces.
   A space-free runtime config path fixed the launch; no test ran on that launch.
2. The first executed NY4H attempt generated zero ticks/bars while the missing
   2026 history was downloaded. It also applied 1:100 because the original config
   used `Leverage=500`. Its unchanged USD100 balance is excluded from comparison.
   The successful retry confirms data coverage and `Leverage=1:500`.
   Both preparation scripts now emit the ratio-formatted value.
3. The isolated terminal logged MCP port bind error 10048 because another process
   already held port 22346. Testing used local agent port 3000 and completed;
   the MCP conflict did not prevent these historical tests. It was not repaired
   by altering the user's existing terminal.
4. Startup logs also contain a MetaEditor update message. Fresh EA compile logs
   show zero errors/warnings and the local tester accepted both compiled binaries.
   There is no evidence that this message caused the completed tests to fail.

## Separate probe: unresolved, not a proven broker root cause

The post-test probe observed tick size 0.01, tick value zero, contract size 1.
For a price move of 1.00 at 0.1 lot, OrderCalcProfit returned success but zero;
OrderCalcMargin returned false with 4758 for both directions. MQL5 defines 4758
as failure to calculate profit or margin:
https://www.mql5.com/en/docs/constants/errorswarnings/errorcodes

The probe did not establish quote freshness, full symbol calculation readiness,
or repeated results after synchronization. Therefore its output does not identify
whether initialization timing, missing symbol/account data or broker specification
caused the calculation failure. Describing this as proven broker unreliability
would overstate the evidence. Raw observations and the historical zero tick-size
observations must remain separate. A readiness-aware repeat is still needed.

## Risk configuration concern

Fixed 0.1-lot tester sizing bypasses percentage risk sizing. Initial modeled stop
risk was approximately USD60.29 for NY4H and USD18.56 for BTC Bias, on USD100.
Thus neither trade represented the displayed 0.25%/0.5% percentage risk input.
BTC Bias's 2% daily guard only blocks entries after an equity threshold; it neither
resizes an existing position nor guarantees a 2% maximum daily loss. These are
material limits of the chosen comparison profile, not evidence of a tester crash.

No new historical tests were launched during this error review. No strategy
parameters were relaxed to force trades. Performance/research admission remains
pending and one session does not support strategy ranking beyond observed P/L.
