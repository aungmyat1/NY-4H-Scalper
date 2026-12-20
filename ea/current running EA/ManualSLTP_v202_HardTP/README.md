# Current workspace alignment

The active wrapper is v3.01, retaining the newer cost-aware TP extension, multi-symbol support and validated legacy-plan cutover. Workspace defaults and all SET files remain disarmed preview; no terminal-file copy or chart reload was performed by this alignment. The common profile is shared with AutoEntry. The newer core has a 19-check native record; the older v2.x notes below are historical. See the master specification for exact migration rules and coverage.

# ManualSLTP workspace alias ? unified v3.01

The MQ5/EX5 here now use the single [TM100 core](../../TradeMgmt_Core.mqh), exactly as the canonical manual wrapper and AutoEntry EA. The historical folder name does not select a separate hard-TP or partial-close policy. All current SET files are disarmed preview and use virtual +1R, BE+buffer, 100%-volume trailing, and a separate hard TP above +1R. The source includes the canonical core; keep the workspace layout when compiling, or install the compiled EX5.

[Unified specification](../../Scalp_AutoEntry_100USD/SIGNAL_BUS.md) ? [Manual wrapper notes](../../../manual_trade_manager/ManualSLTP_1R_PlusCost_Trail_v2/README.md)

No terminal deployment or live chart change was performed. The notes below describe earlier versions only.

## Historical reference

# ManualSLTP cash-risk manager — reviewed v2.01

This is an earlier staged v2.02 snapshot. Its source hash differs from the current
canonical/current-running revision; current 22-case claims must not be applied to
this snapshot. See [current validation](../../../backtests/manual-manager-validation/CURRENT_VALIDATION.md).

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

The new build is staged separately as:
`MQL5/Experts/current running EA/ManualSLTP_v202_HardTP/`
The currently attached v2.01 EX5 and its presets have not been overwritten.
No open position TP has been changed by preparing these files. Remove the old
manager before attaching this staged build. All supplied presets remain preview.

## Installation and use

New source, headers, EX5 and preview presets are staged in:
`MQL5/Experts/current running EA/ManualSLTP_v202_HardTP/`

An organized workspace copy is in `ea/current running EA/ManualSLTP_v202_HardTP/`.
The canonical editable source is this manual_trade_manager folder.

Refresh Navigator > Expert Advisors > current running EA. To evaluate it,
remove the existing manual manager first, then attach this one to a demo chart.
It uses the existing `MM131_LOCK_<login>` account lock. One manual manager per
account is allowed; multi-symbol operation is available from one chart with
InpOnlyCurrentSymbol=false. Calls are driven by the host chart's ticks.

Default state is **PREVIEW**: InpDryRun=true, InpEnableManagement=false.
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
  Frozen state is retained after closure and is not automatically deleted. This
  avoids deleting another position's state but means old keys accumulate.

## Legacy cost-rule and optional runner semantics

In target modes 1 and 2, TP1 is computed from the actual initial SL price-loss R plus the configured
round-trip per-lot commission estimate and an optional capped spread overlay.
The supplied default commission estimate is 6 USD/lot round turn and the spread
overlay cap is 60 symbol points. Neither value was verified against the broker.
Including spread is a conservative extra overlay; it can double-count some
spread effects already reflected by executable entry/exit prices. TP1 is not a
guarantee of exactly net +1R after actual commissions, financing, and slippage.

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
.NET doubles: **12,522 checks passed** for tick rounding, cash-risk direction,
broker clearance boundaries, stop ratchets, and duplicate-quote confirmation.
This is an arithmetic harness, not an MQL5 runtime or order-execution test.

The new EX5 and sources are copied to a separate terminal staging folder and checked for byte identity.

Native Strategy Tester fixture validation is complete: **20/20 cases, 0 failed
assertions**, all on 100% real ticks. Evidence, frozen source hashes and the
reproduction command are in
[backtests/manual-manager-validation/20261219T163142088541Z](../../../backtests/manual-manager-validation/20261219T163142088541Z/README.md).
Covered: BUY/SELL initial protection and hard 1R + USD2 broker TP (verified
against the broker deal ledger), virtual TP1 latch, M5 trailing and partial
close, preview/disabled/foreign-magic/pre-existing exclusion, adoption,
account-lock and incompatible-mode rejection, calculation-failure fail-closed
and the 1R-only existing-SL fallback, stale-quote blocking, reinitialization
state retention, and 250 ms execution delay. Fixture entries exercise
management only; they are not entry signals and their P/L is not evidence of a
profitable strategy.

Not covered: live chart attachment, real broker execution, power-loss or
terminal-crash recovery, and any profitability or out-of-sample performance
test. On demo, still verify partial minimum volume/rejection, policy mismatch,
and state recovery before relying on it.

Reference behavior checked against
[PositionModify](https://www.mql5.com/en/docs/standardlibrary/tradeclasses/ctrade/ctradepositionmodify)
and [PositionClosePartial](https://www.mql5.com/en/docs/standardlibrary/tradeclasses/ctrade/ctradepositionclosepartial):
the CTrade boolean alone does not prove server execution; retcodes are checked.
