#property strict
#property tester_file "H1_times.txt"
#property version "1.00"
#include "Shared_NY_Risk_Execution.mqh"
datetime evaluations[];int next_eval=0,ema_handle=INVALID_HANDLE,output=INVALID_HANDLE;
int OnInit(){
 if(!MQLInfoInteger(MQL_TESTER))return INIT_FAILED;
 int f=FileOpen("H1_times.txt",FILE_READ|FILE_TXT|FILE_ANSI);if(f==INVALID_HANDLE)return INIT_FAILED;
 while(!FileIsEnding(f)){string line=FileReadString(f);if(StringLen(line)<10)continue;datetime t=StringToTime(line);int n=ArraySize(evaluations);ArrayResize(evaluations,n+1);evaluations[n]=t;}FileClose(f);
 ema_handle=iMA(_Symbol,PERIOD_H1,50,0,MODE_EMA,PRICE_CLOSE);
 output=FileOpen("H1_native_audit.csv",FILE_WRITE|FILE_CSV|FILE_ANSI,',',CP_UTF8);
 if(ema_handle==INVALID_HANDLE || output==INVALID_HANDLE)return INIT_FAILED;
 FileWrite(output,"requested_time","observed_time","h1_current_open","h1_closed_open","close1","ema1_series","ema2_series","raw_older","raw_newer","native_bias","closed_candle");return INIT_SUCCEEDED;
}
void OnTick(){
 while(next_eval<ArraySize(evaluations) && TimeCurrent()>=evaluations[next_eval]){
  double e[],raw[];ArraySetAsSeries(e,true);ArraySetAsSeries(raw,false);
  if(CopyBuffer(ema_handle,0,1,2,e)!=2 || CopyBuffer(ema_handle,0,1,2,raw)!=2)return;
  datetime closed=iTime(_Symbol,PERIOD_H1,1),current=iTime(_Symbol,PERIOD_H1,0);
  FileWrite(output,TimeToString(evaluations[next_eval],TIME_DATE|TIME_SECONDS),TimeToString(TimeCurrent(),TIME_DATE|TIME_SECONDS),TimeToString(current,TIME_DATE|TIME_SECONDS),TimeToString(closed,TIME_DATE|TIME_SECONDS),DoubleToString(iClose(_Symbol,PERIOD_H1,1),12),DoubleToString(e[0],12),DoubleToString(e[1],12),DoubleToString(raw[0],12),DoubleToString(raw[1],12),Bias(ema_handle),(int)(closed+3600<=TimeCurrent()));FileFlush(output);next_eval++;
 }
}
void OnDeinit(const int reason){if(output!=INVALID_HANDLE)FileClose(output);if(ema_handle!=INVALID_HANDLE)IndicatorRelease(ema_handle);PrintFormat("H1_AUDIT evaluations=%d expected=%d",next_eval,ArraySize(evaluations));}
