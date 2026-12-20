# Manual trade manager validation

This folder contains isolated native MT5 Strategy Tester fixture tests of the
manual manager. Fixture entries exercise management; they are not trade signals
and their P/L is not evidence of a profitable strategy.

The current source's complete result is [23/23 cases, zero failures](CURRENT_VALIDATION.md),
with 2,309,551 checks. It combines successful results from two resumed runs;
both frozen manager/policy source hashes match the current canonical files.

Historical complete suites remain expanded:
[20261219T163142088541Z](20261219T163142088541Z/README.md) (earlier core, 20 cases) and
[20261219T171626670808Z](20261219T171626670808Z/README.md) (earlier scalper context, 12 cases).
Their results apply to their own source snapshots, not automatically to newer revisions.
Nine other pilot/intermediate runs, including failed attempts, are preserved in
[the verified archive](archives/README.md).

The scalper suite runs the same manager on the symbols and M5 timeframe the
Scalp_AutoEntry scalper trades (EURUSD-VIP, XAUUSD-VIP, BTCUSD). The manager is
manual-magic-0 only, so it does not manage the scalper's magic-1144985 positions;
the fixtures stand in for manual positions on those symbols.

The historical suites include the earlier v2.01 and v2.02 snapshots. The current
23-case suite contains only the current v2.02 revision. Production source is included by the wrapper without changing
its entry, stop, target, or trailing functions. Tester-only hooks inject calculation
errors and stale quotes. The wrapper refuses to run outside Strategy Tester.

**Multi-symbol scope is not backtest-verifiable.** The MT5 Strategy Tester
generates ticks only for the chart symbol; any other symbol returns a stale
placeholder tick, which the manager's `InpMaxQuoteAgeSec` guard correctly
refuses. `InpOnlyCurrentSymbol=false` therefore cannot be exercised in a
single-symbol tester run, and no case claims to validate it. Verify multi-symbol
operation on demo instead.

The `v201` variant has been retired. The `ea/current running EA` mirror is now a
synced copy of the canonical `manual_trade_manager` source (both report
`#property version "2.02"`), so a separate `v201` variant would have been a
duplicate of `v202` under a misleading name. The suite is now 22 cases, all `v202`.

Start a new suite from the project root:

```powershell
python tools/validate_manual_manager.py            # core suite
python tools/validate_manual_manager.py --scalper  # scalper-context suite
python tools/validate_manual_manager.py --only a,b  # subset by case-name substring
```

The runner warms each distinct symbol/timeframe once before its cases, because a
cold portable runtime can otherwise report 0 ticks on a symbol's first run.

The runner enforces a completion gate: if fewer case directories are produced than
the manifest expects (an MT5 self-update exit, a crash, or a timeout), it writes
`COMPLETION.json`, prints the missing cases, and exits non-zero with a ready-made
`--only` resume command. A partial suite is never reported as complete.

If MT5 self-update interrupts a reused runtime before a case produces its summary,
retain those artifacts and resume the missing cases in fresh per-case runtimes:

```powershell
python tools/validate_manual_manager.py --only <missing,case,names>
python tools/consolidate_manual_validation.py backtests/manual-manager-validation/<shard-a> backtests/manual-manager-validation/<shard-b>
```

`consolidate_manual_validation.py` selects only successful per-case results,
requires every manifest case exactly once, and refuses to publish a partial
index. It rewrites `CURRENT_VALIDATION.md` and `CURRENT_VALIDATION.json`.

The case runtime contains private copied account configuration outside the project.
Those files are never exported to the backtest evidence or version control.
The running terminal, installed EA binaries, and real-time chart configuration
are not replaced, attached, or restarted by these tests.
