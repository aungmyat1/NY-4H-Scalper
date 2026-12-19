# Manual Manager v1.32 preset panel

Separate upgrade of the existing v1.31 manager, not the pasted v2.00 scaffold.

## Installation

Copy the MQ5, EX5, and MM131_Policy.mqh together into a new Experts subfolder.
Remove the old manager before attaching this version to a demo hedging chart.
It retains authorized login 1144985 and the account-wide single-manager lock.

Deployed 2026-12-19 to terminal 9BB124B7D418C7FB69DF2865535BA9BF
(VT Markets (Pty) MT5 Terminal, build 6410, account 1144985 / VTMarkets-Demo):

- MQL5/Experts/ManualManager_v132_Presets/ (MQ5, EX5, MM131_Policy.mqh)
- MQL5/Files/ManualManager132/presets/{BTCUSD,XAUUSD-VIP,EURUSD-VIP}/default.ini

The EX5 was recompiled in place with MetaEditor64: 0 errors, 0 warnings.
The v1.31 folder is untouched. Nothing is attached to any chart yet: the
terminal's expert base was cached before the copy, so the EA does not appear in
the Navigator until the terminal is restarted or the Navigator is refreshed.
Attach it manually to a demo hedging chart, then confirm the panel reads PREVIEW.

These presets belong to this manager, not Forex Trade Panel MT5.

The default scope is the current chart symbol, manual magic 0 only.
The panel starts disarmed and InpDryRun=true blocks all management, including
initial protection. Preview means configuration display, not simulated actions.
To use demo management, explicitly set InpDryRun=false and press Arm management.
New positions only remains the default. Existing-position adoption requires the
existing input opt-in and the engine's original history/geometry checks.

## Panel

Enter a preset basename (letters, digits, underscore, hyphen; 1-40 chars).
Save writes the active seven runtime stop-policy settings. Load reads the named
preset and always pauses management, including when validation fails.
Saved filenames are listed on the panel. Trade/Settings buttons switch help text;
they do not offer separate full editing forms. Edit policy defaults in EA inputs,
or edit a validated INI while paused, then Load it. Rename/delete are not included.

Save validates a temporary file, copies the previous file to .bak, then uses
FileMove with replacement. The backup remains available. This is a checked
replacement sequence, not a guarantee of crash-atomic filesystem behavior.

## Preset policy and compatibility

The three initial presets deliberately retain v1.31 baseline behavior:
BE at 1R; extra BE buffer 0 points; trailing starts at 1R, gap 1R,
ATR widening disabled, minimum improvement 0.25R.
BE still includes measured spread + two ticks and the original percentage-of-R
cap. be_extra_pts is EXTRA buffer, not an exact final offset.
ATR initial SL defaults, account controls, adoption, target, and execution guards
remain EA inputs and are not serialized in this seven-field schema.

The earlier BTC/XAU/EUR point-start values, cash-risk sizing, order comments,
and partial closes are NOT implemented by these presets. This version never
places entries, closes positions, or changes volume. It estimates existing risk;
it does not enforce a $2 entry ceiling. Adding those features requires a separate
trade-entry/partial-close design rather than relabeling stop-only settings.

Runtime config is separate from read-only inputs. Loading updates the policy
signature. Existing frozen plans whose policy differs are left untouched and
produce a warning; loading never silently replans initial risk. v1.31 state keys
and lock are retained so compatible plans can resume. Do not delete terminal
state to force a changed policy onto an existing position.

## Verification

MetaEditor compilation: see compile.log; zero errors and warnings. The deployed
EX5 was recompiled in place on 2026-12-19 with the same result.
Source checks: manual magic 0 and demo/hedging/account restrictions preserved;
both broker modification sites revalidate ownership, identifier, and arm gates.
Original policy header is unchanged. New configuration is disabled by default.

No UI, Strategy Tester, broker demo order, restart recovery, or filesystem failure
injection tests have been run. The preset load/save round-trip was NOT exercised:
the EA could not be attached, because the terminal's expert base was cached before
the file copy and the terminal was in active use. Before use, verify save/load,
malformed INI rejection, backup preservation, frozen-policy mismatch, and preview
blocking on a demo chart.
Keep EA magic 1144985 excluded: symbol scope alone is not ownership isolation.
