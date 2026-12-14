// Tester-only experiment controls. Defaults preserve original EA operation.
// These settings never enable or change live/demo trading.
input group "=== Strategy Tester experiment controls ==="
input bool     InpBTEnable       = false;
input double   InpBTFixedLots    = 0.1;
input datetime InpBTWindowStart  = 0; // Broker-server historical time
input datetime InpBTWindowEnd    = 0; // Exclusive entry cutoff; broker-server time
input bool     InpBTCloseAtEnd   = true;
input int      InpBTMaxEntries   = 0; // 0=all valid entries; 1=first entry only

bool BTEnabled()
{
   return InpBTEnable && (bool)MQLInfoInteger(MQL_TESTER);
}
bool BTValidConfiguration()
{
   if(!BTEnabled()) return true;
   if(InpBTWindowStart<=0 || InpBTWindowEnd<=InpBTWindowStart ||
      InpBTFixedLots<=0 || InpBTMaxEntries<0)
   {
      Print("Invalid tester profile: supply ordered broker-time window and positive fixed lots.");
      return false;
   }
   return true;
}
bool BTCanEnter(ulong magic)
{
   if(!BTEnabled()) return true;
   datetime now=TimeCurrent();
   if(now<InpBTWindowStart || now>=InpBTWindowEnd) return false;
   if(InpBTMaxEntries>0)
   {
      if(!HistorySelect(InpBTWindowStart,now)) return false;
      int entries=0;
      for(int i=0;i<HistoryDealsTotal();i++)
      {
         ulong ticket=HistoryDealGetTicket(i);
         if(ticket==0) continue;
         if(HistoryDealGetString(ticket,DEAL_SYMBOL)!=_Symbol ||
            (ulong)HistoryDealGetInteger(ticket,DEAL_MAGIC)!=magic) continue;
         long entry=HistoryDealGetInteger(ticket,DEAL_ENTRY);
         if(entry==DEAL_ENTRY_IN || entry==DEAL_ENTRY_INOUT) entries++;
      }
      if(entries>=InpBTMaxEntries) return false;
   }
   return true;
}
double BTFixedVolume()
{
   double step=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP);
   double minV=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN);
   double maxV=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MAX);
   if(step<=0 || InpBTFixedLots<minV || InpBTFixedLots>maxV) return 0.0;
   double snapped=MathRound(InpBTFixedLots/step)*step;
   if(MathAbs(snapped-InpBTFixedLots)>step*1e-6) return 0.0;
   int volDigits=(int)MathMax(-MathFloor(MathLog10(step)),0);
   return NormalizeDouble(snapped,volDigits); // Never increase or substitute another requested volume.
}

// Some crypto CFDs (observed: VTMarkets BTCUSD) report tick size/value as 0.
// Fall back to point and to contract-size-derived value so risk sizing and
// tick alignment stay defined instead of silently disabling the EA.
double BTTickSize()
{
   double ts=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE);
   if(ts<=0.0) ts=SymbolInfoDouble(_Symbol,SYMBOL_POINT);
   if(ts<=0.0) ts=_Point;
   return ts;
}
double BTTickValue()
{
   double tv=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_VALUE_LOSS);
   if(tv<=0.0) tv=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_VALUE);
   if(tv<=0.0)
   {
      double ts=BTTickSize();
      double cs=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_CONTRACT_SIZE);
      if(ts>0.0 && cs>0.0) tv=ts*cs; // value of one tick for one lot
   }
   return tv;
}
bool BTCheckMargin(bool isLong,double volume,double entry)
{
   if(!BTEnabled()) return true;
   double margin=0;
   if(volume<=0 || !OrderCalcMargin(isLong ? ORDER_TYPE_BUY : ORDER_TYPE_SELL,
                                   _Symbol,volume,entry,margin))
   {
      Print("Tester profile: cannot validate requested lot/margin.");
      return false;
   }
   if(margin>AccountInfoDouble(ACCOUNT_MARGIN_FREE))
   {
      PrintFormat("Tester profile: requested %.3f lots requires %.2f margin; free %.2f.",
                  volume,margin,AccountInfoDouble(ACCOUNT_MARGIN_FREE));
      return false;
   }
   return true;
}
void BTCancelBlockedPending(CTrade &btTrade,ulong magic)
{
   if(!BTEnabled() || BTCanEnter(magic)) return;
   for(int i=OrdersTotal()-1;i>=0;i--)
   {
      ulong ticket=OrderGetTicket(i);
      if(ticket==0) continue;
      if(OrderGetString(ORDER_SYMBOL)!=_Symbol ||
         (ulong)OrderGetInteger(ORDER_MAGIC)!=magic) continue;
      if(!btTrade.OrderDelete(ticket))
         PrintFormat("Tester window cancellation failed: %I64u retcode %u",
                     ticket,btTrade.ResultRetcode());
   }
}


void BTCloseAtWindowEnd(CTrade &btTrade,ulong magic)
{
   if(!BTEnabled() || !InpBTCloseAtEnd || TimeCurrent()<InpBTWindowEnd) return;
   for(int i=PositionsTotal()-1;i>=0;i--)
   {
      ulong ticket=PositionGetTicket(i);
      if(ticket==0) continue;
      if(PositionGetString(POSITION_SYMBOL)!=_Symbol ||
         (ulong)PositionGetInteger(POSITION_MAGIC)!=magic) continue;
      if(!btTrade.PositionClose(ticket))
         PrintFormat("Tester session-end close failed: %I64u retcode %u",
                     ticket,btTrade.ResultRetcode());
   }
}
