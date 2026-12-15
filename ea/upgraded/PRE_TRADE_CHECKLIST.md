# V2 pre-trade gate checklist

Use this for review and Strategy Tester diagnostics. The V2 EAs refuse operation
outside Strategy Tester. If a required check fails, skip and record its reason.

## Common checks

- [ ] Correct EA version and preset; symbol BTCUSD, chart/test timeframe M5.
- [ ] Historical broker-to-NY shift verified for this date; no automatic current-clock assumption.
- [ ] Required closed-bar history and indicators are available.
- [ ] Entry is within the configured session and no winner/equity entry halt is active.
- [ ] No existing position for this variant; no averaging down or scale-in.
- [ ] Structural stop is on the correct side and aligned to a valid reported tick.
- [ ] Stop/target meet broker minimum distances; new target offers at least1.5R.
- [ ] Spread is at most15% of initial stop distance.
- [ ] Broker stop-value calculation is valid and strictly negative for a loss.
- [ ] Rounded-down volume fits the0.25% planned stop budget; minimum lot is not substituted.
- [ ] Margin/request check succeeds; still verify the actual order retcode/deal.
- [ ] Profit target and time exit are defined before submitting the simulated order.

## NY4H

- [ ] NY08:00-12:00 range has48 contiguous M5 bars; no entry before noon.
- [ ] One boundary swept; price closes back inside within the3-bar setup window.
- [ ] A later directional close breaks the reclaim candle's internal high/low.
- [ ] Stop beyond tracked sweep extreme plus buffer; target midpoint or selected opposite edge.
- [ ] Hold only until target/stop or NY16:00 cutoff.

## Pivot

- [ ] Outside NY09:30-10:35 exclusion.
- [ ] Closed H1 EMA50 direction/slope and H1 RSI agree.
- [ ] M5 EMA21/55/100 stack and directional RSI band agree.
- [ ] Previous-D1 pivot rejection, directional close and wick/body condition confirmed.
- [ ] Stop beyond pivot/local5-bar structure; target2R; maximum hold60 minutes.

## BTC Bias

- [ ] Strict H1 bias; neutral or unavailable data blocks entry.
- [ ] Prior20-bar liquidity level swept/reclaimed with a directional rejection candle.
- [ ] Next closed M5 follows through beyond sweep candle; frozen stop not already breached.
- [ ] Stop remains beyond sweep extreme; target2R.
- [ ] At30 minutes close if below0.5R; otherwise hard exit at60 minutes or session end.

## BackBurner

- [ ] Bullish H1 impulse and EMA20/50 trend qualified; context is younger than3 hours.
- [ ] First RSI dip only; use30 normally,40 only under the specified strong-impulse/key-level rule.
- [ ] Bullish RSI recovery arrives within3 later closed bars; episode not consumed/invalidated.
- [ ] Stop below setup low plus buffer; no scale-in.
- [ ] Half exit at1R only if volume/account supports it; trail higher lows without widening; runner target2R.
- [ ] Maximum hold60 minutes and hard NY16:00 cutoff retained.
