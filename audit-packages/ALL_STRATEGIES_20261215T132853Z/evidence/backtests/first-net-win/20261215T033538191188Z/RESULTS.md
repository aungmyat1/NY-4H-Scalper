# Four first-net-winner tester profiles

Executed 2026-12-15 Asia/Rangoon. BTCUSD M5, broker dates 2026.12.11-2026.12.12,
USD100, confirmed 1:500, fixed 0.1 lot, real ticks, entry window 15:00-23:00 broker
(08:00-16:00 NY under the winter assumption). Each completed test processed
651328 ticks / 288 bars, native 100% real ticks. Fresh compilation of all four
and the verification build: 0 errors, 0 warnings.

| Strategy | Trades | Net P/L | Final balance | Entry halt reached |
|---|---:|---:|---:|---|
| NY4H | 1 | +USD26.60 | USD126.60 | 2% equity threshold during open trade |
| Pivot market variant | 1 | -USD13.49 | USD86.51 | 2% equity threshold during open trade |
| BTC Bias | 1 | -USD19.02 | USD80.98 | 2% equity threshold during open trade |
| BackBurner v1.01 | 0 | USD0 | USD100 | None; no qualifying H1 context |

## Implemented profile

`InpBTStopAfterFirstNetWin=true` and `InpBTEquityLossHaltPct=2`.
Both are tester-only, opt-in and disabled by default. Native signal conditions
are unchanged; Pivot retains the previously tested native market mode and 15%
spread cap. A winning fully closed position is identified by position ID, with
its booked profit, commission, swap and fees included. A profitable partial while
the position is still open does not count. Only lifecycles entered within the
configured window on the EA's symbol/magic qualify. Unlinked later charges are
not attributable. The first halt condition reached remains latched until
reinitialization. Pending entries are cancelled; open positions retain management.

The equity entry halt is based on initial tester equity, not peak equity, and
includes floating loss. It does not force-close positions. Fixed lot size still
bypasses percentage risk sizing: a trade can exceed a 2% loss. NY4H latched at
equity USD97.78, Pivot USD97.67 and BTC Bias USD97.83. Their positions continued
to native/session exits, explaining the final outcomes above. There is no claim
that the profile makes all strategies profitable.

## Examples

- Fully close +USD1.20 gross with USD0.30 linked costs: net +USD0.90; halt entries.
- Close half for +USD1: no winner halt while the remainder remains open.
- Lose USD1, then fully close a USD0.60 winner: halt after that winner, but total
  session remains -USD0.40 unless the equity halt already blocked the second entry.
- USD100 reaches USD98 equity: halt fresh entries for the configured run even if
  equity later recovers. Existing SL/TP management continues.
- No valid BackBurner context: no trade; no winner is manufactured.

## Verification and limits

A fifth separately labelled NY4H verification disables only the equity halt. It
records `BT_HALT first fully closed net winner: position=2 net=26.60000000` after
the 23:00 cutoff close. This verifies winner recognition and latching independently
of the loss halt. That win occurred at cutoff, so a subsequent valid pre-cutoff
setup was not exercised. None of these runs exercised partial-close accounting,
nonzero charges, pending cancellation or netting reversal lifecycles; those remain
runtime validation gaps. The first three strategy runs exercised loss-halt latching.
All input deltas, source snapshots, installed artifacts and report settings were checked.

An intermediate Pivot launch was intercepted by a queued platform self-update.
A retry in a private long-path directory failed to load the Expert and generated
a zero-tick report. Both are excluded from the results above. Failed load evidence
and its report are archived under Pivot's failed-attempts directory. The successful
retry uses short private paths. The original user's terminal was not stopped.
Tests submitted only historical simulated orders. Broker calculation readiness,
historical cost realism, source specification gaps and research admission remain
unresolved. Earlier baselines are preserved.

## Reuse and evidence

Each strategy folder's profile.json identifies its installed Expert and preset.
Refresh MT5 Navigator, load those in Strategy Tester, verify dates, real ticks,
USD100 and 1:500. These timestamped presets cover December 11 only.

Reproduce: `python tools/run_first_net_win.py`.
Resume an interrupted batch: `python tools/run_first_net_win.py --resume`.

See comparison.json for native report paths and metrics. Each strategy folder has
source/include/EX5, compile log, actual SET, effective INI, agent/tester journals,
result.json and SHA256SUMS.txt. The outer manifest also covers archived failed
attempts. Private account caches, terminal executables and downloaded price/tick
databases are excluded. No research run was admitted.
