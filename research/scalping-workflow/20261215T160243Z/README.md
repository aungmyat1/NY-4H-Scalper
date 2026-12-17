# Source-based scalping research package

Open RESEARCH_DASHBOARD.html. The source register, four-column candidate profiles, workflow and actual new native MT5 results are kept together. Source summaries are original notes, not copies of copyrighted lessons.

## Results

| Experiment | Capital | Trades | Net USD | PF | Equity DD |
|---|---:|---:|---:|---:|---|
| EXP-RESOURCE-NY4H102-01 | 100 | 0 | +0.00 | N/A | 0.00 (0.00%) |
| EXP-RESOURCE-NY4H102-01 | 10000 | 24 | -61.77 | 0.84 | 200.92 (2.01%) |
| EXP-RESOURCE-PIVOT-BOUNCE-01 | 10000 | 2 | -49.68 | 0.00 | 72.03 (0.72%) |
| EXP-RESOURCE-PIVOT-RETEST-01 | 10000 | 4 | -33.38 | 0.31 | 56.28 (0.56%) |

## Interpretation and boundaries

The educational resources provide concepts and examples, not raw broker tick archives. New backtests use privately cached VTMarkets-Demo BTCUSD real ticks. Native reports, actual presets/configs, frozen source, compile logs and journals accompany each run. Authentication caches and terminal executables are excluded.

NY4H is the owner-defined1.02 wick/reclaim strategy with a declared tester-only filling-policy adapter and measurement hooks. It is not claimed identical to the original video or S06 close-outside interpretation. Source-selected filling is an execution adaptation, not a hidden fallback lot. Its equity halt is anchored to initial attach balance, not day-start equity. The exact preset is preserved.

The two floor-pivot EAs are new project-defined interpretations. Numeric slope/ATR, timing, retest expiry, buffers, risk and holding caps are declared assumptions. No claim of reproducing the publishers' exact results is made. The current legacy Pivot EA/database entry remains unchanged.

The USD100 NY track has no fills: PF and execution excursions are undefined. Confirmed-but-unrequested events are unclassified; the current measurement wrapper does not prove every rejection's exact cause. RESULT retcodes apply to requests; retcodes on earlier observation stages may refer to a prior request. Native stop exits include possible gaps/slippage, not a guaranteed-1R loss.

MAE/MFE use actual observed liquidation-side ticks and original price risk; linked net R includes attributed deal costs. Missing/failed profit calculation would leave cash risk unavailable. The assembler checks each accepted initial risk against its matching request budget and reconciles trade count/net P/L with native reports. Closed-trade metrics do not validate partial-fill or every broker-error path.

No optimization or configured execution delay was applied. Native zero commission/swap results are not evidence that live costs are zero. These dates were already used in development, so there is no unseen holdout here. No strategy is automatically promoted based on this small sample.

market_data contains historical M5 bid OHLC plus derived H1/H4 and previous native broker-D1 pivot inputs. It is a chart/signal-audit dataset, not a replacement for raw real ticks, historical contract specifications or an exchange volume feed. Exact tick reproduction requires the broker data archive. The final historical bar reflects the final available test tick.

Camarilla and equity5minute ORB remain explicitly unimplemented/unbacktested: the former needs a frozen rule specification, the latter needs suitable equity/volume/VWAP data. Vendor/source-site performance claims are separated in publisher_claims_NOT_VERIFIED.json, never mixed into our metrics. Historical P12/legacy results remain reference cohorts only.

The bounce preflight had two compiler shadowing warnings, archived under compile-attempt1. Variables were renamed before its first run; executed builds compiled0errors/0warnings. No tuning followed those results.

## Files and reproduction

- sources.json:19 source assessments and direct URLs.
- candidate_profiles.json:entry window, trigger, confirmation, management, assumptions and status.
- WORKFLOW.md:eight-stage evidence process.
- results.csv / results.json:actual new run summaries.
- trades.csv:accepted position lifecycles and excursions.
- backtests and pivot-backtests:native evidence and frozen code.
- market_data:real historical price context and daily-pivot inputs.
- scalping_research.db:separate research registry; active database unchanged.

Reproduce new timestamped work with tools/run_resource_ny4h.py and its --pivot bounce/retest modes after selecting a NEW workflow root. Do not overwrite sealed run directories. This runner requires installed MT5, private demo configuration and broker historical cache. It never attaches the research EA to a live/demo chart. tools/assemble_scalping_research.py rebuilds the review summary.

SHA256SUMS.txt covers package files. All source access assessments were made2026-12-15.
