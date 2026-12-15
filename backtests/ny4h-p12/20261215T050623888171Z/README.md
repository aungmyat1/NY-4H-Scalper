# NY4H priorities1/2 experiment

Two switches: closed-H1 regime gate and buffered sweep stop. Four matched arms:
control, regime_only, buffer_only, combined. The known December11 comparison is
complete; see runs/20261215T051000372952Z/RESULTS.md. No external benchmark is used.
Source/2R target/00:00-04:00 range/cutoff rules are preserved across all arms.
EA/check compile cleanly;16 helper checks passed. All risk-sized USD100 tests
placed zero orders. Gate behavior was observed; profitability/stop-fill quality
were not established. Risk is0.25%, with minimum-lot overshoot rejected.
The dormant0.01 fixed-volume field is not a fallback. No actual0.1-lot trading.
Protocol: ../../../ea/experiments/NY4H_P12_PROTOCOL.md.
