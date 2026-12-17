#ifndef SHARED_NY_RISK_EXECUTION
#define SHARED_NY_RISK_EXECUTION
#include <Trade/Trade.mqh>
input bool InpTesterOnly=true;
input bool InpCloseAtCutoffNY=true;
input int InpCutoffNYHour=16;
input bool InpUseStopBuffer=true;
input double InpAtrBufferMult=0.30;
input double InpSpreadBufferMult=1.0;
input bool InpUseDailyLossHalt=true;
input double InpPivotMinRR=1.50;
input int InpNYServerShift=-7; // Fixed winter offset; not automatic DST.
input double InpRiskPct=0.25;
input double InpMaxMinLotRisk=35.0;
input double InpMaxSpreadPct=15.0;
input double InpATRBuffer=0.30;
input int InpMaxDailyFills=3;
input double InpDailyLossPct=2.0;
CTrade execution;
string signal_context="{}",trade_context="{}";
datetime signal_trigger_time=0;
double audit_range_high=0,audit_range_low=0;
double requested_budget=0,planned_rr=0,planned_entry=0;
ulong planned_order=0;
int audit_file=INVALID_HANDLE;
ulong adjusted_ticket=0;
double adjusted_entry=0,adjusted_sl=0,adjusted_volume=0;
bool guard_close_pending=false;
string Contact(int dir,double bar_low,double bar_high,double pivot){
 if(bar_low<=pivot && bar_high>=pivot)return "TOUCH_OR_SWEEP";
 return "NEAR_APPROACH_WITHIN_ATR";
}
void SignalContext(datetime bar,int dir,string tag,string contact,double boundary,double before,double inclusive,int bars,double breakout,double retest,datetime d1,double dh,double dl,double dc,double pp,double s1,double s2,double r1,double r2){
 signal_context=StringFormat("{\"signal_bar_server\":%I64d,\"direction\":%d,\"setup_tag\":\"%s\",\"contact_type\":\"%s\",\"pivot_or_boundary\":%.10f,\"sweep_extreme_pre_confirm\":%.10f,\"sweep_extreme_incl_confirm\":%.10f,\"bars_to_reclaim\":%d,\"breakout_bar_extreme\":%.10f,\"retest_swing_extreme\":%.10f,\"broker_d1_source\":%I64d,\"source_high\":%.10f,\"source_low\":%.10f,\"source_close\":%.10f,\"PP\":%.10f,\"S1\":%.10f,\"S2\":%.10f,\"R1\":%.10f,\"R2\":%.10f}",(long)bar,dir,tag,contact,boundary,before,inclusive,bars,breakout,retest,(long)d1,dh,dl,dc,pp,s1,s2,r1,r2);
 signal_context=StringSubstr(signal_context,0,StringLen(signal_context)-1)+StringFormat(",\"trigger_bar_server\":%I64d,\"range_high\":%.10f,\"range_low\":%.10f}",(long)signal_trigger_time,audit_range_high,audit_range_low);
}
void CloseAudit(){if(audit_file!=INVALID_HANDLE){FileClose(audit_file);audit_file=INVALID_HANDLE;}}

ulong family_magic=0;
datetime ny_day=0;
double day_equity=0;
bool daily_halt=false;
string anchor_key="";
datetime NY(datetime t){return t+InpNYServerShift*3600;}
datetime Day(datetime t){MqlDateTime d;TimeToStruct(t,d);d.hour=0;d.min=0;d.sec=0;return StructToTime(d);}
int Minute(datetime t){MqlDateTime d;TimeToStruct(t,d);return d.hour*60+d.min;}
bool Weekday(datetime t){MqlDateTime d;TimeToStruct(t,d);return d.day_of_week>0 && d.day_of_week<6;}
string CsvCell(string value){StringReplace(value,"\"","\"\"");return "\""+value+"\"";}
void Event(string phase,string reason){
 PrintFormat("FAMILY_AUDIT|%I64u|%s|%s|%s",family_magic,TimeToString(TimeCurrent(),TIME_DATE|TIME_SECONDS),phase,reason);
 if(audit_file!=INVALID_HANDLE){FileWriteString(audit_file,CsvCell(TimeToString(TimeCurrent(),TIME_DATE|TIME_SECONDS))+","+CsvCell(TimeToString(NY(TimeCurrent()),TIME_DATE|TIME_SECONDS))+","+CsvCell(StringFormat("%I64u",family_magic))+","+CsvCell(phase)+","+CsvCell(reason)+","+CsvCell(signal_context)+"\r\n");FileFlush(audit_file);}
}
bool InitShared(ulong magic){
 if(InpTesterOnly && !MQLInfoInteger(MQL_TESTER))return false;
 if(InpRiskPct<=0 || InpRiskPct>100 || InpDailyLossPct<=0 || InpMaxDailyFills<1 || InpATRBuffer<0 || InpPivotMinRR<=0)return false;
 if(AccountInfoString(ACCOUNT_CURRENCY)!="USD" || AccountInfoInteger(ACCOUNT_MARGIN_MODE)!=ACCOUNT_MARGIN_MODE_RETAIL_HEDGING){Print("Candidates require USD hedging account for isolated position accounting");return false;}
 family_magic=magic;execution.SetExpertMagicNumber(magic);execution.SetDeviationInPoints(20);execution.SetTypeFillingBySymbol(_Symbol);
 string filename=StringFormat("FAMILY_%I64u_%I64d_%I64u.csv",magic,(long)TimeLocal(),GetTickCount64());
 audit_file=FileOpen(filename,FILE_WRITE|FILE_TXT|FILE_ANSI,',',CP_UTF8);
 if(audit_file==INVALID_HANDLE)return false;
 FileWriteString(audit_file,"server_time,ny_time,magic,phase,detail,context_json\r\n");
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
 if(InpUseDailyLossHalt && day_equity>0 && AccountInfoDouble(ACCOUNT_EQUITY)<=day_equity*(1-InpDailyLossPct/100.0))daily_halt=true;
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
bool OwnPosition(){for(int k=OrdersTotal()-1;k>=0;k--){ulong o=OrderGetTicket(k);if(o && OrderGetString(ORDER_SYMBOL)==_Symbol && (ulong)OrderGetInteger(ORDER_MAGIC)==family_magic)return true;}for(int i=PositionsTotal()-1;i>=0;i--){ulong t=PositionGetTicket(i);if(t && PositionGetString(POSITION_SYMBOL)==_Symbol && (ulong)PositionGetInteger(POSITION_MAGIC)==family_magic)return true;}return false;}
void ReconcileFill();
void ManagePositions(int hold_minutes){
 ReconcileFill();
 for(int i=PositionsTotal()-1;i>=0;i--){ulong t=PositionGetTicket(i);if(!t || PositionGetString(POSITION_SYMBOL)!=_Symbol || (ulong)PositionGetInteger(POSITION_MAGIC)!=family_magic)continue;
  datetime opened=(datetime)PositionGetInteger(POSITION_TIME);
  bool stale=InpCloseAtCutoffNY && Day(NY(opened))<Day(NY(TimeCurrent()));
  bool cutoff=InpCloseAtCutoffNY && Minute(NY(TimeCurrent()))>=InpCutoffNYHour*60;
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
 double entry=dir>0?t.ask:t.bid,pad=InpUseStopBuffer?MathMax(tick,InpAtrBufferMult*closed_atr+InpSpreadBufferMult*spread):tick;
 double sl=RoundPrice(dir>0?MathMin(sweep_price,level)-pad:MathMax(sweep_price,level)+pad,dir<0);
 double distance=dir*(entry-sl);if(distance<=0)return false;
 double tp=fixed2R?RoundPrice(entry+dir*2*distance,dir<0):RoundPrice(target,dir<0);
 if(dir*(tp-entry)<=0 || (!fixed2R && dir*(tp-entry)/distance<InpPivotMinRR)){Event("BLOCK","target_RR");return false;}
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
 ResetLastError();bool checked=OrderCheck(req,check);
 if(!checked || (check.retcode!=0 && check.retcode!=TRADE_RETCODE_DONE)){Event("BLOCK",StringFormat("order_check_%u_%s",check.retcode,check.comment));return false;}
 Event("ORDER_CHECK_PASSED",StringFormat("retcode=%u",check.retcode));
 execution.SetTypeFilling(req.type_filling);
 trade_context=signal_context;requested_budget=budget;planned_entry=entry;planned_rr=dir*(tp-entry)/distance;guard_close_pending=false;adjusted_ticket=0;
 Event("PLANNED_ORDER",StringFormat("tag=%s|planned_entry=%.10f|final_sl_price=%.10f|planned_tp=%.10f|planned_rr=%.10f|buffer_applied=%.10f|budget=%.10f|volume=%.8f",tag,entry,sl,tp,planned_rr,pad,budget,volume));
 bool ok=dir>0?execution.Buy(volume,_Symbol,entry,sl,tp,tag):execution.Sell(volume,_Symbol,entry,sl,tp,tag);
 planned_order=execution.ResultOrder();
 Event("REQUEST_RESULT",StringFormat("%s|ok=%d|retcode=%u|budget=%.8f|risk=%.8f|SL=%.8f|TP=%.8f",tag,(int)ok,execution.ResultRetcode(),budget,-final_loss,sl,tp));return ok;
}
void ReconcileFill(){
 for(int i=PositionsTotal()-1;i>=0;i--){ulong ticket=PositionGetTicket(i);
  if(!ticket || PositionGetString(POSITION_SYMBOL)!=_Symbol || (ulong)PositionGetInteger(POSITION_MAGIC)!=family_magic)continue;
  double fill=PositionGetDouble(POSITION_PRICE_OPEN),sl=PositionGetDouble(POSITION_SL),tp=PositionGetDouble(POSITION_TP),volume=PositionGetDouble(POSITION_VOLUME);
  int dir=PositionGetInteger(POSITION_TYPE)==POSITION_TYPE_BUY?1:-1;
  string tag=PositionGetString(POSITION_COMMENT),saved=signal_context;signal_context=trade_context;
  if(guard_close_pending){bool closed=execution.PositionClose(ticket);Event("POST_FILL_CLOSE_RETRY",StringFormat("ticket=%I64u|ok=%d|retcode=%u",ticket,(int)closed,execution.ResultRetcode()));signal_context=saved;continue;}
  if(adjusted_ticket==ticket && adjusted_entry==fill && adjusted_sl==sl && adjusted_volume==volume){signal_context=saved;continue;}
  double risk=dir*(fill-sl),cash=0;bool valid=sl>0 && risk>0 && OrderCalcProfit(dir>0?ORDER_TYPE_BUY:ORDER_TYPE_SELL,_Symbol,volume,fill,sl,cash) && cash<0;
  double actual_rr=valid?dir*(tp-fill)/risk:0;
  // Request budget is held only for this EA lifetime. Restart cannot reconstruct it reliably.
  bool over_budget=valid && planned_order>0 && -cash>requested_budget+0.00000001;
  bool is_h4=family_magic==2026121601;
  string failure="";
  if(!valid)failure="invalid_or_missing_actual_stop";
  else if(over_budget)failure="actual_fill_risk_exceeds_request_budget";
  else if(!is_h4 && actual_rr<InpPivotMinRR)failure="actual_pivot_RR_below_minimum";
  if(failure=="" && is_h4){
   double desired=RoundPrice(fill+dir*2*risk,dir>0);double tick=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE);
   if(MathAbs(tp-desired)>tick*0.1){bool modified=execution.PositionModify(ticket,sl,desired);uint code=execution.ResultRetcode();
    if(!modified || (code!=TRADE_RETCODE_DONE && code!=TRADE_RETCODE_NO_CHANGES))failure="actual_2R_modify_failed";
    else{tp=desired;actual_rr=dir*(tp-fill)/risk;}}
  }
  Event("ACTUAL_FILL_ACCOUNTING",StringFormat("position=%I64u|planned_order=%I64u|planned_entry=%.10f|actual_fill=%.10f|actual_sl=%.10f|actual_tp=%.10f|actual_risk_dist=%.10f|actual_cash_risk=%.10f|planned_rr=%.10f|actual_rr=%.10f|post_fill_violation=%s",ticket,planned_order,planned_entry,fill,sl,tp,risk,-cash,planned_rr,actual_rr,failure));
  if(failure!=""){guard_close_pending=true;bool closed=execution.PositionClose(ticket);Event("POST_FILL_GUARD_CLOSE",StringFormat("reason=%s|ok=%d|retcode=%u",failure,(int)closed,execution.ResultRetcode()));}
  else{adjusted_ticket=ticket;adjusted_entry=fill;adjusted_sl=sl;adjusted_volume=volume;}
  signal_context=saved;
 }
}
void AuditDeal(const MqlTradeTransaction &trans){if(trans.type!=TRADE_TRANSACTION_DEAL_ADD || !HistoryDealSelect(trans.deal))return;if(HistoryDealGetString(trans.deal,DEAL_SYMBOL)!=_Symbol || (ulong)HistoryDealGetInteger(trans.deal,DEAL_MAGIC)!=family_magic)return;string saved_context=signal_context;signal_context=trade_context;Event("EXECUTED_DEAL",StringFormat("deal=%I64u|order=%I64d|position=%I64d|entry=%I64d|volume=%.8f|price=%.8f|profit=%.8f|commission=%.8f|swap=%.8f",trans.deal,HistoryDealGetInteger(trans.deal,DEAL_ORDER),HistoryDealGetInteger(trans.deal,DEAL_POSITION_ID),HistoryDealGetInteger(trans.deal,DEAL_ENTRY),HistoryDealGetDouble(trans.deal,DEAL_VOLUME),HistoryDealGetDouble(trans.deal,DEAL_PRICE),HistoryDealGetDouble(trans.deal,DEAL_PROFIT),HistoryDealGetDouble(trans.deal,DEAL_COMMISSION),HistoryDealGetDouble(trans.deal,DEAL_SWAP)));signal_context=saved_context;ReconcileFill();}
#endif
