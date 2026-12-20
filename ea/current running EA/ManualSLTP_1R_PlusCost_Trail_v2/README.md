# Current default SET — attached v3.01 profile

`ManualSLTP_1R_PlusCost_Trail_v2.set` is the exact 26-input export of the attached v3.01 manager, saved after cutover. It is armed: `InpDryRun=false`, `InpEnableManagement=true`, `InpAdoptExisting=true`, `InpOnlyCurrentSymbol=false`, manual magic 0. It uses USD10 initial price risk, a 2R cost-adjusted hard target for new plans, virtual +1R, BE+5 points and full-volume M5 ATR(14) x1.25 trailing. Existing frozen plans retain their adopted prices. The matching SET is also beside the terminal-installed EX5.

To use on another account, copy the v3.01 EX5 and this SET, attach one manager to BTCUSD M15, choose **Inputs > Load**, then change `InpAllowedLogin` from `1144985` to the destination account number before pressing OK. Enable Algo Trading. This build requires a **USD demo hedging account**; a SET cannot enable real, netting or non-USD accounts. Existing manual trades on every symbol are adopted. Frozen position state is not transferred. The SET filename does not automatically load it or change compiled input defaults. Broker symbol specifications and costs can produce different prices on another account; the commission is an estimate of USD6/lot round turn.

The current profile manages all eligible manual magic-0 symbols through one chart, including EURUSD-VIP, GBPUSD-VIP, USDJPY-VIP, USDCHF-VIP, XAUUSD-VIP, BTCUSD and ETHUSD. This is not a seven-symbol whitelist. Keep only one manual manager per account. Each position uses its own symbol quotes, tick size, broker stop/freeze clearance and M5 ATR; the one-second timer services symbols independently of host-chart ticks. USD10 is per position, not an account-wide risk cap. The USD6/lot commission input remains a common estimate, not verified per-symbol broker fees.

The canonical manual folder and named preview presets retain their separate preview settings. The alignment notes below predate this exported current-running default.

# Earlier workspace alignment

The active wrapper is v3.01, retaining the newer cost-aware TP extension, multi-symbol support and validated legacy-plan cutover. That earlier alignment left workspace defaults and SET files in disarmed preview; the current-running default above now supersedes that SET state. The common profile is shared with AutoEntry. The newer core has a 19-check native record; the older v2.x notes below are historical. See the master specification for exact migration rules and coverage.

# ManualSLTP workspace alias ? unified v3.01

The MQ5/EX5 here now use the single [TM100 core](../../TradeMgmt_Core.mqh), exactly as the canonical manual wrapper and AutoEntry EA. The historical folder name does not select a separate hard-TP or partial-close policy. Named preview SET files remain disarmed; the default SET above is armed. The shared engine uses virtual +1R, BE+buffer, 100%-volume trailing, and a separate hard TP above +1R. The source includes the canonical core; keep the workspace layout when compiling, or install the compiled EX5.

[Unified specification](../../Scalp_AutoEntry_100USD/SIGNAL_BUS.md) ? [Manual wrapper notes](../../../manual_trade_manager/ManualSLTP_1R_PlusCost_Trail_v2/README.md)

No terminal deployment or live chart change was performed. The notes below describe earlier versions only.

## Historical reference

# ManualSLTP cash-risk manager - v2.03

## v2.03 changes

Two changes, both approved before implementation. No price, risk or trailing
arithmetic was altered.

- **Policy fingerprint hygiene.** `InpPartialPctAtTP1` and `InpTargetExtraCash`
  are now hashed only when they can affect behaviour: the partial percentage
  only when `InpEnableTrailAfterTP1=false`, and the extra cash only in target
  mode 3. Changing either input in a mode where it is ignored no longer pauses
  a frozen plan. `InpPruneIntervalSec` is housekeeping and is deliberately
  excluded from the fingerprint.
- **Orphaned-key pruning.** A new `OnTimer` sweep (default 300 s) deletes
  `MST2_<login>_<serverfp>_<position_id>_*` keys whose position no longer
  exists. A ticket absent for one sweep is only a candidate; it must stay absent
  for a second sweep before deletion, so a transient read failure cannot discard
  a live plan. Live plans are never touched. This is the first code path that
  deletes frozen state; previously keys accumulated indefinitely.

**Fingerprint migration.** Because the hash formula changed, a plan frozen by
v2.02 would otherwise pause. `LegacyPolicyHash()` reproduces the v2.02 formula
exactly, and a plan whose stored `POLICY` equals it adopts the new hash in place
with frozen prices retained, logging `policy fingerprint migrated to v2.03`.
A plan matching neither hash still pauses as before. This is a one-time
transition; the legacy path can be removed once no v2.02 plans remain.

**Not changed, despite being requested:** no breakeven floor was added (the
trail can still sit below entry on a sell until price moves 1.5 x ATR), and the
account lock remains account-wide. Seven separate charts are therefore still
unsupported; multi-symbol operation is one instance with
`InpOnlyCurrentSymbol=false`.

## Default SET profile: runner

For other symbols, load `presets/MST2_RUNNER_ALL_SYMBOLS_DEMO_ENABLED.set`
on the one existing manager instance. It changes OnlyCurrentSymbol to false;
the runner's risk, cost and trailing inputs are otherwise identical to the
demo-enabled runner profile. An ALL_SYMBOLS_PREVIEW alternative remains disarmed.
This scope includes ALL manual-magic-0 symbols, not a seven-symbol whitelist.
Keep just one manager instance per account. Each managed symbol gets its own
ATR handle, using the manager chart timeframe (M15 chart = M15 ATR for all).
Risk remains USD10 per position. Commission is still the common estimated
USD6/lot round turn; symbol-specific broker fees were not verified. A scope-only
change is excluded from the policy fingerprint and does not itself rebase plans;
already mismatched plans stay paused. Writing the preset does not activate it.

`ManualSLTP_1R_PlusCost_Trail_v2.set` is now demo-enabled WHEN LOADED:
DryRun=false, EnableManagement=true, AdoptExisting=true, TargetMode=1,
EnableTrailAfterTP1=true. It uses USD10 risk per position, estimated USD6/lot
round-turn commission, a USD1.50 spread overlay cap, two-quote confirmation,
0% partial closing, and 1.5 x closed ATR(14) on the chart timeframe.
TargetExtraCash is ignored in mode 1: this is cost-adjusted virtual TP1,
not the separate hard 1R + USD2 mode.

The same profile is `presets/MST2_RUNNER_DEMO_ENABLED.set`.
`MST2_RUNNER_PREVIEW.set` and the three symbol PREVIEW presets use the same
runner rules but keep DryRun=true and EnableManagement=false. The separate
`MST2_1R_PLUS_2USD_PREVIEW.set` retains hard mode 3 with trailing off.
All these current presets use cash spread-cap inputs; the obsolete point-cap
input is removed. Original files are retained in a verified preset-backup ZIP.

Use EA Properties > Inputs > Load to select the default SET. Writing the file
does not change the attached EA. Source-coded input defaults still start in
preview/hard-TP mode until a SET is loaded. A SET does not change chart timeframe:
M15 uses M15 ATR; attach to H4 for H4 ATR. Existing frozen plans with a different
policy pause rather than automatically migrating to runner mode; adoption does
not erase or reset those plans. No live position was changed by this preset edit.


Based on the supplied v2.00 cash-risk/TP1/trailing manager. Original code is
preserved verbatim as `supplied_v2.00.mq5.txt`. This is a separate tool, not an
overwrite of P1144985 ManualManager v1.32. **It does not place entries.**

## v2.02 target change

Default target is now **a hard broker TP = original monetary 1R + USD2 per
position**, with trailing disabled. The USD2 replaces the commission/spread
overlay; it is not multiplied by lots and is not guaranteed net profit after fees.
`InpTargetMode=3`, `InpTargetExtraCash=2.0`, `InpEnableTrailAfterTP1=false`.

The target uses OrderCalcProfit and the original frozen entry, volume and SL.
If monetary/cost calculation fails, the explicit existing-SL fallback produces
price-distance 1R only and logs that the extra cash is NOT included. Disable
InpUseExistingSLForTPFallback to block instead. Missing/invalid original SL
never produces a guessed target. No broker stop is widened to reach a budget.

`InpApplyOneRToExistingPlans=true` permits a target-only migration to the new
hard TP while retaining frozen original R and SL. This does not recalculate
initial protection or loosen an existing improved stop. Other target modes
remain available: 0 = hard price 1R, 1 = cost rules with 1R fallback, 2 = cost
rules only. Optional virtual-runner mode requires target mode 1 or 2.

An older build remains staged separately as:
`MQL5/Experts/current running EA/ManualSLTP_v202_HardTP/`
The canonical source and its current-running mirror now both contain v2.02.
The separately named ManualSLTP_v202_HardTP folder is an older staged snapshot
with a different source hash; it is not the current validated revision.
The latest observed attached manager initialized as v2.02 in virtual-runner mode.
Named PREVIEW presets remain disarmed; the default SET is demo-enabled only when loaded.

## Installation and use

Current source, headers, EX5 and preview presets are in:
`MQL5/Experts/current running EA/ManualSLTP_1R_PlusCost_Trail_v2/`

The current workspace mirror is `ea/current running EA/ManualSLTP_1R_PlusCost_Trail_v2/`.
The canonical editable source is this manual_trade_manager folder.

Refresh Navigator > Expert Advisors > current running EA. To evaluate it,
remove the existing manual manager first, then attach this one to a demo chart.
It uses the existing `MM131_LOCK_<login>` account lock. One manual manager per
account is allowed; multi-symbol operation is available from one chart with
InpOnlyCurrentSymbol=false. Calls are driven by the host chart's ticks.

Code defaults before loading a SET are **PREVIEW**: InpDryRun=true, InpEnableManagement=false.
No trade requests, plan writes, TP1 latches, or partial closes occur in preview.
The account-lock variable and status label are the only preview bookkeeping.
Preview does not simulate orders or calculate/display per-position risk.

Restricted to the configured login (default 1144985), USD **demo hedging**
accounts, and manual magic 0. Other magic-filter values are rejected. Defaults
exclude positions already open at attachment; adopting them requires
InpAdoptExisting=true. Persisted valid plans resume when management is enabled.

To evaluate management on demo, explicitly set InpDryRun=false and
InpEnableManagement=true. Validate commission, spread cap, risk, symbol, and
ATR chart timeframe first. No input is automatically armed by installation.
Preview SET files for BTCUSD, XAUUSD-VIP and EURUSD-VIP are in `presets/`;
load via EA Properties > Inputs > Load. They are templates, not broker-calibrated
or backtest-validated symbol configurations.

## Applied corrections to supplied v2.00

- Default manual-only scope and explicit preview/enable switches; no automatic
  takeover of automated positions. Existing v1.32 files and state are unchanged.
- Shares v1.32's account lock. The small MM131_Policy header is copied unchanged
  solely to reuse its checked lock-acquisition routine.
- Monetary SL/TP uses broker OrderCalcProfit in USD account currency, not a
  generic tick-value approximation. If math fails, no change is sent. Optional
  fallback still requires valid broker math; it is not a bypass of missing data.
- Initial price-loss budget defaults to the supplied **USD10**, not the older
  manager's ATR policy or the auto-entry EA's USD1/USD2 caps. Commissions and
  execution slippage are additional to that gross SL price-loss budget.
- SL rounds toward entry. The manager refuses to widen a cash-budget stop to
  satisfy broker clearance. Existing SL is preserved unless overwrite is enabled;
  even then it can only be tightened. A profitable existing SL is not treated as
  an invented original risk.
- **Fail-closed can mean unprotected.** Refusing to widen an SL past the USD10
  budget is correct for risk integrity, but it can leave a manual ticket with no
  broker SL at all. That is a distinct state, not a passively "handled" one. When
  a plan is skipped for a stop/budget/clearance reason and the ticket genuinely
  has `POSITION_SL <= 0.0`, the manager prints an `UNPROTECTED` line (throttled by
  `InpUnprotectedAlertSec`, default 60s) and appends `| UNPROTECTED:<count>` to
  the chart status label. Set `InpAlertUnprotectedSL=false` to silence it. The
  notice never fires for a ticket that already carries a stop.
- Entry, original volume, side, SL, cash R, TP1 and policy are frozen persistently
  before the first broker modification. Partial closes do not recalculate R or
  move TP1. Changed policy/entry, increased volume, or incomplete state pauses
  that plan rather than silently rebasing it.
- **Runner mode has a virtual TP1 and no broker TP.** The supplied hard TP at TP1
  could close the entire position before its confirmation/trailing branch ran.
  With trailing disabled, the target is instead a hard broker TP and partials
  are not supported. An existing TP requires explicit overwrite opt-in.
- TP1 needs consecutive *distinct managed-symbol quote timestamps*, not repeated
  host-chart ticks. Current bid confirms buys; current ask confirms sells.
  Millisecond timestamp ties are conservatively treated as one quote.
- Closed ATR is cached per managed symbol on the host chart's timeframe. An
  unavailable ATR uses the explicit fallback distance; invalid handles retry.
- Stops/freeze clearance, quote age, broker retcodes, per-position retries, and
  immediately re-read stop ownership/protection checks guard modification calls.
- Optional partial closing is hedging-only. A durable attempt marker prevents
  duplicate reduction after restart. Failed/ambiguous attempts are logged and
  are not automatically retried. A crash after its marker may omit the partial;
  this at-most-once attempt policy does not promise exactly-once execution.
- State keys use server fingerprint + login + stable position identifier.
  Frozen state is retained after closure; a periodic sweep deletes keys for
  positions that have been absent for two consecutive sweeps. This avoids
  deleting another position's state while bounding accumulation.

## Legacy cost-rule and optional runner semantics

In target modes 1 and 2, TP1 is computed from the actual initial SL price-loss R plus the configured
round-trip per-lot commission estimate and an optional capped spread overlay.
The supplied default commission estimate is 6 USD/lot round turn. Neither the
commission nor the spread cap was verified against the broker.
Including spread is a conservative extra overlay; it can double-count some
spread effects already reflected by executable entry/exit prices. TP1 is not a
guarantee of exactly net +1R after actual commissions, financing, and slippage.

**The spread overlay cap is denominated in account currency, not raw points.**
`InpMaxSpreadCashForTP` defaults to **1.50 USD** and replaces the earlier
`InpMaxSpreadPtsForTP=60` raw-point cap. A point-denominated cap was not
basket-comparable: 60 points meant 0.6 pips on a 5-digit FX pair but 0.60 USD on
a 2-digit gold contract. The cash cap applies equivalent friction to both.
`InpSymbolSpreadCapMap` accepts optional per-symbol overrides in the form
`"XAUUSD-VIP:2.50,BTCUSD:3.00"`; unlisted symbols fall back to the global cap.
**Magnitude change:** if you had tuned the old 60-point value, re-check it — the
new default is not numerically equivalent on any symbol.

Default partial percentage is 0. In optional virtual-runner mode the full position trails after TP1. This version
does not add a separate guaranteed breakeven floor. ATR trailing can initially
leave the SL below entry on a buy or above entry on a sell. A virtual TP1 does
not close the position; terminal disconnection leaves only the last broker SL,
and there is no broker TP in runner mode. Stop fills can differ from stop prices.

This version has an input-based enable switch and status label; it does not
inherit v1.32's preset-panel UI or its exact R-gap trailing policy.

## Verification and limits

MetaEditor: **0 errors, 0 warnings**, see compile.log.
Test-MST2Policy.ps1 executes the shared production arithmetic expressions in
.NET doubles: **12,534 checks passed** for tick rounding, cash-risk direction,
broker clearance boundaries, stop ratchets, duplicate-quote confirmation, and
cash-denominated spread-cap equivalence across differing tick economics.
This is an arithmetic harness, not an MQL5 runtime or order-execution test.
The v2.03 changes are fingerprint and housekeeping logic; they are not covered
by this harness, which exercises only the shared `MST2_Policy.mqh` arithmetic.

The new EX5 and sources are copied to a separate terminal staging folder and checked for byte identity.

Current-source native fixture validation is complete: **23/23 cases, 0 failed
assertions, 2,309,551 checks**, all on 100% real ticks. The results span two
run shards whose manager and policy-header hashes match this source.
[Current validation and evidence index](../../backtests/manual-manager-validation/CURRENT_VALIDATION.md).
The earlier 20-case core and 12-case scalper-context runs remain historical
evidence for their own frozen source revisions.
Covered: BUY/SELL initial protection and hard 1R + USD2 broker TP (verified
against the broker deal ledger), virtual TP1 latch, M5 and M15 trailing and
partial close, preview/disabled/foreign-magic/pre-existing exclusion, adoption,
account-lock and incompatible-mode rejection, calculation-failure fail-closed
and the 1R-only existing-SL fallback, stale-quote blocking, reinitialization
state retention, and 250 ms execution delay. Fixture entries exercise
management only; they are not entry signals and their P/L is not evidence of a
profitable strategy.

Not covered: live chart attachment, real broker execution, power-loss or
terminal-crash recovery, and any profitability or out-of-sample performance
test. **Multi-symbol scope is not backtest-verifiable.** The MT5 Strategy Tester
generates ticks only for the chart symbol; any other symbol returns a stale
placeholder tick, which the manager's `InpMaxQuoteAgeSec` guard correctly
refuses. `InpOnlyCurrentSymbol=false` therefore cannot be exercised in a
single-symbol tester run, and no case claims to validate it. On demo, still
verify partial minimum volume/rejection, policy mismatch, multi-symbol
operation, and state recovery before relying on it.

Reference behavior checked against
[PositionModify](https://www.mql5.com/en/docs/standardlibrary/tradeclasses/ctrade/ctradepositionmodify)
and [PositionClosePartial](https://www.mql5.com/en/docs/standardlibrary/tradeclasses/ctrade/ctradepositionclosepartial):
the CTrade boolean alone does not prove server execution; retcodes are checked.
