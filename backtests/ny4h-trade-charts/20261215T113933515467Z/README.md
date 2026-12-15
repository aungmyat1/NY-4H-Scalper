# NY4H trade-entry candlestick viewer

Open `NY4H_Trade_Entries.html` in a browser. It works offline. Choose an arm, then a trade; use the full-day button for context. All52 actual filled trades and3,456 native M5 bid candles are included. Execution markers use actual fill prices, so buys may sit above bid candles by the spread. New York timestamps are winter UTC−5, derived from broker time−7 hours. Range lines show the completed00:00–04:00 NY range. SL/TP lines are the original fixed levels, not simulated changes.

The candle exporter is a separate, non-trading tester EA. It does not rerun any strategy or change earlier results. Native exporter report and journals are retained. Last bar is the final bar available at the test-end tick. The viewer is a visual aid; original execution reports remain authoritative.

Rebuild after exporting candles: `python tools/build_ny4h_trade_charts.py`.

Preview: `First_Combined_Trade.png` / `.svg` shows the first combined-arm trade, not a selected winner. Generate a new separate candle export with `python tools/export_ny4h_chart_bars.py`, then build the viewer. Plotly and Kaleido are required for the preview. The interactive HTML contains its own Plotly runtime and needs no installation.

Validation: all52 actual entry bids match their M5 candle open; exporter native coverage matches all eight strategy tests;52 trades were checked in both context and full-day modes (109 render-function calls). Browser UI preview was unavailable; the static Plotly PNG was rendered and visually inspected.
