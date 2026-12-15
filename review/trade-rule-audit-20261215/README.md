# Trade and rule audit — complete viewer records

This package reads the complete saved viewer dataset, not a truncated HTML
paste. It audits **55 saved fills**: 52 P12 NY4H arm executions and three legacy
December11 positions. BackBurner has zero fills. No strategy is rerun, retuned
or changed. The user's primary checkout remains on `main`; this package is
prepared separately on the existing review branch.

## Data to share with another reviewer

- [trade-records.json](trade-records.json): all 55 original trade records,
  stage candles, indicator context, run labels and BackBurner's zero-entry evidence.
  The embedded Plotly library and full chart candle arrays are omitted.
- [viewer-tail.txt](viewer-tail.txt): exactly the complete HTML tail beginning
  at the `</script>` after Plotly and ending at `</html>`. This is review text,
  not a replacement standalone viewer.
- [trade-audit.csv](trade-audit.csv): every entry in NY/MMT time, risk, spread,
  target R, reconstructed checks and profile differences.
- [audit.json](audit.json): machine-readable checks, cohort summaries and limitations.

All original trade records remain unchanged. This audit uses the consistent
SQLite snapshot in `review/database-audit-20261215T123740032184Z/`, whose four
standardized profiles are marked **PROPOSED_REQUIRES_ALIGNMENT**. Passing an
older EA's rules and differing from a newer proposed profile are distinct facts.

## Findings

### 1. Legacy fixed-volume sizing materially exceeds the proposed risk cap

| Legacy December11 run | NY entry / MMT entry | Modeled initial stop risk on USD100 | Proposed DB cap |
|---|---|---:|---:|
| NY4H buy | 10:25 / 21:55 | USD60.29, about60.29% | 0.5% |
| Pivot sell | 10:30 / 22:00 | USD13.47, about13.47% | 0.5% |
| BTC Bias sell | 12:15 / 23:45 | USD18.56, about18.56% | 0.5% |

These are the explicitly labelled USD100/fixed0.1-lot diagnostic runs, not
the newer current-equity-sized P12 experiment. Fixed-volume testing bypassed
percentage sizing by design. A2% equity **entry halt** did not force-close the
existing positions or guarantee2% maximum realized loss. Leverage does not
reduce this entry-to-stop exposure. Initial modeled risk excludes uncertain
fees, gap risk and adverse stop fills.

### 2. BTC Bias's ATR stop was inside the sweep extreme

The12:10 NY M5 candle swept a prior20-bar high47051.67, reached47059.21 and
closed bearish at46836.15. The actual12:15 sell's original SL was47021.77:
**37.44 price units below the sweep high**. It follows the legacy ATR-distance
formula, but does not meet the proposed beyond-sweep-wick structural stop rule.
The stop filled at47026.41,4.64 beyond its requested SL, for aUSD19.02 loss.

The reconstructed closed-H1 bias was **bearish**, not neutral. Neutral admission
is a general legacy vulnerability, but this entry is not evidence that neutral
bias caused this loss. Trigger and reclaim share the same M5 candle; no separate
next-bar follow-through confirmation exists in the tested source. Its original
target is2.5R, which must not be silently labelled as a2R test.

### 3. Pivot entered during the later profile's blocked interval

The10:30 NY sell is inside the proposed09:30–10:35 exclusion. The legacy EA
did not implement that block. Its saved H1-below-EMA50, descending M5 EMA21/55/100
and M5 RSI14≈47.43 checks pass on the reconstructed native indicator data.
Trigger and bearish confirmation occur on the same10:25 candle.

The interaction is near daily S1=46140.46 under a0.5-ATR tolerance; exact wick
contact is not required by this source. The original SL46331.38 equals the M5
signal high46331.08 plus30 points (0.30). It is not an implemented H1-swing
stop. The proposed profile leaves the exact relevant-H1-swing lookback undefined,
so a precise alternative stop cannot be invented for this audit. The original
TP44928.10 is the opposing S2 structural target, not a fixed2R target.

### 4. P12 mechanics pass the saved checks, but outcomes remain negative

All52 P12 executions pass the reconstructed initial structural-stop formula,
15% spread/SL gate, actual initial risk-budget comparison,2R target,04:00–16:00
NY entry window, stage chronology and session cutoff checks. Buffered SLs equal
the tracked extreme±(0.3 M5 ATR+entry spread), with protective tick rounding.
Control stops retain the declared10-point buffer. These checks cover initial
placement; they are not a claim about all possible live gap or fill behavior.

| Arm | Fills | Net USD | Maximum entry spread / SL | Losses whose MFE reached≥1R |
|---|---:|---:|---:|---:|
| Control | 17 | −143.70 | 9.90% | 3 |
| H1 only | 10 | −116.77 | 11.81% | 3 |
| Buffer only | 16 | −135.58 | 7.93% | 2 |
| Combined | 9 | −86.45 | 7.93% | 2 |

A hypothetical10% spread cap differs from the actual15% cap. Entries between
10% and15% are not violations of this experiment. Wider stops mechanically
lower spread/SL and change rounded position size; a lower ratio is not proof
of better selection. MFE≥1R losers indicate exit sensitivity, not proof that
partials or breakeven would create an edge after altered fills, costs and later
eligibility. P3/P4 remain separate proposed experiments.

**The52 fills represent only19 distinct entry-time/direction pairs** across
repeated arms. Do not pool the arm executions as52 independent market setups.
Long-direction net P/L is negative in every P12 arm; short samples are small
and partly overlap. This is a diagnostic observation, not a validated short-only
strategy or justification for selecting a new filter on the same data.

### 5. The original NY4H10:25 entry was after range completion

Its00:00–04:00 NY range was complete. The trigger bar opened09:35 and became
known at09:40; confirmation opened10:20 and became known at10:25. That is a
45-minute/9-bar reclaim interval. It would fail a newly imposed1–3-bar limit,
but that limit was explicitly deferred and is not a violated legacy/P12 rule.
The original legacy trade wonUSD26.60 at cutoff despite its oversized initial
risk. In every USD10,000 P12 arm, that timestamp was blocked by an earlier
same-day net winner, so it is not an executed gate-on/gate-off comparison here.

### 6. BackBurner supplies no execution evidence

The native journal records24 H1 checks, zero contexts, zero armed setups, zero
confirmations and zero requests. No trade or trigger is manufactured. Loosening
the RSI threshold alone cannot fix the absence of the required H1 context.
The legacy context horizon was6h; the newer proposed DB profile says3h.

## Evidence limits and next review actions

Trigger/confirmation identities and H1 feature snapshots are reconstructed from
archived closed M5 bars and a separate native context export. Actual fills and
exits retain their native record provenance. Full plotted H1/H4 bars can contain
prices after entry; they must not substitute for prior-closed-H1 gate evidence.
Pivots use the previous completed broker D1, not the current day's future range.

The database has five stale source/dependency fingerprints and unresolved legacy
NY4H lifecycle fields; see the separate database audit. Its governed run/result
ledger remains empty even though diagnostic files exist. Strategy registration,
chart overlays and newer database prose are not implementation admission.

Before another strategy test, bind each proposed profile to an explicit code
version, make swing/follow-through definitions executable, and separately label
any fixed-volume or capital change. Preserve these historical outcomes. Do not
rewrite source hashes, manufacture winner fills, infer neutral bias as this
BTC loss's cause, or optimize a new filter against this same small sample and
call it holdout evidence.

Reproduce: `python tools/audit_trade_entry_rules.py` from this review checkout.
This audits records only and makes no MT5, database or parameter changes.
