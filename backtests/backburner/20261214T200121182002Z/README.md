# BackBurner short diagnostic preparation

Fresh compilation: zero errors, zero warnings. No test launched. Database status remains DRAFT; no research run admitted. This is an independent project interpretation of the BackBurner concept, not an official trader EA. Version 1.01 adds diagnostics and data-read retries; entry thresholds and preset values are unchanged.

## Run in the existing MT5 terminal
1. Refresh Navigator, open Strategy Tester (Ctrl+R), select `ExternalStrategies\ProjectDatabase\BackBurner_Short\20261214T200121182002Z\TCG_BackBurner_BTC_M5_Research.ex5`.
2. Symbol BTCUSD, timeframe M5, custom dates **2026.12.11 to 2026.12.12**, Every tick based on real ticks, visual mode, USD100 deposit, leverage 1:500, no optimization. The date boundaries are broker time.
3. Load `C:\Users\aungp\AppData\Roaming\MetaQuotes\Terminal\9BB124B7D418C7FB69DF2865535BA9BF\MQL5\Profiles\Tester\BackBurner_NY_20261211_20261214T200121182002Z.set`. Confirm InpAllowLive=false, InpBTEnable=true, fixed 0.1 lot, window 15:00-23:00 broker, close at end=true. Fixed lots overrides the 0.25% risk input and can create much larger monetary exposure.
4. The intended window is 08:00-16:00 NY under the same UTC+2 broker winter assumption as the prior three tests. This EA gates entries directly by broker timestamps; it performs no NY conversion. Change both window inputs when changing dates.
5. Start manually when ready. Save the native HTML report and PNGs, full tester/agent journal and actual inputs in this folder. Record actual tester build, leverage, ticks/bars, history quality, commission, swap and fills. No execution evidence is claimed by this preparation.

The INI is for a fresh config launch only; do not assume /config reconfigures an existing terminal. Report is a relative filename in the launched terminal directory. Prepared config uses ShutdownTerminal=0. No terminal was started, stopped or reconfigured by preparation, and no EA was attached to a chart.

## Rules retained
- Long only. Closed H1 bullish breakout above prior 20 H1 highs, candle range >=1.5 H1 ATR14, EMA20 above EMA50 and rising versus three H1 bars earlier.
- Context lasts six hours, invalidated by closed H1 close <=EMA20.
- First M5 RSI14 cross below 30 arms the setup. A later bullish M5 candle must recross RSI to >=30 within three closed bars.
- Market buy after confirmation; SL below setup low by 0.1 M5 ATR14, TP 1.5R. Spread <=15% of stop distance, minimum-stop/margin/volume checks and one matching position.
- Expired or rejected episodes are consumed. No partial exits, breakeven or trailing stop. Session-end adapter closes matching exposure at the first available tick at/after 23:00 broker.

## Diagnostic checks
At least 250 H1 and 250 M5 history bars and initialized indicators are required. The terminal may download these before testing. Tester history warmup does not replay EA state: an H1 impulse completed before the first test tick is not generally reconstructed. On this selected profile the test begins at midnight, 15 hours before the entry window, exceeding the six-hour context lifetime; context eligible at session open can therefore develop during the test. A prior context can still affect first-episode state, so do not assume full equivalence to a continuously running EA.

Strict H1 impulse + RSI recovery rules can produce zero entries on one day. Do not relax rules merely to force a trade. Version 1.01 logs H1 prerequisite flags, lifecycle events, execution exclusions and BB_SUMMARY; use those to identify the blocking stage. Broker profit/margin probe failures from the prior diagnostics remain unresolved. Raw observations have not been replaced. No trust in historical costs, profitability or live readiness follows from compilation.

Source, include, EX5, compile log, input SET, INI, manifest and SHA256SUMS.txt are saved together. The original comparison packages remain intact.
