Current update:1.02 implements owner-clarified wick breakout + re-entry, M5 close strictly inside (same candle allowed), positive tick SL and2R. The following is the historical1.00 review, not current failure status.

# Historical validation of supplied version1.00

Update: owner authorized version1.01 strict-interior confirmation and minimum one-tick stop; these two mismatches are now corrected. Other findings below remain historical review context. No new backtest.

# Validation against owner-supplied visual-sequence specification

Result: PARTIAL ALIGNMENT; not fully validated. This is code-to-written-spec review, not independent video verification or backtest validation. No EA logic or database rules changed.

| Stage | Result | Exact comparison |
|---|---|---|
| First completed4H range | Conditional match | Code constructs00:00-04:00 NY from four closed H1 bars. Matches if this is the intended first session candle. The date caption alone does not establish midnight anchoring. Broker H4 candle boundaries need not equal NY midnight. |
| Range completion | Match for whole-hour aligned broker shifts | Only four completed H1 bars inside the range window lock it. Manual server-to-NY shift-7 is winter-specific, not automatic NY DST conversion. |
| Breakout trigger | More restrictive than written visual spec | Code requires M5 CLOSE outside. Visual text says push/pierce outside and does not explicitly require an outside close. Wick-only sweeps are rejected by this code. |
| Subsequent reclaim | MISMATCH | Code upper-break close<=high or lower-break close>=low checks only one boundary. Written spec requires a later close inside BOTH boundaries. A candle crossing the entire range can incorrectly confirm under current code. Boundary equality policy is not specified by the visual description. |
| Breakout extreme | Partial match | Tracked extreme includes subsequent armed bars and confirmation wick. Visual description does not establish whether confirmation wick is part of the stop reference. |
| Protective stop | MISMATCH in default preset | Default buffer is disabled, so SL is AT the tracked extreme, not strictly beyond it. Optional ATR/spread buffer changes this. Tick rounding and final requested-volume risk verification also need separate engineering review. |
| Target | Match in planned price calculation | Target distance=2x entry-to-original-stop distance. Actual executable fills, costs and slippage can change realized R. No replacement backtest exists. |
| Same-day setup validity | Partial match | Day reset clears armed state, but the hard cutoff is16:00 NY, not an established midnight/day-end from the supplied visual text. Code also skips weekends, which the description does not require. |
| End-of-day exit | Project addition/ambiguous | Visual text explicitly says no new entries; it does not unambiguously require forced closure of existing positions. Code closes matching positions at16:00 NY. Tick gaps across midnight can defer closure. |
| Risk/admission controls | Additional project rules |0.25% equity risk, spread/SL cap15%, max3 counted fills, initial-balance2% equity halt, no H1 regime filter, winner halt disabled. These are not established by the visual sequence. |

## Minimum alignment decisions before implementation

1. Confirm whether trigger is wick penetration or an outside close. Keep the existing close-outside rule labelled as a chosen interpretation until resolved.
2. Confirmation must check low<=close<=high (or strict low<close<high if equality is explicitly excluded). Do not silently choose equality from the visual.
3. Make stop strictly beyond the tracked extreme with an explicit positive tick/spread/volatility buffer, then recalculate sizing and2R from the final aligned SL. Preserve risk cap and reject incompatible minimum volume.
4. Specify first session window and session end explicitly:00:00-04:00 and16:00 are current project choices; the supplied date/end-of-day captions alone do not verify those exact times.
5. Specify whether cutoff only blocks new entries or also closes positions; keep weekend suppression and other project controls separately documented.

Do not label the replacement as an exact implementation of the visual strategy until these points are resolved. The existing historical sample is illustrative only and remains not a new execution/backtest result.
