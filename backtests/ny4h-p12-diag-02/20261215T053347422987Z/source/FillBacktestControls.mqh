// Isolated multi-day envelope. Original BacktestControls.mqh is unchanged.
#include "FillSessionMath.mqh"
// Tester-only experiment controls. Defaults preserve original EA operation.
// These settings never enable or change live/demo trading.
input group "=== Strategy Tester experiment controls ==="
input bool     InpBTEnable       = false;
input double   InpBTFixedLots    = 0.1;
input datetime InpBTWindowStart  = 0; // Broker-server historical time
input datetime InpBTWindowEnd    = 0; // Exclusive entry cutoff; broker-server time
input bool     InpBTCloseAtEnd   = true;
input int      InpBTMaxEntries   = 0; // 0=all valid entries; 1=first entry only
input bool     InpBTStopAfterFirstNetWin = false; // Fully closed position, including attributed costs
input double   InpBTEquityLossHaltPct = 0.0; // Entry halt from initial tester equity; 0=disabled

input int InpBTDayNYShiftHours=-7;
input int InpBTNYEntryStartHour=4;
input int InpBTNYEntryEndHour=16;
datetime g_btNYDayStart=0;
double g_btInitialEquity=0.0;
bool g_btEntryHalted=false;
string g_btHaltReason="";
int g_btLastHistoryCount=-1;

bool BTEnabled()
{
   return InpBTEnable && (bool)MQLInfoInteger(MQL_TESTER);
}
void BTResetNYDay()
{
 datetime day=FillNYDayStart(TimeCurrent(),InpBTDayNYShiftHours);
 if(day==g_btNYDayStart) return;
 g_btNYDayStart=day;
 g_btInitialEquity=AccountInfoDouble(ACCOUNT_EQUITY);
 g_btEntryHalted=false;
 g_btHaltReason="";
 g_btLastHistoryCount=-1;
 PrintFormat("BT_NY_DAY_RESET start_server=%s initial_equity=%.8f",TimeToString(day,TIME_DATE|TIME_SECONDS),g_btInitialEquity);
}
bool BTValidConfiguration()
{
   if(!BTEnabled()) return true;
   if(InpBTWindowStart<=0 || InpBTWindowEnd<=InpBTWindowStart ||
      InpBTFixedLots<=0 || InpBTMaxEntries<0 ||
      InpBTEquityLossHaltPct<0 || InpBTEquityLossHaltPct>=100 ||
      InpBTNYEntryStartHour<0 || InpBTNYEntryEndHour>23 || InpBTNYEntryStartHour>=InpBTNYEntryEndHour)
   {
      Print("Invalid tester profile: supply ordered broker-time window and positive fixed lots.");
      return false;
   }
   g_btInitialEquity=AccountInfoDouble(ACCOUNT_EQUITY);
   g_btEntryHalted=false;
   g_btHaltReason="";
   g_btLastHistoryCount=-1;
   if(InpBTEquityLossHaltPct>0 && g_btInitialEquity<=0) return false;
   return true;
}

// History is evaluated by complete position lifecycle, not by profitable partial
// exits. Entry/exit commission, swap and fee are included when linked to its ID.
void BTUpdateEntryHalt(ulong magic)
{
   if(!BTEnabled()) return;
   BTResetNYDay();
   if(g_btEntryHalted) return;
   if(InpBTEquityLossHaltPct>0 && g_btInitialEquity>0 &&
      AccountInfoDouble(ACCOUNT_EQUITY)<=g_btInitialEquity*(1.0-InpBTEquityLossHaltPct/100.0))
   {
      g_btEntryHalted=true;
      g_btHaltReason="daily_2pct_equity_halt";
      PrintFormat("BT_HALT equity loss threshold: initial=%.2f equity=%.2f limit=%.2f%%; existing position management continues.",
                  g_btInitialEquity,AccountInfoDouble(ACCOUNT_EQUITY),InpBTEquityLossHaltPct);
      return;
   }
   if(!InpBTStopAfterFirstNetWin || TimeCurrent()<InpBTWindowStart) return;
   if(!HistorySelect((datetime)MathMax((long)InpBTWindowStart,(long)g_btNYDayStart),TimeCurrent())) return;
   int count=HistoryDealsTotal();
   if(count==g_btLastHistoryCount) return;
   g_btLastHistoryCount=count;
   ulong ids[];
   for(int i=0;i<count;i++)
   {
      ulong ticket=HistoryDealGetTicket(i);
      if(ticket==0 || HistoryDealGetString(ticket,DEAL_SYMBOL)!=_Symbol ||
         (ulong)HistoryDealGetInteger(ticket,DEAL_MAGIC)!=magic) continue;
      long entry=HistoryDealGetInteger(ticket,DEAL_ENTRY);
      if(entry!=DEAL_ENTRY_IN && entry!=DEAL_ENTRY_INOUT) continue;
      ulong id=(ulong)HistoryDealGetInteger(ticket,DEAL_POSITION_ID);
      if(id==0) continue;
      bool known=false;
      for(int k=0;k<ArraySize(ids);k++) if(ids[k]==id) known=true;
      if(!known) { int n=ArraySize(ids); ArrayResize(ids,n+1); ids[n]=id; }
   }
   for(int k=0;k<ArraySize(ids);k++)
   {
      bool stillOpen=false;
      for(int j=PositionsTotal()-1;j>=0;j--)
      {
         if(PositionGetTicket(j)>0 && (ulong)PositionGetInteger(POSITION_IDENTIFIER)==ids[k])
            stillOpen=true;
      }
      if(stillOpen) continue;
      double net=0;
      bool hasExit=false;
      for(int i=0;i<count;i++)
      {
         ulong ticket=HistoryDealGetTicket(i);
         if(ticket==0 || (ulong)HistoryDealGetInteger(ticket,DEAL_POSITION_ID)!=ids[k] ||
            HistoryDealGetString(ticket,DEAL_SYMBOL)!=_Symbol) continue;
         long entry=HistoryDealGetInteger(ticket,DEAL_ENTRY);
         if(entry==DEAL_ENTRY_OUT || entry==DEAL_ENTRY_OUT_BY || entry==DEAL_ENTRY_INOUT) hasExit=true;
         net+=HistoryDealGetDouble(ticket,DEAL_PROFIT)+HistoryDealGetDouble(ticket,DEAL_COMMISSION)+
              HistoryDealGetDouble(ticket,DEAL_SWAP)+HistoryDealGetDouble(ticket,DEAL_FEE);
      }
      if(hasExit && net>0.00000001)
      {
         g_btEntryHalted=true;
         g_btHaltReason="daily_net_winner_halt";
         PrintFormat("BT_HALT first fully closed net winner: position=%I64u net=%.8f; new entries blocked.",ids[k],net);
         return;
      }
   }
}
bool BTCanEnter(ulong magic)
{
   if(!BTEnabled()) return true;
   BTUpdateEntryHalt(magic);
   if(g_btEntryHalted) return false;
   datetime now=TimeCurrent();
   if(now<InpBTWindowStart || now>=InpBTWindowEnd || !FillEntryClock(now,InpBTDayNYShiftHours,InpBTNYEntryStartHour,InpBTNYEntryEndHour)) return false;
   if(InpBTMaxEntries>0)
   {
      if(!HistorySelect((datetime)MathMax((long)InpBTWindowStart,(long)g_btNYDayStart),now)) return false;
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
   if(!BTEnabled()) return;
   BTUpdateEntryHalt(magic);
   if(g_btEntryHalted) BTCancelBlockedPending(btTrade,magic);
   if(!InpBTCloseAtEnd) return;
   for(int i=PositionsTotal()-1;i>=0;i--)
   {
      ulong ticket=PositionGetTicket(i);
      if(ticket==0) continue;
      if(PositionGetString(POSITION_SYMBOL)!=_Symbol ||
         (ulong)PositionGetInteger(POSITION_MAGIC)!=magic) continue;
      datetime scheduledCutoff=FillNYDayStart((datetime)PositionGetInteger(POSITION_TIME),InpBTDayNYShiftHours)+InpBTNYEntryEndHour*3600;
      if(TimeCurrent()<InpBTWindowEnd && TimeCurrent()<scheduledCutoff) continue;
      if(!btTrade.PositionClose(ticket))
         PrintFormat("Tester session-end close failed: %I64u retcode %u",
                     ticket,btTrade.ResultRetcode());
   }
   BTUpdateEntryHalt(magic);
   if(g_btEntryHalted) BTCancelBlockedPending(btTrade,magic);
}
