# Current indicator collection

Custom indicators collected from the terminal files referenced by the saved
`P1144985_live` profile on 2026-12-19. Each indicator has its own folder,
containing the available MQ5 source, EX5 binary, and compile log.

See [profile_inventory.csv](profile_inventory.csv) for chart references,
original terminal paths, file availability, and collection status.
This is evidence from saved charts; live attachment status was not verified.

Market indicators are listed in the inventory and remain in their original
terminal locations. Use MT5 Market to install licensed products.

Terminal originals and existing workspace indicator paths were retained so
saved charts and scripts continue resolving their existing paths. These folders
are organized copies; subsequent edits are not automatically synchronized.

Each indicator now has a `presets/` folder here and in the terminal's
`MQL5/Indicators/current running indicator/` collection. Six matching existing presets
were moved from terminal `MQL5/Presets` and copied here. Seven additional
`SavedProfile_P1144985_live_chartXX.set` files export the inputs from the saved
chart profile; these represent saved settings, not verified live settings.
Workspace top-level scanner presets remain for script compatibility.

To load a preset, open the indicator's Inputs tab, click Load, and browse to
its `current running indicator/<indicator>/presets/` folder. SET files do not appear in
Navigator. Loading a preset changes that indicator's inputs.

The new overlay is included in its own subfolder:
[D1_H4_M15_RangeOverlay](D1_H4_M15_RangeOverlay/README.md).

## D1_H4_M15_RangeOverlay v2.10 rules

Visual-only chart-window overlay (0 buffers, 0 plots, no trading calls). It
selects the next two higher timeframes from M1 > M5 > M15 > H1 > H4 > D1 > W1 > MN1.

| Chart | First (aqua) | Second (gold) |
|---|---|---|
| M1 | M5 | M15 |
| M5 | M15 | H1 |
| M15 / M30 | H1 | H4 |
| H1 / H2 / H3 | H4 | D1 |
| H4 | D1 | W1 |
| D1 | W1 | MN1 |

Range sources:

| Slot | Source |
|---|---|
| H4 | New York 00:00-04:00 opening range, built from the four completed H1 candles |
| H1 | Previous completed H1 candle |
| D1 | Previous completed D1 candle |
| W1 / MN1 | Previous completed period |
| M5 / M15 | Today's first candle opening exactly at the broker D1 open |

- The H4 range is the NY opening range, not the broker 4H candle. It appears
  only after the 04:00 NY candle closes. A missing or still-forming H1 candle
  shows an unavailable/gap status; a later candle is never substituted.
- On a NY weekend (Sat/Sun NY clock) the H4 slot keeps the most recent
  completed NY 00:00-04:00 range, so the last Friday range stays visible.
  Outside the weekend, the same last-completed fallback is drawn while today's
  NY range is pending, and the status text reports both states.
- The H1 slot always uses the previous completed H1 candle, including weekends.
- New York time is derived from the broker server clock with the same EST/EDT
  boundaries and rounded offset measurement as the H4RangeReclaim signal
  adapter. `InpNyServerShift` (default -7) is the fixed broker-to-NY offset;
  `InpAutoDstNY` enables the measured EST/EDT offset instead.
- High/low lines extend across today and forward by `InpProjectionBars` chart
  bars. Optional source-candle boxes, EQ midpoints and price labels are
  available. Each instance owns its own objects and removes them on detach.

## Scanner v1.25 workspace update

[Scalp_MultiSymbol_Scanner](Scalp_MultiSymbol_Scanner/README.md) now includes the v1.25 source, helper, compiled binary, complete GOLD/seven-symbol bus presets, and shadow EA registry settings. Historical collected presets remain unchanged. This workspace update does not confirm deployment to the running terminal.
