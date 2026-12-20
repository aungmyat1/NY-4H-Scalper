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

## Scanner v1.25 workspace update

[Scalp_MultiSymbol_Scanner](Scalp_MultiSymbol_Scanner/README.md) now includes the v1.25 source, helper, compiled binary, complete GOLD/seven-symbol bus presets, and shadow EA registry settings. Historical collected presets remain unchanged. This workspace update does not confirm deployment to the running terminal.
