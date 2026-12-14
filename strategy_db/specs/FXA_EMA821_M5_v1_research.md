# FXA_EMA821_M5: complete proposed research specification
Version: v1-research
Recorded: 2026-12-14
Status: DRAFT / UNVERIFIED / NOT IMPLEMENTED

Source: FX Academy, lesson 12.5, retrieved 2026-12-14:
https://www.fxacademy.com/learn/scalping/lessons/lets-build-a-scalping-strategy

## Provenance
The five database rules named source_trend, source_signal, source_entry,
source_stop and source_targets summarize the published method.
Everything labelled PROPOSED below is an assistant-designed operational choice,
not an asserted source rule, optimized parameter or established trading edge.
This variant uses partial exits; do not silently replace them with a single 2R
target or treat the old NY4H EA as its implementation.

## 1. Trigger preparation -- PROPOSED
Initial research scope is EURUSD, not gold, indices or crypto.
Use broker Bid M5 and H1 candles, close-price EMAs, and M5 ATR14.
Require 250 completed H1 bars and 250 completed M5 bars before evaluating.
Evaluate at the first tick after each M5 close.
Only use the last H1 candle fully closed at that evaluation timestamp.
Do not read a forming H1 candle or an EMA value unavailable at decision time.

## 2. Session eligibility -- PROPOSED
Monday-Friday 08:00 inclusive to 16:00 exclusive Europe/London local time.
Convert historical broker timestamps through UTC using the broker's actual DST
schedule, then Europe/London DST. Broker and London DST must not be conflated.
No new order/fill is intended after 16:00: cancel pending and close exposure on
the first executable tick at/after that time. Tick gaps can delay those actions.
No news exclusion is included in this baseline; do not claim news protection.
Test news-event exposure separately with timestamped historical calendar data.

## 3. Opportunity window -- PROPOSED
At each evaluation:
LONG admission:
- latest completed H1 EMA8 > EMA21;
- each H1 EMA exceeds its own value three completed H1 bars earlier;
- latest H1 low is strictly above both current completed H1 EMAs;
- completed M5 EMA8 > EMA21, each rising against three completed M5 bars earlier;
- M5 EMA separation >= 0.1 * completed M5 ATR14.
SHORT reverses all directional comparisons, using H1 high below both averages.
A zero/invalid ATR rejects admission.
The opportunity opens when these conditions and eligibility first become true.
It ends when any of them fails, the session ends or a risk halt activates.
This window is a market-state condition, not the indicator preparation period.
These numeric definitions replace subjective slope/separation language for testing.

## 4. Armed setup -- PROPOSED interpretation of source_signal
While admission is true:
LONG: completed signal low <= its EMA8, high >= its EMA8, close > its EMA21.
SHORT: signal high >= its EMA8, low <= its EMA8, close < its EMA21.
Only one pending setup/exposure per symbol. Ignore additional signals while armed.
Include the signal candle in the five completed-bar source_entry lookback.
An order is eligible from the next tick until 15 minutes after the signal CLOSE.
Do not extend its expiry because later candles also qualify.
Before fill cancel on admission failure, session end, daily halt or opposite
signal extreme breach: LONG Bid <= signal low; SHORT Ask >= signal high.
A cancelled, rejected or missed signal is consumed. A later fresh signal can
rearm only after pending/exposure has resolved. No same-signal retry.

## 5. Confirmation -- PROPOSED
The closed signal permits a pending order; it is not a trade.
LONG confirms only when executable Ask reaches the buy-stop level.
SHORT confirms only when executable Bid reaches the sell-stop level.
If price has already reached/passed the planned level before initial placement,
skip; do not chase with a market order.
Once filled, the entry is confirmed by broker execution retcode/deal records.
Process ticks in actual order. If gap/latency causes fill despite requested
cancellation, record it and manage the resulting exposure; never erase the trade.

## 6. Execution and risk -- PROPOSED
For EURUSD a pip is 0.0001 regardless of whether broker quotes have 4 or 5 digits.
At placement require spread <= 1 pip and spread <= 15% of planned stop distance.
These are placement filters; they do not guarantee the spread at a later fill.
Validate symbol trade mode, order/fill type, margin, tick-size price alignment,
stop-distance limits and the directional order/SL/TP relationships.
Do not move an invalid planned level merely to make the broker accept it.
Size using OrderCalcProfit loss for planned entry-to-SL and 0.25% current equity.
Allow for estimated commission and adverse-fill allowance in the risk budget;
actual slippage can still exceed planned loss.
Round volume DOWN to the broker step; if below minimum or not splittable into two
valid equal halves, skip. Never round up or substitute a minimum/fixed lot.
One exposure/pending order maximum. On netting accounts use a dedicated test
without other trades in that symbol; aggregate position state must not hide risk.

Daily risk accounting uses Europe/London date, starting-day equity and marked
equity including floating P&L and booked costs:
- at 1% daily equity loss, cancel pending and close exposure, halt until next day;
- after 3 net losing completed setups, halt new entries until next day;
- a setup includes all partial exits/costs, not each exit deal as a new trade.
Thresholds are research assumptions, not guaranteed limits under gaps.

## 7. Trade management -- PROPOSED implementation policy
Use source_stop and source_targets with broker-valid price rounding.
Record actual fill and resulting initial monetary risk.
Set 1R and 2R levels from actual fill versus the unchanged protective stop.
Close half of total original volume at the first level and all remaining volume
at the second; keep the original stop for the remainder. No breakeven/trailing.
Gross total payoff at both targets is 1.5R, before costs, not 2R.
If split execution is impossible, reject the setup before entry.
Close any remainder 30 minutes after first fill or at the session cutoff,
whichever comes first. A risk-halt liquidation takes priority.
If protective SL or partial-close operations fail, log the failure and attempt
to close exposure; preserve observed fills rather than assuming target prices.
Use real-tick event ordering for SL/TP/partial/time-exit collisions.

## Backtest plan -- PROPOSED, no results yet
1. Implement a separate EA and validate closed-bar/no-lookahead behavior.
2. Verify historical timezone conversion, broker symbol specs and half-lot sizing.
3. Run a diagnostic slice to compare chart setups, pending orders and actual deals.
4. Before performance testing freeze chronological train/validation/holdout dates,
   costs, acceptance thresholds and all parameter choices in an experiment.
5. Retain all attempted settings and failed/rejected runs. Reserve holdout data.
6. Test higher costs/slippage, adjacent parameter values and multiple market regimes.
7. Compare a baseline without proposed time/expiry filters as a separate version;
   do not select only favorable variants without accounting for those trials.
8. Paper-test and reconcile signals/fills after historical validation.

No win rate, profit factor, trade count or positive expectancy has been established.
