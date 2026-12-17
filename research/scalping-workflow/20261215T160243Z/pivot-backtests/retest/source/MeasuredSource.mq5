// Project-defined mechanical research interpretations, not publisher-supplied EAs.
// Compiled only through the tester-only ResourceNYResearch measurement wrapper.
#include "First4H_RangeReclaim_Core.mqh"
input int InpMode=0; //0=floor pivot bounce;1=floor pivot breakout/retest
input int InpNyUtcOffsetHours=-7;
input int InpEntryStartHourNY=8;
input int InpEntryEndHourNY=16;
input bool InpSkipWeekendsNY=true;
input double InpRiskPctEquity=.25;
input double InpMaxMinLotRiskUsd=35;
input double InpMaxSpreadToSlPct=15;
input int InpMaxFillsPerDay=3;
input double InpSlopeATR=.1;
input int InpRetestBars=3;
input double InpToleranceATR=.1;
input double InpBufferATR=.1;
input double InpMinRR=1.5;
input int InpMaxHoldMinutes=60;
input ulong InpMagicNumber=2026121601;
CTrade g_trade;SFirst4HRange g_ctx;
int pa=INVALID_HANDLE,pe=INVALID_HANDLE,ph=INVALID_HANDLE;
datetime lastbar=0,day=0;int armed=0,age=0;double level=0;
bool PVValue(int handle,int shift,double &v){double b[1];if(CopyBuffer(handle,0,shift,1,b)!=1||b[0]==EMPTY_VALUE||b[0]<=0)return false;v=b[0];return true;}
int OnInit(){if(!MQLInfoInteger(MQL_TESTER)||InpMode<0||InpMode>1)return INIT_FAILED;g_trade.SetExpertMagicNumber(InpMagicNumber);pa=iATR(_Symbol,PERIOD_M5,14);pe=iMA(_Symbol,PERIOD_H1,50,0,MODE_EMA,PRICE_CLOSE);ph=iATR(_Symbol,PERIOD_H1,14);return pa!=INVALID_HANDLE&&pe!=INVALID_HANDLE&&ph!=INVALID_HANDLE?INIT_SUCCEEDED:INIT_FAILED;}
void OnDeinit(const int reason){if(pa!=INVALID_HANDLE)IndicatorRelease(pa);if(pe!=INVALID_HANDLE)IndicatorRelease(pe);if(ph!=INVALID_HANDLE)IndicatorRelease(ph);}
void OnTradeTransaction(const MqlTradeTransaction &t,const MqlTradeRequest &q,const MqlTradeResult &r){}
void OnTick()
{
 datetime now=TimeCurrent(),ny=F4H_ServerToNY(now,InpNyUtcOffsetHours),anchor=F4H_NYDayAnchor(ny);int hour=F4H_NYHourOfDay(ny);
 // Management continues outside the admission window and across missing-tick gaps.
 for(int i=PositionsTotal()-1;i>=0;i--){ulong ticket=PositionGetTicket(i);if(ticket==0||PositionGetString(POSITION_SYMBOL)!=_Symbol||(ulong)PositionGetInteger(POSITION_MAGIC)!=InpMagicNumber)continue;datetime pvOpenTime=(datetime)PositionGetInteger(POSITION_TIME);datetime ed=F4H_NYDayAnchor(F4H_ServerToNY(pvOpenTime,InpNyUtcOffsetHours));if(hour>=InpEntryEndHourNY||anchor!=ed||now>=pvOpenTime+InpMaxHoldMinutes*60)g_trade.PositionClose(ticket);}
 if(anchor!=day){day=anchor;ZeroMemory(g_ctx);g_ctx.ny_day_start=anchor;armed=0;age=0;}
 datetime cur=iTime(_Symbol,PERIOD_M5,0);if(cur==0||cur==lastbar)return;lastbar=cur;
 if(hour<InpEntryStartHourNY||hour>=InpEntryEndHourNY||(InpSkipWeekendsNY&&F4H_IsWeekendNY(ny)))return;
 MqlRates b[1],d[1];double atr=0,e1=0,e4=0,ha=0;
 if(CopyRates(_Symbol,PERIOD_M5,1,1,b)!=1||CopyRates(_Symbol,PERIOD_D1,1,1,d)!=1||!PVValue(pa,1,atr)||!PVValue(pe,1,e1)||!PVValue(pe,4,e4)||!PVValue(ph,1,ha))return;
 double pp=NormalizeDouble((d[0].high+d[0].low+d[0].close)/3,_Digits),r1=NormalizeDouble(2*pp-d[0].low,_Digits),s1=NormalizeDouble(2*pp-d[0].high,_Digits),r2=NormalizeDouble(pp+d[0].high-d[0].low,_Digits),s2=NormalizeDouble(pp-d[0].high+d[0].low,_Digits);
 g_ctx.high=r1;g_ctx.low=s1;double slope=(e1-e4)/ha,hclose=iClose(_Symbol,PERIOD_H1,1);int pvDirection=0;double target=0,key=0;
 if(InpMode==0){
  if(MathAbs(slope)>InpSlopeATR)return;
  if(b[0].low<=s1&&b[0].close>s1&&b[0].close>b[0].open){pvDirection=1;target=pp;key=s1;}
  else if(b[0].high>=r1&&b[0].close<r1&&b[0].close<b[0].open){pvDirection=-1;target=pp;key=r1;}
 }else{
  int bias=hclose>e1&&slope>InpSlopeATR?1:hclose<e1&&slope< -InpSlopeATR?-1:0;
  if(armed==0){if(bias==1&&b[0].close>r1&&b[0].open<=r1){armed=1;level=r1;age=0;RStage("BREAKOUT_ARMED",1,0,r2,0);}else if(bias==-1&&b[0].close<s1&&b[0].open>=s1){armed=-1;level=s1;age=0;RStage("BREAKOUT_ARMED",-1,0,s2,0);}return;}
  age++;if(age>InpRetestBars||bias!=armed){armed=0;return;}
  double tol=InpToleranceATR*atr;
  if(armed==1&&b[0].low<=level+tol&&b[0].close>level&&b[0].close>b[0].open){pvDirection=1;target=r2;key=level;armed=0;}
  else if(armed==-1&&b[0].high>=level-tol&&b[0].close<level&&b[0].close<b[0].open){pvDirection=-1;target=s2;key=level;armed=0;}
 }
 if(pvDirection==0)return;RStage("CONFIRM",pvDirection,0,target,0);
 if(F4H_HasOpenPositionForMagic(_Symbol,InpMagicNumber)||(InpMaxFillsPerDay>0&&g_ctx.daily_fills>=InpMaxFillsPerDay))return;
 MqlTick q;if(!SymbolInfoTick(_Symbol,q)||q.ask<q.bid||q.bid<=0)return;double tick=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE);if(tick<=0)return;
 double spread=q.ask-q.bid,entry=pvDirection>0?q.ask:q.bid,buffer=MathMax(tick,MathMax(InpBufferATR*atr,spread));double extreme=pvDirection>0?MathMin(b[0].low,key):MathMax(b[0].high,key);double stop=F4H_ProtectiveStop(pvDirection,extreme,buffer,tick,_Digits);
 target=NormalizeDouble((pvDirection>0?MathFloor(target/tick):MathCeil(target/tick))*tick,_Digits);double distance=pvDirection*(entry-stop),reward=pvDirection*(target-entry);
 if(distance<=0||reward/distance<InpMinRR||spread/distance*100>InpMaxSpreadToSlPct)return;
 double budget=AccountInfoDouble(ACCOUNT_EQUITY)*InpRiskPctEquity/100,volume=0,minrisk=0,loss=0,margin=0;
 if(!F4H_CalcRiskVolume(_Symbol,pvDirection>0?ORDER_TYPE_BUY:ORDER_TYPE_SELL,entry,stop,budget,InpMaxMinLotRiskUsd,volume,minrisk)||!OrderCalcProfit(pvDirection>0?ORDER_TYPE_BUY:ORDER_TYPE_SELL,_Symbol,volume,entry,stop,loss)||loss>=0||-loss>budget+1e-8)return;
 if(!OrderCalcMargin(pvDirection>0?ORDER_TYPE_BUY:ORDER_TYPE_SELL,_Symbol,volume,entry,margin)||margin>AccountInfoDouble(ACCOUNT_MARGIN_FREE))return;
 RStage("REQUEST",pvDirection,stop,target,volume);bool sent=pvDirection>0?g_trade.Buy(volume,_Symbol,entry,stop,target,"PivotResearch"):g_trade.Sell(volume,_Symbol,entry,stop,target,"PivotResearch");RStage("RESULT",pvDirection,stop,target,volume);
 if(sent&&(g_trade.ResultRetcode()==TRADE_RETCODE_DONE||g_trade.ResultRetcode()==TRADE_RETCODE_DONE_PARTIAL)&&g_trade.ResultDeal()!=0)g_ctx.daily_fills++;
}
