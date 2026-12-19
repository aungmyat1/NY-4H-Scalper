# Recorded A/B run ? ab_run7

Metrics exported read-only from the local `ab_runs` catalog. The original report
paths no longer exist. Their recorded SHA-256 values are retained in
[RECORDED_RESULTS.json](RECORDED_RESULTS.json), but the reports cannot currently
be independently re-parsed. Current source/binary files are not proof of which
bytes produced this earlier run.

| Arm | Trades | Recorded net USD | Recovery factor |
|---|---:|---:|---:|
| BASELINE | 5 | 34.62 | 0.365 |
| VAR_A_NO_TRAIL | 7 | -48.07 | -0.273 |
| VAR_B_TRAIL | 7 | -12.27 | -0.087 |

The baseline has the strongest recorded result in this small diagnostic sample.
This is not an untouched holdout or proof of live profitability. Different trade
counts also limit a simple like-for-like exit comparison. The external ladder
remains disabled by default; this documentation/export changes no trading flags.

The INI files are preserved here, and the input signal/state snapshot is retained
under `backtests/ab-snapshots/ab_run7`. Recover the original native reports or run
a separately frozen reproducible experiment before treating these catalog
numbers as independently verified evidence.
