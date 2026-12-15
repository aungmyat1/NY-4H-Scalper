# Four-strategy entry chart viewer

Open **Strategy_Entry_Viewer.html** in a browser. Everything is bundled for
offline use; MT5, Python and an internet connection are not required to view it.

1. Select NY4H, Pivot, BTC Bias or BackBurner.
2. Select the saved run and trade.
3. Use the **M5 / H1 / H4 tabs directly below the chart**. The selected trade
   stays the same when switching timeframe.
4. Toggle daily pivots or indicators, zoom with the toolbar, or choose Full NY
   day. Fit SL/TP includes distant original profit targets in the price scale.

The chart marks the M5 trigger candle, M5 confirmation candle, actual fill and
actual exit. Four cards describe the context, trigger, confirmation and trade
management. Hover shows prices and candle times. Trigger/confirmation markers
remain on M5 for precision; the larger timeframes locate the same actual entry.

## Included evidence

There are 55 saved fills: 52 across the four multi-day NY4H P12 arms, plus one
original NY4H, one Pivot market variant and one BTC Bias trade from the saved
December 11 first-net-winner runs. BackBurner v1.01 had no qualifying context,
trigger, confirmation or order; its no-entry view is explicit on all three tabs.
It is not assigned fabricated signal or entry markers.

The multi-day P12 experiments used USD 10,000 and 0.25% current-equity sizing.
The legacy December 11 runs used USD 100 and fixed 0.1 lot. These are different
experiments, with different native rules; run labels keep them separate. No
performance totals are pooled and no new strategy run is inferred from this view.

Actual fills/exits come from the saved trade JSON or original native tester
journals. Trigger and confirmation candle identities are **reconstructed** from
the source rules and closed M5 bars, not newly logged event timestamps. Wick
timing within a candle is unknown. Each trade has evidence provenance in
chart-data.json. Native indicators and previous-D1 OHLC come from a separate
read-only tester export; it contains no trade calls and native reports show zero
trades. It does not rerun or modify any strategy.

## Exact visual mechanics

- NY4H: first consecutive M5 close outside the completed 00:00–04:00 NY range,
  followed by the actual entry's prior M5 close back inside. No new fast-reclaim
  limit or structure-shift confirmation is added. Enabled P12 H1 regimes are
  replay-checked against native closed-H1 EMA/ATR values.
- Pivot: saved H1 direction, M5 EMA21/55/100 stack, RSI14 in the actual 30–70
  band, pivot proximity within 0.5 M5 ATR, and bearish rejection confirmation.
  Trigger and confirmation occur on the same M5 candle. This legacy version
  permits proximity; exact pivot wick contact is not required. Its original TP
  is displayed rather than replacing it with a new 2R target.
- BTC Bias: sweep of the preceding 20-bar high, bearish same-candle reclaim and
  the saved H1 bias rule, which admits neutral. No second confirmation candle
  is invented. The original ATR stop and 2.5R target are shown.
- BackBurner: the journal reports 24 H1 checks and zero contexts, arms,
  confirmations or requests. RSI candles are context, not valid armed signals.

All axes show NY winter time (UTC−5). M5 prices are native bid OHLC; ask fills
can lie above bid candles. Candles are centered within their actual intervals;
hover reports the original bar-open time. H1 and H4 aggregate complete groups
of 12 and 48 M5 bars at broker boundaries (UTC+2). **Broker H4 is not the
NY00:00–04:00 reference window.** Full historical higher-timeframe candles may
include prices after entry; entry gate snapshots use only the prior closed H1.
The final dataset bar contains prices available at the historical test-end tick.

Daily floor pivots use the **previous completed native broker D1** H/L/C. PP is
rounded to two decimals before deriving R1/R2/S1/S2, matching the saved Pivot EA.
Lines step at broker midnight, which is 17:00 NY in this winter window. No pivot
uses the current day's future high/low/close. Adding overlays does not add new
pivot entry gates to NY4H, BTC Bias or BackBurner. All values remain listed below
the chart even when distant levels fall outside the current price viewport.

## Validation and reproduction

The builder checks 55 trigger/confirmation chains, Pivot confluence, BTC sweep
and H1 eligibility, P12 regime admission, no-lookahead pivot dates, 3,456 M5
bars, 288 H1 bars and 72 H4 bars. Every H1/H4 group contains the expected M5
count. The JavaScript render-function checks cover all 55 trades, all three
timeframes, both context modes and overlay states; 346 calls pass, including
BackBurner's no-trade views. Timeframe changes preserve the trade selection.
These are data/function checks, not a claim of live browser UI testing: the
browser access host was unavailable. A Plotly preview was rendered and inspected.

Rebuild with `python tools/build_strategy_entry_charts.py`. Render the example
with `python tools/render_strategy_entry_preview.py`. The source template is
tools/templates/strategy_entry_viewer.html. Plotly is needed to rebuild, and
Kaleido is needed only for PNG/SVG preview export. The offline HTML needs neither.
Source snapshots, native context report/journals, context CSV, validation scripts,
chart-data.json and SHA256 manifests accompany this package. Older viewers,
experiment packages, original EAs and canonical database remain unchanged.
