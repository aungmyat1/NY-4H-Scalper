# Scalping research workflow

This workflow produces research candidates and evidence. It does not approve
strategies for trading, equate educational examples with results, or promise an
edge. The source register records what could actually be read and verified.

## 1. Capture and classify the source

Record URL, author/title, retrieval date, accessible sections, market, timeframe,
timezone and exact claims. Distinguish written rules, illustrations, third-party
interpretations, vendor claims, inspectable code and independent execution data.
Missing numerical rules remain missing until a project interpretation is frozen.
Do not bypass a paywall or invent inaccessible code/transcripts. A chart example
or an advertised win rate is not a backtest dataset.

## 2. Write four separate rule fields

| Field | Required definition |
|---|---|
| Operating window | Instrument/venue, reference session, timezone/DST, eligibility regime, weekends and exact cutoff |
| Trigger | Price event, reference level, closed/open candle, wick/body distinction, arming and expiry |
| Confirmation | Separate execution gate, same/later candle, equality policy, indicator shifts, invalidation |
| Management | Executable bid/ask, final SL/TP, volume floor and risk recheck, costs/margin, time exits, partial/BE/trailing policy |

Record each item as SOURCE_DEFINED, OWNER_DEFINED or PROJECT_INTERPRETATION.
Name every candidate/version separately. Never silently substitute a trend
breakout for a fakeout reversal, a swing pivot for a calculated daily pivot,
or equity VWAP/volume rules for a BTC CFD port.

## 3. Freeze a reproducible experiment before execution

Freeze source/include hashes, parameters, dates, capital, account currency,
leverage, symbol specifications, tick model, delay and agent settings. Keep
strict risk-budget rejection; do not force minimum volume to manufacture fills.
Use a tester-only harness. Label symbol-supported filling-policy adapters and
measurement hooks; archive their source as well as the canonical strategy.

This batch is BTCUSD CFD, M5, broker dates2026-11-30 through2026-12-11, tester
end2026-12-12 exclusive, fixed server-to-NY shift-7 in a winter-only period.
The dates were already used in development. They are not an unseen holdout.
Native BTC CFD evidence does not validate FX, equities, futures or BTC/USDT spot.

## 4. Verify mechanics before performance

Check closed-bar indexing, range completeness, previous-D1 provenance, pivot
formula/session boundary and strict equality rules. A wick trigger plus inside
close can happen on the same M5 candle; an outside-close trigger cannot be
interchanged with it. With only OHLC, order of both-side sweeps is unknown.
Check symbol volume/tick limits, side-correct stops, final rounded-volume cash
risk, margin and actual fill/deal confirmation. Native helper checks are not
execution or profitability tests.

## 5. Export raw market, signal and execution evidence

Preserve native HTML/PNGs, journals, SET/INI, compiled artifact, source and hashes.
Export entries/exits, original SL/TP, volume, bid/ask spread, initial cash risk,
linked-position net P/L, exit reason and MAE/MFE. Mark missing or unclassified
events explicitly. Do not count a signal as a fill. Confirmed-but-unrequested
events in the current wrapper are labelled unclassified; exact blocking causes
need deeper instrumentation before gate-specific causal claims.

Price R uses original entry-to-SL price distance; realized R uses linked-deal net
P/L divided by modeled initial cash stop risk. MAE is signed adverse movement,
MFE nonnegative favorable movement, using liquidation-side quotes. A gap can
produce loss beyond-1R. Do not calculate hypothetical exits from M5 high/low
ordering when both SL and TP lie inside one candle.

## 6. Reconcile and compare

Native trade count and net P/L must reconcile with position-linked exports.
Compare equal-risk policies within the same instrument/data/cost setup. Keep
USD100 sizing feasibility separate from USD10,000 execution diagnostics. Report
zero fills as unmeasured execution, with PF/expectancy undefined.

Break down by direction, NY date/hour, range/regime, spread/SL and holding time.
M5 is a decision timeframe; it does not guarantee a five-minute holding period.
Show both losing and winning examples plus blocked and ambiguous setups.
Different holds, targets, daily halts and admission filters make comparisons
whole-policy results rather than paired per-trade causal effects.

## 7. Stress and validate without fitting the displayed sample

After the baseline is reconciled, change one factor per named experiment:
buffer, confirmation, regime, session or exit. Assess realistic spread/cost/delay
stress and parameter-neighborhood sensitivity. Define the assumptions first.
Do not relabel an already-inspected window as holdout. Reserve an untouched
chronological period or collect later demo-forward observations with frozen
rules. No live trading is authorized by this research workflow.

## 8. Admission gate

Keep a candidate in research unless source/code alignment, execution accounting,
sample adequacy across regimes and independent validation support it. A minimum
trade count is a planning target, not statistical proof. Report uncertainty,
cost dependence, drawdown/streaks and failure cases. Rejection/no-signal results
are useful. Do not tune toward one profit trade per day or guaranteed wins.

Official operational references: [MT5 testing](https://www.metatrader5.com/en/terminal/help/algotrading/testing),
[OrderCalcProfit](https://www.mql5.com/en/docs/trading/ordercalcprofit),
[TradingView pivot conventions](https://www.tradingview.com/support/solutions/43000521824-pivot-points-standard/).
