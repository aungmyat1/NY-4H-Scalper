# Three-strategy single-session comparison
Executed 2026-12-15 Asia/Rangoon. Same historical day: 2026.12.11, BTCUSD M5, USD100 deposit, confirmed leverage 1:500, fixed 0.1 lot, entry window 15:00-23:00 broker (08:00-16:00 NY under the configured winter offset). Local MT5 build 6410, nonvisual tests, reported 100% real ticks, 651,328 ticks and 288 bars for each EA. NY4H uses the previously completed run; both other EAs were freshly compiled with zero errors and warnings. Their source/include match the reviewed package. No strategy rules were changed for this comparison.

| Strategy | Closed trades | Net P/L | Return on initial deposit | Final balance | Max equity drawdown |
|---|---:|---:|---:|---:|---:|
| NY4H Reentry | 1 | +$26.60 | +26.60% | $126.60 | $56.06 (31.43%) |
| Pivot EMA RSI v1.48 | 0 | $0.00 | 0.00% | $100.00 | $0.00 (0.00%) |
| BTC Scalp Bias v3.00 | 1 | -$19.02 | -19.02% | $80.98 | $31.57 (28.05%) |

## What happened
NY4H bought 0.1 at 46247.33 at 17:25 broker (10:25 NY), then closed at the 23:00 session cutoff at 46513.33. SL was 45644.41 and TP 47453.17. The profit came from the explicit session-close variant, rather than reaching 2R. Its initial stop implied roughly $60.29 risk under the tester model, before adverse execution.

Pivot had no orders or fills. Its journal records a 17:30 broker (10:30 NY) rejection: spread 17.07 represented 25.3% of the proposed stop distance, exceeding its configured 15% maximum. Other filters are not fully logged, so the journal does not establish every reason each bar was skipped. Zero return and drawdown reflect no exposure, rather than validated trade management or lower inherent risk. Pending order, partial-close, breakeven and trailing behavior remain untested by this run.

BTC Scalp Bias sold 0.1 at 46836.15 at 19:15 broker (12:15 NY). Its SL 47021.77 triggered at 19:50:28 broker; the actual exit was 47026.41, 4.64 price units beyond the stop (about $0.464 extra loss at 0.1 lot). The final loss was $19.02. Initial stop risk was approximately $18.56. No partial close occurred. Its 2% daily entry gate did not cap this single-position loss at 2%; it is an entry gate, not a guaranteed loss limit.

## Interpretation
NY4H leads on realized P/L for this session, while also having the largest observed equity drawdown. Two executed trades across the three EAs cannot support a reliable ranking, win-rate estimate or profitability claim. Fixed 0.1 lots did not equalize risk: NY4H's initial stop risk was more than three times BTC Scalp Bias's. No profit factor comparison is meaningful with a single win, single loss or no trades; native reports may display 0.00 in these cases.

All reports show zero commissions/swaps for these trades. Historical costs, broker profit/margin calculations, historical specification parity and provisional NY4H opportunity/session rules remain unresolved. The prior read-only broker probe returned zero calculated profit and failed margin calculations. Its readiness/timing was not established, so the root cause remains unproven; see ../../ERROR_REVIEW_20261215.md. These remain diagnostic results; no research run admission or live-trading validation is claimed. Native strategy management and limits differ, and the shared end-of-session closure overrides native holding durations.

## Evidence
- [NY4H native report](../../short/20261214T151417049070Z/runs/20261214T193020Z/NY4H_short_report.htm) and its adjacent RESULTS.md, journals and hashes.
- [Pivot native report](pivot-ema-rsi-scalper-v148/ThreeWay_pivot-ema-rsi-scalper-v148_20261214T193549684251Z.htm) plus source, EX5, compile log, actual preset, effective INI, journals and hashes in the same folder.
- [BTC Scalp Bias native report](btc-scalp-bias-v300/ThreeWay_btc-scalp-bias-v300_20261214T193549684251Z.htm) plus the same evidence set in its folder.
- comparison.json records report-derived metrics. Each journal confirms deposit, leverage, data count, dates and inputs. The original open MT5 terminal was not stopped; the isolated test instances exited after completion.
