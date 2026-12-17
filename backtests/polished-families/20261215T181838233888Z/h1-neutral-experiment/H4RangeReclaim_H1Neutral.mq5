#property strict
#property version "1.00"
#include "Shared_NY_Risk_Execution.mqh"
int ema=INVALID_HANDLE,atr=INVALID_HANDLE,h1atr=INVALID_HANDLE,state=0;
double hi=0,lo=0,extreme=0;datetime last=0,sweep_started=0;
int OnInit(){if(!InitShared(2026121601))return INIT_FAILED;ema=iMA(_Symbol,PERIOD_H1,50,0,MODE_EMA,PRICE_CLOSE);atr=iATR(_Symbol,PERIOD_M5,14);h1atr=iATR(_Symbol,PERIOD_H1,14);return ema!=INVALID_HANDLE && atr!=INVALID_HANDLE && h1atr!=INVALID_HANDLE?INIT_SUCCEEDED:INIT_FAILED;}
void OnDeinit(const int reason){CloseAudit();if(ema!=INVALID_HANDLE)IndicatorRelease(ema);if(atr!=INVALID_HANDLE)IndicatorRelease(atr);if(h1atr!=INVALID_HANDLE)IndicatorRelease(h1atr);}
void OnTick(){
 bool reset=RefreshDay();ManagePositions(0);if(reset){hi=0;lo=0;state=0;last=0;sweep_started=0;}
 datetime now=NY(TimeCurrent());if(!Weekday(now) || Minute(now)<240 || Minute(now)>=960)return;
 if(hi==0){MqlRates bars[];datetime start=ny_day-InpNYServerShift*3600;if(CopyRates(_Symbol,PERIOD_H1,start,start+4*3600-1,bars)!=4)return;hi=-DBL_MAX;lo=DBL_MAX;
  for(int i=0;i<4;i++){if(bars[i].time!=start+i*3600 || bars[i].time+3600>TimeCurrent()){hi=0;return;}hi=MathMax(hi,bars[i].high);lo=MathMin(lo,bars[i].low);}if(hi<=lo){hi=0;return;}}
 MqlRates b[];if(CopyRates(_Symbol,PERIOD_M5,1,1,b)!=1 || b[0].time==last)return;last=b[0].time;
 if(NY(b[0].time)<ny_day+4*3600)return;
 bool upper=b[0].high>hi,lower=b[0].low<lo,inside=b[0].close>lo && b[0].close<hi;
 if(upper && lower){state=0;Event("SKIP","both_boundaries");return;}
 // Opposite excursion invalidates the old sweep and starts the new side.
 double pre_confirm=state==0?0:extreme;
 if(upper && state!=-1){state=-1;extreme=b[0].high;sweep_started=b[0].time;pre_confirm=0;}else if(lower && state!=1){state=1;extreme=b[0].low;sweep_started=b[0].time;pre_confirm=0;}
 if(state==-1)extreme=MathMax(extreme,b[0].high);else if(state==1)extreme=MathMin(extreme,b[0].low);
 if(state==0 || !inside)return;
 int dir=state;double wick=extreme;state=0;
 int bars_to_reclaim=iBarShift(_Symbol,PERIOD_M5,sweep_started,true)-iBarShift(_Symbol,PERIOD_M5,b[0].time,true);
 signal_trigger_time=sweep_started;audit_range_high=hi;audit_range_low=lo;
 SignalContext(b[0].time,dir,dir>0?"H4_BUY":"H4_SELL","TOUCH_OR_SWEEP",dir>0?lo:hi,pre_confirm,wick,bars_to_reclaim,0,0,0,0,0,0,0,0,0,0,0);
 Event("SIGNAL","H4_RECLAIM");
 int bias=Bias(ema); bool allowed=(bias==dir); if(!allowed){double ev[4],av[4];if(CopyBuffer(ema,0,1,4,ev)==4 && CopyBuffer(h1atr,0,1,4,av)==4 && av[0]>0 && av[3]>0){double hc=iClose(_Symbol,PERIOD_H1,1);double slope=(ev[3]-ev[0])/av[3];bool flat=(MathAbs(slope)<=0.1 && av[3]/av[0]<=1.1);bool trend=(dir>0 ? (hc>ev[3] && slope>0.1) : (hc<ev[3] && slope< -0.1));allowed=(flat || trend);}} if(!allowed){Event("BLOCK","H1_regime");return;}
 double a[];if(CopyBuffer(atr,0,1,1,a)!=1)return;Submit(dir,wick,wick,a[0],0,dir>0?"H4_BUY":"H4_SELL",true);
}
void OnTradeTransaction(const MqlTradeTransaction &t,const MqlTradeRequest &r,const MqlTradeResult &s){AuditDeal(t);}
