# TCG BackBurner BTC M5 research adaptation
Recorded: 2026-12-14
Status: DRAFT / UNVERIFIED
Professional trader source: Dan McDermitt (ChartingManDan), The Chart Guys.

## Primary sources
- Author profile: https://www.chartguys.com/team/chartingmandan
- Published strategy lesson:
  https://www.chartguys.com/educational-videos/backburner-trade-strategy
- Publisher's method/indicator explanation:
  https://www.chartguys.com/indicators/backburner

The public trader profile identifies Dan as trading since 2010 and describes his
crypto experience. This establishes an identifiable trader/publisher attribution;
it is not an independent audit of his financial performance.

## Source concept summary
BackBurner seeks the first sharp countertrend pullback after a strong directional
move, while the larger trend remains intact. The lesson describes crypto origins
and a Bitcoin example using M5 RSI below 30. The indicator page associates an M5
oversold reaction with a potential H1 higher low. The public lesson discusses
discretionary entries and risk control rather than a complete mechanical MT5 rulebook.

No proprietary indicator was purchased, copied or reverse-engineered.
This project's code is NOT Dan's EA or the official BackBurner indicator.
The numeric algorithm below is our testable interpretation. Published testimonials
and success claims are not treated as verified performance evidence.

## Exact project rules -- all proposed research assumptions
1. Preparation: M5 RSI14/ATR14; closed H1 EMA20/50 and ATR14. At least250 H1/M5
   bars available. Use close-price indicator inputs and completed bars only.
2. Context/opportunity opens when a completed bullish H1 candle closes above
   the previous20 completed H1 highs, its range>=1.5*H1 ATR14, EMA20>EMA50
   and EMA20 exceeds its value3 H1 bars earlier.
   Context starts at that H1 close, not earlier.
3. Context expires6 hours later or on a subsequent completed H1 close<=EMA20.
   Do not refresh the active context on every new high.
4. First M5 RSI cross from>=30 to<30 after the context start arms LONG only.
   Track the low of that signal and subsequent setup candles.
5. A later closed M5 candle must recross RSI to>=30 with a bullish body,
   within3 subsequent completed M5 candles. This recovery confirmation is an
   added project filter, not claimed to be the trader's published exact entry.
6. Expired, confirmed-but-rejected and traded setups all consume that episode.
   Require a new qualifying H1 impulse to rearm. No averaging down or scale-in.
7. Market buy on the next executable tick; no short mirror is invented.
   SL below the setup low by0.1*current completed M5 ATR, tick-aligned.
   TP1.5R, fixed stop, no partials/BE/trailing. No volume fallback below minimum.
8. Entry spread<=15% initial stop; broker minimum-stop check; one matching position.
   Log request retcode/deal; validate actual fills and protective orders in tester.
9. Research default risk0.25% equity when shared tester controls are OFF.
   Non-tester entry disabled by default; no live trading approval.
10. Comparison override: BTCUSD CFD, USD100, requested leverage500, fixed0.1lot,
    2026-12-11 08:00-16:00 NY (15:00-23:00 broker UTC+2), close at common cutoff.
    The session/account/volume controls are user/project choices, not source rules.

## Seven lifecycle features
- Trigger preparation: indicator warmup and historical reference construction.
- Session eligibility: project comparison session; no source-prescribed clock.
- Opportunity window: eligible H1 impulse context until defined expiry/invalidation.
- Armed setup: first qualifying oversold event within that context.
- Entry confirmation: later closed RSI recovery plus bullish M5 candle.
- Execution: next-tick market request subject to cost/volume/margin/position checks.
- Trade management: project SL/TP and shared session-end close.

## Market-transfer and validation limits
Published Bitcoin/crypto examples are not proof for a broker-specific BTCUSD CFD.
Contract size, spread, financing, pricing and market hours can differ.
The rule for a strong impulse, context expiry, RSI period, confirmation, stop,
target and all exact execution choices above are unoptimized project assumptions.
No profit, win rate or expectancy is established. A one-session comparison is
diagnostic; inspect signals, missing data, orders, fills, SL/TP and rejection logs.
Test independent holdout periods and higher costs before making edge claims.

The source discusses news-sensitive selection. No historical news exclusion is implemented in this EA; this is an explicit simplification requiring a separate event-aware validation.
