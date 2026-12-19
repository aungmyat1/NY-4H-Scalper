# Session continuation — 2026-12-20

## Current manual manager

The canonical and current-running mirror sources both report v2.02 and have
SHA-256 `2143cfbfccecce1f9e9e9f105493bca0146910b7fc02a6c3e0117f672f71c637`.
The separately named ManualSLTP_v202_HardTP folder is an earlier v2.02 revision;
its hash matches the historical 20-case core suite, not the newer 22-case suite.
Version strings alone do not distinguish these revisions.

Current validation: [22/22 cases, zero failed assertions, 2,178,823 checks](../backtests/manual-manager-validation/CURRENT_VALIDATION.md).
The manager and both policy headers match the frozen source bytes across the
three successful run shards. Every selected native report hash was verified and
each reports 100% real ticks. The current policy arithmetic harness passed
12,534 checks. These are functional fixtures, not entry-strategy profitability.

The terminal remains PID 3448, connected to a USD demo account. Its journal
records v2.02 initializing at 02:34:35 in virtual-TP1 runner mode and an accepted
manual-position SL modification at 02:45:36. Position readback confirmed that
SL. This is recent protection activity; no continuous heartbeat exists, so
absence of subsequent Experts messages alone is not an execution failure.
[Minimal health observation](../backtests/manual-manager-validation/CURRENT_HEALTH.json).

This continuation changed no live EA input, binary, chart attachment, or position.

## Evidence organization

Five evidence runs remain expanded: historical core/scalper suites and the three
shards supporting the current 22 cases. Nine older pilot/intermediate runs,
including failed and interrupted attempts, are retained in a verified ZIP.
All 563 archived files were SHA-256 checked before removing their expanded copies.
The archive saves approximately 12 MiB; it does not discard failed results.
[Archive index](../backtests/manual-manager-validation/archives/INDEX.json).

README titles, current case counts, source-revision descriptions, and relative
links were corrected. Canonical and mirror folders have different depths, so
their evidence links intentionally use different numbers of `../` segments.

## Scalper A/B result

The ab_run7 catalog records baseline +34.62 USD (5 trades, recovery 0.365),
ladder without ATR -48.07 USD (7 trades), and ladder with ATR -12.27 USD
(7 trades). Original native HTML paths are absent. Exported catalog rows and
recorded report digests are preserved, with that limitation explicitly stated.
[Recorded comparison](../backtests/ab-runs/ab_run7/README.md).

This small development comparison does not establish live/OOS superiority or
independently prove the generating binary. External ladder defaults remain off;
no feature was activated by this documentation and evidence cleanup.
