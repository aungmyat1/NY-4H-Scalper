# Visual baseline replay check — 2026-12-20

The supplied explanation is directionally correct: this is a single baseline
management replay, not a test that establishes the scanner's entry edge. However,
its effective parameters and current runtime status need correction.

## Verified configuration

Read-only inspection of `VIS_vis1/vis.ini`, `vis_baseline.set`, native tester
journals, the replay CSV, and current EA source established:

- EA: Scalp_AutoEntry_100USD_EA, magic 1144985; external ladder false.
- Internal path: ManageOpenPositions1R().
- Host symbol/timeframe: XAUUSD-VIP M5; model 4; visual mode enabled.
- Requested interval: 2026-12-17 00:00 to 2026-12-19 00:00, end exclusive.
- Deposit USD10,000; requested leverage 1:100; zero configured execution delay.
- Partial enabled as a capability but InpUsePartialAt1R=false, so no 50% partial.
- AutoSymbolProfile=true, ClearTpOnTrailArm=false, SymbolFilter blank.
- Visual EX5 SHA-256 matches the current workspace binary.

## Correct effective management values

| Symbol class | BE buffer with current defaults | ATR trailing multiple |
|---|---:|---:|
| Gold | at least 20 symbol points | at least 1.50 x closed M5 ATR |
| Crypto | at least 100 points | at least 1.60 x closed M5 ATR |
| FX | at least 8 points | at least 1.25 x closed M5 ATR |

The raw input values 5 BE points and 1.25 ATR do not override those class floors
while AutoSymbolProfile is enabled. Broker-clearance handling can further adjust
the requested stop. The minimum trailing improvement is the maximum of 0.25 ATR,
5 trade ticks, and the class-adjusted point step (20 points for gold).

Source references: current-running EA lines 420–430, 442–457, 1438–1464.
The scanner SL can be normalized or widened by entry placement; only the
management path leaves the resulting initial SL alone below +1R.

ClearTpOnTrailArm=false also means an existing scanner TP is retained. Keeping
100% volume does not imply an uncapped runner; a broker TP can still close it.

## Baseline implementation issues

1. **The latch does not bypass the +1R gate.** At lines 594–597 an unconditional
   continue skips all later management when current favorable movement drops
   below original R. This occurs even after trailArmed was latched. The text's
   implication of continuous post-latch trailing through a pullback is therefore
   inaccurate. A corrected implementation should be tested as a separately frozen
   baseline revision, not silently substituted into an existing A/B result.
2. **A BE log is not broker confirmation.** Lines 668–676 set beDone on a true
   CTrade.PositionModify result without validating the server retcode/readback.
   That boolean alone checks request structures; it does not guarantee execution.
   Visual assertions should inspect the actual position SL and server retcode.
   [MQL5 PositionModify documentation](https://www.mql5.com/en/docs/standardlibrary/tradeclasses/ctrade/ctradepositionmodify).

No EA code was changed by this check.

## Replay scope and interpretation

The current shared replay CSV has 52 rows: 48 XAUUSD-VIP, 1 GBPUSD-VIP, and
3 BTCUSD. Of these, **50 timestamps fall inside the configured interval**:
48 gold, 1 GBPUSD, 1 BTCUSD. Two BTCUSD rows on December 19 are after the
configured exclusive end. Status/score/exposure/risk gates can further reject rows.

The symbol filter is blank, so an XAUUSD host chart does not make this a
gold-only EA replay. Every included symbol needs usable price/history data.
Input rows are fixed; actual executed entries and fills are not fixed. Account
equity, concurrent exposure, guard rejections, market entry prices, stop
adjustments, and exit timing can change the executed trade set across arms.
Replay P/L therefore reflects this whole constrained pipeline, not management
in isolation. A strict exit-only comparison would freeze the same entry tickets,
times, prices, volumes, and initial risk for each arm as a separate experiment.

## Current visual-run status

The latest completed visual log at 02:53:31 explicitly reports **0 ticks,
0 bars**, final balance USD10,000, and OnTester=-1000000000. There was no valid
management replay or performance result. The visual window was later closed;
no visual terminal/tester process was running at inspection.

2026 HCC files now exist in the runtime for gold and BTC, but they are smaller
than the current live files; GBPUSD's 2026 HCC is still absent. The copy job
is still on the first XAUUSD file. Read attempts against all three live HCC
files returned PermissionError, and its Robocopy command has no bounded retry
options. Consequently, 'copying in the background' must not be treated as a
completed history repair. Existing December tick-cache filenames alone also
do not prove coverage of the requested dates.

Use a completed accessible history snapshot or let the isolated terminal
download/synchronize its own history. Do not restart or alter the user's active
terminal merely to release its history files. Before another arm is accepted,
require nonzero bars and ticks, verified date coverage for every included symbol,
the same replay hash and reset state, and retained reports/source/preset hashes.

No additional visual arms were launched, no running copy process was terminated,
and no shared replay file or trading setting was changed during this inspection.
