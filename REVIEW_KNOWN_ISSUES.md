# Known issues for independent review
Recorded: 2026-12-14

A prior readiness report describes all packages as prepared. Independent checking
found these unresolved issues; do not accept that report as runtime validation.

1. Four draft run manifests fail research.add_run with "Invalid tick_size".
   They retain broker-reported zero. Preserve raw observations separately from
   verified effective model values; do not invent an observed tick specification.
2. NY4H auto mode computes broker offset from TimeCurrent()-TimeGMT().
   MQL5 documents TimeGMT equals simulated server time during testing.
   This does not establish historical broker UTC offset. Current comparison
   preset uses manual mode1 and shift-7 for the selected winter date.
3. Prior "100 points on0.1lot equals USD10" claims contain a unit ambiguity.
   With point0.01 and contract1,100 platform points=price1.00; simple USD CFD
   arithmetic gives USD0.10 at0.1lot. Independently verify exact OrderCalcProfit
   inputs and output units without placing a trade.
4. Python tests pass, but they do not establish MT5 runtime correctness.
   No completed historical backtest result is recorded.
5. Inspect seed-authoritative rebuilding carefully: mutable tables are cleared;
   unseeded/manual register changes may be removed. Research history should survive.

References:
https://www.mql5.com/en/docs/dateandtime/timegmt
https://www.mql5.com/en/docs/trading/ordercalcprofit

GitHub packaging change: build_db.read_sql now resolves the original hard-coded
project prefix against the current checkout, enabling fresh source builds.
This does not rewrite historical database snapshots or resolve the issues above.
