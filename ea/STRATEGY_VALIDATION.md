# Strategy-rule validation: NY4H M5 reentry
Reviewed: 2026-12-14
Scope: current project ea/NY_4H_Range_5M_Reentry_EA.mq5 against
strategy_db/seed_ny_4h_range_5m_reentry.sql.
Method: source/control-flow inspection and prior MetaEditor compilation
(0 errors, 0 warnings). No broker-data tester run or profitability validation.

## Verdict
Core failed-breakout sequence is implemented. Suitable for diagnostic testing,
but not yet validated for faithful session timing and performance measurement.
The seed is a recorded video summary, not independently verified video content.

## Fixes applied 2026-12-14
- Broker offset is now derived from the terminal clock (TimeCurrent() - TimeGMT(),
  rounded to 15 minutes and clamped) instead of assuming the broker follows the
  US DST schedule. The configured winter offset is only a fallback. NY local time
  is derived from the true UTC instant, so the automatic conversion is no longer
  a constant shift.
- The range now requires complete 00:00-04:00 NY coverage (48 M5 bars starting at
  00:00 NY) before locking. Incomplete coverage is logged and not locked.
- Order confirmation now requires a DONE/PLACED retcode and a nonzero deal ticket
  before the daily trade count increments.
- Lot precision follows the symbol volume step; tick size/value fall back to point
  and contract-size-derived value when the broker reports zero.
- The opportunity window and exact session cutoff remain UNKNOWN in the recorded
  source. This is a specification gap, not a code defect, and is reported as a
  blocker rather than resolved by assumption.

## Trigger preparation and opportunity window
- Builds high/low from closed M5 bars with NY-local opening times 00:00 <= t < 04:00.
- Because rates[1] is used, the normal lock is at the 04:05 tick, after the 04:00
  candle closes; a fully closed 03:55 candle already completes the range at 04:00.
  This delays range publication by one M5 bar. The 04:00 breakout candle is still
  evaluated at its close, so it is not automatically lost.
- Default entry-signal bar opening time is 04:00 <= t < 22:00 NY.
  Actual order submission is at the first tick of the following M5 bar.
  A 21:55 signal can therefore submit at 22:00 or later after a tick gap.
- Database describes 04:00-24:00, with exact session cutoff explicitly unfrozen.
  22:00 is an implementation choice, not a frozen source rule.
- Uses the signal candle's date, not execution date; midnight/day-end handling
  must be fixed before extending the cutoff to day end.
- NY-day reset clears pending breakouts and daily count, but does not close trades.
- The range now requires complete 00:00-04:00 NY coverage before locking; missing
  or incomplete history is logged and the range is not locked. Default minimum
  range is 20 symbol points.
- Defaults add spread/SL <= 15%, maximum 1 open EA position on symbol and
  maximum 3 daily counted entries. These are implementation filters.

## Phase definitions
- Trigger preparation: build the NY 00:00-04:00 high/low reference range. This prepares levels; it is not the opportunity window.
- Entry eligibility: signal candles opening from 04:00 up to, but excluding, 22:00 NY by default. This session filter alone does not establish an opportunity.
- Armed setup window: starts after an M5 close outside the prepared range. The EA waits for a later close inside. Confirmation consumes the setup; an opposite breakout cancels that side. Entry eligibility ends at cutoff, and daily reset clears pending state. No independent timeout in bars or minutes is implemented.
- Entry confirmation: later M5 close inside; order attempt follows on the next available tick if spread, position and daily-count gates allow it.
- Trade management: after an actual fill, fixed SL/TP govern the position. The entry cutoff does not close it.

## Trigger and confirmation
PASS by source inspection:
- Close strictly above range high arms SHORT; close strictly below low arms LONG.
- A wick outside with a close inside does not arm a setup.
- A later closed M5 candle inside confirms; same-candle wick/reclaim cannot trade.
- Confirmation at exactly either boundary qualifies (inclusive inside test).
- SHORT follows failed high breakout; LONG follows failed low breakout.
- Multiple outside candles update the breakout extreme.
- Confirmation candle's wick is included in the extreme.
- Opposite-side outside close cancels the prior side and arms the opposite side.
- No confirmed reentry means no order.
- No EMA, RSI, MSS, displacement or retest-after-reentry confirmation is required.
  These filters should not be assumed from other EAs in the terminal.

Important semantics:
- Entry is the next available tick, not a guaranteed fill at the signal close.
- Once confirmation occurs, the setup is consumed even if spread/position/daily
  gates reject entry or the broker rejects the order. There is no retry.
- Signals before 04:00 and after the cutoff are not tracked.
- No setup expiry shorter than the remaining day is defined.

## Trade management
- Default stop: tracked breakout extreme plus 10 points beyond it.
- Wide-stop option is ON by default: if initial distance exceeds 2.5 M5 ATR,
  searches 12 bars for a smaller-distance alternative.
  The loop selects the LOWEST qualifying low / HIGHEST qualifying high,
  not a confirmed nearest structural swing or order block.
  It does not guarantee the replacement stop satisfies a 2.5 ATR cap.
  This is an unvalidated numerical interpretation of an unfrozen rule.
- Target: 2 x estimated entry-to-stop distance; one fixed SL and one fixed TP.
  Actual fill/slippage may change realized initial R.
- No trailing, partials, breakeven, scale-in, time stop or end-of-day liquidation.
  Positions may remain open overnight until broker SL/TP or tester end.
- No check that the opposite range boundary leaves 2R room. A 2R target may lie
  beyond the range; the hypothesis mentions range-interior reversion but the
  entry implementation does not enforce target containment.
- Raw lot size uses equity risk and tick value; below-minimum volume falls back
  to fixed/minimum lots and may exceed the requested percentage risk.
- Lot precision is hard-coded to 2 decimals; some symbol steps need more.
- Stop/target rounding uses digits rather than explicit tick-size alignment.
  No stop-side, minimum-stop-distance, filling-policy or margin preflight.
- CTrade boolean return is treated as a fill. ResultRetcode/ResultDeal must be
  checked before incrementing the daily filled-trade count.
- Dry-run logs consume daily quota but do not simulate positions, SL/TP or P&L;
  dry-run is not a performance backtest.
- Position gating filters symbol+magic; it does not explicitly prevent netting
  interaction with other positions on the same symbol outside an isolated test.

## Database documentation defect
The setup target formula strings have reversed signs:
- SHORT correct formula: entry - 2*(stop-entry).
- LONG correct formula: entry + 2*(entry-stop).
EA computes the intended directional 2R target, provided the stop is on the
correct side. Database formulas should be corrected before downstream reuse.
The seed target formulas were corrected on 2026-12-14; the EA was not changed
for this item because it already computed the intended directional 2R target.

## Required validation cases before relying on results
1. Visual range times in broker winter, summer and DST transition weeks.
2. Complete range history versus missing bars and mid-session initialization.
3. Wick-only rejection; high-outside/inside SHORT; low-outside/inside LONG.
4. Multiple outside candles, boundary equality and opposite-side cancellation.
5. Last eligible candle versus execution cutoff, midnight and tick gaps.
6. Default extreme stop versus wide-stop alternative, including wrong-side
   current quotes after a gap and stops beyond broker minimum distances.
7. Below-minimum risk volume, non-0.01 volume step, tick size != point.
8. Accepted fill versus rejection/partial execution and accurate daily quota.
9. Confirm fixed SL/TP behavior and overnight holding.
10. Run with InpDryRun=false, M5 and broker real ticks; save inputs, report and
    journal. Record EA hash, symbol specs, costs, dates and broker time schedule.

Items 2, 7 and 8 were addressed in code on 2026-12-14 (complete-range coverage,
volume-step precision and tick fallback, retcode/deal confirmation) and now
require tester confirmation rather than further code change.

Reference for trade-return validation:
https://www.mql5.com/en/docs/standardlibrary/tradeclasses/ctrade/ctradebuy

