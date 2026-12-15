# NY4H P1/P2 multi-day execution research

This tester-only derivative supports the separately labelled $100 diagnostic
`EXP-NY4H-P12-DIAG-02` and $10,000 capital experiment
`EXP-NY4H-P12-FILL-01`. It does not change the canonical strategy database,
original NY4H EA, other strategies, December 11 package, baseline pointers or
`NY4H_P12_PROTOCOL.md`.

The signal and stop rules come from the frozen December 11 P12 package.
`SOURCE_DIFF.patch` is the complete source/control comparison. The P12 pure
rule helper is byte-identical to the frozen helper. The added envelope resets
the existing entry halts each NY date and closes each position at the first
available tick at/after its entry-date16:00 NY cutoff. Three fills per NY day
remain the original native limit. This envelope differs explicitly from the
original single-window harness and is shared by all eight new arms.

`FillTelemetry.mqh` records signal events, current-equity risk budgets, broker
specifications, M5 lifecycle snapshots, actual filling mode, linked-deal net
P/L and tick-by-tick liquidation-price excursions. It does not add a signal,
change an order's stop or target, or turn rejection into a fill. Native
reports remain authoritative; the audit reconciles them against the CSVs.
Negative min-lot-risk/spread audit values mean unavailable/not evaluated.

Both tracks use 0.25% of current mark-to-market equity, strict minimum-lot
rejection, the same four P1/P2 switches and November30–December11 broker dates.
The initial $0.25/$25 budgets change with equity. Weekend trading is not
suppressed. The twelve NY entry sessions are fully covered within the broker
test interval; the partial preceding NY evening has no eligible entries.

Compile `NY4H_P12_ExecutionTelemetry.mq5` and `FillSessionChecks.mq5` with the
installed MetaEditor. Run `python tools/run_ny4h_multiday.py --checks-only`,
then `python tools/run_ny4h_multiday.py`, then
`python tools/audit_ny4h_multiday.py`. These commands use private portable
terminals, disable remote/cloud testing and live/DLL permission, and export
tester artifacts without copying authentication caches into this repository.
Keep run directories immutable after sealing their hashes; later changes
require a new timestamped run. P3/P4 and Pivot work remain deferred.

Passing clock tests does not exercise the 2% equity halt or missing-tick cutoff
path. Actual runs and their journals show which branches were observed; no
branch is considered validated solely because no loss occurred.
