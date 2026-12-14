// Read-only broker calculations. No order submission or account changes.
#property strict
// Inputs dialog omitted for unattended read-only probe.
input string InpSymbol="BTCUSD";
input double InpLots=0.1;
void OnStart()
{
   string s=InpSymbol;
   MqlTick tick;
   if(!SymbolInfoTick(s,tick) || tick.bid<=0 || InpLots<=0)
   {
      Print("PROBE FAILED: select symbol in Market Watch, obtain a quote and use positive lots.");
      return;
   }
   double point=SymbolInfoDouble(s,SYMBOL_POINT);
   PrintFormat("PROBE server=%s currency=%s build=%d symbol=%s bid=%.8f ask=%.8f quote_time=%s",
      AccountInfoString(ACCOUNT_SERVER),AccountInfoString(ACCOUNT_CURRENCY),
      (int)TerminalInfoInteger(TERMINAL_BUILD),s,tick.bid,tick.ask,TimeToString(tick.time,TIME_DATE|TIME_SECONDS));
   PrintFormat("RAW point=%.10f tick_size=%.10f tick_value=%.10f contract=%.8f calc_mode=%d min=%.8f max=%.8f step=%.8f",
      point,SymbolInfoDouble(s,SYMBOL_TRADE_TICK_SIZE),SymbolInfoDouble(s,SYMBOL_TRADE_TICK_VALUE),
      SymbolInfoDouble(s,SYMBOL_TRADE_CONTRACT_SIZE),(int)SymbolInfoInteger(s,SYMBOL_TRADE_CALC_MODE),
      SymbolInfoDouble(s,SYMBOL_VOLUME_MIN),SymbolInfoDouble(s,SYMBOL_VOLUME_MAX),SymbolInfoDouble(s,SYMBOL_VOLUME_STEP));
   if(point<=0) { Print("PROBE FAILED: invalid point"); return; }
   for(int side=0;side<2;side++)
   {
      ENUM_ORDER_TYPE type=(side==0 ? ORDER_TYPE_BUY : ORDER_TYPE_SELL);
      double open=(side==0 ? tick.ask : tick.bid);
      double close=open+(side==0 ? -100*point : 100*point);
      double profit=0,margin=0;
      ResetLastError();
      bool ok=OrderCalcProfit(type,s,InpLots,open,close,profit);
      int profitError=GetLastError();
      ResetLastError();
      bool marginOK=OrderCalcMargin(type,s,InpLots,open,margin);
      PrintFormat("CALC %s lots=%.8f open=%.8f close=%.8f delta_price=%.8f delta_points=100 profit_ok=%s profit=%.8f profit_error=%d margin_ok=%s margin=%.8f margin_error=%d",
         EnumToString(type),InpLots,open,close,MathAbs(close-open),
         (ok ? "true" : "false"),profit,profitError,(marginOK ? "true" : "false"),margin,GetLastError());
   }
   Print("PROBE complete: calculations only; raw zero tick size remains unresolved. Save these Experts log lines.");
}
