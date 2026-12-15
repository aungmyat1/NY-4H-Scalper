# Tester-only first net winner profile

This profile keeps valid strategy entry conditions and stops fresh entries after
the first fully closed position with positive net P/L. It does not guarantee a
trade, a winner or a profitable session. Existing baseline packages are preserved.

## Conditions

- `InpBTEnable=true` and `MQL_TESTER` are both required. Live/demo behavior is
  unchanged by the new controls. Both new settings default to disabled.
- `InpBTStopAfterFirstNetWin=true`: block further entries once a matching position
  is fully closed and its summed deal profit, commission, swap and fee are positive.
  A profitable partial exit while the position remains open does not count.
- Only position lifecycles opened within the configured window, on the symbol and
  strategy magic, are candidates. Their linked closing deals are included even if
  their closing magic differs. Later/unlinked account-level charges cannot be
  attributed by this rule; it uses costs already booked to that position ID.
- `InpBTEquityLossHaltPct=2`: latch an entry halt when account equity is at or below
  98% of initial tester equity. This includes floating loss and does not reset if
  equity recovers. It is measured from initial equity, not the highest equity.
- The first condition reached latches the halt until EA reinitialization. This
  profile is for one configured session, not an automatically resetting daily rule.
- Pending entries are cancelled after a halt. Existing positions continue native
  management and retain stops/targets; common session-end closure still applies.
  Cancellation and closing requests remain subject to execution outcomes.

## Examples

1. A fully closed trade books $1.20 profit and $0.30 total linked costs: net
   +$0.90. Stop fresh entries even if another valid setup appears.
2. A half-position books +$1 while the remainder is open: continue position
   management. If the whole lifecycle eventually nets -$0.20, it is not a winner.
3. First trade -$1, second trade +$0.60: stop after the second trade, but session
   net is still -$0.40. First net winning trade does not mean net winning session.
4. USD100 account touches USD98 equity: no further entries for this run, even if
   the open position subsequently recovers. The halt itself does not close it.
5. BackBurner has no qualifying H1 context: no trade and no invented winner.

## Risk limitation

The diagnostic profile retains fixed 0.1 lot for compatibility with prior tests.
This bypasses percentage sizing. A 2% entry halt is NOT a guaranteed 2% maximum
loss: one open trade can pass through the threshold and lose much more. Do not
interpret the profile as enforcing a pre-trade monetary risk budget. Broker-valid
risk-based sizing and cost calculations remain a separate prerequisite for that.

## Four strategy profiles

All use BTCUSD M5, 2026.12.11-2026.12.12 broker date boundaries, USD100, requested
1:500, real ticks, entry window 15:00-23:00 broker (08:00-16:00 NY under the
configured winter assumption), and common cutoff closure. Pivot uses its previously
tested native market-entry mode and original 15% spread/stop cap. NY4H, BTC Bias
and BackBurner retain baseline entry rules. Native additional entry limits remain.

`python tools/run_first_net_win.py` prepares fresh sources/binaries/presets and
executes serial tests in the existing isolated portable diagnostic terminal.
It also runs a separately labelled NY4H check with the equity halt disabled to
exercise the winner gate independently. That fifth run is verification, not a
different strategy candidate. Result pointer: `backtests/FIRST_NET_WIN_LATEST.txt`.
