// Project-defined, tester-only rulebook variants. No canonical-profit claim.
// UPGRADE_STRATEGY: 0 NY4H, 1 Pivot, 2 BTC Bias, 3 BackBurner.
#include <Trade/Trade.mqh>
#include "BacktestControls.mqh"
#include "RulebookMath.mqh"

input double InpRiskPct=0.25;
input bool InpDiagnosticFixedLots=false; // Separate execution-only experiment
input int InpNYShiftHours=-7; // NY = broker + shift; historical winter profile
input int InpNYRangeStart=8;
input int InpNYRangeEnd=12;
input int InpNYEntryEnd=16;
input int InpNYTargetMode=0; // 0 midpoint; 1 opposite boundary
input int InpConfirmBars=3;
input double InpMinRewardRisk=1.5;
input double InpTargetR=2.0;
input double InpStopATRBuffer=0.1;
input double InpSpreadBufferMult=1.5;
input double InpMaxSpreadStopPct=15.0;
input int InpStructuralBars=5;
input double InpRejectionWickBody=1.0;
input int InpLiquidityBars=20;
input int InpStallMinutes=30;
input double InpStallMinR=0.5;
input int InpMaxHoldMinutes=60;
input int InpContextHours=3;
input double InpImpulseATR=1.5;
input double InpStrongImpulseATR=2.0;
input int InpImpulseBreakoutBars=3;
input double InpOversold=30.0;
input double InpStrongOversold=40.0;
input int InpSlippagePoints=20;
input ulong InpMagicBase=2026121510;

CTrade uTrade;
int uAtr=INVALID_HANDLE,uHAtr=INVALID_HANDLE,uH20=INVALID_HANDLE,uH50=INVALID_HANDLE;
int u21=INVALID_HANDLE,u55=INVALID_HANDLE,u100=INVALID_HANDLE,uRsi=INVALID_HANDLE,uHRsi=INVALID_HANDLE;
datetime uLastBar=0,uLastH1=0;
ulong uMagic=0,uTicket=0;
double uInitialRisk=0,uInitialSL=0;
bool uPartialDone=false,uStallChecked=false;
int uDate=0,uSetupDir=0,uAge=0;
double uRangeHigh=0,uRangeLow=0,uExtreme=0,uStructure=0,uSetupSL=0;
bool uRangeLocked=false,uReentered=false,uContext=false,uArmed=false;
datetime uContextStart=0;
datetime uSetupBar=0;
double uContextLevel=0,uThreshold=30,uPullbackLow=0;
int uBars=0,uSignals=0,uOrders=0,uBlocks=0,uWaits=0;

void ULog(string reason) { PrintFormat("UPGRADE strategy=%d %s",UPGRADE_STRATEGY,reason); }
bool URead(int handle,int shift,double &value)
{
 double x[1];
 if(CopyBuffer(handle,0,shift,1,x)!=1 || !MathIsValidNumber(x[0])) return false;
 value=x[0]; return true;
}
datetime UNY(datetime time) { return time+InpNYShiftHours*3600; }
int UDateKey(datetime time)
{
 MqlDateTime d; TimeToStruct(UNY(time),d); return d.year*10000+d.mon*100+d.day;
}
int UMinute(datetime time)
{ return RuleNYMinute(time,InpNYShiftHours); }
double UTick() { return SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE); }
double UDown(double price) { return RuleAlign(price,UTick(),_Digits,false); }
double UUp(double price) { return RuleAlign(price,UTick(),_Digits,true); }
double UBuffer(double atr,MqlTick &q) { return MathMax(2*UTick(),MathMax(InpStopATRBuffer*atr,InpSpreadBufferMult*(q.ask-q.bid))); }
bool UPosition()
{
 for(int i=PositionsTotal()-1;i>=0;i--)
 {
  ulong ticket=PositionGetTicket(i);
  if(ticket>0 && PositionGetString(POSITION_SYMBOL)==_Symbol && (ulong)PositionGetInteger(POSITION_MAGIC)==uMagic) return true;
 }
 return false;
}
bool UClose(string reason)
{
 bool ok=uTrade.PositionClose((ulong)PositionGetInteger(POSITION_TICKET));
 bool done=ok && (uTrade.ResultRetcode()==TRADE_RETCODE_DONE || uTrade.ResultRetcode()==TRADE_RETCODE_DONE_PARTIAL);
 ULog(StringFormat("EXIT reason=%s done=%d retcode=%u",reason,done,uTrade.ResultRetcode()));
 return done;
}

// Required calculations fail closed: no point/contract fallback presented as
// a verified broker specification. Risk budget excludes unpredictable slippage.
double USize(bool buy,double entry,double stop)
{
 double minimum=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN);
 double maximum=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MAX);
 double step=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP);
 if(minimum<=0 || maximum<minimum || step<=0) { ULog("BLOCK volume specification unavailable"); return 0; }
 if(InpDiagnosticFixedLots)
 {
  double volume=BTFixedVolume();
  if(volume<=0) ULog("BLOCK diagnostic volume invalid");
  return volume;
 }
 double loss=0;
 ResetLastError();
 if(!OrderCalcProfit(buy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL,_Symbol,minimum,entry,stop,loss) || loss>=-1e-10)
 { ULog(StringFormat("BLOCK stop-value calculation failed error=%d loss=%.8f",GetLastError(),loss)); return 0; }
 double budget=AccountInfoDouble(ACCOUNT_EQUITY)*InpRiskPct/100.0;
 if(-loss>budget+1e-8)
 { ULog(StringFormat("BLOCK minimum-volume risk %.4f exceeds budget %.4f",-loss,budget)); return 0; }
 double volume=RuleVolume(minimum,maximum,step,-loss,budget);
 double verified=0;
 if(volume<minimum || !OrderCalcProfit(buy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL,_Symbol,volume,entry,stop,verified) ||
    verified>=0 || -verified>budget+1e-8)
 { ULog("BLOCK rounded-volume risk validation"); return 0; }
 ULog(StringFormat("RISK volume=%.8f modeled_stop_loss=%.4f budget=%.4f",volume,-verified,budget));
 return volume;
}
bool UEnter(int direction,double stop,double target,double atr,string tag)
{
 uSignals++;
 if(!BTCanEnter(uMagic)) { uBlocks++; ULog("BLOCK session or entry halt"); return false; }
 if(UPosition()) { uBlocks++; ULog("BLOCK existing position"); return false; }
 MqlTick q;
 if(!SymbolInfoTick(_Symbol,q) || q.ask<=q.bid || q.bid<=0 || UTick()<=0)
 { uBlocks++; ULog("BLOCK quote/tick specification"); return false; }
 bool buy=direction>0;
 double entry=buy ? q.ask : q.bid;
 stop=buy ? UDown(stop) : UUp(stop);
 double risk=buy ? entry-stop : stop-entry;
 if(risk<=0) { uBlocks++; ULog("BLOCK wrong-side structural stop"); return false; }
 target=target>0 ? target : (buy ? entry+risk*InpTargetR : entry-risk*InpTargetR);
 target=buy ? UDown(target) : UUp(target);
 double reward=buy ? target-entry : entry-target;
 double minDistance=SymbolInfoInteger(_Symbol,SYMBOL_TRADE_STOPS_LEVEL)*_Point;
 if((buy ? q.bid-stop : stop-q.ask)<minDistance ||
    (buy ? target-q.bid : q.ask-target)<minDistance || !RuleRewardRisk(buy,entry,stop,target,InpMinRewardRisk))
 { uBlocks++; ULog(StringFormat("BLOCK stop/target distance or RR reward=%.4f risk=%.4f",reward,risk)); return false; }
 if(q.ask-q.bid>risk*InpMaxSpreadStopPct/100.0)
 { uBlocks++; ULog(StringFormat("BLOCK spread_stop_pct=%.2f",100*(q.ask-q.bid)/risk)); return false; }
 double volume=USize(buy,entry,stop);
 if(volume<=0) { uBlocks++; return false; }
 MqlTradeRequest request={}; MqlTradeCheckResult checked={};
 request.action=TRADE_ACTION_DEAL; request.symbol=_Symbol; request.magic=uMagic;
 request.type=buy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL; request.volume=volume;
 request.price=entry; request.sl=stop; request.tp=target; request.deviation=InpSlippagePoints;
 uint filling=(uint)SymbolInfoInteger(_Symbol,SYMBOL_FILLING_MODE);
 request.type_filling=(filling & SYMBOL_FILLING_FOK)!=0 ? ORDER_FILLING_FOK :
                      (filling & SYMBOL_FILLING_IOC)!=0 ? ORDER_FILLING_IOC : ORDER_FILLING_RETURN;
 if(!OrderCheck(request,checked) || (checked.retcode!=0 && checked.retcode!=TRADE_RETCODE_DONE) || checked.margin_free<0)
 { uBlocks++; ULog(StringFormat("BLOCK OrderCheck retcode=%u comment=%s",checked.retcode,checked.comment)); return false; }
 uTrade.SetTypeFilling(request.type_filling);
 bool sent=buy ? uTrade.Buy(volume,_Symbol,entry,stop,target,tag) : uTrade.Sell(volume,_Symbol,entry,stop,target,tag);
 bool filled=sent && (uTrade.ResultRetcode()==TRADE_RETCODE_DONE || uTrade.ResultRetcode()==TRADE_RETCODE_DONE_PARTIAL) && uTrade.ResultDeal()>0;
 ULog(StringFormat("REQUEST tag=%s dir=%d entry=%.2f sl=%.2f tp=%.2f volume=%.8f filled=%d retcode=%u",tag,direction,entry,stop,target,volume,filled,uTrade.ResultRetcode()));
 if(filled)
 {
  uOrders++;
  if(UPosition())
  {
   uTicket=(ulong)PositionGetInteger(POSITION_TICKET);
   uInitialSL=PositionGetDouble(POSITION_SL);
   uInitialRisk=MathAbs(PositionGetDouble(POSITION_PRICE_OPEN)-uInitialSL);
   uPartialDone=false; uStallChecked=false;
  }
 }
 return filled;
}

void UManage()
{
 BTCloseAtWindowEnd(uTrade,uMagic);
 if(!UPosition()) return;
 if(UMinute(TimeCurrent())>=InpNYEntryEnd*60) { UClose("NY_SESSION_END"); return; }
 if(uInitialRisk<=0) return;
 bool buy=PositionGetInteger(POSITION_TYPE)==POSITION_TYPE_BUY;
 double entry=PositionGetDouble(POSITION_PRICE_OPEN),sl=PositionGetDouble(POSITION_SL);
 MqlTick q; if(!SymbolInfoTick(_Symbol,q)) return;
 double r=(buy ? q.bid-entry : entry-q.ask)/uInitialRisk;
 datetime opened=(datetime)PositionGetInteger(POSITION_TIME);
 int held=(int)((TimeCurrent()-opened)/60);
 if(UPGRADE_STRATEGY==2 && held>=InpStallMinutes && !uStallChecked)
 {
  uStallChecked=true;
  if(r<InpStallMinR) { if(!UClose("STALL_TIME_STOP")) uStallChecked=false; return; }
 }
 if(UPGRADE_STRATEGY!=0 && held>=InpMaxHoldMinutes) { UClose("MAX_HOLD"); return; }
 if(UPGRADE_STRATEGY!=3) return;
 if(r>=1.0 && !uPartialDone)
 {
  double volume=PositionGetDouble(POSITION_VOLUME),step=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP);
  double minimum=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN);
  double half=step>0 ? NormalizeDouble(MathFloor(volume*0.5/step+1e-9)*step,8) : 0;
  if(half>=minimum && volume-half>=minimum && AccountInfoInteger(ACCOUNT_MARGIN_MODE)==ACCOUNT_MARGIN_MODE_RETAIL_HEDGING)
  {
   bool ok=uTrade.PositionClosePartial(uTicket,half);
   if(ok && (uTrade.ResultRetcode()==TRADE_RETCODE_DONE || uTrade.ResultRetcode()==TRADE_RETCODE_DONE_PARTIAL))
   { uPartialDone=true; ULog("PARTIAL half closed at >=1R"); }
   else ULog(StringFormat("PARTIAL_FAILED retcode=%u",uTrade.ResultRetcode()));
  }
  else { uPartialDone=true; ULog("PARTIAL_SKIPPED volume/account compatibility; runner management retained"); }
 }
 if(r<1.0 || !UPosition()) return;
 MqlRates m[]; ArraySetAsSeries(m,true);
 if(CopyRates(_Symbol,PERIOD_M5,1,2,m)!=2) return;
 double atr=0; if(!URead(uAtr,1,atr)) return;
 if(m[0].low>m[1].low && m[0].close>m[1].high)
 {
  double candidate=UDown(m[0].low-UBuffer(atr,q));
  double minimum=SymbolInfoInteger(_Symbol,SYMBOL_TRADE_STOPS_LEVEL)*_Point;
  double freeze=SymbolInfoInteger(_Symbol,SYMBOL_TRADE_FREEZE_LEVEL)*_Point;
  if(candidate>sl+UTick() && candidate<q.bid-MathMax(minimum,freeze))
  {
   bool ok=uTrade.PositionModify(uTicket,candidate,PositionGetDouble(POSITION_TP));
   ULog(StringFormat("HIGHER_LOW_TRAIL sl=%.2f accepted=%d retcode=%u",candidate,ok,uTrade.ResultRetcode()));
  }
 }
}

bool URange(MqlRates &m[])
{
 int key=UDateKey(TimeCurrent());
 if(key!=uDate) { uDate=key; uRangeLocked=false; uSetupDir=0; uReentered=false; }
 if(uRangeLocked) return true;
 if(UMinute(TimeCurrent())<InpNYRangeEnd*60) return false;
 double hi=-DBL_MAX,lo=DBL_MAX; int count=0;
 datetime previous=0; bool contiguous=true,first=false;
 for(int i=ArraySize(m)-1;i>=1;i--)
 {
  int minute=UMinute(m[i].time);
  if(UDateKey(m[i].time)!=key || minute<InpNYRangeStart*60 || minute>=InpNYRangeEnd*60) continue;
  if(count==0) first=minute==InpNYRangeStart*60;
  if(previous>0 && m[i].time-previous!=300) contiguous=false;
  previous=m[i].time; count++; hi=MathMax(hi,m[i].high); lo=MathMin(lo,m[i].low);
 }
 if(!RuleRangeComplete(UMinute(TimeCurrent()),InpNYRangeEnd,count,InpNYRangeEnd-InpNYRangeStart,first,contiguous) || hi<=lo)
 { ULog(StringFormat("RANGE_WAIT bars=%d contiguous=%d start=%d",count,contiguous,first)); return false; }
 uRangeHigh=hi; uRangeLow=lo; uRangeLocked=true;
 ULog(StringFormat("RANGE_LOCK NY=%02d-%02d bars=%d high=%.2f low=%.2f",InpNYRangeStart,InpNYRangeEnd,count,hi,lo));
 return true;
}
void UNYSignal(MqlRates &m[],double atr,MqlTick &q)
{
 if(!URange(m) || UMinute(m[1].time)<InpNYRangeEnd*60) return;
 bool inside=m[1].close>uRangeLow && m[1].close<uRangeHigh;
 if(uSetupDir==0)
 {
  bool low=m[1].low<uRangeLow,high=m[1].high>uRangeHigh;
  if(low==high) return;
  uSetupDir=low ? 1 : -1; uExtreme=low ? m[1].low : m[1].high;
  uAge=0; uReentered=inside; uStructure=low ? m[1].high : m[1].low;
  ULog(StringFormat("NY_SWEEP dir=%d reclaimed=%d structure=%.2f",uSetupDir,inside,uStructure)); return;
 }
 uAge++; uExtreme=uSetupDir>0 ? MathMin(uExtreme,m[1].low) : MathMax(uExtreme,m[1].high);
 if(!RuleConfirmationAge(uAge,InpConfirmBars)) { ULog("NY_EXPIRED sweep confirmation window"); uSetupDir=0; return; }
 bool shift=uReentered && inside && (uSetupDir>0 ? m[1].close>uStructure && m[1].close>m[1].open : m[1].close<uStructure && m[1].close<m[1].open);
 if(shift)
 {
  int dir=uSetupDir; uSetupDir=0;
  double stop=dir>0 ? uExtreme-UBuffer(atr,q) : uExtreme+UBuffer(atr,q);
  double target=InpNYTargetMode==0 ? (uRangeHigh+uRangeLow)/2.0 : (dir>0 ? uRangeHigh : uRangeLow);
  UEnter(dir,stop,target,atr,"U_NY4H_V2"); return;
 }
 if(inside && !uReentered) { uReentered=true; uStructure=uSetupDir>0 ? m[1].high : m[1].low; ULog("NY_RECLAIM awaiting minor structure break"); }
 if(!inside) uReentered=false;
}
int UBias(MqlRates &h[],double e50,double old)
{
 return RuleBias(h[1].close,e50,old);
}
void UPivotSignal(MqlRates &m[],MqlRates &h[],double atr,double e50,double old,MqlTick &q)
{
 int minute=UMinute(TimeCurrent());
 if(RuleOpenExcluded(minute)) { ULog("PIVOT_BLOCK NY open exclusion 09:30-10:35"); return; }
 int dir=UBias(h,e50,old); if(dir==0) { ULog("PIVOT_BLOCK neutral H1"); return; }
 double f,mid,slow,rsi,hrsi;
 if(!URead(u21,1,f) || !URead(u55,1,mid) || !URead(u100,1,slow) || !URead(uRsi,1,rsi) || !URead(uHRsi,1,hrsi)) { ULog("PIVOT_WAIT indicator data"); return; }
 bool aligned=dir>0 ? f>mid && mid>slow && rsi>=50 && rsi<=70 && hrsi>50 : f<mid && mid<slow && rsi>=30 && rsi<=50 && hrsi<50;
 if(!aligned) { ULog("PIVOT_BLOCK directional EMA/RSI alignment"); return; }
 MqlRates daily[]; if(CopyRates(_Symbol,PERIOD_D1,1,1,daily)!=1) { ULog("PIVOT_WAIT prior D1"); return; }
 double pp=(daily[0].high+daily[0].low+daily[0].close)/3.0;
 double levels[5]={pp,2*pp-daily[0].high,pp-(daily[0].high-daily[0].low),2*pp-daily[0].low,pp+(daily[0].high-daily[0].low)};
 double body=MathMax(_Point,MathAbs(m[1].close-m[1].open));
 for(int i=0;i<5;i++)
 {
  double level=levels[i];
  double wick=dir>0 ? MathMin(m[1].open,m[1].close)-m[1].low : m[1].high-MathMax(m[1].open,m[1].close);
  bool reject=dir>0 ? m[1].low<=level && m[1].close>level && m[1].close>m[1].open : m[1].high>=level && m[1].close<level && m[1].close<m[1].open;
  if(!reject || wick<body*InpRejectionWickBody || MathAbs(m[1].close-level)>atr) continue;
  double extreme=level;
  for(int k=1;k<=InpStructuralBars;k++) extreme=dir>0 ? MathMin(extreme,m[k].low) : MathMax(extreme,m[k].high);
  ULog(StringFormat("PIVOT_CONFIRM dir=%d H1RSI=%.2f M5RSI=%.2f pivot=%.2f structural_extreme=%.2f",dir,hrsi,rsi,level,extreme));
  UEnter(dir,dir>0 ? extreme-UBuffer(atr,q) : extreme+UBuffer(atr,q),0,atr,"U_PIVOT_V2"); return;
 }
}
void UBtcSignal(MqlRates &m[],MqlRates &h[],double atr,double e50,double old,MqlTick &q)
{
 int bias=UBias(h,e50,old);
 if(uSetupDir!=0)
 {
  int dir=uSetupDir; uSetupDir=0;
  if(!RuleNextM5(m[1].time,uSetupBar)) { ULog("BIAS_EXPIRED followthrough must be the next M5 bar"); return; }
  bool invalid=dir>0 ? m[1].low<=uSetupSL : m[1].high>=uSetupSL;
  bool follow=bias==dir && !invalid && (dir>0 ? m[1].close>uStructure && m[1].close>m[1].open : m[1].close<uStructure && m[1].close<m[1].open);
  if(follow) UEnter(dir,uSetupSL,0,atr,"U_BIAS_V2");
  else ULog(StringFormat("BIAS_EXPIRED followthrough bias=%d expected=%d invalidated=%d",bias,dir,invalid));
  return;
 }
 if(bias==0) { ULog("BIAS_BLOCK neutral H1"); return; }
 double lo=DBL_MAX,hi=-DBL_MAX;
 for(int k=2;k<InpLiquidityBars+2;k++) { lo=MathMin(lo,m[k].low); hi=MathMax(hi,m[k].high); }
 double body=MathMax(_Point,MathAbs(m[1].close-m[1].open));
 double wick=bias>0 ? MathMin(m[1].open,m[1].close)-m[1].low : m[1].high-MathMax(m[1].open,m[1].close);
 bool sweep=bias>0 ? m[1].low<lo && m[1].close>lo && m[1].close>m[1].open : m[1].high>hi && m[1].close<hi && m[1].close<m[1].open;
 if(!sweep || wick<body*InpRejectionWickBody) return;
 uSetupDir=bias; uStructure=bias>0 ? m[1].high : m[1].low;
 uSetupBar=m[1].time;
 uSetupSL=bias>0 ? UDown(m[1].low-UBuffer(atr,q)) : UUp(m[1].high+UBuffer(atr,q));
 ULog(StringFormat("BIAS_ARM dir=%d frozen_sl=%.2f followthrough_level=%.2f",bias,uSetupSL,uStructure));
}
void UBackBurner(MqlRates &m[],MqlRates &h[],double atr,double hatr,double e20,double e50,double e20old,MqlTick &q)
{
 if(uContext && (TimeCurrent()>=uContextStart+InpContextHours*3600 || h[1].close<=e20))
 { uContext=false; uArmed=false; ULog("BB_CONTEXT_END expired or H1 EMA20 invalidation"); }
 if(h[1].time!=uLastH1)
 {
  uLastH1=h[1].time;
  double high=-DBL_MAX;
  for(int k=2;k<InpImpulseBreakoutBars+2;k++) high=MathMax(high,h[k].high);
  double ratio=(h[1].high-h[1].low)/hatr;
  bool impulse=h[1].close>high && h[1].close>h[1].open && ratio>=InpImpulseATR && (h[1].close-h[1].open)>=0.6*hatr && e20>e50 && e20>e20old;
  ULog(StringFormat("BB_H1 impulse=%d range_atr=%.3f breakout=%d stack=%d rising=%d",impulse,ratio,h[1].close>high,e20>e50,e20>e20old));
  if(impulse && !uContext)
  {
   uContext=true; uArmed=false; uAge=0; uContextStart=h[1].time+3600;
   uContextLevel=(h[1].open+h[1].close)/2;
   uThreshold=ratio>=InpStrongImpulseATR ? InpStrongOversold : InpOversold;
   ULog(StringFormat("BB_CONTEXT_START RSI_threshold=%.1f expires_hours=%d",uThreshold,InpContextHours));
  }
 }
 if(!uContext || m[1].time<uContextStart) return;
 double rsi,previous;
 if(!URead(uRsi,1,rsi) || !URead(uRsi,2,previous)) return;
 if(!uArmed && rsi<uThreshold && previous>=uThreshold)
 {
  if(uThreshold>InpOversold && MathMin(MathAbs(m[1].close-uContextLevel),MathAbs(m[1].close-e20))>0.25*atr)
  { uContext=false; ULog("BB_EPISODE_CONSUMED strong-threshold dip away from key level"); return; }
  uArmed=true; uAge=0; uPullbackLow=m[1].low; ULog("BB_ARM first RSI pullback"); return;
 }
 if(!uArmed) return;
 uAge++; uPullbackLow=MathMin(uPullbackLow,m[1].low);
 bool recovered=rsi>=uThreshold && previous<uThreshold && m[1].close>m[1].open;
 if(!recovered && uAge<InpConfirmBars) return;
 uContext=false; uArmed=false;
 if(recovered && RuleConfirmationAge(uAge,InpConfirmBars)) UEnter(1,uPullbackLow-UBuffer(atr,q),0,atr,"U_BB_V2");
 else ULog("BB_EPISODE_EXPIRED no bullish recovery in confirmation window");
}

int OnInit()
{
 if(!MQLInfoInteger(MQL_TESTER)) { Print("Research upgrade: Strategy Tester only."); return INIT_FAILED; }
 if(!BTValidConfiguration() || _Period!=PERIOD_M5 || !BTEnabled() ||
    InpRiskPct<=0 || InpRiskPct>2 || InpNYRangeStart<0 || InpNYRangeEnd>23 ||
    InpNYRangeEnd-InpNYRangeStart!=4 || InpNYEntryEnd<=InpNYRangeEnd || InpNYEntryEnd>23 ||
    InpConfirmBars<1 || InpStructuralBars<2 || InpStructuralBars>100 || InpLiquidityBars<2 || InpLiquidityBars>100 ||
    InpImpulseBreakoutBars<2 || InpImpulseBreakoutBars>100 || InpMinRewardRisk<=0 ||
    InpTargetR<InpMinRewardRisk || InpContextHours<1 || InpStopATRBuffer<0 || InpSpreadBufferMult<0 ||
    InpMaxSpreadStopPct<=0 || InpNYTargetMode<0 || InpNYTargetMode>1 || InpRejectionWickBody<0 ||
    InpStallMinutes<1 || InpMaxHoldMinutes<InpStallMinutes || InpOversold<=0 || InpStrongOversold<InpOversold || InpStrongOversold>=50)
 { ULog("INIT invalid configuration"); return INIT_PARAMETERS_INCORRECT; }
 uMagic=InpMagicBase+(ulong)UPGRADE_STRATEGY;
 uTrade.SetExpertMagicNumber(uMagic); uTrade.SetDeviationInPoints(InpSlippagePoints);
 uAtr=iATR(_Symbol,PERIOD_M5,14); uHAtr=iATR(_Symbol,PERIOD_H1,14);
 uH20=iMA(_Symbol,PERIOD_H1,20,0,MODE_EMA,PRICE_CLOSE); uH50=iMA(_Symbol,PERIOD_H1,50,0,MODE_EMA,PRICE_CLOSE);
 u21=iMA(_Symbol,PERIOD_M5,21,0,MODE_EMA,PRICE_CLOSE); u55=iMA(_Symbol,PERIOD_M5,55,0,MODE_EMA,PRICE_CLOSE); u100=iMA(_Symbol,PERIOD_M5,100,0,MODE_EMA,PRICE_CLOSE);
 uRsi=iRSI(_Symbol,PERIOD_M5,14,PRICE_CLOSE); uHRsi=iRSI(_Symbol,PERIOD_H1,14,PRICE_CLOSE);
 if(uAtr==INVALID_HANDLE || uHAtr==INVALID_HANDLE || uH20==INVALID_HANDLE || uH50==INVALID_HANDLE || u21==INVALID_HANDLE || u55==INVALID_HANDLE || u100==INVALID_HANDLE || uRsi==INVALID_HANDLE || uHRsi==INVALID_HANDLE) return INIT_FAILED;
 ULog(StringFormat("INIT NY_range=%02d-%02d entry_end=%02d risk_pct=%.3f fixed_diagnostic=%d",InpNYRangeStart,InpNYRangeEnd,InpNYEntryEnd,InpRiskPct,InpDiagnosticFixedLots));
 return INIT_SUCCEEDED;
}
void OnDeinit(const int reason)
{
 ULog(StringFormat("SUMMARY bars=%d data_waits=%d signals=%d filled_requests=%d entry_blocks=%d",uBars,uWaits,uSignals,uOrders,uBlocks));
 if(uAtr!=INVALID_HANDLE) IndicatorRelease(uAtr); if(uHAtr!=INVALID_HANDLE) IndicatorRelease(uHAtr);
 if(uH20!=INVALID_HANDLE) IndicatorRelease(uH20); if(uH50!=INVALID_HANDLE) IndicatorRelease(uH50);
 if(u21!=INVALID_HANDLE) IndicatorRelease(u21); if(u55!=INVALID_HANDLE) IndicatorRelease(u55); if(u100!=INVALID_HANDLE) IndicatorRelease(u100);
 if(uRsi!=INVALID_HANDLE) IndicatorRelease(uRsi); if(uHRsi!=INVALID_HANDLE) IndicatorRelease(uHRsi);
}
void OnTick()
{
 UManage();
 datetime current=iTime(_Symbol,PERIOD_M5,0);
 if(current==0 || current==uLastBar) return;
 MqlRates m[],h[]; ArraySetAsSeries(m,true); ArraySetAsSeries(h,true);
 double atr,hatr,e20,e50,e20old,e50old;
 if(CopyRates(_Symbol,PERIOD_M5,0,320,m)!=320 || CopyRates(_Symbol,PERIOD_H1,0,110,h)!=110 ||
    !URead(uAtr,1,atr) || !URead(uHAtr,1,hatr) || !URead(uH20,1,e20) || !URead(uH50,1,e50) ||
    !URead(uH20,4,e20old) || !URead(uH50,2,e50old) || atr<=0 || hatr<=0)
 { uWaits++; return; }
 uLastBar=current; uBars++;
 if(UPGRADE_STRATEGY==0) URange(m);
 if(UPGRADE_STRATEGY==3) // Prepare/consume context even before the entry window.
 {
  MqlTick q; if(SymbolInfoTick(_Symbol,q)) UBackBurner(m,h,atr,hatr,e20,e50,e20old,q);
  return;
 }
 int minute=UMinute(current);
 if(minute<480 || minute>=InpNYEntryEnd*60 || !BTCanEnter(uMagic) || UPosition()) return;
 MqlTick q; if(!SymbolInfoTick(_Symbol,q)) return;
 if(UPGRADE_STRATEGY==0) UNYSignal(m,atr,q);
 else if(UPGRADE_STRATEGY==1) UPivotSignal(m,h,atr,e50,e50old,q);
 else UBtcSignal(m,h,atr,e50,e50old,q);
}
