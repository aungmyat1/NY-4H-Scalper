# Automatic opening ranges ? v2.00

Visual-only overlay selecting the next two higher timeframes from:
M1 > M5 > M15 > H1 > H4 > D1 > W1 > MN1.

| Chart | First range | Second range |
|---|---|---|
| M1 | M5 | M15 |
| M5 | M15 | H1 |
| M15 / M30 | H1 | H4 |
| H1 / H2 / H3 | H4 | D1 |
| H4 | D1 | W1 |
| D1 | W1 | MN1 |

Intraday ranges use the high/low of today's first candle opening exactly at
the broker D1 open. They appear only after that candle closes and remain fixed
for the day. Missing opening candles show an unavailable/loading status; a
later candle is never substituted. Yesterday's intraday levels are removed
at the new broker day while today's opening candle is pending.

D1 uses the previous completed daily candle, as requested. W1 and MN1 also
use their previous completed candle when selected on larger charts.

Aqua = first higher timeframe; gold = second. High/low lines extend across
today and forward by InpProjectionBars chart bars. Optional source-candle
boxes, EQ midpoints, and timeframe/price labels are available. Status text
explains pending ranges. Data loads retry on ticks and a two-second timer.
Each instance owns its own objects and cleans them up when removed.

Today follows the broker D1 candle, not local or New York time. On M15,
the H1 range appears after one broker hour and H4 after four. On H1, the
previous D1 range appears immediately while today's H4 waits for its close.

Source and EX5 are installed in:
`MQL5/Indicators/current running indicator/D1_H4_M15_RangeOverlay/`

Refresh Navigator and remove/re-attach the indicator to load v2.00. Filename
is retained. Old lookback inputs and fixed M15 projections are replaced by
automatic opening-range settings. No trading calls; AutoTrading is not required.

MetaEditor compilation: 0 errors, 0 warnings. Live chart rendering and broker
history availability have not been visually verified in this session.
