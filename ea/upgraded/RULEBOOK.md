# Four EA rulebook upgrades - V2 research variants

These are project-defined mechanical interpretations of the user's requested
frameworks. They are not verified canonical rules, official trader EAs or proven
improvements. The earlier EA files, snapshots, presets and reports are preserved.
The new wrappers select strategies in UpgradeEngine.mqh, with deterministic rules
shared through RulebookMath.mqh. All four refuse non-tester initialization.

Owner selected **08:00-12:00 NY** as the new NY4H reference window. The previous
00:00-04:00 NY window was already complete at its 10:25 entry; that trade was not
a pre-completion error. All earlier EAs had SL/TP logic. A summary omission is not
evidence of an absent exit. The BTC Bias entry's actual old neutral/bearish value
was not logged, so neutral admission was a vulnerability, not a proven loss cause.

## Frozen diagnostic settings

BTCUSD M5, 2026.12.11-2026.12.12 broker dates, USD100, 1:500, real ticks,
local agents only, no optimization or execution delay. NY=broker-7 for this winter
day. General entry window 08:00-16:00 NY / 15:00-23:00 broker; NY4H additionally
requires the completed noon range. Closed candles only; next executable tick for
market orders, not a promise to fill at the candle's close/open price.

0.25% current-equity planned stop risk; round volume down, never up to minimum.
If minimum-volume loss exceeds budget, profit calculation fails/returns zero,
or tick/volume specifications are unavailable, log and skip. Use actual
OrderCalcProfit then recheck the rounded volume. No point/contract fallback is
claimed as verified monetary evidence. Commissions not independently known and
unpredictable slippage are excluded from this planned stop budget; this is not a
guaranteed maximum realized loss. InpDiagnosticFixedLots=false in the primary tests.
Its optional true mode is an explicitly different execution experiment, not risk sizing.

Common spread limit 15% of stop distance. Structural buffer is the maximum of
0.1 M5 ATR14, 1.5 times current spread, and two reported trade ticks. SL and TP
align to reported ticks, with protective rounding. Check stop/target side and
broker minimum distances; OrderCheck must succeed with an acceptable check code
and free margin. Accepted check does not guarantee a fill; validate actual retcode
and deal. At most one position per variant. Unique magic =2026121510+variant ID.

Tester first-net-winner and 2% initial-equity entry halts remain enabled. They
block future entries, not guarantee a winner or forcibly cap an open trade's loss.
No pending entries, no scale-in, no live/demo attachment or trading authorization.

## Exact per-strategy rules

| Stage | NY4H V2 | Pivot V2 | BTC Bias V2 | BackBurner V2 |
|---|---|---|---|---|
| Context | Exactly 48 contiguous M5 bars, 08:00-12:00 NY | Closed H1 close/EMA50 and EMA50 slope agree | Same strict H1 EMA50 direction/slope; neutral blocks | Bullish H1 closes above prior 3 H1 highs, range >=1.5 H1 ATR14, body >=0.6 ATR, EMA20>EMA50 and rising versus 3 H1 bars earlier |
| Trigger | Wick pierces one range boundary; reject a bar sweeping both | Interact with a previous completed broker-D1 pivot | Wick sweeps prior 20 M5 extremes and reclaims | First fresh M5 RSI cross below the context's frozen threshold |
| Confirmation | Close back inside then a later directional close beyond the reclaim candle's high/low; within 3 subsequent bars from sweep | Directional candle closes beyond pivot, rejection wick >=body; M5 EMA21/55/100 stack, M5 RSI 50-70 long /30-50 short, H1 RSI >50 long /<50 short | Sweep candle directional, rejection wick >=body; immediately following M5 closes beyond sweep candle's high/low, bias still agrees and frozen stop not breached | Later bullish closed candle recrosses threshold upward within 3 bars |
| Stop | Beyond tracked sweep extreme +buffer; no substitute closer stop | Beyond most extreme of pivot and previous 5 closed M5 bars +buffer | Freeze beyond sweep wick +buffer at arming; never widen | Below lowest setup/recovery low +buffer |
| Primary target | Range midpoint; optional explicit opposite-boundary mode | Fixed 2R | Fixed 2R | Fixed 2R runner; half at >=1R when compatible |
| Minimum reward | 1.5R available to chosen target; otherwise skip | 1.5R minimum | 1.5R minimum | 1.5R minimum |
| Time exit | Hard NY16:00 cutoff | Hard 60-minute hold or NY16:00 | At 30 minutes close if <0.5R; hard 60 minutes or NY16:00 | Hard 60 minutes or NY16:00 |

Pivot excludes 09:30 inclusive to 10:35 exclusive NY. Its original broad
confluence alternative is not carried into this strict rejection variant. This
exclusion is a user-proposed filter, not an established universal BTC rule.
No partials, breakeven or trailing in NY4H/Pivot/BTC Bias V2: their structural
SLs remain frozen and exits are explicit. This isolates entry/stop changes.

BackBurner context lasts 3 hours from impulse close and invalidates on a completed
H1 close <=EMA20. Ordinary threshold=30. If impulse range >=2 H1 ATR, freeze
threshold=40 for that context, but accept its first dip only when the M5 close is
within 0.25 M5 ATR of the impulse body midpoint or H1 EMA20. A first dip failing
that key-level test consumes the context; no later dip is substituted. No scale-in.
Confirmed, rejected and expired episodes consume the context. Do not refresh an
active context on new highs. H1 history is not replayed to reconstruct pre-start
state; this limitation remains documented.

BackBurner partials require hedging mode and valid minimum/remaining volumes.
Otherwise log a skip and keep runner management. After >=1R, trail only when the
latest closed M5 has a higher low and closes above the preceding candle high;
move below that higher low plus buffer only if it tightens the stop and respects
stop/freeze distances. Never widen. This is a mechanical higher-low definition.

## Examples (illustrative, not measured outcomes)

- NY range 46000-47000 completes at noon. A sweep reaches 45970 and reclaims.
  A later bullish close breaks the reclaim candle high. With entry46090 and
  buffered stop45950, midpoint46500 offers 410/140=2.93R. At USD100, even
  0.01 lot with USD1.40 modeled loss exceeds a USD0.25 budget, so skip.
- Pivot short after10:35 NY: H1 bearish, M5 RSI45, H1 RSI48, descending EMA
  stack; candle rejects pivot46700. If structural stop46800 is beyond the local
  highs and entry46700, TP46500 is2R. Check actual quote, spread and volume first.
- BTC sweep high47000 to47080, bearish reclaim46970. Require the next closed
  bar to break the sweep candle low while H1 remains bearish. Keep the original
  buffered stop above47080; do not replace it with entry plus ATR.
- BackBurner ordinary impulse opens a fresh context. RSI crosses33 to27, then
  within3 bars recovers to32 on a bullish candle. Buy only if risk/fees assumptions,
  spread, session and margin checks allow it. A downtrend still produces no buy.

## Validation plan and limits

Run RulebookChecks.mq5 first: 29 deterministic checks using the same helper
functions as the production engine (noon range boundary/completeness, NY open
exclusion boundaries, strict bias, next-bar timing, expiry, minimum-volume risk,
reward/risk and tick alignment). It contains no trading calls.

Then run the four primary 0.25%-risk variants on the declared December11 session.
Save exact sources, EX5, compile logs, presets, effective settings, native HTML,
journals and hashes. Do not widen thresholds or switch to fixed lots just because
the chosen date has no trade. These rules were chosen after seeing this session;
it is a diagnostic rerun, not independent validation or a frozen holdout.
Later dates must be selected before examining their returns.

The SQLite database and its terminal copy are not reseeded/promoted by this work.
These V2 source/evidence packages are separate research variants; existing five
strategy lifecycle records do not become approved by compilation or these tests.

MT5 check semantics: https://www.mql5.com/en/docs/trading/ordercheck
OrderCheck success can use retcode0; OrderSend success is separately confirmed.
