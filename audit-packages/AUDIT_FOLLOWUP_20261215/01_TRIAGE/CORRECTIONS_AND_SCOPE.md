# Corrections and audit scope

1. P12 multi-day runs contain52 fills:17+10+16+9. There are53 NY4H fills only after adding the separate legacy December11 fill. Including Pivot and BTC Bias gives55 total saved fills. The legacy cohort has3 fills, not4.
2. The locked P12 reference is00:00?04:00 NY, entries04:00?16:00. The08:00?12:00 noon-range UpgradeEngine/RULEBOOK V2 is a separately labelled variant. Do not switch P12 to noon or treat that rulebook as its executed specification.
3. The executed multi-day source is NY4H_P12_ExecutionTelemetry.mq5 with FillBacktestControls.mqh, FillSessionMath.mqh, FillTelemetry.mqh and NY4H_P12_Rules.mqh, bundled in batch03 from the exact run/source directory. NY4H_P12_Research.mq5 alone is the earlier derivative and does not contain the multi-day envelope.
4. BTC Bias's legacy code admits neutral via htfBias<=0 for shorts (>=0 for longs). Its EMA slope check exists. Neutral admission is a design option; do not call it the cause of the recorded loss without checking that trade's actual context. A stop-out alone does not establish a false breakout.
5. Keep BTC changes isolated: strict bias first; then a separately labelled stop change; then separately test follow-through. Changing stop and follow-through together confounds attribution.
6. Establish equal percentage-risk baselines for Pivot/BTC/BackBurner before comparing their new rule variants. Preserve fixed0.1-lot legacy diagnostics as historical evidence.
7. Review only. No new EA changes, backtests or database updates were performed for these batches. Proposed rule profiles are not executed rules. This attachment's metadata-only review is not a completed code audit.

Upload batch01 then02 then03. Their archives omit Plotly. Exact paths are retained to distinguish sources and cohorts.
