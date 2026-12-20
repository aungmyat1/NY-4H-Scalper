# Automatic opening ranges ? v2.10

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

## Range sources

| Slot | Source |
|---|---|
| H4 | New York 00:00-04:00 opening range, built from the four completed H1 candles |
| H1 | Previous completed H1 candle |
| D1 | Previous completed D1 candle |
| W1 / MN1 | Previous completed period |
| M5 / M15 | Today's first candle opening exactly at the broker D1 open |

The H4 range is the NY opening range, not the broker 4H candle. It appears
only after the 04:00 NY candle has closed, and it is built from the four
completed H1 candles 00:00-03:00 NY. A missing or still-forming H1 candle
shows an unavailable/gap status; a later candle is never substituted.

On a NY weekend (Saturday/Sunday NY clock) the H4 slot keeps the most recent
completed NY 00:00-04:00 range found in completed H1 history, so the last
Friday opening range stays visible. Outside the weekend, if today's NY range
is not ready yet, the same last-completed fallback is drawn and the status
text reports both states.

The H1 slot always uses the previous completed H1 candle, including on
weekends. D1 uses the previous completed daily candle. W1 and MN1 also use
their previous completed candle when selected on larger charts.

New York time is derived from the broker server clock with the same
EST/EDT boundaries and rounded offset measurement as the H4RangeReclaim
signal adapter. `InpNyServerShift` (default -7) is the fixed broker-to-NY
offset; `InpAutoDstNY` enables the measured EST/EDT offset instead.

Aqua = first higher timeframe; gold = second. High/low lines extend across
today and forward by InpProjectionBars chart bars. Optional source-candle
boxes, EQ midpoints, and timeframe/price labels are available. Status text
explains pending ranges and shows the current NY clock. Data loads retry on
ticks and a two-second timer. Each instance owns its own objects and cleans
them up when removed.

Source and EX5 are installed in:
`MQL5/Indicators/current running indicator/D1_H4_M15_RangeOverlay/`

Refresh Navigator and remove/re-attach the indicator to load v2.10. Filename
is retained. No trading calls; AutoTrading is not required.

MetaEditor compilation: 0 errors, 0 warnings. Live chart rendering and broker
history availability have not been visually verified in this session.
