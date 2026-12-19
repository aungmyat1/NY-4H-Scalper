# Five market-condition gates — source audit

Audit date: 2026-12-19. Compared the supplied requirements with project sources
and saved presets. No trading settings, indicator code, or terminal attachments
were changed. No real-tick backtest or forward test was performed.

**Verdict: partial implementation. No reviewed indicator supplies all five hard
gates, and a green status is not evidence of positive expected returns.**

## Relevant components

| Component | Role / fit |
|---|---|
| Scalp_MultiSymbol_Scanner | Closest multi-symbol market-condition dashboard; CSV signals feed the auto-entry EA. |
| Scalp_1R_Room_Check v2.13 | Closest manual structural-room/friction checker; H1 stack, pivots, RSI, and observed arrows. |
| NY4H_M5_RangeSetupMonitor | Specific session range-reclaim detector, with spread/risk filter and optional H1 bias. |
| D1_H4_M15_RangeOverlay v2.00 | Visual opening-range context only. No tradability verdict or integration with the gates. |
| SuperScalp_Pro_Mode1_Signals | Different strategy: EMA50/200, default D1 EMA200, RSI, Supertrend. Does not implement the requested combined gate. |
| Pivot_Points_Scalp_Pro | Pivot context; its presence does not make its levels an automatic gate in another indicator/EA. |

## Gate comparison

| Requested gate | Multi-symbol scanner | Room checker |
|---|---|---|
| Spread + round-trip fees / actual planned risk <=15% | Spread-only hard status gate, but denominator is ATR x InpSlAtrMult, not each emitted setup's entry-to-stop distance. | Spread only; denominator includes base stop plus spread. Room/friction are INFO by default and in the saved chart05 profile. |
| Closed M5 ATR14 / baseline floor and ceiling | ATR14 with baseline20 exists. Outside 0.70–2.50 is a score penalty, not a mandatory rejection. Separate spike filter compares candle range to ATR, default 3x. | Closed chart-TF ATR for stop sizing; previous D1 range/D1 ATR dead-zone gate. Neither implements the requested M5 ATR-ratio band. |
| H1 EMA50 + M5 EMA21/55/100 + RSI chop exclusion | H1 EMA50 and M5 EMA20 pullback; M15 ADX regime. No requested M5 stack or RSI chop gate. H1 filter is optional/off for NY4H strategy. | EMA21/55/100 are on H1, not M5. RSI14 defaults permit long <=70 and short >=30, so 45–55 is not an explicit exclusion. |
| >=1R to nearest pivot / confirmed swing / round number | No combined opposing-level room gate. | Pivot and confirmed swing obstacles exist; round numbers absent. Mandatory only when Room_Role=GATE. |
| Fresh stable quotes / usable size-dependent depth | Recent/baseline tick-count ratio, hard skip below 0.20. No explicit quote-age, spread-instability, DOM depth, or funding gate. | Basic positive/noncrossed quotes; no age, depth, funding, or spread-instability gate. |

## Important source findings

Paths below are relative to the workspace. Lines refer to files at audit time.

1. **Mixed live and closed timing in scanner.**
   `indicators/current running indicator/Scalp_MultiSymbol_Scanner/Scalp_MultiSymbol_Scanner.mq5:821–836`
   copies ATR and ADX at shift 0 into series arrays and reads index 0. These are
   forming values, then passed into the closed-M5 strategy evaluator at line 904.
   The evaluator uses `m5[1]` and processes each candle once (lines 553–556), so
   its first evaluation's live conditions can affect the recorded closed-candle
   signal. Closed trigger candles alone do not establish closed-input determinism.
   This does not by itself prove that existing historical arrows are rewritten.

2. **Scanner friction does not describe actual setup risk.**
   Scanner lines 828–835 calculate spread / (ATR x stop multiplier), while the
   pullback strategy builds its stop from candle extreme, EMA, ATR buffer, and
   spread (lines 582–595). Logged spread percentage is the generic dashboard
   ratio, not a recalculation against that setup's actual risk. Fees are absent.

3. **ATR score cannot substitute for an ATR hard gate.**
   Scanner lines 848–853 reduce points for low/high ATR ratios. Lines 879–885
   hard-reject only spread and weak tick pulse. A low-ATR symbol can still earn
   GOOD/PRIME from other components. The default 3x candle-range guard at
   lines 558–561 is a different quantity from ATR / baseline >2.5.

4. **Room/friction do not block the saved manual verdict.**
   `Scalp_1R_Room_Check.mq5:125` defaults to INFO; the saved
   `presets/SavedProfile_P1144985_live_chart05.set` has `Room_Role=0`.
   Lines 1437–1479 block for room/friction only in GATE mode.
   Lines 1381–1384 calculate spread/(base stop + spread), without commission.
   This differs from spread/base stop and must not be compared interchangeably.

5. **Manual checker has useful closed-input safeguards, with live verdicts.**
   Room checker lines 799–801 read the H1 stack at shift 1; ATR/RSI at lines
   822–825 use shift 1. Plotted HTF values use the preceding completed H1
   (lines 772–779). Swings require closed right-hand confirmation
   (lines 1024–1038). However, the default anchor is live price, and quotes and
   room are recalculated each tick; eligibility can legitimately change within
   a bar. Optional TRIGGER_LIVE_TOUCH is explicitly provisional. Full replay
   validation remains necessary before calling the complete indicator nonrepainting.

6. **No direct signal-buffer parity for the auto-entry EA.**
   The room checker exports three EMA plot buffers, not an entry/verdict buffer
   (`indicator_buffers 3`, lines 27–45). The auto-entry EA instead consumes scanner
   CSV rows. A room-check arrow does not imply the EA used the same eligibility.

7. **EA execution guards do not complete the five gates.**
   `ea/Scalp_AutoEntry_100USD/Scalp_AutoEntry_100USD_EA.mq5:936–942`
   checks an absolute spread cap. Entry uses live Ask/Bid at lines 982–983 and
   stops may be widened at lines 997–1013. No fee-inclusive percentage-of-final-risk
   check or structural room recalculation accompanies that adjustment. A configured
   deviation limit is not an empirical slippage model or fill-quality measurement.

8. **Part of the scanner remains session based.**
   NY4H_RECL requires a NY range window and cutoff/end times (scanner lines
   641–658). That strategy's time logic is separate from liquidity gating. It
   cannot be described as wholly clock-independent without changing its definition.

## Clarifications to the supplied specification

- Friction and 1R must use the same units. For differing instruments and sizes,
  compare estimated monetary costs with monetary stop risk, or explicitly convert
  round-trip fees into an equivalent price distance. Define quote side and stop
  trigger basis to avoid counting spread twice. Add a separate slippage stress
  estimate rather than assuming spread and commission capture all execution cost.
- The proposed 15%, ATR band, and RSI exclusions are research assumptions, not
  universally validated thresholds. A pass describes conditions; it does not prove
  an entry has an edge. Stacking all gates can also reduce sample sizes materially.
- FX/CFD tick activity is not a consolidated exchange order book. Bybit depth,
  fees, instrument increments, and funding require venue-specific data and logic.
  An MT5 BTCUSD feed is not equivalent to Bybit BTCUSDT perpetuals.
- Funding is not universally eight-hourly. Read each contract's actual next
  funding timestamp/interval. A funding exclusion is an explicit event-time gate,
  even if no human clock/calendar is consulted.

References checked: [MQL5 CopyBuffer](https://www.mql5.com/en/docs/series/copybuffer)
documents shift 0 as current/forming; [Bybit funding calculation](https://www.bybit.com/en/help-center/article/Funding-fee-calculation)
documents differing funding intervals between pairs.

## Validation plan and implementation priorities

1. Freeze the decision contract: closed M5 setup timestamp, completed H1 inputs
   available at that timestamp, actual entry/stop/size, and separately timestamped
   live execution-cost/liquidity checks. Keep live market-quality fields separate
   from the immutable closed-setup record.
2. Add fee-inclusive actual-risk friction and explicit missing-cost handling;
   enforce the configured threshold again after the EA finalizes entry and stop.
3. Add explicit closed-M5 ATR floor/ceiling and the requested H1/M5 alignment
   rules. Keep gates configurable by strategy; do not silently turn a range-fade
   strategy into a trend-only strategy.
4. Make structural room an explicit mandatory verdict component for this profile,
   add configurable round-number levels, and treat missing structural data as
   unknown rather than fabricated clearance.
5. Add quote age and spread-instability diagnostics. Implement Bybit depth/funding
   through actual Bybit data rather than MT5 proxies. If a required field is
   missing, mark UNKNOWN and block the five-green verdict.
6. Log all candidates including rejects: setup timestamp, individual gate states,
   raw metrics and thresholds, actual stop risk, cost components, quote age,
   structural obstacle, and final decision. Current scanner CSV logs emitted
   signals; EA funnel logs its evaluations, not every rejected scanner candidate.
7. Freeze code/input/data hashes and IS/OOS windows before running real-tick
   tests. Compare raw, cumulative gates, and leave-one-gate-out variants using
   identical candidate sets; cumulative tests alone cannot isolate interactions.
   Use realistic fees/delay/slippage, symbol/regime breakdowns, and untouched OOS.
8. Record trade count, net expectancy after costs, PF, drawdown, recovery,
   gate pass/reject counts, and forward fill-vs-signal divergence. Finish with
   shadow/demo observation; compilation is not performance validation.

[source-and-input-hashes.json](source-and-input-hashes.json) identifies reviewed
source/preset bytes. No dataset was frozen or hashed for a new validation run;
existing historical reports are not claimed as validation of these five gates.
