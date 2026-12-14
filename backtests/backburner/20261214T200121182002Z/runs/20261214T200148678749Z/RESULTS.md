# BackBurner v1.01 fix and diagnostic rerun

Executed 2026-12-15 Asia/Rangoon. Same BTCUSD M5 historical day, December 11,
USD100, confirmed 1:500, fixed 0.1 lot, 15:00-23:00 broker entry window.
MT5 build 6410, nonvisual local tester. 651328 ticks / 288 bars; native report
shows 100% real ticks. No change to any preset value from the original test.

## What was fixed
- Added one diagnostic line per evaluated closed H1 bar with each prerequisite:
  breakout, bullish candle, impulse size, EMA20/50 alignment and EMA20 slope.
- Added context/arming/confirmation/expiry and execution-guard logs, plus final
  lifecycle counters. A zero-trade test now has evidence for the blocking stage.
- Moved lastM5 assignment until after successful history/indicator reads. Previously
  a temporary missing-data return consumed that bar and prevented another attempt
  until the next M5 bar. Now its next tick can retry. This correctness fix did not
  affect this particular rerun because data_waits=0; it is not the measured cause
  of the earlier zero-trade result.

## Why this session still has no trade
The EA requires a bullish H1 close above the preceding 20 highs, range >=1.5 ATR,
EMA20>EMA50 and EMA20 rising. The 24 evaluated H1 bars all had breakout=0,
ema_stack=0 and ema_rising=0. This includes the H1 contexts available during the
entry window. Therefore no long context opened, and the RSI oversold/recovery
entry stage was never armed. This conclusion is measured on the v1.01 rerun,
rather than inferred from the original silent journal.

Final summary: bars=288 data_waits=0 h1_checks=24 contexts=0 arms=0 confirmations=0 expired_setups=0 window_blocks=0 position_blocks=0 spread_blocks=0 requests=0

Outcome: zero trades, net USD0, final balance USD100, equity drawdown zero.
There was no order request or reported submission failure. Zero drawdown reflects
no market exposure; it is not evidence of validated risk management.

A short mirror, weaker trend/breakout criteria or a different date would be a
separate strategy/test variant, not a fix for this session's valid filter rejection.
No threshold was relaxed to manufacture activity. State reconstruction before test
start, historical specification/cost realism and broker calculation readiness remain
unresolved. Lifecycle remains DRAFT and no research run was admitted.

## Validation and evidence
Fresh compile: 0 errors, 0 warnings. Original and rerun SET files match byte for
byte. H1 flags, counters, leverage and data coverage verified against journals.
The transient-data retry branch was code-reviewed and compiled but not exercised
by this session (zero waits). No claim of coverage for that branch is made.

[Native MT5 report](BackBurner_run_20261214T200148678749Z.htm). Adjacent inputs, effective INI, agent/tester
journals and result.json. Source/EX5/compile log are in the preparation directory
above runs/. Original v1.00 evidence is preserved in the earlier package.
No original terminal restart and no live/demo order placement occurred.
