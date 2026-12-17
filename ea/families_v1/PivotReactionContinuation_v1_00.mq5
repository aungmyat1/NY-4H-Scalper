#property strict
#property version "1.00"
#include "Shared_NY_Risk_Execution.mqh"
input double InpProximityATR=0.50;
input int InpRetestMaxBars=3;
input int InpMaxHoldMinutes=60;
input bool InpExclude0930To1035NY=true;
input bool InpTouchOnly=false; // Baseline admits and labels near approaches.
input bool InpUseRetestSwingStop=false; // Baseline preserves breakout+retest extreme.
double breakout_extreme=0,retest_extreme=0,source_high=0,source_low=0,source_close=0;
string ContactAt(int dir,double low,double high,double pivot){return Contact(dir,low,high,pivot);}
void PivotContext(datetime bar,int dir,string tag,string contact,double level,double breakout,double retest){
 signal_trigger_time=tag=="PIVOT_RETEST"?armed_time:bar;
 SignalContext(bar,dir,tag,contact,level,0,0,-1,breakout,retest,pivot_source,source_high,source_low,source_close,levels[2],levels[1],levels[0],levels[3],levels[4]);
}

int ema=INVALID_HANDLE,atr=INVALID_HANDLE,armed=0,age=0,previous_bias=0;
double levels[5],armed_level=0,armed_extreme=0;datetime pivot_source=0,last=0,armed_time=0;
int OnInit(){if(!InitShared(2026121602) || InpProximityATR<0 || InpRetestMaxBars<1 || InpMaxHoldMinutes<1)return INIT_FAILED;ema=iMA(_Symbol,PERIOD_H1,50,0,MODE_EMA,PRICE_CLOSE);atr=iATR(_Symbol,PERIOD_M5,14);return ema!=INVALID_HANDLE && atr!=INVALID_HANDLE?INIT_SUCCEEDED:INIT_FAILED;}
void OnDeinit(const int reason){CloseAudit();if(ema!=INVALID_HANDLE)IndicatorRelease(ema);if(atr!=INVALID_HANDLE)IndicatorRelease(atr);}
double Target(int dir,double entry){if(dir>0){for(int i=0;i<5;i++)if(levels[i]>entry)return levels[i];}else{for(int i=4;i>=0;i--)if(levels[i]<entry)return levels[i];}return 0;}
void OnTick(){
 bool reset=RefreshDay();ManagePositions(InpMaxHoldMinutes);if(reset){armed=0;last=0;previous_bias=0;}
 datetime now=NY(TimeCurrent());int mins=Minute(now);
 MqlRates daily[];if(CopyRates(_Symbol,PERIOD_D1,1,1,daily)!=1)return;
 if(pivot_source!=daily[0].time){double h=daily[0].high,l=daily[0].low,c=daily[0].close;if(h<=l)return;source_high=h;source_low=l;source_close=c;double pp=(h+l+c)/3;levels[0]=pp-(h-l);levels[1]=2*pp-h;levels[2]=pp;levels[3]=2*pp-l;levels[4]=pp+(h-l);pivot_source=daily[0].time;armed=0;
 PivotContext(0,0,"PIVOT_REFRESH","NOT_APPLICABLE",0,0,0);Event("PIVOT_SOURCE","previous_completed_broker_D1");}
 if(!Weekday(now) || mins<480 || mins>=960 || (InpExclude0930To1035NY && mins>=570 && mins<635)){armed=0;return;}
 MqlRates b[];ArraySetAsSeries(b,true);if(CopyRates(_Symbol,PERIOD_M5,1,2,b)!=2 || b[0].time==last)return;last=b[0].time;
 // The signal bar must itself open in an allowed interval, so 10:30 cannot become an entry at 10:35.
 int bm=Minute(NY(b[0].time));if(bm<480 || bm>=960 || (InpExclude0930To1035NY && bm>=570 && bm<635))return;
 int bias=Bias(ema);if(bias!=previous_bias){if(armed)Event("CANCEL","H1_bias_changed");armed=0;}previous_bias=bias;if(!bias)return;
 double a[];if(CopyBuffer(atr,0,1,1,a)!=1 || a[0]<=0)return;double tol=InpProximityATR*a[0];
 bool bullish=b[0].close>b[0].open,bearish=b[0].close<b[0].open;
 if(armed){age++;if(age>InpRetestMaxBars || b[0].time>armed_time+InpRetestMaxBars*300 || armed!=bias || armed*(b[0].close-armed_level)<=0)armed=0;
  else{armed_extreme=armed>0?MathMin(armed_extreme,b[0].low):MathMax(armed_extreme,b[0].high);
   if(age==1)retest_extreme=armed>0?b[0].low:b[0].high;else retest_extreme=armed>0?MathMin(retest_extreme,b[0].low):MathMax(retest_extreme,b[0].high);
   bool retest=armed>0?b[0].low<=armed_level+tol && bullish:b[0].high>=armed_level-tol && bearish;
   string contact=ContactAt(armed,b[0].low,b[0].high,armed_level);
   if(retest && (!InpTouchOnly || contact=="TOUCH_OR_SWEEP")){int dir=armed;double level=armed_level,wick=InpUseRetestSwingStop?retest_extreme:armed_extreme;
   PivotContext(b[0].time,dir,"PIVOT_RETEST",contact,level,breakout_extreme,retest_extreme);Event("SIGNAL","PIVOT_RETEST");armed=0;MqlTick t;if(SymbolInfoTick(_Symbol,t))Submit(dir,wick,level,a[0],Target(dir,dir>0?t.ask:t.bid),"PIVOT_RETEST",false);return;}}
 }
 // True close-to-close crossing has priority; nearest crossed level to current close wins.
 int crossed=-1;double nearest=DBL_MAX;
 for(int i=0;i<5;i++){bool cross=bias>0?b[1].close<=levels[i] && b[0].close>levels[i]:b[1].close>=levels[i] && b[0].close<levels[i];if(cross && MathAbs(b[0].close-levels[i])<nearest){crossed=i;nearest=MathAbs(b[0].close-levels[i]);}}
 if(crossed>=0){armed=bias;armed_level=levels[crossed];armed_extreme=bias>0?b[0].low:b[0].high;armed_time=b[0].time;breakout_extreme=armed_extreme;retest_extreme=0;age=0;PivotContext(b[0].time,bias,"PIVOT_BREAKOUT_ARM","NOT_APPLICABLE",armed_level,breakout_extreme,0);Event("ARM","PIVOT_TRUE_CROSS");return;}
 if(armed)return;
 // Rejection requires the preceding close to be on the same support/resistance side.
 int chosen=-1;nearest=DBL_MAX;
 for(int i=0;i<5;i++){double v=levels[i];bool rejection=bias>0?b[1].close>v && MathAbs(b[0].low-v)<=tol && b[0].close>v && bullish:b[1].close<v && MathAbs(b[0].high-v)<=tol && b[0].close<v && bearish;double proximity=MathAbs((bias>0?b[0].low:b[0].high)-v);if(rejection && (!InpTouchOnly || ContactAt(bias,b[0].low,b[0].high,v)=="TOUCH_OR_SWEEP") && proximity<nearest){chosen=i;nearest=proximity;}}
 if(chosen>=0){PivotContext(b[0].time,bias,"PIVOT_REJECTION",ContactAt(bias,b[0].low,b[0].high,levels[chosen]),levels[chosen],0,bias>0?b[0].low:b[0].high);Event("SIGNAL","PIVOT_REJECTION");MqlTick t;if(SymbolInfoTick(_Symbol,t))Submit(bias,bias>0?b[0].low:b[0].high,levels[chosen],a[0],Target(bias,bias>0?t.ask:t.bid),"PIVOT_REJECTION",false);}
}
void OnTradeTransaction(const MqlTradeTransaction &t,const MqlTradeRequest &r,const MqlTradeResult &s){AuditDeal(t);}
