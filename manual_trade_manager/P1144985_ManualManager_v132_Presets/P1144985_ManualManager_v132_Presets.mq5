// v1.32: preset panel over the v1.31 stop-only engine; preview/disarmed by default.
// Manual management only. No entry placement, no position close, no volume change.
// v1.31: one mechanism serves all three stages requested by the owner, over a frozen original R
//        where 1R is the loss at the initial stop ("1R = 1SL", NOT 1R = margin):
//        (1) BREAKEVEN at +InpBeTriggerR: the stop is ratcheted to entry +/- a measured cost
//            buffer (live spread + 2 ticks + optional extra points, capped at
//            InpBEBufferMaxPctOfR of R) and never inside the entry price;
//        (2) +1R at +InpTrailStartR: the peak-anchored trail arms and the stop becomes
//            best executable price - gap, so the locked profit grows with every new peak;
//        (3) TRAILING: the same expression keeps running, and the give-back from the peak is
//            capped by the gap (InpTrailGapR x R, optionally widened by an ATR multiple).
//        Because stop = peak - 1R, stages (1) and (2) coincide at exactly +1R: the BE floor
//        wins there. From +2R the banked profit is +1R and it grows by 1R per further 1R of peak.
//        Ratchet-only: a stop is only ever moved in the position's favour, every move is
//        confirmed by the broker before it is recorded, and an externally weakened earned stop
//        is restored without waiting for a new trigger.
//        The frozen R and the initial volatility SL are frozen once per position, so changing an
//        input later never re-plans a position that is already in flight (PolicySignature guard).
//        The manager never enters, never closes and never resizes: its only broker actions are a
//        ratchet stop-loss modify and, when enabled, an additive order take-profit.
#property strict
#property version "1.320"
#property description "Demo manual manager. Frozen original R = the initial stop. Stage 1 breakeven at +InpBeTriggerR with a measured cost buffer; stages 2/3 peak-anchored trail with an R-sized gap (InpTrailGapR x R, optionally widened by ATR); optional broker take-profit at InpFinalTpR x R. Ratchet-only, broker-confirmed stops. Never enters, closes or resizes a position."
#include <Trade/Trade.mqh>
#include "MM131_Policy.mqh"
CTrade trade;

input group "=== Demo account and manual scope ==="
input long   InpAllowedLogin=1144985;
input bool   InpManageAllSymbols=false;
input string InpTargetSymbol=""; // Empty = current chart symbol.
input bool   InpManageExistingPositions=false; // New positions only by default; known v1.31 plans always resume.
input group "=== Stage 0: initial protection and the frozen original R ==="
input bool   InpAutoApplyInitialSL=true;
input double InpSlAtrMult=2.00;                  // Initial SL = this multiple of the closed ATR (0 = broker minimum only).
input ENUM_TIMEFRAMES InpAtrTimeframe=PERIOD_M15;
input int    InpAtrPeriod=14;
input double InpStopLossUSD=0.00;                // Cash fallback initial SL when the ATR is unavailable (0 disables).
input double InpRiskPctCap=2.00;                 // Advisory cap: warns when the frozen R exceeds this % of equity (0 disables).
input group "=== Stage 1: breakeven at +InpBeTriggerR ==="
input double InpBeTriggerR=1.00;                 // Stage 1 trigger in R.
input double InpBEBufferPts=0.0;                 // Extra buffer in points, on top of the measured spread + 2 ticks.
input double InpBEBufferMaxPctOfR=25.0;          // Ceiling for the measured buffer, as a % of the R distance.
input group "=== Stages 2 and 3: peak-anchored trail with an R-sized gap ==="
input bool   InpEnableTrailing=true;
input double InpTrailStartR=1.00;                // Stage 2/3 arm level in R.
input double InpTrailGapR=1.00;                  // Gap below the peak in R: the give-back cap.
input double InpTrailAtrMult=0.00;               // Optional ATR widening of the gap (0 = gap is exactly InpTrailGapR x R).
input double InpTrailMinStepR=0.25;              // Minimum stop improvement, as a fraction of R.
input group "=== Execution guards ==="
input double InpSpreadMaxPctOfR=15.0;            // No new stop move while the spread exceeds this % of the R distance (0 disables).
input double InpFinalTpR=0.00;                   // Additive broker take-profit at this multiple of the frozen R (0 disables). An existing TP is never overridden.
input int    InpRetrySeconds=3;
input int    InpDeviationPoints=80;

double cfg_InpBeTriggerR=1.00;
double cfg_InpBEBufferPts=0.0;
bool cfg_InpEnableTrailing=true;
double cfg_InpTrailStartR=1.00;
double cfg_InpTrailGapR=1.00;
double cfg_InpTrailAtrMult=0.00;
double cfg_InpTrailMinStepR=0.25;
input bool InpDryRun=true; // Preview only; never sends trade requests.
input string InpPresetName="default";
bool g_armed=false;
bool g_settings=false;
string g_preset_status="Preview only";
long g_login=0;
uint g_policy=0;
string g_lock="";
double g_owner=0;
bool g_busy=false;
bool g_storage_failed=false;
ulong g_existing[];
string g_atr_symbols[];
int g_atr_handles[];

string Prefix(ulong id) { return "MM131_"+(string)g_login+"_"+(string)id+"_"; }
double Get(ulong id,string field) { return GlobalVariableGet(Prefix(id)+field); }
bool Has(ulong id,string field) { return GlobalVariableCheck(Prefix(id)+field); }
void Put(ulong id,string field,double value)
{
   if(GlobalVariableSet(Prefix(id)+field,value)==0)
   { g_storage_failed=true; PrintFormat("MM131 state storage failed, management halted: %d",GetLastError()); }
}
bool Ready(ulong id)
{
   if(!Has(id,"READY") || Get(id,"READY")!=131) return false;
   string required[10]={"POLICY","ENTRY","SIDE","V0","R","CASHR","BEPRICE","BE","RISKPCT","BRESTORE"};
   for(int i=0;i<10;i++) if(!Has(id,required[i])) return false;
   return Get(id,"ENTRY")>0 && Get(id,"V0")>0 && Get(id,"R")>0 && Get(id,"BEPRICE")>0;
}
void Flush() { GlobalVariablesFlush(); }
bool RetryAllowed(ulong id) { return !Has(id,"RETRY") || TimeCurrent()>=Get(id,"RETRY")+InpRetrySeconds; }
void Stamp(ulong id) { Put(id,"RETRY",(double)TimeCurrent()); }

void Warn(ulong id,string message)
{
   if(!Has(id,"WARN") || TimeCurrent()>=Get(id,"WARN")+30)
   {
      PrintFormat("MM131 #%I64u: %s",id,message);
      Put(id,"WARN",(double)TimeCurrent());
   }
}

// NOTE: InpFinalTpR is deliberately NOT part of this signature. The broker take-profit is an
// additive, per-position-frozen order target (BTP); excluding it keeps in-flight positions
// managed when only that input changes, and it never loosens any protection. Every input that
// defines the frozen R, the breakeven floor or the trail behaviour IS part of the signature.
uint PolicySignature()
{
   string p=StringFormat("131|%.8f|%d|%d|%.8f|%.8f|%.8f|%.8f|%.8f|%d|%d|%.8f|%.8f|%.8f",
      InpSlAtrMult,(int)InpAtrTimeframe,InpAtrPeriod,InpStopLossUSD,InpRiskPctCap,cfg_InpBeTriggerR,
      cfg_InpBEBufferPts,InpBEBufferMaxPctOfR,(int)cfg_InpEnableTrailing,(int)InpAutoApplyInitialSL,
      cfg_InpTrailStartR,cfg_InpTrailGapR,cfg_InpTrailAtrMult);
   p+=StringFormat("|%.8f|%.8f",cfg_InpTrailMinStepR,InpSpreadMaxPctOfR);
   uint h=2166136261;
   for(int i=0;i<StringLen(p);i++) { h^=(uint)StringGetCharacter(p,i); h*=16777619; }
   return h;
}

bool ContextAllowed()
{
   return AccountInfoInteger(ACCOUNT_LOGIN)==g_login &&
      AccountInfoInteger(ACCOUNT_TRADE_MODE)==ACCOUNT_TRADE_MODE_DEMO &&
      AccountInfoInteger(ACCOUNT_MARGIN_MODE)==ACCOUNT_MARGIN_MODE_RETAIL_HEDGING;
}

bool SelectID(ulong id,ulong &ticket)
{
   for(int i=PositionsTotal()-1;i>=0;i--)
   {
      ulong t=PositionGetTicket(i);
      if(t>0 && (ulong)PositionGetInteger(POSITION_IDENTIFIER)==id) { ticket=t; return true; }
   }
   return false;
}

// Only unmagic-ed manual positions are managed. The pivot EA's magic-numbered trades and any
// button trade carrying a magic number are never adopted.
bool ScopeAllowed(string symbol,long magic)
{
   if(magic!=0) return false;
   string target=StringLen(InpTargetSymbol)>0?InpTargetSymbol:_Symbol;
   return InpManageAllSymbols || symbol==target;
}

bool WasExisting(ulong id)
{
   for(int i=0;i<ArraySize(g_existing);i++) if(g_existing[i]==id) return true;
   return false;
}

// Broker minimum stop distance for this symbol, measured from the executable quote.
double MinimumDistance(string symbol)
{
   double point=SymbolInfoDouble(symbol,SYMBOL_POINT),tick=SymbolInfoDouble(symbol,SYMBOL_TRADE_TICK_SIZE);
   MqlTick quote;
   if(point<=0 || tick<=0 || !SymbolInfoTick(symbol,quote) || quote.ask<quote.bid) return -1;
   double broker=MathMax((double)SymbolInfoInteger(symbol,SYMBOL_TRADE_STOPS_LEVEL),
                        (double)SymbolInfoInteger(symbol,SYMBOL_TRADE_FREEZE_LEVEL))*point;
   return MathMax(broker+tick,quote.ask-quote.bid+2*tick);
}

// Closed-bar ATR. Shift 1, so the value is final and cannot change while a plan is frozen on it.
bool ClosedATR(string symbol,double &atr)
{
   int index=-1;
   for(int i=0;i<ArraySize(g_atr_symbols);i++) if(g_atr_symbols[i]==symbol) { index=i; break; }
   if(index<0)
   {
      int handle=iATR(symbol,InpAtrTimeframe,InpAtrPeriod);
      if(handle==INVALID_HANDLE) return false;
      index=ArraySize(g_atr_symbols); ArrayResize(g_atr_symbols,index+1); ArrayResize(g_atr_handles,index+1);
      g_atr_symbols[index]=symbol; g_atr_handles[index]=handle;
   }
   double values[];
   if(CopyBuffer(g_atr_handles[index],0,1,1,values)!=1 || values[0]<=0) return false;
   atr=values[0]; return true;
}

// Price at a multiple of the frozen original R, tick-aligned away from entry.
double PriceAtMultipleR(string symbol,int direction,double entry,double risk,double multiple)
{
   if(entry<=0 || risk<=0 || multiple<=0) return 0.0;
   return PriceAtDistance(symbol,direction,entry,multiple*risk);
}

// Price at an absolute distance from entry, tick-aligned away from entry so the stop always sits
// at least the requested distance away.
double PriceAtDistance(string symbol,int direction,double entry,double distance)
{
   if(entry<=0 || distance<=0) return 0.0;
   double tick=SymbolInfoDouble(symbol,SYMBOL_TRADE_TICK_SIZE);
   if(tick<=0) return 0.0;
   int digits=(int)SymbolInfoInteger(symbol,SYMBOL_DIGITS);
   double raw=entry+(double)direction*distance;
   double aligned=(direction==1?MathCeil(raw/tick-1e-8):MathFloor(raw/tick+1e-8))*tick;
   return NormalizeDouble(aligned,digits);
}

// Cash price offset for a given cash amount, used only for the optional cash fallback SL when the
// ATR is unavailable. Bisection on OrderCalcProfit, tick-aligned away from entry.
bool CalcCashPrice(string symbol,ENUM_ORDER_TYPE side,double volume,double entry,
                   double cash,bool loss,double &price)
{
   double tick=SymbolInfoDouble(symbol,SYMBOL_TRADE_TICK_SIZE);
   if(tick<=0 || volume<=0 || entry<=0 || cash<=0) return false;
   double direction=(side==ORDER_TYPE_BUY?1.0:-1.0)*(loss?-1.0:1.0);
   double lo=0,hi=tick,pnl=0;
   bool bracket=false;
   for(int i=0;i<60;i++)
   {
      double end=entry+direction*hi;
      if(end<=0 || !OrderCalcProfit(side,symbol,volume,entry,end,pnl)) return false;
      if((loss && pnl>0) || (!loss && pnl<0)) return false;
      if(MathAbs(pnl)>=cash) { bracket=true; break; }
      lo=hi; hi*=2;
   }
   if(!bracket) return false;
   for(int i=0;i<52;i++)
   {
      double mid=(lo+hi)/2;
      if(!OrderCalcProfit(side,symbol,volume,entry,entry+direction*mid,pnl)) return false;
      if(MathAbs(pnl)<cash) lo=mid; else hi=mid;
   }
   double raw=entry+direction*hi;
   price=NormalizeDouble((side==ORDER_TYPE_BUY?MathCeil(raw/tick-1e-8):MathFloor(raw/tick+1e-8))*tick,
                         (int)SymbolInfoInteger(symbol,SYMBOL_DIGITS));
   if(price<=0 || !OrderCalcProfit(side,symbol,volume,entry,price,pnl)) return false;
   return loss?(pnl<0 && -pnl<=cash+.01):(pnl>0 && pnl>=cash-.01);
}

// Sends one ratchet stop move and requires the broker to report the new protection back. A
// pre-existing stronger stop satisfies the request without loosening anything, so this is
// idempotent. A stop that is currently illegal (too close) is never clipped: it waits.
bool ConfirmedStop(ulong ticket,ulong id,int direction,double desired,string tag)
{
   if(!PositionSelectByTicket(ticket)) return false;
   string symbol=PositionGetString(POSITION_SYMBOL);
   double old=PositionGetDouble(POSITION_SL),tp=PositionGetDouble(POSITION_TP);
   double tick=SymbolInfoDouble(symbol,SYMBOL_TRADE_TICK_SIZE);
   if(old>0 && (double)direction*(old-desired)>=-tick*.1) return true;
   MqlTick q;
   double distance=MinimumDistance(symbol);
   if(distance<0 || !SymbolInfoTick(symbol,q)) return false;
   double quote=direction==1?q.bid:q.ask;
   if(!MM131StopSafe(direction,desired,quote,distance))
   {
      Warn(id,tag+": exact stop currently too close; waiting, not clipping the protection.");
      return false;
   }
   if(InpDryRun || !g_armed || !ContextAllowed() || !PositionSelectByTicket(ticket) ||
      (ulong)PositionGetInteger(POSITION_IDENTIFIER)!=id ||
      !ScopeAllowed(PositionGetString(POSITION_SYMBOL),PositionGetInteger(POSITION_MAGIC))) return false;
   bool basic=trade.PositionModify(ticket,desired,tp);
   uint rc=trade.ResultRetcode();
   if(!basic || (rc!=TRADE_RETCODE_DONE && rc!=TRADE_RETCODE_NO_CHANGES))
   {
      Stamp(id);
      Warn(id,StringFormat("%s not confirmed: broker code %u (%s).",tag,rc,trade.ResultRetcodeDescription()));
      return false;
   }
   if(!PositionSelectByTicket(ticket)) return false;
   double actual=PositionGetDouble(POSITION_SL);
   if(actual<=0 || (double)direction*(actual-desired)<-tick*.1)
   {
      Stamp(id);
      Warn(id,tag+": broker SL does not yet show the required protection; will reconcile.");
      return false;
   }
   PrintFormat("MM131 #%I64u: %s confirmed SL=%.8f, TP preserved=%.8f.",id,tag,actual,PositionGetDouble(POSITION_TP));
   return true;
}

// Additive order-level target, frozen per position as BTP and excluded from PolicySignature.
// Places the target only when the order carries none, so a user take-profit is never overridden.
bool EnsureBrokerTarget(ulong ticket,ulong id,int direction,double entry,double risk)
{
   if(InpFinalTpR<=0) return false;
   if(!PositionSelectByTicket(ticket)) return false;
   if(PositionGetDouble(POSITION_TP)>0) return true;
   string symbol=PositionGetString(POSITION_SYMBOL);
   double price=Has(id,"BTP")?Get(id,"BTP"):PriceAtMultipleR(symbol,direction,entry,risk,InpFinalTpR);
   if(price<=0) return false;
   double distance=MinimumDistance(symbol);
   MqlTick q;
   if(distance<0 || !SymbolInfoTick(symbol,q)) return false;
   double quote=direction==1?q.ask:q.bid;
   if(!MM131StopSafe(-direction,price,quote,distance))
   {
      Warn(id,"Broker take-profit is currently too close to the market; will retry when legal.");
      return false;
   }
   if(!Has(id,"BTP")) { Put(id,"BTP",price); Flush(); if(g_storage_failed) return false; }
   double sl=PositionGetDouble(POSITION_SL);
   if(InpDryRun || !g_armed || !ContextAllowed() || !PositionSelectByTicket(ticket) ||
      (ulong)PositionGetInteger(POSITION_IDENTIFIER)!=id ||
      !ScopeAllowed(PositionGetString(POSITION_SYMBOL),PositionGetInteger(POSITION_MAGIC))) return false;
   bool basic=trade.PositionModify(ticket,sl,price);
   uint rc=trade.ResultRetcode();
   if(!basic || (rc!=TRADE_RETCODE_DONE && rc!=TRADE_RETCODE_NO_CHANGES))
   {
      Warn(id,StringFormat("Broker take-profit not confirmed: broker code %u (%s).",rc,trade.ResultRetcodeDescription()));
      return false;
   }
   if(!PositionSelectByTicket(ticket)) return false;
   if(PositionGetDouble(POSITION_TP)<=0) { Warn(id,"Broker take-profit accepted but not yet shown on the order; will reconcile."); return false; }
   PrintFormat("MM131 #%I64u: broker take-profit set=%.8f (%.2fR of the frozen original R).",id,PositionGetDouble(POSITION_TP),InpFinalTpR);
   return true;
}

// Adoption requires an unscaled hedging position: no live order on it and exactly one incoming
// deal of the current volume. Never infer the original R from a stop that has already moved.
bool UnscaledHistory(ulong id,double volume,double step)
{
   for(int i=0;i<OrdersTotal();i++)
   {
      ulong order=OrderGetTicket(i);
      if(order>0 && (ulong)OrderGetInteger(ORDER_POSITION_ID)==id) return false;
   }
   if(!HistorySelectByPosition(id)) return false;
   double incoming=0,outgoing=0;
   for(int i=0;i<HistoryDealsTotal();i++)
   {
      ulong deal=HistoryDealGetTicket(i);
      ENUM_DEAL_ENTRY entry=(ENUM_DEAL_ENTRY)HistoryDealGetInteger(deal,DEAL_ENTRY);
      if(entry==DEAL_ENTRY_INOUT) return false;
      if(entry==DEAL_ENTRY_IN) incoming+=HistoryDealGetDouble(deal,DEAL_VOLUME);
      if(entry==DEAL_ENTRY_OUT || entry==DEAL_ENTRY_OUT_BY) outgoing+=HistoryDealGetDouble(deal,DEAL_VOLUME);
   }
   return incoming>0 && outgoing<step*1e-5 && MathAbs(incoming-volume)<step*1e-5;
}

// Advisory risk report. Never resizes anything: it only states what the frozen R costs and what
// volume would have kept the same stop inside the configured cap.
void ReportRisk(ENUM_ORDER_TYPE side,string symbol,double entry,double risk,
                double cash_r,double equity,double risk_pct,double step,double minimum)
{
   if(!MM131RiskWithinCap(cash_r,equity,InpRiskPctCap))
      PrintFormat("MM131 RISK OVER CAP: frozen R = %.2f (%.2f%% of equity %.2f) exceeds the %.2f%% advisory cap; the stop distance is kept as placed and the position is NOT resized.",
                  cash_r,risk_pct,equity,InpRiskPctCap);
   if(InpRiskPctCap<=0 || equity<=0) return;
   double unit=0;
   int loss_direction=(side==ORDER_TYPE_BUY?1:-1);
   if(!OrderCalcProfit(side,symbol,1.0,entry,entry-(double)loss_direction*risk,unit) || unit>=0) return;
   double per_lot=-unit;
   if(per_lot<=0) return;
   double cap_cash=InpRiskPctCap/100.0*equity;
   double capped=MathFloor(cap_cash/per_lot/step+1e-8)*step;
   if(capped>=minimum-1e-9)
      PrintFormat("MM131 ADVISORY: at this stop distance a risk-cap-compliant volume for %.2f%% of equity (%.2f) would be about %.4f lots; this manager never resizes positions.",
                  InpRiskPctCap,cap_cash,capped);
}

// Stage 0. Applies the initial volatility SL when the position carries none, then freezes the
// original R (the loss implied by that stop), the breakeven floor and the cost buffer. The R cap
// is advisory: an over-cap manual lot is reported loudly but never resized by this manager.
bool InitializePosition(ulong ticket,ulong id)
{
   if(!PositionSelectByTicket(ticket) || !RetryAllowed(id)) return false;
   string symbol=PositionGetString(POSITION_SYMBOL);
   double volume=PositionGetDouble(POSITION_VOLUME),entry=PositionGetDouble(POSITION_PRICE_OPEN);
   double sl=PositionGetDouble(POSITION_SL),step=SymbolInfoDouble(symbol,SYMBOL_VOLUME_STEP);
   double minimum=SymbolInfoDouble(symbol,SYMBOL_VOLUME_MIN),point=SymbolInfoDouble(symbol,SYMBOL_POINT);
   double tick=SymbolInfoDouble(symbol,SYMBOL_TRADE_TICK_SIZE);
   int direction=PositionGetInteger(POSITION_TYPE)==POSITION_TYPE_BUY?1:-1;
   ENUM_ORDER_TYPE side=direction==1?ORDER_TYPE_BUY:ORDER_TYPE_SELL;
   if(step<=0 || minimum<=0 || tick<=0 || point<=0 || !UnscaledHistory(id,volume,step))
   {
      Warn(id,"Original unscaled volume cannot be established; preserving broker stops, refusing adoption.");
      return false;
   }
   if(sl<=0)
   {
      if(!InpAutoApplyInitialSL) { Warn(id,"UNPROTECTED: no SL and initial protection disabled."); return false; }
      double distance=MinimumDistance(symbol);
      if(distance<0) { Warn(id,"Minimum stop distance unavailable; cannot place an initial SL yet."); return false; }
      double candidate=0,atr=0;
      if(InpSlAtrMult>0 && ClosedATR(symbol,atr))
         candidate=PriceAtDistance(symbol,direction,entry,MM131StopDistance(atr,InpSlAtrMult,distance));
      else if(InpSlAtrMult>0)
         Warn(id,"Closed ATR unavailable for the initial SL; the cash fallback is used when configured.");
      if(candidate<=0 && InpStopLossUSD>0)
      {
         double cash_price=0;
         if(CalcCashPrice(symbol,side,volume,entry,InpStopLossUSD,true,cash_price)) candidate=cash_price;
      }
      if(candidate<=0)
      {
         Warn(id,"UNPROTECTED: no usable ATR or cash distance for the initial SL; retrying.");
         return false;
      }
      if(!ConfirmedStop(ticket,id,direction,candidate,"INITIAL SL"))
      {
         Warn(id,"UNPROTECTED: initial SL is not confirmed; retrying when legal.");
         return false;
      }
      if(!PositionSelectByTicket(ticket)) return false;
      sl=PositionGetDouble(POSITION_SL);
   }
   double risk=direction*(entry-sl);
   if(risk<=tick*0.5)
   {
      Warn(id,"Existing stop is at/past entry but no v1.31 plan exists; the original R cannot be inferred.");
      return false;
   }
   double pnl=0;
   if(!OrderCalcProfit(side,symbol,volume,entry,sl,pnl) || pnl>=0)
   {
      Warn(id,"Cash R cannot be established from the existing stop; refusing adoption.");
      return false;
   }
   MqlTick quote;
   if(!SymbolInfoTick(symbol,quote) || quote.ask<quote.bid)
   {
      Warn(id,"No executable quote for the cost buffer; retrying.");
      return false;
   }
   // Measured cost buffer: the live spread plus two ticks of slippage allowance plus an optional
   // extra, capped so a temporarily wide spread cannot freeze an absurd floor.
   double buffer=MathMin((quote.ask-quote.bid)+2*tick+cfg_InpBEBufferPts*point,InpBEBufferMaxPctOfR*risk/100.0);
   double beprice=MM131BePrice(direction,entry,buffer,tick);
   if(beprice<=0) { Warn(id,"Breakeven floor cannot be priced; retrying."); return false; }
   double cash_r=-pnl,equity=AccountInfoDouble(ACCOUNT_EQUITY);
   double risk_pct=(equity>0)?100.0*cash_r/equity:0.0;
   Put(id,"POLICY",(double)g_policy); Put(id,"ENTRY",entry); Put(id,"SIDE",direction);
   Put(id,"V0",volume); Put(id,"R",risk); Put(id,"CASHR",cash_r); Put(id,"BEPRICE",beprice);
   Put(id,"RISKPCT",risk_pct); Put(id,"BE",0); Put(id,"BRESTORE",0);
   if(g_storage_failed) return false; // Never publish a partially written plan as READY.
   Put(id,"READY",131); Flush();
   if(g_storage_failed) return false;
   PrintFormat("MM131 #%I64u: plan frozen: entry=%.8f stop=%.8f R=%.8f (price) cashR=%.2f (%.2f%% of equity) volume=%.4f BE floor=%.8f.",
               id,entry,sl,risk,cash_r,risk_pct,volume,beprice);
   ReportRisk(side,symbol,entry,risk,cash_r,equity,risk_pct,step,minimum);
   EnsureBrokerTarget(ticket,id,direction,entry,risk);
   return true;
}

void ManagePosition(ulong ticket,ulong id)
{
   if(!InpManageExistingPositions && WasExisting(id) && !Ready(id)) return;
   if(!Ready(id) && !InitializePosition(ticket,id)) return;
   if(Get(id,"POLICY")!=(double)g_policy) { Warn(id,"Inputs differ from the frozen position policy; preserving SL/TP, no further actions."); return; }
   if(!PositionSelectByTicket(ticket)) return;
   string symbol=PositionGetString(POSITION_SYMBOL);
   double step=SymbolInfoDouble(symbol,SYMBOL_VOLUME_STEP),tick=SymbolInfoDouble(symbol,SYMBOL_TRADE_TICK_SIZE);
   double volume=PositionGetDouble(POSITION_VOLUME),entry=PositionGetDouble(POSITION_PRICE_OPEN);
   int direction=PositionGetInteger(POSITION_TYPE)==POSITION_TYPE_BUY?1:-1;
   if(step<=0 || tick<=0 || direction!=(int)Get(id,"SIDE") || MathAbs(entry-Get(id,"ENTRY"))>tick*.5 ||
      volume>Get(id,"V0")+step*1e-5)
   { Warn(id,"Position geometry changed outside the frozen plan; preserving stops and refusing additional actions."); return; }
   if(!RetryAllowed(id)) return;
   MqlTick quote;
   if(!SymbolInfoTick(symbol,quote) || quote.ask<quote.bid) return;
   double executable=direction==1?quote.bid:quote.ask,risk=Get(id,"R"),beprice=Get(id,"BEPRICE");
   EnsureBrokerTarget(ticket,id,direction,entry,risk);
   // Stage 1 protection that an external edit removed is restored immediately, without waiting
   // for a new R trigger. This only ever re-asserts protection that was already earned.
   double current_sl=PositionGetDouble(POSITION_SL);
   if((Get(id,"BE")>.5 && (current_sl<=0 || (double)direction*(current_sl-beprice)<-tick*.1)) || Get(id,"BRESTORE")>.5)
   {
      Put(id,"BE",0); Put(id,"BRESTORE",1); Flush();
      Warn(id,"External SL removed/weakened the earned protection; attempting to restore it without waiting for a new R trigger.");
      if(ConfirmedStop(ticket,id,direction,beprice,"RESTORE PROTECTION")) { Put(id,"BE",1); Put(id,"BRESTORE",0); Flush(); }
      return;
   }
   // Spread guard: no NEW stop move while the spread is wide. Earned protection was already
   // handled above, so this never leaves a position less protected than it was.
   double spread=quote.ask-quote.bid;
   if(!MM131SpreadOk(spread,risk,InpSpreadMaxPctOfR))
   {
      Warn(id,StringFormat("Spread %.8f is %.2f%% of the R distance (limit %.2f%%); deferring stop updates, no protection loosened.",
                           spread,100.0*spread/risk,InpSpreadMaxPctOfR));
      return;
   }
   double distance=MinimumDistance(symbol);
   if(distance<0) { Warn(id,"Minimum stop distance unavailable; existing protected SL retained."); return; }
   double atr=0;
   bool have_atr=ClosedATR(symbol,atr);
   double gap=MM131Gap(risk,have_atr?atr:0.0,cfg_InpTrailAtrMult,distance);
   if(gap<=0) { Warn(id,"Trail gap cannot be computed; existing protected SL retained."); return; }
   double favorable=direction*(executable-entry);
   // Stage 2/3: peak-anchored. The peak proxy is the live executable quote, so the stop is always
   // a legal distance from the market and can never be placed from a stale peak.
   bool armed=cfg_InpEnableTrailing && MM131Armed(favorable,risk,cfg_InpTrailStartR);
   double trail=armed?MM131TrailPrice(direction,executable,gap,tick):0.0;
   // Stage 1: the breakeven floor, applied once its own trigger is reached.
   double floor_be=MM131Armed(favorable,risk,cfg_InpBeTriggerR)?beprice:0.0;
   double candidate=MM131Candidate(direction,floor_be,trail);
   if(candidate<=0) return;
   double min_step=MM131Max(risk*cfg_InpTrailMinStepR,tick);
   if(!MM131Tightens(direction,candidate,current_sl,min_step)) return;
   if(!MM131StopSafe(direction,candidate,executable,distance))
   {
      Warn(id,"Stop candidate is inside the broker minimum distance; waiting, not clipping the candidate.");
      return;
   }
   string tag=armed?"1R-GAP TRAIL":(floor_be>0?"BREAKEVEN":"PROTECT");
   if(ConfirmedStop(ticket,id,direction,candidate,tag))
   {
      if(floor_be>0 && Get(id,"BE")<=0.5) { Put(id,"BE",1); Flush(); }
   }
}

bool AnotherManager()
{
   for(long chart=ChartFirst();chart>=0;chart=ChartNext(chart))
   {
      if(chart==ChartID()) continue;
      string name=ChartGetString(chart,CHART_EXPERT_NAME);
      if(StringFind(name,"P1144985_ManualManager")>=0) return true;
   }
   return false;
}

int OnInit()
{
   cfg_InpBeTriggerR=InpBeTriggerR;cfg_InpBEBufferPts=InpBEBufferPts;cfg_InpEnableTrailing=InpEnableTrailing;cfg_InpTrailStartR=InpTrailStartR;cfg_InpTrailGapR=InpTrailGapR;cfg_InpTrailAtrMult=InpTrailAtrMult;cfg_InpTrailMinStepR=InpTrailMinStepR;
   g_login=AccountInfoInteger(ACCOUNT_LOGIN);
   if(g_login!=InpAllowedLogin || !ContextAllowed())
   { Print("MM131 blocked: requires authorized Demo hedging account."); return INIT_FAILED; }
   if(InpSlAtrMult<0 || InpAtrPeriod<1 || InpAtrTimeframe==PERIOD_CURRENT || InpStopLossUSD<0 ||
      InpRiskPctCap<0 || cfg_InpBeTriggerR<=0 || cfg_InpBEBufferPts<0 || InpBEBufferMaxPctOfR<=0 ||
      cfg_InpTrailStartR<=0 || cfg_InpTrailGapR<=0 || cfg_InpTrailAtrMult<0 || cfg_InpTrailMinStepR<0 ||
      InpSpreadMaxPctOfR<0 || InpFinalTpR<0 || InpRetrySeconds<1 || InpDeviationPoints<0)
   { Print("MM131 blocked: invalid staged management parameters."); return INIT_PARAMETERS_INCORRECT; }
   if(InpSlAtrMult<=0 && InpStopLossUSD<=0)
   { Print("MM131 blocked: the initial SL needs either an ATR multiple or a cash fallback."); return INIT_PARAMETERS_INCORRECT; }
   if(AnotherManager()) { Print("MM131 blocked: another ManualManager is active; replace it, do not run both."); return INIT_FAILED; }
   g_lock="MM131_LOCK_"+(string)g_login; g_owner=(double)ChartID();
   double holder=0;
   int lock_status=MM131AcquireAccountLock(g_lock,g_owner,holder);
   if(lock_status==-1)
   { PrintFormat("MM131 blocked: cannot create account lock, error=%d.",GetLastError()); return INIT_FAILED; }
   if(lock_status==-2)
   { PrintFormat("MM131 blocked: lock is owned by chart %.0f, this chart %.0f.",holder,g_owner); return INIT_FAILED; }
   if(lock_status==-3)
   { PrintFormat("MM131 blocked: lock changed while claiming it, error=%d.",GetLastError()); return INIT_FAILED; }
   g_policy=PolicySignature();
   if(!InpManageExistingPositions)
   {
      for(int i=0;i<PositionsTotal();i++)
      {
         ulong t=PositionGetTicket(i);
         if(t==0) continue;
         int n=ArraySize(g_existing);ArrayResize(g_existing,n+1);
         g_existing[n]=(ulong)PositionGetInteger(POSITION_IDENTIFIER);
      }
   }
   trade.SetAsyncMode(false);trade.SetExpertMagicNumber(0);trade.SetDeviationInPoints(InpDeviationPoints);
   if(!EventSetTimer(1)) return INIT_FAILED;
   PrintFormat("MM131 ACTIVE DEMO v1.310 1R-GAP TRAIL: manual Magic=0 only; scope=%s; stage0 initial SL = %.2f x %s ATR(%d)%s; stage1 BE at %.2fR with buffer spread+2 ticks + %.1fpts capped at %.1f%% of R; stages2/3 arm at %.2fR with gap %.2fR x R%s; minimum stop step %.2fR; spread guard %.1f%% of R; broker TP %.2fR of the frozen R (0 disables); risk cap advisory %.2f%% of equity; never enters, closes or resizes.",
      InpManageAllSymbols?"ALL SYMBOLS":InpTargetSymbol,InpSlAtrMult,EnumToString(InpAtrTimeframe),
      InpAtrPeriod,(InpStopLossUSD>0?StringFormat(" (cash fallback $%.2f)",InpStopLossUSD):""),
      cfg_InpBeTriggerR,cfg_InpBEBufferPts,InpBEBufferMaxPctOfR,cfg_InpTrailStartR,cfg_InpTrailGapR,
      (cfg_InpTrailAtrMult>0?StringFormat(" widened by %.2f x ATR",cfg_InpTrailAtrMult):""),
      cfg_InpTrailMinStepR,InpSpreadMaxPctOfR,InpFinalTpR,InpRiskPctCap);
   PanelDraw();
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   EventKillTimer();
   ObjectsDeleteAll(0,"MM132_UI_");
   for(int i=0;i<ArraySize(g_atr_handles);i++) if(g_atr_handles[i]!=INVALID_HANDLE) IndicatorRelease(g_atr_handles[i]);
   if(g_lock!="" && GlobalVariableCheck(g_lock) && GlobalVariableGet(g_lock)==g_owner)
      GlobalVariableSetOnCondition(g_lock,0,g_owner);
}

void OnTick()
{
   if(InpDryRun || !g_armed) return;
   if(g_busy || g_storage_failed || !ContextAllowed() || !GlobalVariableCheck(g_lock) || GlobalVariableGet(g_lock)!=g_owner) return;
   g_busy=true;
   if(AnotherManager()) { Print("MM131 paused: another ManualManager is attached; remove the duplicate."); g_busy=false; return; }
   // Snapshot tickets: a broker action can change the position list while it is processed.
   ulong tickets[];
   for(int i=0;i<PositionsTotal();i++)
   {
      ulong t=PositionGetTicket(i);
      if(t==0 || !ScopeAllowed(PositionGetString(POSITION_SYMBOL),PositionGetInteger(POSITION_MAGIC))) continue;
      int n=ArraySize(tickets);ArrayResize(tickets,n+1);tickets[n]=t;
   }
   for(int i=0;i<ArraySize(tickets);i++)
   {
      if(!PositionSelectByTicket(tickets[i])) continue;
      ulong id=(ulong)PositionGetInteger(POSITION_IDENTIFIER);
      trade.SetTypeFillingBySymbol(PositionGetString(POSITION_SYMBOL));
      ManagePosition(tickets[i],id);
   }
   g_busy=false;
}
void OnTimer() { PanelDraw(); OnTick(); }

// v1.32 presets configure only the existing stop-management policy.
string PanelRoot() { return "ManualManager132\\presets\\"+_Symbol+"\\"; }
bool SafeName(string name)
{
   if(StringLen(name)<1 || StringLen(name)>40) return false;
   for(int i=0;i<StringLen(name);i++)
   {
      ushort c=StringGetCharacter(name,i);
      if(!((c>='a' && c<='z') || (c>='A' && c<='Z') ||
           (c>='0' && c<='9') || c=='_' || c=='-')) return false;
   }
   return true;
}
string PanelName() { return ObjectGetString(0,"MM132_UI_name",OBJPROP_TEXT); }
void PanelObject(string name,ENUM_OBJECT type,string text,int x,int y,int width)
{
   string id="MM132_UI_"+name;
   if(ObjectFind(0,id)<0) ObjectCreate(0,id,type,0,0,0);
   ObjectSetInteger(0,id,OBJPROP_CORNER,CORNER_LEFT_UPPER);
   ObjectSetInteger(0,id,OBJPROP_XDISTANCE,x);ObjectSetInteger(0,id,OBJPROP_YDISTANCE,y);
   ObjectSetInteger(0,id,OBJPROP_XSIZE,width);ObjectSetInteger(0,id,OBJPROP_YSIZE,25);
   ObjectSetInteger(0,id,OBJPROP_COLOR,clrWhite);ObjectSetInteger(0,id,OBJPROP_BGCOLOR,clrMidnightBlue);
   ObjectSetInteger(0,id,OBJPROP_FONTSIZE,9);
   if(type!=OBJ_EDIT || ObjectGetString(0,id,OBJPROP_TEXT)=="") ObjectSetString(0,id,OBJPROP_TEXT,text);
}
void PanelDraw()
{
   PanelObject("trade",OBJ_BUTTON,"Trade",15,25,100);
   PanelObject("settings",OBJ_BUTTON,"Settings",120,25,100);
   PanelObject("arm",OBJ_BUTTON,InpDryRun?"Dry run (locked)":(g_armed?"Pause management":"Arm management"),225,25,160);
   PanelObject("name",OBJ_EDIT,InpPresetName,15,55,180);
   PanelObject("save",OBJ_BUTTON,"Save",200,55,85);
   PanelObject("load",OBJ_BUTTON,"Load",290,55,85);
   string text="MM v1.32 | "+_Symbol+" | manual magic 0 only | "+(g_armed&&!InpDryRun?"ARMED":"PREVIEW");
   PanelObject("title",OBJ_LABEL,text,15,90,600);
   text=StringFormat("BE %.2fR + extra %.0f pts (spread/tick buffer + cap retained)",cfg_InpBeTriggerR,cfg_InpBEBufferPts);
   PanelObject("be",OBJ_LABEL,text,15,115,650);
   text=StringFormat("Trail %s at %.2fR | gap %.2fR | ATR widening %.2f | step %.2fR",cfg_InpEnableTrailing?"ON":"OFF",cfg_InpTrailStartR,cfg_InpTrailGapR,cfg_InpTrailAtrMult,cfg_InpTrailMinStepR);
   PanelObject("trail",OBJ_LABEL,text,15,140,650);
   PanelObject("status",OBJ_LABEL,g_preset_status,15,165,700);
   string listing="Saved: ";string found;
   long search=FileFindFirst(PanelRoot()+"*.ini",found);
   if(search!=INVALID_HANDLE) { do { listing+=found+"  "; } while(FileFindNext(search,found)); FileFindClose(search); }
   PanelObject("list",OBJ_LABEL,listing,15,190,750);
   PanelObject("help",OBJ_LABEL,g_settings?"Load by exact name above. Presets change seven stop-policy settings only; no sizing or partial close.":"No entries/closes/resizing. Loading pauses management. Existing frozen policies remain protected.",15,215,800);
   ChartRedraw();
}
// Strict decimal grammar: reject StringToDouble's silent conversion of invalid text.
bool PresetNumber(string value,double &result)
{
   bool digit=false,dot=false;
   for(int i=0;i<StringLen(value);i++)
   {
      ushort c=StringGetCharacter(value,i);
      if(c=='.' && !dot) { dot=true;continue; }
      if(c<'0' || c>'9') return false;
      digit=true;
   }
   result=StringToDouble(value);return digit && MathIsValidNumber(result);
}
bool ReadPanelPreset(string path,double &v[])
{
   int h=FileOpen(path,FILE_READ|FILE_TXT|FILE_ANSI);
   if(h==INVALID_HANDLE) return false;
   string keys[7]={"be_trigger_r","be_extra_pts","trail_enabled","trail_start_r","trail_gap_r","trail_atr_mult","trail_step_r"};
   bool seen[7];ArrayInitialize(seen,false);bool schema=false,symbol=false,ok=true;
   while(!FileIsEnding(h))
   {
      string line=FileReadString(h);if(line=="") continue;
      int eq=StringFind(line,"=");if(eq<1) { ok=false;break; }
      string k=StringSubstr(line,0,eq),value=StringSubstr(line,eq+1);
      if(k=="schema_version") { if(schema || value!="1") {ok=false;break;} schema=true;continue; }
      if(k=="symbol") { if(symbol || value!=_Symbol) {ok=false;break;} symbol=true;continue; }
      int idx=-1;for(int j=0;j<7;j++) if(k==keys[j]) idx=j;
      if(idx<0) {ok=false;break;}
      if(seen[idx] || !PresetNumber(value,v[idx])) {ok=false;break;}
      seen[idx]=true;
   }
   FileClose(h);
   for(int i=0;i<7;i++) if(!seen[i]) ok=false;
   return ok && schema && symbol && v[0]>0 && v[0]<=100 && v[1]<=1000000 &&
      (v[2]==0 || v[2]==1) && v[3]>0 && v[3]<=100 && v[4]>0 && v[4]<=100 && v[5]<=100 && v[6]<=100;
}
bool SavePanelPreset(string name)
{
   if(!SafeName(name)) return false;
   string path=PanelRoot()+name+".ini",tmp=path+".tmp",bak=path+".bak";
   int h=FileOpen(tmp,FILE_WRITE|FILE_TXT|FILE_ANSI);if(h==INVALID_HANDLE) return false;
   string body=StringFormat("schema_version=1\r\nsymbol=%s\r\nbe_trigger_r=%.8f\r\nbe_extra_pts=%.8f\r\ntrail_enabled=%d\r\ntrail_start_r=%.8f\r\ntrail_gap_r=%.8f\r\ntrail_atr_mult=%.8f\r\ntrail_step_r=%.8f\r\n",_Symbol,cfg_InpBeTriggerR,cfg_InpBEBufferPts,(int)cfg_InpEnableTrailing,cfg_InpTrailStartR,cfg_InpTrailGapR,cfg_InpTrailAtrMult,cfg_InpTrailMinStepR);
   uint written=FileWriteString(h,body);FileFlush(h);FileClose(h);
   double test[7];if(written==0 || !ReadPanelPreset(tmp,test)) return false;
   // Backup first. Keep original in place until a validated replacement is ready.
   if(FileIsExist(path) && !FileCopy(path,0,bak,FILE_REWRITE)) return false;
   return FileMove(tmp,0,path,FILE_REWRITE);
}
bool LoadPanelPreset(string name)
{
   g_armed=false;
   if(!SafeName(name)) return false;
   double v[7];if(!ReadPanelPreset(PanelRoot()+name+".ini",v)) return false;
   cfg_InpBeTriggerR=v[0];cfg_InpBEBufferPts=v[1];cfg_InpEnableTrailing=(v[2]==1);
   cfg_InpTrailStartR=v[3];cfg_InpTrailGapR=v[4];cfg_InpTrailAtrMult=v[5];cfg_InpTrailMinStepR=v[6];
   g_policy=PolicySignature();return true;
}
void OnChartEvent(const int id,const long &lparam,const double &dparam,const string &sparam)
{
   if(id!=CHARTEVENT_OBJECT_CLICK) return;
   if(sparam=="MM132_UI_save") g_preset_status=SavePanelPreset(PanelName())?"Saved and validated":"Save failed; check name/path/Journal";
   if(sparam=="MM132_UI_load") g_preset_status=LoadPanelPreset(PanelName())?"Loaded preview; management paused":"Load rejected; management paused, configuration unchanged";
   if(sparam=="MM132_UI_arm") { if(!InpDryRun) g_armed=!g_armed;g_preset_status=InpDryRun?"Set InpDryRun=false in inputs before arming":(g_armed?"Management armed":"Management paused"); }
   if(sparam=="MM132_UI_trade") g_settings=false;
   if(sparam=="MM132_UI_settings") g_settings=true;
   if(ObjectFind(0,sparam)>=0) ObjectSetInteger(0,sparam,OBJPROP_STATE,false);
   PanelDraw();
}
