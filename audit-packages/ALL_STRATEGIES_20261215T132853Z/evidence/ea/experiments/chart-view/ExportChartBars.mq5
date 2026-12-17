#property strict
#property version "1.00"
// Read-only tester exporter: no order or position mutation calls.
int fh=INVALID_HANDLE;
datetime last=0;
int count=0;
int OnInit()
{
 if(!MQLInfoInteger(MQL_TESTER)) return INIT_FAILED;
 fh=FileOpen("NY4H_chart_M5.csv",FILE_WRITE|FILE_CSV|FILE_ANSI,',');
 if(fh==INVALID_HANDLE) return INIT_FAILED;
 FileWrite(fh,"server_time","open","high","low","close","tick_volume","spread_points");
 return INIT_SUCCEEDED;
}
void OnTick()
{
 MqlRates r[1];
 if(CopyRates(_Symbol,PERIOD_M5,1,1,r)!=1 || r[0].time==last) return;
 last=r[0].time;
 if(last<D'2026.11.30 00:00' || last>=D'2026.12.12 00:00') return;
 FileWrite(fh,TimeToString(last,TIME_DATE|TIME_SECONDS),DoubleToString(r[0].open,2),DoubleToString(r[0].high,2),DoubleToString(r[0].low,2),DoubleToString(r[0].close,2),r[0].tick_volume,r[0].spread);
 count++;
}
void OnDeinit(const int reason)
{
 // The final completed bar is available when the historical run ends.
 MqlRates r[1];
 if(CopyRates(_Symbol,PERIOD_M5,0,1,r)==1 && r[0].time!=last && r[0].time>=D'2026.11.30 00:00' && r[0].time<D'2026.12.12 00:00')
 {FileWrite(fh,TimeToString(r[0].time,TIME_DATE|TIME_SECONDS),DoubleToString(r[0].open,2),DoubleToString(r[0].high,2),DoubleToString(r[0].low,2),DoubleToString(r[0].close,2),r[0].tick_volume,r[0].spread);count++;}
 if(fh!=INVALID_HANDLE) FileClose(fh);
 PrintFormat("CHART_EXPORT bars=%d no trading calls",count);
}
