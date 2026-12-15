# NY4H priorities1/2 - December11 controlled test

Executed 2026-12-15 Asia/Rangoon. Only two factors vary: the H1 regime gate and
buffered structural stop. No external performance benchmark is used. No fast
reclaim, extra structure shift, partial/breakeven or new exit target was added.

## Fixed conditions

BTCUSD M5,2026.12.11-2026.12.12 broker dates, USD100,1:500, local real-tick model,
no optimization or configured delay. Reference00:00-04:00 NY; entry04:00-16:00 NY
(11:00-23:00 broker under the configured historical-7 shift). Original closed-
outside then closed-inside setup rules, fixed2R target,16:00 NY cutoff.0.25%
planned stop risk, first-net-winner and2% equity entry halts, native3 fills/NY day.
No fixed-volume fallback. The original wide-breakout swing/ATR substitution is
disabled in all four arms so structural stops are not moved closer.

All arms use the same compiled binary and input values except the two switches.
Native reports confirm651328 ticks,288 M5 bars,100% real ticks and1:500 each.

| Arm | Regime blocks | Spread blocks | Minimum-risk blocks | Filled trades | Net P/L |
|---|---:|---:|---:|---:|---:|
| Control: neither factor | 0 | 2 | 4 | 0 | USD0 |
| H1 regime only | 2 | 2 | 2 | 0 | USD0 |
| Buffer only | 0 | 0 | 6 | 0 | USD0 |
| H1 regime + buffer | 2 | 0 | 4 | 0 | USD0 |

All final balances remainUSD100 with zero drawdown because no orders were placed.
Native PF0.00 is not meaningful with zero trades. No profitability improvement
or stop-fill benefit can be estimated from these risk-constrained runs.

## What changed operationally

**Priority1:** the gate rejected the10:25 and10:35 NY long signals. The four short
signals passed its closed-H1 rules. The10:25 signal corresponds to the earlier
profitable fixed-lot diagnostic's entry time: a trend gate can remove winners,
not just losers. The current test does not establish that this rejection helps.

**Priority2:** the added0.3 M5 ATR +spread buffer widened the modeled structural
stops, so two shorts previously rejected at15.1% and16.7% spread/SL passed that
15% cost gate. They then failed monetary risk sizing. This is not evidence of a
better entry; a wider stop can mechanically improve the spread/SL ratio while
raising minimum-lot monetary exposure.

For example, the10:25 long's minimum-volume modeled stop loss wasUSD6.03 in the
control andUSD6.96 with the buffer. Both exceed theUSD0.25 budget. The earliest
06:25 NY short wasUSD2.19 versusUSD2.73; the12:15 shortUSD2.23 versusUSD2.96.
The two additional buffered shorts modeledUSD1.65 andUSD1.62 minimum-lot loss.
The code rejected them instead of silently substituting0.01/0.1 lots or increasing
risk. Leverage is checked through margin availability, not used to shrink stop risk.

## Implementation and checks

The separate tester-only source is ea/experiments/NY4H_P12_Research.mq5. The
original NY4H, other three EAs, V2 noon-range variant and canonical DB are unchanged.
The closed-H1 rule and exact buffer definition are frozen in
ea/experiments/NY4H_P12_PROTOCOL.md. Source/control behavior changes common to all
arms are explicitly documented there; this is a controlled research derivative.

Research EA and helper-check EA compiled with0 errors/0 warnings. The non-trading
helper EA passed16 deterministic checks for trend/range admission, missing/EMPTY
data rejection and additive buffer direction. These actual strategy runs exercise
regime blocking/passing, spread blocking and minimum-volume risk blocking. They
do not exercise order fills, new stop exits or rounded-volume sizing of accepted
orders, so those remain validation gaps. New thresholds are not optimized here.

## Evidence

Each arm directory contains its actual SET, effective INI, native HTML/PNGs,
agent/tester journals, result.json and SHA256SUMS.txt. Source, shared controls,
helper, compiled EX5 and compile logs are in the parent preparation directory.
comparison.json records metrics and explicit zero-trade interpretation. Outer
SHA256SUMS.txt covers all artifacts. Original terminal was not stopped and no
live/demo orders were submitted; only isolated historical tester runs occurred.

Run again from the latest prepared package: python tools/run_ny4h_p12.py
Prepare/check a new package: python tools/prepare_ny4h_p12.py --run-checks
Current run pointer: backtests/NY4H_P12_RUN_LATEST.txt.

Any later change to deposit, risk fraction, minimum volume or fixed-lot mode must
be labelled as a separate experiment. Do not manufacture fills to make this table
look profitable, or interpret no exposure as validated risk/exit management.
