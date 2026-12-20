#property strict
#property version "2.03"
#property description "Reviewed cash-risk manual manager. Demo/hedging, manual magic 0, preview by default. No entries."
#include <Trade/Trade.mqh>
#include "MST2_Policy.mqh"
#include "MM131_Policy.mqh"

enum ENUM_MST_TARGET_MODE
{
   MST_TARGET_ONE_R=0,             // Hard TP at original entry-to-SL distance; no cost overlay.
   MST_TARGET_RULES_OR_ONE_R=1,     // Cost rules when available; otherwise original-SL 1R.
   MST_TARGET_RULES_ONLY=2,        // No fallback if cost calculation is unavailable.
   MST_TARGET_ONE_R_PLUS_CASH=3    // Original monetary R + fixed account-currency profit.
};

input long InpAllowedLogin=1144985;
input bool InpDryRun=true;
input bool InpEnableManagement=false;
input bool InpOnlyCurrentSymbol=true;
input long InpMagicFilter=0;               // Manual only; other values rejected.
input bool InpAdoptExisting=false;         // Otherwise positions open at attachment are excluded.
input double InpRiskUSD=10.0;             // Gross price loss budget, USD account only; fees extra.
input bool InpFailClosedOnCalcError=true;
input bool InpAllowFallbackSL=false;
input double InpFallbackSL_USD=5.0;
input double InpCommissionPerLotRT=6.0;    // User-supplied estimate, not detected broker fees.
input bool InpIncludeSpreadInTP=true;
input double InpMaxSpreadCashForTP=1.50;   // Max spread overlay in TP1, account currency (was 60 raw points).
input string InpSymbolSpreadCapMap="";     // Optional per-symbol cash overrides, e.g. "XAUUSD-VIP:2.50,BTCUSD:3.00".
input bool InpAlertUnprotectedSL=true;     // Print when a managed ticket is left with no broker SL.
input int InpUnprotectedAlertSec=60;       // Minimum seconds between repeat unprotected notices per position.
input bool InpOverwriteExisting=false;    // Allows replacing existing TP; never loosens an SL.
input ENUM_MST_TARGET_MODE InpTargetMode=MST_TARGET_ONE_R_PLUS_CASH;
input double InpTargetExtraCash=2.0;       // USD per position, not per lot; replaces fee/spread overlay.
input bool InpApplyOneRToExistingPlans=true; // Explicit target-only migration; original SL/R are retained.
input bool InpUseExistingSLForTPFallback=true;
input bool InpEnableTrailAfterTP1=false;
input double InpPartialPctAtTP1=0.0;
input int InpConfirmTicksForTP1=2;
input int InpAtrPeriod=14;
input double InpTrailAtrMult=1.5;
input int InpTrailFallbackPts=150;
input int InpTrailMinDeltaPts=20;
input int InpMaxQuoteAgeSec=10;
input int InpRetrySeconds=3;
input int InpPruneIntervalSec=300;         // Housekeeping only; not part of the policy fingerprint.

struct AtrEntry { string symbol; int handle; };
CTrade trade;
AtrEntry g_atr[];
long g_login=0;
string g_server,g_lock,g_prefix,g_status;
double g_owner=0;
uint g_policy=0;
uint g_legacy_policy=0;
bool g_storage_failed=false;
ulong g_existing[];
ulong g_absent[];

uint Fingerprint(string text)
{
   uint value=17;
   for(int i=0;i<StringLen(text);i++) value=value*31+(uint)StringGetCharacter(text,i);
   return value;
}
//--- Policy fingerprint. Fields that cannot affect behaviour in the active mode
//--- are excluded, so a no-op input change cannot pause a frozen plan.
uint PolicyHash()
{
   string policy=StringFormat("%s|%.8f|%.8f|%d|%.8f|%s|%d|%d|%.8f|%d|%d|%.8f|%d|%d|%d",
      EnumToString(_Period),InpRiskUSD,InpCommissionPerLotRT,(int)InpIncludeSpreadInTP,
      InpMaxSpreadCashForTP,InpSymbolSpreadCapMap,(int)InpEnableTrailAfterTP1,InpAtrPeriod,
      InpTrailAtrMult,InpTrailFallbackPts,InpTrailMinDeltaPts,InpFallbackSL_USD,
      (int)InpFailClosedOnCalcError,(int)InpAllowFallbackSL,InpConfirmTicksForTP1);
   string tail="|TPMODE="+(string)(int)InpTargetMode;
   if(InpTargetMode==MST_TARGET_ONE_R_PLUS_CASH) tail+="|EXTRA="+DoubleToString(InpTargetExtraCash,8);
   return Fingerprint((string)Fingerprint(policy)+tail);
}
//--- The v2.02 formula, retained only so an existing frozen plan can adopt the
//--- current formula without being paused or rebased.
uint LegacyPolicyHash()
{
   string policy=StringFormat("%s|%.8f|%.8f|%d|%.8f|%s|%d|%.8f|%d|%.8f|%d|%d|%.8f|%d|%d|%d",
      EnumToString(_Period),InpRiskUSD,InpCommissionPerLotRT,(int)InpIncludeSpreadInTP,
      InpMaxSpreadCashForTP,InpSymbolSpreadCapMap,(int)InpEnableTrailAfterTP1,InpPartialPctAtTP1,InpAtrPeriod,
      InpTrailAtrMult,InpTrailFallbackPts,InpTrailMinDeltaPts,InpFallbackSL_USD,
      (int)InpFailClosedOnCalcError,(int)InpAllowFallbackSL,InpConfirmTicksForTP1);
   return Fingerprint((string)Fingerprint(policy)+"|TPMODE="+(string)(int)InpTargetMode+"|EXTRA="+DoubleToString(InpTargetExtraCash,8));
}
string Key(ulong id,string field) { return g_prefix+(string)id+"_"+field; }
bool Has(ulong id,string field) { return GlobalVariableCheck(Key(id,field)); }
double Get(ulong id,string field) { return GlobalVariableGet(Key(id,field)); }
bool Put(ulong id,string field,double value)
{
   if(GlobalVariableSet(Key(id,field),value)==0)
   { g_storage_failed=true; Print("MST2 storage failure; all management paused"); return false; }
   return true;
}
bool ContextAllowed()
{
   return AccountInfoInteger(ACCOUNT_LOGIN)==g_login &&
          AccountInfoString(ACCOUNT_SERVER)==g_server &&
          AccountInfoInteger(ACCOUNT_TRADE_MODE)==ACCOUNT_TRADE_MODE_DEMO &&
          AccountInfoInteger(ACCOUNT_MARGIN_MODE)==ACCOUNT_MARGIN_MODE_RETAIL_HEDGING &&
          AccountInfoString(ACCOUNT_CURRENCY)=="USD";
}
bool Authorized(ulong ticket,ulong id)
{
   return ContextAllowed() && PositionSelectByTicket(ticket) &&
          (ulong)PositionGetInteger(POSITION_IDENTIFIER)==id &&
          PositionGetInteger(POSITION_MAGIC)==0 &&
          (!InpOnlyCurrentSymbol || PositionGetString(POSITION_SYMBOL)==_Symbol);
}
bool Writable(ulong ticket,ulong id)
{
   return !InpDryRun && InpEnableManagement && !g_storage_failed &&
          GlobalVariableCheck(g_lock) && GlobalVariableGet(g_lock)==g_owner &&
          Authorized(ticket,id);
}
void Warn(ulong id,string text)
{
   if(!Has(id,"WARN") || TimeCurrent()-Get(id,"WARN")>=30)
   { PrintFormat("MST2 #%I64u: %s",id,text); Put(id,"WARN",(double)TimeCurrent()); }
}
//--- A skipped plan can leave a manual ticket with no broker SL at all.
//--- That is a distinct, actionable state, not a passive "handled" one.
void NotifyUnprotected(ulong ticket,ulong id,string sym,string reason)
{
   if(!InpAlertUnprotectedSL) return;
   if(!PositionSelectByTicket(ticket)) return;
   if(PositionGetDouble(POSITION_SL)>0.0) return;
   if(Has(id,"UNPROT") && TimeCurrent()-Get(id,"UNPROT")<InpUnprotectedAlertSec) return;
   Put(id,"UNPROT",(double)TimeCurrent());
   PrintFormat("MST2 #%I64u (%s): UNPROTECTED - no broker SL (%s)",id,sym,reason);
}
//--- Skip path: log the reason, then flag the ticket if it truly has no SL.
bool SkipPlan(ulong ticket,ulong id,string sym,string reason)
{
   Warn(id,reason);
   NotifyUnprotected(ticket,id,sym,reason);
   return false;
}
//--- Count managed magic-0 tickets currently carrying no broker SL.
int UnprotectedCount()
{
   int n=0;
   for(int i=0;i<PositionsTotal();i++)
   {
      ulong t=PositionGetTicket(i);
      if(t==0) continue;
      if(PositionGetInteger(POSITION_MAGIC)!=0) continue;
      if(PositionGetDouble(POSITION_SL)<=0.0) n++;
   }
   return n;
}
bool Modify(ulong ticket,ulong id,double sl,double tp)
{
   if(!Writable(ticket,id)) return false;
   if(!MathIsValidNumber(sl) || !MathIsValidNumber(tp) || sl<=0 || tp<0) return false;
   int side=PositionGetInteger(POSITION_TYPE)==POSITION_TYPE_BUY?1:-1;
   double currentSL=PositionGetDouble(POSITION_SL);
   // Re-read immediately before sending: an external improvement must survive.
   if(currentSL>0) sl=side==1?MathMax(sl,currentSL):MathMin(sl,currentSL);
   if(Has(id,"RETRY") && TimeCurrent()-Get(id,"RETRY")<InpRetrySeconds) return false;
   if(!Put(id,"RETRY",(double)TimeCurrent())) return false;
   string sym=PositionGetString(POSITION_SYMBOL);
   if(!trade.SetTypeFillingBySymbol(sym)) return false;
   bool sent=trade.PositionModify(ticket,sl,tp);
   uint result=trade.ResultRetcode();
   if(!sent || (result!=TRADE_RETCODE_DONE && result!=TRADE_RETCODE_NO_CHANGES))
   { Warn(id,"modify rejected: "+trade.ResultRetcodeDescription()); return false; }
   return true;
}
bool MoneyPrice(string sym,int side,double entry,double volume,double money,
                bool profit,double &price)
{
   price=0;
   double tick=SymbolInfoDouble(sym,SYMBOL_TRADE_TICK_SIZE);
   if(tick<=0 || volume<=0 || money<=0 || !MathIsValidNumber(money)) return false;
   ENUM_ORDER_TYPE type=side==1?ORDER_TYPE_BUY:ORDER_TYPE_SELL;
   double direction=profit?side:-side;
   double low=0,high=tick,value=0;
   bool bracket=false;
   for(int i=0;i<60;i++)
   {
      double candidate=entry+direction*high;
      if(candidate<=0 || !OrderCalcProfit(type,sym,volume,entry,candidate,value) ||
         !MathIsValidNumber(value)) return false;
      double magnitude=profit?value:-value;
      if(magnitude<0) return false;
      if(magnitude>=money) { bracket=true; break; }
      high*=2;
   }
   if(!bracket) return false;
   for(int i=0;i<64;i++)
   {
      double mid=(low+high)*0.5;
      if(!OrderCalcProfit(type,sym,volume,entry,entry+direction*mid,value)) return false;
      if((profit?value:-value)<money) low=mid; else high=mid;
   }
   price=entry+direction*((low+high)*0.5);
   return price>0 && MathIsValidNumber(price);
}
double Clearance(string sym,double point,double tick)
{
   long stops=SymbolInfoInteger(sym,SYMBOL_TRADE_STOPS_LEVEL);
   long freeze=SymbolInfoInteger(sym,SYMBOL_TRADE_FREEZE_LEVEL);
   return (double)MathMax(stops,freeze)*point+tick;
}
//--- Spread overlay is capped in account currency, not raw points, so a
//--- 5-digit FX pair and a 2-digit gold contract face equivalent friction.
double GetSpreadCashCap(string symbol)
{
   string items[];
   int n=StringSplit(InpSymbolSpreadCapMap,',',items);
   for(int i=0;i<n;i++)
   {
      string pair[];
      if(StringSplit(items[i],':',pair)==2)
      {
         string key=pair[0];
         StringTrimLeft(key); StringTrimRight(key);
         if(key==symbol)
         {
            double val=StringToDouble(pair[1]);
            if(val>=0.0 && MathIsValidNumber(val)) return val;
         }
      }
   }
   return MathMax(0.0,InpMaxSpreadCashForTP);
}
//--- Live spread converted to cash for this volume, capped, then returned as
//--- a per-lot price offset. Returns 0 when the symbol cannot be valued.
double CalcCappedSpreadOverlayPrice(string symbol,double volume)
{
   double bid=SymbolInfoDouble(symbol,SYMBOL_BID);
   double ask=SymbolInfoDouble(symbol,SYMBOL_ASK);
   double tickSize=SymbolInfoDouble(symbol,SYMBOL_TRADE_TICK_SIZE);
   double tickValue=SymbolInfoDouble(symbol,SYMBOL_TRADE_TICK_VALUE);
   return MST2SpreadOverlayPrice(MathMax(0.0,ask-bid),tickSize,tickValue,volume,GetSpreadCashCap(symbol));
}
bool BuildPlan(ulong ticket,ulong id,string sym,int side,MqlTick &quote)
{
   double entry=PositionGetDouble(POSITION_PRICE_OPEN),volume=PositionGetDouble(POSITION_VOLUME);
   double currentSL=PositionGetDouble(POSITION_SL),currentTP=PositionGetDouble(POSITION_TP);
   double tick=SymbolInfoDouble(sym,SYMBOL_TRADE_TICK_SIZE),point=SymbolInfoDouble(sym,SYMBOL_POINT);
   if(tick<=0 || point<=0 || volume<=0 || entry<=0) return false;
   if(currentTP>0 && !InpOverwriteExisting)
   { Warn(id,"existing TP preserved; explicit overwrite opt-in required to adopt this plan"); return false; }
   double sl=0;
   bool preserveStop=(currentSL>0 && !InpOverwriteExisting);
   if(preserveStop) sl=currentSL;
   else if(!MoneyPrice(sym,side,entry,volume,InpRiskUSD,false,sl))
   {
      if(InpFailClosedOnCalcError || !InpAllowFallbackSL ||
         !MoneyPrice(sym,side,entry,volume,InpFallbackSL_USD,false,sl))
         return SkipPlan(ticket,id,sym,"cannot verify monetary stop; no modification");
   }
   sl=NormalizeDouble(MST2StopRound(side,sl,tick),(int)SymbolInfoInteger(sym,SYMBOL_DIGITS));
   // Existing protection can only be kept or tightened, even with overwrite enabled.
   if(currentSL>0)
      sl=!InpOverwriteExisting?currentSL:(side==1?MathMax(sl,currentSL):MathMin(sl,currentSL));
   if((entry-sl)*side<=0) return SkipPlan(ticket,id,sym,"existing SL has no recoverable original loss risk");
   double cash=0;
   bool cashKnown=OrderCalcProfit(side==1?ORDER_TYPE_BUY:ORDER_TYPE_SELL,sym,volume,entry,sl,cash) &&
                  MathIsValidNumber(cash) && cash<0;
   cash=cashKnown?-cash:0;
   if(!cashKnown && (!InpUseExistingSLForTPFallback || !preserveStop ||
      InpTargetMode==MST_TARGET_RULES_ONLY || InpEnableTrailAfterTP1))
      return SkipPlan(ticket,id,sym,"cannot verify monetary risk and no existing-SL TP fallback is authorized");
   double budget=InpRiskUSD;
   if(cash>budget+0.01) return SkipPlan(ticket,id,sym,"stop exceeds requested price-loss budget");
   double tp=MST2OneR(side,entry,sl);
   if(tp<=0) return false;
   if(InpTargetMode==MST_TARGET_ONE_R_PLUS_CASH)
   {
      double cashTP=0;
      if(cashKnown && MoneyPrice(sym,side,entry,volume,MST2TargetCash(cash,InpTargetExtraCash),true,cashTP)) tp=cashTP;
      else if(InpUseExistingSLForTPFallback)
         Warn(id,"1R + cash conversion unavailable; using original-SL 1R only (extra cash NOT included)");
      else return false;
   }
   else if(InpTargetMode!=MST_TARGET_ONE_R)
   {
      double rulesTP=0;
      bool rulesOK=cashKnown && MoneyPrice(sym,side,entry,volume,cash+InpCommissionPerLotRT*volume,true,rulesTP);
      if(rulesOK)
      {
         double spread=InpIncludeSpreadInTP?CalcCappedSpreadOverlayPrice(sym,volume):0.0;
         tp=rulesTP+side*spread;
      }
      else if(InpTargetMode==MST_TARGET_RULES_ONLY) return false;
      else Warn(id,"cost rules unavailable; using original-SL 1R target");
   }
   if(!cashKnown) Warn(id,"TP-only fallback from existing SL; monetary risk is unverified");
   tp=NormalizeDouble(MST2TargetRound(side,tp,tick),(int)SymbolInfoInteger(sym,SYMBOL_DIGITS));
   double clear=Clearance(sym,point,tick);
   if(!MST2StopValid(side,sl,quote.bid,quote.ask,clear))
      return SkipPlan(ticket,id,sym,"cash-budget SL is inside broker clearance; refusing to widen risk");
   if(!InpEnableTrailAfterTP1 && (side==1?tp<=quote.ask+clear:tp>=quote.bid-clear))
   { Warn(id,"hard TP already reached or inside broker clearance"); return false; }
   // Durable plan precedes broker request; restarts resume these exact prices.
   Put(id,"POLICY",g_policy); Put(id,"ENTRY",entry); Put(id,"SIDE",side);
   Put(id,"V0",volume); Put(id,"SL",sl); Put(id,"TP1",tp); Put(id,"CASHR",cash);
   Put(id,"CNT",0); Put(id,"QUOTE",0); Put(id,"HIT",0); Put(id,"PART",0);
   if(!g_storage_failed) Put(id,"READY",201);
   GlobalVariablesFlush();
   return !g_storage_failed;
}
int AtrHandle(string sym)
{
   for(int i=0;i<ArraySize(g_atr);i++) if(g_atr[i].symbol==sym)
   {
      if(g_atr[i].handle==INVALID_HANDLE) g_atr[i].handle=iATR(sym,_Period,InpAtrPeriod);
      return g_atr[i].handle;
   }
   int n=ArraySize(g_atr); ArrayResize(g_atr,n+1);
   g_atr[n].symbol=sym; g_atr[n].handle=iATR(sym,_Period,InpAtrPeriod);
   return g_atr[n].handle;
}
void Partial(ulong ticket,ulong id,string sym,double volume)
{
   if(InpPartialPctAtTP1<=0 || Get(id,"PART")!=0) return;
   double step=SymbolInfoDouble(sym,SYMBOL_VOLUME_STEP),minv=SymbolInfoDouble(sym,SYMBOL_VOLUME_MIN);
   if(step<=0 || minv<=0) return;
   double amount=NormalizeDouble(MathFloor(Get(id,"V0")*InpPartialPctAtTP1/100.0/step+1e-9)*step,8);
   if(amount<minv || volume-amount<minv)
   { Put(id,"PART",3); Warn(id,"partial skipped: broker minimum volume"); return; }
   if(!Writable(ticket,id) || !trade.SetTypeFillingBySymbol(sym)) return;
   // Write-ahead attempt marker prevents a repeated reduction after a crash.
   if(!Put(id,"PART",1)) return;
   GlobalVariablesFlush();
   bool sent=trade.PositionClosePartial(ticket,amount);
   uint rc=trade.ResultRetcode();
   Put(id,"PART",sent && (rc==TRADE_RETCODE_DONE || rc==TRADE_RETCODE_DONE_PARTIAL)?2:3);
   GlobalVariablesFlush();
   PrintFormat("MST2 partial attempt #%I64u ret=%u; no automatic repeat",id,rc);
}
void Manage(ulong ticket)
{
   if(!PositionSelectByTicket(ticket)) return;
   ulong id=(ulong)PositionGetInteger(POSITION_IDENTIFIER);
   if(!Writable(ticket,id)) return;
   if(!InpAdoptExisting && !Has(id,"READY"))
      for(int i=0;i<ArraySize(g_existing);i++) if(g_existing[i]==id) return;
   string sym=PositionGetString(POSITION_SYMBOL);
   int side=PositionGetInteger(POSITION_TYPE)==POSITION_TYPE_BUY?1:-1;
   MqlTick q;
   if(!SymbolInfoTick(sym,q) || q.bid<=0 || q.ask<q.bid || q.time_msc<=0 ||
      TimeTradeServer()-q.time>InpMaxQuoteAgeSec || TimeTradeServer()<q.time) return;
   if(!Has(id,"READY"))
   {
      if(Has(id,"INIT_RETRY") && TimeCurrent()-Get(id,"INIT_RETRY")<InpRetrySeconds) return;
      if(!Put(id,"INIT_RETRY",(double)TimeCurrent()) || !BuildPlan(ticket,id,sym,side,q)) return;
   }
   string required[]={"POLICY","ENTRY","SIDE","V0","SL","TP1","CASHR","CNT","QUOTE","HIT","PART"};
   for(int i=0;i<ArraySize(required);i++)
      if(!Has(id,required[i]) || !MathIsValidNumber(Get(id,required[i])))
      { Warn(id,"incomplete frozen plan; management paused"); return; }
   if(Get(id,"READY")!=201 || Get(id,"SL")<=0 || Get(id,"TP1")<=0 || Get(id,"CASHR")<0)
   { Warn(id,"invalid frozen plan; management paused"); return; }
   if(g_storage_failed) return;
   if(Get(id,"ENTRY")!=PositionGetDouble(POSITION_PRICE_OPEN) ||
      Get(id,"SIDE")!=side || PositionGetDouble(POSITION_VOLUME)>Get(id,"V0")+1e-8)
   { Warn(id,"frozen plan mismatch; management paused for this position"); return; }
   double point=SymbolInfoDouble(sym,SYMBOL_POINT),tick=SymbolInfoDouble(sym,SYMBOL_TRADE_TICK_SIZE);
   if(point<=0 || tick<=0) return;
   if(Get(id,"POLICY")!=g_policy)
   {
      if(Get(id,"POLICY")==g_legacy_policy)
      {
         //--- Same inputs, current formula: adopt the hash without touching prices.
         if(!Put(id,"POLICY",g_policy)) return;
         GlobalVariablesFlush();
         PrintFormat("MST2 #%I64u: policy fingerprint migrated to v2.03; frozen prices retained",id);
      }
      else if((InpTargetMode!=MST_TARGET_ONE_R && InpTargetMode!=MST_TARGET_ONE_R_PLUS_CASH) ||
         InpEnableTrailAfterTP1 || !InpApplyOneRToExistingPlans)
      { Warn(id,"policy mismatch; retain original settings or explicitly choose hard 1R migration"); return; }
      else
      {
      double migrated=MST2OneR(side,Get(id,"ENTRY"),Get(id,"SL"));
      if(migrated<=0) return;
      if(InpTargetMode==MST_TARGET_ONE_R_PLUS_CASH)
      {
         double originalPnl=0,cashTP=0;
         bool cashOK=OrderCalcProfit(side==1?ORDER_TYPE_BUY:ORDER_TYPE_SELL,sym,Get(id,"V0"),
                                    Get(id,"ENTRY"),Get(id,"SL"),originalPnl) &&
                     MathIsValidNumber(originalPnl) && originalPnl<0 &&
                     MoneyPrice(sym,side,Get(id,"ENTRY"),Get(id,"V0"),MST2TargetCash(-originalPnl,InpTargetExtraCash),true,cashTP);
         if(cashOK) migrated=cashTP;
         else if(InpUseExistingSLForTPFallback)
            Warn(id,"target migration uses 1R only: cannot verify additional cash conversion");
         else return;
      }
      migrated=NormalizeDouble(MST2TargetRound(side,migrated,tick),(int)SymbolInfoInteger(sym,SYMBOL_DIGITS));
      if(!Put(id,"TP1",migrated)) return;
      GlobalVariablesFlush();
      if(!Put(id,"POLICY",g_policy)) return;
      GlobalVariablesFlush();
      PrintFormat("MST2 #%I64u: target-only migration to hard TP %.8f (%s); original SL retained",
                  id,migrated,EnumToString(InpTargetMode));
      }
   }
   double sl=PositionGetDouble(POSITION_SL),tp=PositionGetDouble(POSITION_TP);
   double desired=Get(id,"SL"),clear=Clearance(sym,point,tick);
   // Establish protection before counting TP1. Never remove TP without a valid SL.
   if(sl<=0 || MST2Tightens(side,sl,desired,tick*0.5))
   {
      if(!MST2StopValid(side,desired,q.bid,q.ask,clear))
      { Warn(id,"frozen initial stop no longer executable; no replacement risk invented"); return; }
      if(!Modify(ticket,id,desired,InpEnableTrailAfterTP1?0:Get(id,"TP1"))) return;
      if(!Authorized(ticket,id)) return;
      sl=PositionGetDouble(POSITION_SL); tp=PositionGetDouble(POSITION_TP);
   }
   if(!InpEnableTrailAfterTP1)
   {
      double target=Get(id,"TP1");
      if(MathAbs(tp-target)>tick*0.5 && (side==1?target>q.ask+clear:target<q.bid-clear))
         Modify(ticket,id,sl,target);
      return;
   }
   // Runner mode uses a virtual milestone; a hard TP would defeat the latch.
   if(tp>0) { if(!Modify(ticket,id,sl,0)) return; }
   if(Get(id,"HIT")==0)
   {
      bool fresh=(double)q.time_msc>Get(id,"QUOTE");
      bool beyond=side==1?q.bid>=Get(id,"TP1"):q.ask<=Get(id,"TP1");
      int count=MST2Count(beyond,fresh,(int)Get(id,"CNT"));
      if(fresh) Put(id,"QUOTE",(double)q.time_msc);
      if(fresh || count!=(int)Get(id,"CNT")) Put(id,"CNT",count);
      if(count<InpConfirmTicksForTP1 || g_storage_failed) return;
      if(!Put(id,"HIT",1)) return;
      GlobalVariablesFlush();
      PrintFormat("MST2 TP1 latched #%I64u: %d distinct symbol quote timestamps",id,count);
   }
   Partial(ticket,id,sym,PositionGetDouble(POSITION_VOLUME));
   if(!Authorized(ticket,id) || g_storage_failed) return;
   sl=PositionGetDouble(POSITION_SL);
   double distance=InpTrailFallbackPts*point,buf[1];
   int handle=AtrHandle(sym);
   if(handle!=INVALID_HANDLE && CopyBuffer(handle,0,1,1,buf)==1 && MathIsValidNumber(buf[0]) && buf[0]>0)
      distance=buf[0]*InpTrailAtrMult;
   distance=MathMax(distance,clear+tick);
   double candidate=MST2TrailRound(side,(side==1?q.bid:q.ask)-side*distance,tick);
   candidate=NormalizeDouble(candidate,(int)SymbolInfoInteger(sym,SYMBOL_DIGITS));
   if(MST2StopValid(side,candidate,q.bid,q.ask,clear) &&
      MST2Tightens(side,sl,candidate,MathMax(tick,InpTrailMinDeltaPts*point)))
      Modify(ticket,id,candidate,0);
}
//--- Housekeeping: drop frozen keys whose position no longer exists. A ticket
//--- absent for one sweep is only a candidate; it must stay absent for a second
//--- sweep before its keys are deleted, so a transient read failure cannot
//--- discard a live plan. Live plans are never touched.
void PruneOrphans()
{
   ulong seen[];
   int n=PositionsTotal();
   ArrayResize(seen,n);
   for(int i=0;i<n;i++) seen[i]=(ulong)PositionGetInteger(POSITION_IDENTIFIER);
   for(int i=0;i<ArraySize(g_absent);i++)
   {
      bool present=false;
      for(int j=0;j<n;j++) if(seen[j]==g_absent[i]) { present=true; break; }
      if(present) continue;
      string base=g_prefix+(string)g_absent[i]+"_";
      int total=GlobalVariablesTotal(),removed=0;
      for(int k=total-1;k>=0;k--)
      {
         string name=GlobalVariableName(k);
         if(StringFind(name,base)!=0) continue;
         if(GlobalVariableDel(name)) removed++;
      }
      if(removed>0) PrintFormat("MST2 prune: removed %d orphaned keys for closed position #%I64u",removed,g_absent[i]);
   }
   ArrayResize(g_absent,0);
   for(int i=0;i<n;i++)
   {
      bool known=false;
      for(int j=0;j<ArraySize(g_existing);j++) if(g_existing[j]==seen[i]) { known=true; break; }
      if(known) continue;
      int m=ArraySize(g_absent); ArrayResize(g_absent,m+1); g_absent[m]=seen[i];
   }
}
int OnInit()
{
   g_login=AccountInfoInteger(ACCOUNT_LOGIN); g_server=AccountInfoString(ACCOUNT_SERVER);
   if(g_login!=InpAllowedLogin || !ContextAllowed())
   { Print("MST2 requires authorized USD demo hedging account"); return INIT_FAILED; }
   if(InpMagicFilter!=0 || InpRiskUSD<=0 || !MathIsValidNumber(InpRiskUSD) ||
      InpCommissionPerLotRT<0 || !MathIsValidNumber(InpCommissionPerLotRT) ||
      InpFallbackSL_USD<=0 || !MathIsValidNumber(InpFallbackSL_USD) ||
      !MathIsValidNumber(InpPartialPctAtTP1) || InpPartialPctAtTP1<0 || InpPartialPctAtTP1>=100 ||
      InpConfirmTicksForTP1<1 || InpAtrPeriod<1 || InpTrailAtrMult<=0 || !MathIsValidNumber(InpTrailAtrMult) ||
      InpTrailFallbackPts<1 || InpTrailMinDeltaPts<0 || InpMaxSpreadCashForTP<0 ||
      !MathIsValidNumber(InpMaxSpreadCashForTP) || InpUnprotectedAlertSec<1 ||
      InpMaxQuoteAgeSec<1 || InpRetrySeconds<1 || InpPruneIntervalSec<1 ||
      InpTargetExtraCash<0 || !MathIsValidNumber(InpTargetExtraCash) ||
      (!InpEnableTrailAfterTP1 && InpPartialPctAtTP1>0) ||
      ((InpTargetMode==MST_TARGET_ONE_R || InpTargetMode==MST_TARGET_ONE_R_PLUS_CASH) && InpEnableTrailAfterTP1) ||
      InpTargetMode<MST_TARGET_ONE_R || InpTargetMode>MST_TARGET_ONE_R_PLUS_CASH) return INIT_PARAMETERS_INCORRECT;
   g_prefix="MST2_"+(string)g_login+"_"+(string)Fingerprint(g_server)+"_";
   g_lock="MM131_LOCK_"+(string)g_login; g_owner=(double)ChartID();
   double holder=0;
   if(MM131AcquireAccountLock(g_lock,g_owner,holder)!=1)
   { g_lock=""; Print("MST2 blocked: remove the existing manual manager first; account lock held"); return INIT_FAILED; }
   g_policy=PolicyHash();
   g_legacy_policy=LegacyPolicyHash();
   for(int i=0;i<PositionsTotal();i++)
   {
      if(PositionGetTicket(i)==0) continue;
      int n=ArraySize(g_existing); ArrayResize(g_existing,n+1);
      g_existing[n]=(ulong)PositionGetInteger(POSITION_IDENTIFIER);
   }
   trade.SetAsyncMode(false); trade.SetDeviationInPoints(20);
   EventSetTimer(InpPruneIntervalSec);
   g_status="MST2_STATUS_"+(string)ChartID();
   ObjectCreate(0,g_status,OBJ_LABEL,0,0,0);
   ObjectSetInteger(0,g_status,OBJPROP_XDISTANCE,12);
   ObjectSetInteger(0,g_status,OBJPROP_YDISTANCE,170);
   ObjectSetInteger(0,g_status,OBJPROP_COLOR,clrSilver);
   ObjectSetInteger(0,g_status,OBJPROP_SELECTABLE,false);
   ObjectSetString(0,g_status,OBJPROP_TEXT,"MST2 v2.03 | "+(InpEnableTrailAfterTP1?"VIRTUAL TP1":"HARD TP")+" | manual only | "+
      (InpDryRun || !InpEnableManagement?"PREVIEW: no trade requests":"DEMO MANAGEMENT ENABLED")+
      (UnprotectedCount()>0?" | UNPROTECTED:"+(string)UnprotectedCount():""));
   PrintFormat("MST2 v2.03 installed: manual-only; mode=%s; target=%s; no entry placement",
      InpEnableTrailAfterTP1?"virtual TP1 runner":"hard broker TP",EnumToString(InpTargetMode));
   return INIT_SUCCEEDED;
}
void OnTick()
{
   if(InpDryRun || !InpEnableManagement) return;
   if(!ContextAllowed() || g_storage_failed) return;
   for(int i=PositionsTotal()-1;i>=0;i--) { ulong t=PositionGetTicket(i); if(t>0) Manage(t); }
}
void OnTimer()
{
   if(InpDryRun || !InpEnableManagement || g_storage_failed || g_prefix=="") return;
   if(!ContextAllowed()) return;
   PruneOrphans();
}
void OnDeinit(const int reason)
{
   EventKillTimer();
   if(g_status!="") ObjectDelete(0,g_status);
   for(int i=0;i<ArraySize(g_atr);i++) if(g_atr[i].handle!=INVALID_HANDLE) IndicatorRelease(g_atr[i].handle);
   if(g_lock!="" && GlobalVariableCheck(g_lock) && GlobalVariableGet(g_lock)==g_owner)
      GlobalVariableSetOnCondition(g_lock,0,g_owner);
   // Persistent plans are deliberately retained; no other chart's state is deleted.
}
