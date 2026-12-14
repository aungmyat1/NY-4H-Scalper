# NY4H short diagnostic result
Executed 2026-12-15 Asia/Rangoon. Historical period: 2026.12.11 00:00 to 2026.12.12 00:00 broker time. VTMarkets-Demo, MT5/tester build 6410, BTCUSD M5, local agent, nonvisual. Original terminal was not stopped. Automated trading was disabled in the isolated terminal; orders below are historical tester simulations.

## Completed run
- USD100 initial deposit; actual tester leverage 1:500; fixed 0.1 lot.
- MT5 reports 100% real ticks, 651,328 ticks and 288 bars. This is the tester's data-quality report, not independent tick verification.
- One buy at 17:25 broker (10:25 NY under the configured -7 shift), price 46247.33, SL 45644.41, TP 47453.17.
- Closed at the tester session cutoff, 23:00 broker (16:00 NY), price 46513.33. Neither SL nor TP caused this exit.
- Net profit USD26.60; final balance USD126.60. Reported commission and swap both zero.
- Maximum equity drawdown USD56.06 (31.43%); absolute equity drawdown USD12.11. Balance drawdown zero because there was only one closed, profitable trade.
- Range locked at 11:05 broker with 48 bars: high 46948.08, low 46198.28. No order rejection appears for the completed trade. Visual range validation was not performed.

## Reliability limits
Fixed volume overrides the 0.25% risk input. Entry-to-stop distance implies approximately USD60.29 loss at 0.1 lot under the tester's contract arithmetic, before adverse execution: about 60% of the starting deposit. The high drawdown and single observation do not support a profitability or robustness claim.

The post-test, read-only broker probe reports raw tick size 0.01 (different from the prior recorded zero), tick value zero and contract size 1. It returns success but zero profit for a price move of 1.00 at 0.1 lot; OrderCalcMargin fails with error 4758 for both directions. Those calculations are not validated monetary evidence. The tester deal arithmetic is internally consistent: (46513.33 - 46247.33) * 0.1 = USD26.60. This does not establish reliable current broker calculations or historical specification parity. No old raw observations were replaced and no research run was admitted.

The manual -7 timezone shift and 08:00-16:00 NY opportunity window remain provisional. Commissions, execution realism and historical symbol specifications need verification beyond this diagnostic.

## Attempts and configuration repair
An initial command-line launch failed to parse a config path containing spaces; it did not run a test. A space-free config launch then produced zero ticks/bars while the missing 2026 history was downloaded, and applied leverage 1:100 because the old INI used Leverage=500. Its result is excluded. Both journals were retained as attempt1 evidence.

After history synchronization and correcting leverage to Leverage=1:500, the completed run produced the results above. The report uses a relative path as required by MT5. `tester-effective.ini` records the actual config; `inputs.set` matches actual journal/report inputs. The original EA and compiled binary were unchanged. The read-only probe omitted its inputs dialog for unattended startup. The separate instance shut itself down after the test/probe.

## Evidence
- NY4H_short_report.htm and accompanying PNG files: native MT5 report.
- agent-journal.log: both tester attempts, actual input values, range locks and deals.
- tester-journal.log: model/date setup and completion.
- broker-probe.log: exact read-only calculations and raw metrics.
- terminal-journal-redacted.log: startup, history synchronization and shutdown; account/IP redacted.
- result.json and SHA256SUMS.txt: structured diagnostic summary and evidence hashes.

MT5 configuration reference: https://www.metatrader5.com/en/terminal/help/start_advanced/start
