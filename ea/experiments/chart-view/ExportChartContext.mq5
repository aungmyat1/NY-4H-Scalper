#property strict
#property version "1.00"
// Read-only context exporter. No trading or strategy state mutations.
int fh=INVALID_HANDLE,handles[10];
datetime last=0;
double Value(int h,int shift=1)
{ double b[1]; return CopyBuffer(h,0,shift,1,b)==1 && b[0]!=EMPTY_VALUE ? b[0] : -1; }
int OnInit()
{
 if(!MQLInfoInteger(MQL_TESTER)) return INIT_FAILED;
 handles[0]=iMA(_Symbol,PERIOD_M5,21,0,MODE_EMA,PRICE_CLOSE);
 handles[1]=iMA(_Symbol,PERIOD_M5,55,0,MODE_EMA,PRICE_CLOSE);
 handles[2]=iMA(_Symbol,PERIOD_M5,100,0,MODE_EMA,PRICE_CLOSE);
 handles[3]=iRSI(_Symbol,PERIOD_M5,14,PRICE_CLOSE);
 handles[4]=iATR(_Symbol,PERIOD_M5,14);
 handles[5]=iMA(_Symbol,PERIOD_H1,50,0,MODE_EMA,PRICE_CLOSE);
 handles[6]=iRSI(_Symbol,PERIOD_H1,14,PRICE_CLOSE);
 handles[7]=iATR(_Symbol,PERIOD_H1,14);
 handles[8]=iMA(_Symbol,PERIOD_H1,20,0,MODE_EMA,PRICE_CLOSE);
 handles[9]=iATR(_Symbol,PERIOD_D1,14);
 for(int i=0;i<10;i++) if(handles[i]==INVALID_HANDLE) return INIT_FAILED;
 fh=FileOpen("NY4H_chart_context.csv",FILE_WRITE|FILE_CSV|FILE_ANSI,',');
 if(fh==INVALID_HANDLE) return INIT_FAILED;
 FileWrite(fh,"bar_server","evaluation_server","ema21","ema55","ema100","rsi14","atr14","h1_ema50","h1_ema50_previous","h1_ema50_shift4","h1_rsi14","h1_atr14","h1_atr14_shift4","h1_ema20","h1_close","h1_bar_server","previous_d1_server","previous_d1_high","previous_d1_low","previous_d1_close","d1_atr14");
 return INIT_SUCCEEDED;
}
void OnTick()
{
 datetime nowbar=iTime(_Symbol,PERIOD_M5,0);
 if(nowbar==last) return;
 last=nowbar;
 MqlRates m[1],h[1],d[1];
 if(CopyRates(_Symbol,PERIOD_M5,1,1,m)!=1 || CopyRates(_Symbol,PERIOD_H1,1,1,h)!=1 || CopyRates(_Symbol,PERIOD_D1,1,1,d)!=1) return;
 FileWrite(fh,TimeToString(m[0].time,TIME_DATE|TIME_SECONDS),TimeToString(TimeCurrent(),TIME_DATE|TIME_SECONDS),
   Value(handles[0]),Value(handles[1]),Value(handles[2]),Value(handles[3]),Value(handles[4]),
   Value(handles[5]),Value(handles[5],2),Value(handles[5],4),Value(handles[6]),Value(handles[7]),Value(handles[7],4),Value(handles[8]),
   h[0].close,TimeToString(h[0].time,TIME_DATE|TIME_SECONDS),TimeToString(d[0].time,TIME_DATE|TIME_SECONDS),d[0].high,d[0].low,d[0].close,Value(handles[9]));
}
void OnDeinit(const int reason)
{
 if(fh!=INVALID_HANDLE) FileClose(fh);
 for(int i=0;i<10;i++) if(handles[i]!=INVALID_HANDLE) IndicatorRelease(handles[i]);
 Print("CHART_CONTEXT_EXPORT completed; no trading calls");
}
