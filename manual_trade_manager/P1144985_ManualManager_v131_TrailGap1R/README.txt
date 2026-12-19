P1144985 Manual Manager v1.310 — packaged copy

FILES
- P1144985_ManualManager_v131_TrailGap1R.ex5: compiled MT5 expert advisor.
- P1144985_ManualManager_v131_TrailGap1R.mq5: source.
- MM131_Policy.mqh: policy/math include required to compile the source.
- *_demo.set: only positions opened after attachment are enrolled.
- *_adopt_existing.set: enrolls already-open positions; if they lack an SL it tries to add
  the configured initial ATR stop immediately.

INSTALL
Copy the EA source, EX5, and MM131_Policy.mqh into a single folder below MQL5\Experts,
preserving their filenames. In MT5 Navigator, refresh Expert Advisors or restart MT5.
Attach to one chart, open Inputs > Load, and select the desired .set. Allow Algo Trading
and EA live trading if prompted. Verify the Experts log reports the expected login/scope.

LOGIC (v1.310)
1. Scope is all symbols when InpManageAllSymbols=true. In this package the allowed login is
   1144985, and only un-magic-ed manual positions (POSITION_MAGIC=0) are managed.
   Positions opened by EAs with nonzero magic numbers are excluded.
2. On enrollment, the manager freezes the initial stop distance as 1R. If the position has
   no SL and InpAutoApplyInitialSL=true, it places an initial stop at 2 x closed M15 ATR(14).
   Stop distance is converted to cash risk for the live volume; the configured 2% equity cap
   is advisory and warns only. It does not resize or reject a manual entry.
3. At +1R favorable movement, stage 1 moves SL to entry plus a measured spread/tick cost
   buffer (bounded by 25% of R).
4. At +1R, trailing arms. The stop follows the best observed price with a 1R gap, updating
   only when it improves by at least 0.25R. This is a peak-anchored ratchet; it never loosens.
5. Broker TP is disabled by default (InpFinalTpR=0). An existing TP is preserved; the EA
   does not enter trades, close positions, resize volume, or partially close.
6. Spread guard skips a new stop move when spread exceeds 15% of R. Stop changes are broker
   confirmed, retry interval is 3 seconds, deviation is 80 points.

IMPORTANT PRESET DIFFERENCE
Both presets have InpAutoApplyInitialSL=true and InpSlAtrMult=2.0, so newly enrolled trades
without a stop should receive an initial stop 2 x closed M15 ATR(14), if ATR data is available
and the broker accepts the stop distance. The demo preset has InpManageExistingPositions=false:
positions already open at startup are recorded and intentionally left unmanaged; only later
manual entries are enrolled. Use adopt_existing only when you explicitly want existing eligible
manual positions enrolled. For those trades, an absent SL may be added immediately. Existing
saved plans are resumed. Stop placement can still fail or retry if data is unavailable or the
broker's stop/freeze constraints reject it; inspect Experts/Journal for UNPROTECTED or retry
messages and verify an actual SL in the Trade tab.

MULTI-SYMBOL NOTE
The code supports all symbols and does not filter to only the 7-symbol basket. It will manage
every eligible manual (magic 0) position on the allowed account. If strict 7-symbol-only scope
is required, source modification is needed before using it. InpTargetSymbol is not a filter
when InpManageAllSymbols=true.

LIMITS
The % risk cap is advisory, not a hard risk control. The EA assumes a meaningful initial SL
distance; an existing SL is used as the frozen R. Test on demo and inspect Experts/Journal logs.
This package is copied from the installed terminal build dated 2026-12-13; it is not a new
compile. The workspace copy has not been compiled or attached during this packaging step.

ADDED ALTERNATIVE PRESET
P1144985_ManualManager_v131_TrailGap1R_ATR_R_TP_adopt.set uses the existing v1.310 logic:
2 x M15 ATR initial SL, existing-position adoption, breakeven at +1R, trailing from +1.5R
with a 1R peak gap and 0.25R ratchet step, and a broker TP at +2R. This is an R-based TP,
not a swing-high/low TP. Loading with InpManageExistingPositions=true can modify eligible
currently open magic-0 positions; review first. v1.310 has no swing inputs, so actual swing
SL/TP requires a code upgrade and compile. This alternative preset has not been loaded or
validated on the live terminal.
