#property strict
#property version "1.10"
#include "Shared_NY_Risk_Execution_v1_10.mqh"

enum ENUM_NY4H_RECLAIM_MODE { NY4H_OUTSIDE_CLOSE_THEN_RECLAIM=0, NY4H_WICK_SWEEP_RECLAIM=1 };
enum ENUM_NY4H_H1_FILTER { NY4H_H1_OFF=0, NY4H_H1_DIRECTIONAL=1, NY4H_H1_DIRECTIONAL_OR_FLAT=2 };
input int InpRangeStartHourNY=0;
input int InpRangeEndHourNY=4;
input int InpEntryStartHourNY=4;
input int InpEntryEndHourNY=16;


input ENUM_NY4H_RECLAIM_MODE InpReclaimMode=NY4H_WICK_SWEEP_RECLAIM;
input bool InpStrictInsideClose=true;
input ENUM_NY4H_H1_FILTER InpH1FilterMode=NY4H_H1_DIRECTIONAL_OR_FLAT;
input int InpH1EmaPeriod=50;
input double InpFlatSlopeAtrMax=0.10;
input double InpFlatAtrExpansionMax=1.10;
int ema=INVALID_HANDLE,atr=INVALID_HANDLE,h1atr=INVALID_HANDLE,state=0;
double hi=0,lo=0,extreme=0; datetime last=0,sweep_started=0;

bool LockRange(datetime ny_date){
 if(hi>lo)return true;
 datetime range_day=ny_date;
 if(InpRangeEndHourNY==24 && InpRangeStartHourNY>0)range_day-=86400;
 datetime start_ny=range_day+InpRangeStartHourNY*3600;
 datetime end_ny=range_day+InpRangeEndHourNY*3600;
 if(NY(TimeCurrent())<end_ny)return false;
 datetime start_srv=start_ny-InpNYServerShift*3600;
 datetime end_srv=end_ny-InpNYServerShift*3600;
 int expected=InpRangeEndHourNY-InpRangeStartHourNY;
 MqlRates r[]; if(CopyRates(_Symbol,PERIOD_H1,start_srv,end_srv-1,r)!=expected)return false;
 double top=-DBL_MAX,bottom=DBL_MAX;
 for(int i=0;i<expected;i++){
  if(r[i].time!=start_srv+i*3600 || r[i].time+3600>TimeCurrent())return false;
  top=MathMax(top,r[i].high);bottom=MathMin(bottom,r[i].low);
 }
 if(top<=bottom)return false;
 hi=top;lo=bottom;return true;
}

bool H1Allows(int dir){
 if(InpH1FilterMode==NY4H_H1_OFF)return true;
 int bias=Bias(ema);if(bias==dir)return true;
 if(InpH1FilterMode!=NY4H_H1_DIRECTIONAL_OR_FLAT)return false;
 double e[4],a[4];
 if(CopyBuffer(ema,0,1,4,e)!=4 || CopyBuffer(h1atr,0,1,4,a)!=4 || a[0]<=0 || a[3]<=0)return false;
 double close=iClose(_Symbol,PERIOD_H1,1);
 double slope=(e[3]-e[0])/a[3];
 bool flat=(MathAbs(slope)<=InpFlatSlopeAtrMax && a[3]/a[0]<=InpFlatAtrExpansionMax);
 bool trend=(dir>0 ? close>e[3] && slope>InpFlatSlopeAtrMax : close<e[3] && slope< -InpFlatSlopeAtrMax);
 return flat || trend;
}

int OnInit(){
 if(InpRangeStartHourNY<0 || InpRangeStartHourNY>23 || InpRangeEndHourNY<1 || InpRangeEndHourNY>24 || InpRangeEndHourNY<=InpRangeStartHourNY || InpEntryStartHourNY<0 || InpEntryEndHourNY>24 || InpEntryEndHourNY<=InpEntryStartHourNY || InpH1EmaPeriod<2 || InpFlatSlopeAtrMax<0 || InpFlatAtrExpansionMax<1)return INIT_PARAMETERS_INCORRECT;
 if(!InitShared(2026121601))return INIT_FAILED;
 ema=iMA(_Symbol,PERIOD_H1,InpH1EmaPeriod,0,MODE_EMA,PRICE_CLOSE);atr=iATR(_Symbol,PERIOD_M5,14);h1atr=iATR(_Symbol,PERIOD_H1,14);
 return ema!=INVALID_HANDLE && atr!=INVALID_HANDLE && h1atr!=INVALID_HANDLE?INIT_SUCCEEDED:INIT_FAILED;
}
void OnDeinit(const int reason){CloseAudit();if(ema!=INVALID_HANDLE)IndicatorRelease(ema);if(atr!=INVALID_HANDLE)IndicatorRelease(atr);if(h1atr!=INVALID_HANDLE)IndicatorRelease(h1atr);}
void OnTick(){
 bool reset=RefreshDay();ManagePositions(0);if(reset){hi=0;lo=0;state=0;last=0;sweep_started=0;}
 datetime now=NY(TimeCurrent());if(!Weekday(now))return;
 datetime range_end_ny=ny_day+InpRangeEndHourNY*3600;
 if(InpRangeEndHourNY==24 && InpRangeStartHourNY>0)range_end_ny=ny_day;
 if(InpCloseAtCutoffNY && Minute(now)>=InpEntryEndHourNY*60){ManagePositions(0);return;}
 if(!LockRange(ny_day))return;
 MqlRates b[];if(CopyRates(_Symbol,PERIOD_M5,1,1,b)!=1 || b[0].time==last)return;last=b[0].time;
 datetime bar_ny=NY(b[0].time);if(bar_ny<range_end_ny)return;
 int minute=Minute(bar_ny);if(minute<InpEntryStartHourNY*60 || minute>=InpEntryEndHourNY*60)return;
 bool upper=b[0].high>hi,lower=b[0].low<lo;
 bool inside=InpStrictInsideClose?(b[0].close>lo && b[0].close<hi):(b[0].close>=lo && b[0].close<=hi);
 if(upper && lower){state=0;Event("SKIP","both_boundaries");return;}
 int dir=0;double wick=0,pre=state==0?0:extreme;
 if(InpReclaimMode==NY4H_OUTSIDE_CLOSE_THEN_RECLAIM){
  if(state==0){if(b[0].close>hi){state=-1;extreme=b[0].high;sweep_started=b[0].time;}else if(b[0].close<lo){state=1;extreme=b[0].low;sweep_started=b[0].time;}}
  else if(state==-1){if(b[0].close<lo){state=1;extreme=b[0].low;sweep_started=b[0].time;}else{extreme=MathMax(extreme,b[0].high);if(inside){dir=-1;wick=extreme;state=0;}}}
  else if(state==1){if(b[0].close>hi){state=-1;extreme=b[0].high;sweep_started=b[0].time;}else{extreme=MathMin(extreme,b[0].low);if(inside){dir=1;wick=extreme;state=0;}}}
 }else{
  if(state==0){if(upper && inside){dir=-1;wick=b[0].high;}else if(lower && inside){dir=1;wick=b[0].low;}else if(upper){state=-1;extreme=b[0].high;sweep_started=b[0].time;}else if(lower){state=1;extreme=b[0].low;sweep_started=b[0].time;}}
  else if(state==-1){if(lower){state=1;extreme=b[0].low;sweep_started=b[0].time;}else{extreme=MathMax(extreme,b[0].high);if(inside){dir=-1;wick=extreme;state=0;}}}
  else if(state==1){if(upper){state=-1;extreme=b[0].high;sweep_started=b[0].time;}else{extreme=MathMin(extreme,b[0].low);if(inside){dir=1;wick=extreme;state=0;}}}
 }
 if(dir==0)return;
 int bars_to_reclaim=sweep_started>0?iBarShift(_Symbol,PERIOD_M5,sweep_started,true)-iBarShift(_Symbol,PERIOD_M5,b[0].time,true):0;
 signal_trigger_time=sweep_started;audit_range_high=hi;audit_range_low=lo;
 SignalContext(b[0].time,dir,dir>0?"H4_BUY":"H4_SELL","TOUCH_OR_SWEEP",dir>0?lo:hi,pre,wick,bars_to_reclaim,0,0,0,0,0,0,0,0,0,0,0);
 Event("SIGNAL",InpReclaimMode==NY4H_OUTSIDE_CLOSE_THEN_RECLAIM?"H4_OUTSIDE_CLOSE_RECLAIM":"H4_WICK_RECLAIM");
 if(!H1Allows(dir)){Event("BLOCK","H1_regime");return;}
 double a[];if(CopyBuffer(atr,0,1,1,a)!=1)return;
 Submit(dir,wick,dir>0?lo:hi,a[0],0,dir>0?"H4_BUY":"H4_SELL",true);
}
void OnTradeTransaction(const MqlTradeTransaction &t,const MqlTradeRequest &r,const MqlTradeResult &s){AuditDeal(t);}