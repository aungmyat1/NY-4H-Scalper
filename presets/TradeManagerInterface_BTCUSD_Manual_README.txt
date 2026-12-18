Trade Manager Interface MT5 4.11 ? manual BTCUSD setup

Load the .set with F7 > Inputs > Load. Only verified inputs are included:
CloseOnlyCurrentSymbol=true, TradingViewStyleChart=false.
Theme remains unchanged. This file cannot store panel risk or management settings.
File syntax and copied bytes checked; loading in MT5 is not yet verified.

Existing PivotEmaRsiScalper preset reference:
0.5% risk; BE trigger 1R; partial close disabled; 2x ATR trailing; max TP 3.5R.
Other strategy presets differ.

Panel setup for NEW manual trades:
Size: Risk > Balance % > 0.50, not Volume > Balance %.
SL: Level, set for the individual setup before sizing.
TP: Level, choose for the setup. Do not reuse stale example levels.
Magic: use a separate number such as 20261218.
BE: 1R means initial entry-to-SL distance. If the panel uses points,
convert that distance to points; verify units first.
Partial closes: off, matching the saved Pivot preset.
Trailing: off pending verification; fixed points do not reproduce 2x ATR trailing.
Keep Advanced panel active when opening trades using advanced management.

These are setup instructions, not applied panel settings.
No order was intentionally submitted, modified or closed during preset preparation.
The observed existing magic-0 BTCUSD position had no SL/TP in the MCP snapshot.
This .set does not add protection to existing trades.
Earlier XP manager logs showed invalid-stop errors. Use only one manager per trade.

Manual: https://www.mql5.com/en/blogs/post/767843
