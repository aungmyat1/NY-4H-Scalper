# D1 / H4 / M15 Range Overlay

Standalone visual indicator extracted from the supplied MQL5 code, unchanged.

- D1: previous completed daily candle high and low.
- H4: high/low of 6 completed candles, with an EQ midpoint.
- M15: high/low of 16 completed candles, projected 24 chart bars forward.
- No order execution. Updates on chart candle closes.

Compiled locally with MetaEditor on 2026-12-19: **0 errors, 0 warnings**.
Source, compiled EX5, and compile log are in this folder.

Installed source and EX5 to:
`C:\Users\aungp\AppData\Roaming\MetaQuotes\Terminal\9BB124B7D418C7FB69DF2865535BA9BF\MQL5\Indicators\current running indicator\D1_H4_M15_RangeOverlay\`

In MT5, refresh Navigator > Indicators, expand current running indicator > D1_H4_M15_RangeOverlay,
and drag the indicator onto the desired chart. It has not been attached or
visually verified in this session. AutoTrading is not required.

Use a different InpPrefixBase for each instance on the same chart: the supplied
code otherwise shares object names. Load D1/H4/M15 history if levels are absent.
The supplied code can use fewer lookback candles when only partial history is
available. The EQ line is shown only when the H4 box is enabled.

Other custom indicators referenced by the saved P1144985_live chart profile
are collected in [the parent folder](../README.md).
