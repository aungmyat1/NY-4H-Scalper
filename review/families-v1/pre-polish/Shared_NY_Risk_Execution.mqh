#ifndef SHARED_NY_RISK_EXECUTION
#define SHARED_NY_RISK_EXECUTION
#include <Trade/Trade.mqh>
input bool InpTesterOnly=true;
input int InpNYServerShift=-7; // Fixed winter offset; not automatic DST.
input double InpRiskPct=0.25;
input double InpMaxMinLotRisk=35.0;
input double InpMaxSpreadPct=15.0;
input double InpATRBuffer=0.30;
input int InpMaxDailyFills=3;
input double InpDailyLossPct=2.0;
CTrade execution;
ulong family_magic=0;
datetime ny_day=0;
double day_equity=0;
bool daily_halt=false;
string anchor_key="";
datetime NY(datetime t){return t+InpNYServerShift*3600;}
datetime Day(datetime t){MqlDateTime d;TimeToStruct(t,d);d.hour=0;d.min=0;d.sec=0;return StructToTime(d);}
int Minute(datetime t){MqlDateTime d;TimeToStruct(t,d);return d.hour*60+d.min;}
bool Weekday(datetime t){MqlDateTime d;TimeToStruct(t,d);return d.day_of_week>0 && d.day_of_week<6;}
void Event(string phase,string reason){PrintFormat("FAMILY_AUDIT|%I64u|%s|%s|%s",family_magic,TimeToString(TimeCurrent(),TIME_DATE|TIME_SECONDS),phase,reason);}
bool InitShared(ulong magic){
 if(InpTesterOnly && !MQLInfoInteger(MQL_TESTER))return false;
 if(InpRiskPct<=0 || InpRiskPct>100 || InpDailyLossPct<=0 || InpMaxDailyFills<1 || InpATRBuffer<0)return false;
 if(AccountInfoString(ACCOUNT_CURRENCY)!="USD" || AccountInfoInteger(ACCOUNT_MARGIN_MODE)!=ACCOUNT_MARGIN_MODE_RETAIL_HEDGING){Print("Candidates require USD hedging account for isolated position accounting");return false;}
 family_magic=magic;execution.SetExpertMagicNumber(magic);execution.SetDeviationInPoints(20);execution.SetTypeFillingBySymbol(_Symbol);
 return true;
}
bool RefreshDay(){
 datetime now=NY(TimeCurrent()),d=Day(now);bool changed=(d!=ny_day);
 if(changed){
  bool continuous=(ny_day!=0);ny_day=d;daily_halt=false;day_equity=0;
  anchor_key=StringFormat("FAM.%I64d.%I64u.%s.%I64d",AccountInfoInteger(ACCOUNT_LOGIN),family_magic,_Symbol,(long)d);
  // Tester globals are not reused across independent runs. Continuous midnight transitions sample first available tick.
  if(!MQLInfoInteger(MQL_TESTER) && GlobalVariableCheck(anchor_key))day_equity=GlobalVariableGet(anchor_key);
  else if(continuous || Minute(now)==0){day_equity=AccountInfoDouble(ACCOUNT_EQUITY);if(!MQLInfoInteger(MQL_TESTER))GlobalVariableSet(anchor_key,day_equity);}
  else Event("BLOCK","missing_day_start_anchor_wait_next_NY_day");
 }
 if(day_equity>0 && AccountInfoDouble(ACCOUNT_EQUITY)<=day_equity*(1-InpDailyLossPct/100.0))daily_halt=true;
 string hk=anchor_key+".halt";
 if(!MQLInfoInteger(MQL_TESTER)){
  if(GlobalVariableCheck(hk))daily_halt=true;
  if(daily_halt)GlobalVariableSet(hk,1);
 }
 return changed;
}
int DailyFills(){
 if(!HistorySelect(ny_day-InpNYServerShift*3600,TimeCurrent()))return InpMaxDailyFills;
 ulong orders[];int count=0;
 for(int i=0;i<HistoryDealsTotal();i++){
  ulong deal=HistoryDealGetTicket(i);
  if(HistoryDealGetString(deal,DEAL_SYMBOL)!=_Symbol || (ulong)HistoryDealGetInteger(deal,DEAL_MAGIC)!=family_magic)continue;
  long entry=HistoryDealGetInteger(deal,DEAL_ENTRY);if(entry!=DEAL_ENTRY_IN && entry!=DEAL_ENTRY_INOUT)continue;
  ulong order=(ulong)HistoryDealGetInteger(deal,DEAL_ORDER);bool seen=false;
  for(int j=0;j<count;j++)if(orders[j]==order)seen=true;
  if(!seen){ArrayResize(orders,count+1);orders[count++]=order;}
 }return count;
}
bool OwnPosition(){for(int i=PositionsTotal()-1;i>=0;i--){ulong t=PositionGetTicket(i);if(t && PositionGetString(POSITION_SYMBOL)==_Symbol && (ulong)PositionGetInteger(POSITION_MAGIC)==family_magic)return true;}return false;}
void ManagePositions(int hold_minutes){
 for(int i=PositionsTotal()-1;i>=0;i--){ulong t=PositionGetTicket(i);if(!t || PositionGetString(POSITION_SYMBOL)!=_Symbol || (ulong)PositionGetInteger(POSITION_MAGIC)!=family_magic)continue;
  datetime opened=(datetime)PositionGetInteger(POSITION_TIME);
  bool stale=Day(NY(opened))<Day(NY(TimeCurrent()));
  bool cutoff=Minute(NY(TimeCurrent()))>=960;
  bool expired=hold_minutes>0 && TimeCurrent()-opened>=hold_minutes*60;
  if(stale || cutoff || expired){bool ok=execution.PositionClose(t);Event("EXIT_REQUEST",StringFormat("%s|ticket=%I64u|ok=%d|retcode=%u",stale?"late_cutoff":cutoff?"NY16":"hold_limit",t,(int)ok,execution.ResultRetcode()));}
 }
}
int Bias(int handle){double e[];ArraySetAsSeries(e,true);if(CopyBuffer(handle,0,1,2,e)!=2)return 0;double c=iClose(_Symbol,PERIOD_H1,1);if(c>e[0] && e[0]>e[1])return 1;if(c<e[0] && e[0]<e[1])return -1;return 0;}
double RoundPrice(double price,bool up){double tick=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE);if(tick<=0)return 0;return NormalizeDouble((up?MathCeil(price/tick-1e-9):MathFloor(price/tick+1e-9))*tick,(int)SymbolInfoInteger(_Symbol,SYMBOL_DIGITS));}
bool Submit(int dir,double sweep_price,double level,double closed_atr,double target,string tag,bool fixed2R){
 Event("CONFIRM",tag);
 if(day_equity<=0 || daily_halt || DailyFills()>=InpMaxDailyFills || OwnPosition()){Event("BLOCK","anchor_or_daily_halt_or_cap_or_position");return false;}
 MqlTick t;if(!SymbolInfoTick(_Symbol,t))return false;
 double tick=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE),spread=t.ask-t.bid;
 if(tick<=0 || closed_atr<=0 || spread<0)return false;
 double entry=dir>0?t.ask:t.bid,pad=MathMax(tick,InpATRBuffer*closed_atr+spread);
 double sl=RoundPrice(dir>0?MathMin(sweep_price,level)-pad:MathMax(sweep_price,level)+pad,dir<0);
 double distance=dir*(entry-sl);if(distance<=0)return false;
 double tp=fixed2R?RoundPrice(entry+dir*2*distance,dir<0):RoundPrice(target,dir<0);
 if(dir*(tp-entry)<=0 || (!fixed2R && dir*(tp-entry)/distance<1.5)){Event("BLOCK","target_RR");return false;}
 if(spread/distance*100>InpMaxSpreadPct){Event("BLOCK","spread");return false;}
 ENUM_ORDER_TYPE type=dir>0?ORDER_TYPE_BUY:ORDER_TYPE_SELL;
 double vmin=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN),step=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP),vmax=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MAX);
 double loss=0,budget=AccountInfoDouble(ACCOUNT_EQUITY)*InpRiskPct/100;
 if(vmin<=0 || step<=0 || !OrderCalcProfit(type,_Symbol,vmin,entry,sl,loss) || loss>=0)return false;
 loss=-loss;if(loss>budget || loss>InpMaxMinLotRisk){Event("BLOCK","min_volume_risk");return false;}
 double volume=NormalizeDouble(MathFloor(MathMin(vmax,vmin*budget/loss)/step+1e-10)*step,8),final_loss=0;
 if(volume<vmin || !OrderCalcProfit(type,_Symbol,volume,entry,sl,final_loss) || final_loss>=0 || -final_loss>budget+1e-8)return false;
 MqlTradeRequest req={};MqlTradeCheckResult check={};
 req.action=TRADE_ACTION_DEAL;req.symbol=_Symbol;req.magic=family_magic;req.type=type;req.volume=volume;req.price=entry;req.sl=sl;req.tp=tp;req.deviation=20;req.comment=tag;
 long modes=SymbolInfoInteger(_Symbol,SYMBOL_FILLING_MODE);
 req.type_filling=((modes & SYMBOL_FILLING_FOK)!=0)?ORDER_FILLING_FOK:((modes & SYMBOL_FILLING_IOC)!=0)?ORDER_FILLING_IOC:ORDER_FILLING_RETURN;
 double margin=0;if(!OrderCalcMargin(type,_Symbol,volume,entry,margin) || margin>AccountInfoDouble(ACCOUNT_MARGIN_FREE)){Event("BLOCK","margin");return false;}
 if(!OrderCheck(req,check) || check.retcode!=TRADE_RETCODE_DONE){Event("BLOCK",StringFormat("order_check_%u_%s",check.retcode,check.comment));return false;}
 execution.SetTypeFilling(req.type_filling);
 bool ok=dir>0?execution.Buy(volume,_Symbol,entry,sl,tp,tag):execution.Sell(volume,_Symbol,entry,sl,tp,tag);
 Event("REQUEST_RESULT",StringFormat("%s|ok=%d|retcode=%u|budget=%.8f|risk=%.8f|SL=%.8f|TP=%.8f",tag,(int)ok,execution.ResultRetcode(),budget,-final_loss,sl,tp));return ok;
}
void AuditDeal(const MqlTradeTransaction &trans){if(trans.type!=TRADE_TRANSACTION_DEAL_ADD || !HistoryDealSelect(trans.deal))return;if(HistoryDealGetString(trans.deal,DEAL_SYMBOL)!=_Symbol || (ulong)HistoryDealGetInteger(trans.deal,DEAL_MAGIC)!=family_magic)return;Event("EXECUTED_DEAL",StringFormat("deal=%I64u|order=%I64d|position=%I64d|entry=%I64d|volume=%.8f|price=%.8f|profit=%.8f|commission=%.8f|swap=%.8f",trans.deal,HistoryDealGetInteger(trans.deal,DEAL_ORDER),HistoryDealGetInteger(trans.deal,DEAL_POSITION_ID),HistoryDealGetInteger(trans.deal,DEAL_ENTRY),HistoryDealGetDouble(trans.deal,DEAL_VOLUME),HistoryDealGetDouble(trans.deal,DEAL_PRICE),HistoryDealGetDouble(trans.deal,DEAL_PROFIT),HistoryDealGetDouble(trans.deal,DEAL_COMMISSION),HistoryDealGetDouble(trans.deal,DEAL_SWAP)));}
#endif
