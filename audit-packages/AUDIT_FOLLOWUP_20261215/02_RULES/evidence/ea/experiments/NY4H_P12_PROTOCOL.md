# NY4H priorities1/2: declared ablation protocol

This implements the owner's request to start with the H1 regime gate and buffered
sweep stop, before changing reclaim timing or exit management. It is a separate
tester-only derivative of the original NY4H source, not an edit to that baseline,
the V2 noon-range variant, the canonical database profile or other three EAs.

## Scope and evidence status

The owner dropped the external performance benchmark. Compare the four declared
arms on the known December11 session only; no other report is required for this
comparison. See the latest run pointer for actual execution status. Compilation
and no-trading helper checks alone are not strategy performance results.

Countertrend fades and wick stop-outs remain hypotheses. Buffering a stop can
lower stop frequency while increasing distance or reducing risk-sized volume;
it need not improve expectancy. A filter can remove winners as well as losers.

## Frozen priority1 hypothesis

Evaluate only the last completed H1 close, EMA50 at shifts1/4 and ATR14 at shifts1/4.
Slope = (EMA50[1]-EMA50[4])/ATR14[1]. ATR expansion = ATR14[1]/ATR14[4].

- Range-like: absolute slope <=0.10 and ATR expansion <=1.10; either fade direction allowed.
- Bull trend: H1 close>EMA50[1], slope>0.10; buys only, countertrend shorts blocked.
- Bear trend: H1 close<EMA50[1], slope<-0.10; sells only, countertrend buys blocked.
- Conflicting price/slope, flat but expanding volatility, missing/invalid/EMPTY
  indicator values: block. No use of forming H1 values or current clock offsets.

The0.10/1.10 thresholds are explicit project hypotheses, not sourced canonical
constants. No H4 or today's-open filter is invented in this first test.

## Frozen priority2 hypothesis

Buffered long SL = lowest tracked breakout/re-entry wick - (0.3*M5ATR14 + current spread).
Buffered short SL = highest tracked breakout/re-entry wick + (0.3*M5ATR14 + current spread).
Use the completed M5 ATR, actual quote spread and reported tick alignment.
Missing tick/ATR/quote or a wrong-side stop blocks entry. No ATR/swing substitution
may pull the structural stop closer. Spread must remain <=15% of SL distance.

Examples: sweep high47000, ATR100, spread17 -> short SL47047.
Sweep low46000 under the same conditions -> long SL45953. These are illustrative.

## Four prepared arms

| Arm | Regime gate | Buffered sweep stop |
|---|---|---|
| control | off | off |
| regime_only | on | off |
| buffer_only | off | on |
| combined | on | on |

All use identical source/binary and otherwise identical inputs. The control uses
the original source's10-point wick buffer. Wide-breakout ATR/swing stop substitution is disabled in all arms so
that buffered stops stay beyond the actual tracked extreme. No3-bar fast reclaim,
new structure-shift requirement, partial, breakeven or trailing logic is added.
TP remains2R and the common session cutoff remains16:00 NY.

Declared diagnostic settings: BTCUSD M5, real ticks,
December11-12,2026 broker dates, USD100,1:500, manualNY shift-7, reference00:00-04:00,
entry04:00-16:00 NY (11:00-23:00 broker), native3 trades/NY day,0.25% planned
stop-risk sizing, first-net-winner and2% equity entry halts. Broker-calculated loss
at minimum volume must fit the budget; no minimum-volume/fixed-lot substitution.
Rounded volume is revalidated using the actual order side, entry and stop.
Commission/slippage are not guaranteed within this planned stop budget. If minimum
size cannot fit USD0.25 risk, no order is the correct outcome.
The dormant fixed-volume input is0.01, ignored while InpP12RiskSizing=true.
It is not an automatic sizing fallback. At a300-price-unit stop and contract1,
even0.01 lot models USD3 loss, exceeding USD0.25 and even a USD2 budget on USD100.
Account leverage does not enter this stop-loss budget; margin is separately checked.
The existing2% equity entry halt remains, but does not close an open position or
cap its realized loss. A new consecutive-loss halt is not bundled into priorities1/2.

Keep source/rules, date range, deposit, lot/risk mode, native trade limits,
winner/loss halts, spread/commission, financing and execution assumptions identical
across all four arms. State any deliberate change for a later experiment.

## Measurement and decision

Run control, gate-only, buffer-only and combined serially on the same declared
development dataset. Save native reports, actual SET, journals, source/EX5 hashes,
actual trades, net expectancy, PF, drawdown and rejected-signal counts. Check whether
an apparent PF gain comes only from very few trades. Compare normalized R outcomes
and money risk as well as nominal P/L. Verify representative blocked winners and
losers without changing thresholds after observing a holdout.

Do not claim edge from a single date or improvement in one metric. Select an
untouched validation period before inspecting it and preserve the development
selection history. Costs and adverse fills remain material uncertainties.

## Deferred priorities and payoff arithmetic

Priority3 (1-3-bar fast reclaim/displacement) and priority4 (50% at1R plus BE)
remain separate future arms; they are not bundled into this test. The other three
strategies and canonical database record are unchanged. Partial exits do not
guarantee avoiding losses: half at1R plus half atBE yields about0.5R before costs;
half at1R plus half at2R yields1.5R total, not2R. A nominal BE stop is not cost-free
and cannot guarantee its fill price.

## Reproduce preparation and rule checks

python tools/prepare_ny4h_p12.py --run-checks

Result pointer: backtests/NY4H_P12_LATEST.txt. Each arm has a preset and INI;
manifest.json identifies installed paths and preparation status. Actual run pointer:
backtests/NY4H_P12_RUN_LATEST.txt. Read its RESULTS.md for measured outcomes.
Do not launch /config against an already-running terminal and assume it applied.
The16 deterministic checks exercise trend/range decisions, invalid/empty data and
additive buffer direction using the same NY4H_P12_Rules.mqh helpers as the EA.
They do not validate trade frequency, stop fills, runtime risk sizing or PF.
