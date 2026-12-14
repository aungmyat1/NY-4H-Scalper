# Pivot NY session execution configuration

Historical session: 2026.12.11, 08:00-16:00 NY (15:00-23:00 broker assumption).
BTCUSD M5, USD100, fixed 0.1 lot, confirmed leverage 1:500, MT5 build 6410.
Executed 2026-12-15 Asia/Rangoon. Nonvisual; 651328 ticks, 288 bars.

The tested reusable preset is `ea/presets/Pivot_BTCUSD_NY_20261211_Market.set`.
Only `InpExecutionMode` changes from 1 (limit) to 0 (market). The original
`InpMaxSpreadToSL=15.0` remains active. Signal confluence, trend, pivot, EMA, RSI,
management and all other baseline inputs remain unchanged. EA source unchanged.
Fresh compilation: zero errors and warnings. Original comparison is preserved.

## Diagnostic sequence
1. Baseline limit mode, spread cap 15%: zero orders; logged setup rejected at 25.3% spread/SL.
2. Explicit exploratory limit-mode preset, cap 30%: sell limit accepted at 46264.03,
   SL 46331.38, TP 46140.46. Immediately cancelled at the same simulated timestamp:
   bid 46194.77 was already more than one stop-risk unit below the limit price.
   No fill, final balance USD100. Evidence: ../20261214T194907867544Z/pivot-ema-rsi-scalper-v148/.
3. Selected execution preset: native market mode, original cap 15%. Short filled
   at 46196.67, 17:30 broker / 10:30 NY; SL 46331.38, TP 44928.10.
   Spread 17.07 / initial stop distance 134.71 = approximately 12.67%, within 15%.
   Stop triggered 17:32:05 broker, actual exit 46331.62. Net -USD13.49,
   final balance USD86.51. Maximum equity drawdown: 13.49 (13.49%).
   No partial close, breakeven or trailing behavior was exercised before this stop.

Market mode changes entry price and timing, so this is a separately identified
execution variant chosen after seeing the session, not an improvement to an
independent performance test. The 30% exploratory preset is not the recommended
reuse preset. No spread limit was relaxed in the selected result. The common
entry window was an adapter restriction; native filters can still produce no trade
on other days. A fill on this day is not guaranteed activity on future sessions.
Fixed lots bypasses 0.5% sizing; initial modeled stop exposure was USD13.47.
Historical costs and broker calculation readiness remain unresolved.

## Reuse in MT5 Strategy Tester
Refresh Navigator. Use the installed Expert listed in pivot-ema-rsi-scalper-v148/installed.json.
Load Pivot_BTCUSD_NY_20261211_Market.set from the original terminal's Tester presets.
Set BTCUSD M5, real ticks, dates 2026.12.11-2026.12.12, USD100, leverage 1:500.
These preset timestamps are specific to December 11; update both broker entry-window
inputs for any other session. Use Strategy Tester for this preset.

Reproduce this variant: `python tools/run_short_comparison.py --pivot-market`.
The runner preserves prior results. The original terminal was not stopped or
attached to an EA; only isolated tester instances were launched and exited.

Native report: pivot-ema-rsi-scalper-v148/ThreeWay_pivot-ema-rsi-scalper-v148_20261214T194947849901Z.htm
Evidence: source/EX5, compile log, inputs, effective INI, variant metadata,
agent/tester journals, result.json, installed.json and SHA256SUMS.txt.
