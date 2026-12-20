#property strict
#property version "1.01"
#property description "Signal-only H4RangeReclaim v1.00 adapter; no order or position management."

input string InpSymbol="BTCUSD";             // Empty uses chart symbol; this adapter requires BTCUSD.
input string InpSourceTag="BTC_H4RCL";        // Fixed bus identity, validated at initialization.
input string InpStrategyId="H4_RCL";
input int InpValiditySec=90;                  // Seconds after closed M5 candle ends.
input int InpHeartbeatTimerSec=10;
input bool InpEmitCsv=true;
input bool InpPopupAlert=false;
input bool InpPushAlert=false;
input bool InpAutoDstNY=false;                // false preserves the measured v1.00 fixed-offset baseline.
input int InpNYServerShift=-7;
input double InpATRBuffer=0.30;               // v1.00 structural buffer plus current spread.
input int InpMaxQuoteAgeSec=120;

string g_symbol;
int g_lock=INVALID_HANDLE,g_writerLock=INVALID_HANDLE,g_ema=INVALID_HANDLE,g_atr=INVALID_HANDLE;
datetime g_lastBar=0;
bool g_pending=false;
string g_pendingDirection,g_reason="INITIALIZING";
datetime g_pendingBar=0;
double g_pendingEntry=0,g_pendingSl=0,g_pendingTp=0;
int g_pendingScore=0;

// H4_KERNEL_BEGIN -- pure v1.00 transitions, also exercised by the regression tool.
struct H4BusState
  {
   int direction;
   double extreme;
   double signalExtreme;
  };
void ResetH4(H4BusState &s)
  { s.direction=0; s.extreme=0; s.signalExtreme=0; }
int StepH4(H4BusState &s,const double high,const double low,const double close,
           const double hi,const double lo)
  {
   s.signalExtreme=0;
   bool upper=high>hi,lower=low<lo,inside=close>lo && close<hi;
   if(upper && lower) { ResetH4(s); return 0; }
   if(upper && s.direction!=-1) { s.direction=-1; s.extreme=high; }
   else if(lower && s.direction!=1) { s.direction=1; s.extreme=low; }
   if(s.direction==-1) s.extreme=MathMax(s.extreme,high);
   else if(s.direction==1) s.extreme=MathMin(s.extreme,low);
   if(s.direction==0 || !inside) return 0;
   int direction=s.direction;
   s.signalExtreme=s.extreme; s.direction=0;
   return direction;
  }
double H4Round(const double price,const double tick,const bool up,const int digits)
  { return NormalizeDouble((up?MathCeil(price/tick-1e-9):MathFloor(price/tick+1e-9))*tick,digits); }
bool H4Prices(const int direction,const double extreme,const double atr,
              const double bid,const double ask,const double tick,const double buffer,const int digits,
              double &entry,double &sl,double &tp)
  {
   if((direction!=1 && direction!=-1) || atr<=0 || tick<=0 || bid<=0 || ask<bid || buffer<0) return false;
   entry=direction>0?ask:bid;
   double spread=ask-bid;
   double pad=MathMax(tick,buffer*atr+spread);
   sl=H4Round(extreme-direction*pad,tick,direction<0,digits);
   double distance=direction*(entry-sl);
   if(sl<=0 || distance<=0) return false;
   // v1.00 planned TP rounds toward entry; post-fill reconciliation is intentionally absent here.
   tp=H4Round(entry+direction*2*distance,tick,direction<0,digits);
   return tp>0 && direction*(tp-entry)>0;
  }
int H4Score(const double spread,const double distance)
  {
   // Transparent, uncalibrated ranking: confirmed setup=70, tighter spread adds up to 30.
   // This never filters a valid setup; admission and the 15% gate belong to the consumer.
   if(distance<=0 || spread<0) return 0;
   return 70+(int)MathRound(30*(1-MathMin(1.0,spread/distance/0.15)));
  }
// H4_KERNEL_END

datetime ServerNow()
  { datetime now=TimeTradeServer(); return now>0?now:TimeCurrent(); }
// Same EST/EDT boundaries and rounded broker-offset calculation as scanner v1.25.
int EasternOffset(const datetime utc)
  {
   MqlDateTime t,m; TimeToStruct(utc,t); ZeroMemory(m);
   m.year=t.year; m.mon=3; m.day=1; TimeToStruct(StructToTime(m),m);
   m.day=((7-m.day_of_week)%7+1)+7; m.hour=7;
   datetime start=StructToTime(m);
   ZeroMemory(m); m.year=t.year; m.mon=11; m.day=1; TimeToStruct(StructToTime(m),m);
   m.day=(7-m.day_of_week)%7+1; m.hour=6;
   return utc>=start && utc<StructToTime(m)?-4*3600:-5*3600;
  }
long NyShift(const datetime anchor)
  {
   if(!InpAutoDstNY || MQLInfoInteger(MQL_TESTER)) return (long)InpNYServerShift*3600;
   datetime now=ServerNow(),gmt=TimeGMT();
   if(now<=0 || gmt<=0) return (long)InpNYServerShift*3600;
   long offset=(long)MathRound((double)((long)now-(long)gmt)/900.0)*900;
   return (long)EasternOffset((datetime)((long)anchor-offset))-offset;
  }
datetime Ny(const datetime server) { return (datetime)((long)server+NyShift(server)); }
datetime FromNy(const datetime ny)
  { datetime p=(datetime)((long)ny-NyShift(ServerNow())); return (datetime)((long)ny-NyShift(p)); }
datetime StartOfDay(const datetime time)
  { MqlDateTime t; TimeToStruct(time,t); t.hour=0; t.min=0; t.sec=0; return StructToTime(t); }
string NyDate(const datetime server)
  { MqlDateTime t; TimeToStruct(Ny(server),t); return StringFormat("%04d-%02d-%02d",t.year,t.mon,t.day); }
string Stamp(const datetime time) { return TimeToString(time,TIME_DATE|TIME_SECONDS); }

void Heartbeat()
  {
   // .csv matches the existing consumer exactly; no FILE_COMMON.
   int h=FileOpen("Heartbeat_"+InpSourceTag+".csv",FILE_WRITE|FILE_TXT|FILE_ANSI|FILE_SHARE_READ);
   if(h==INVALID_HANDLE) { Print("HEARTBEAT_WRITE_FAILED ",GetLastError()); return; }
   FileWriteString(h,IntegerToString((long)TimeLocal())); FileFlush(h); FileClose(h);
  }
void AlertPublishedSignal(const bool preview)
  {
   int digits=(int)SymbolInfoInteger(g_symbol,SYMBOL_DIGITS);
   string status=g_pendingScore>=78?"PRIME":g_pendingScore>=60?"GOOD":"WATCH";
   string msg=StringFormat("[%s] %s %s | score=%d status=%s | entry=%s SL=%s TP=%s | expires=%s",
                          g_symbol,InpStrategyId,g_pendingDirection,g_pendingScore,status,
                          DoubleToString(g_pendingEntry,digits),DoubleToString(g_pendingSl,digits),DoubleToString(g_pendingTp,digits),
                          Stamp(g_pendingBar+300+InpValiditySec));
   Print(preview?"H4_SIGNAL_PREVIEW ":"H4_SIGNAL_ALERT ",msg);
   if(InpPopupAlert) Alert(msg);
   if(InpPushAlert && !SendNotification(msg)) PrintFormat("H4_NOTIFICATION_FAILED err=%d; CSV delivery unaffected",GetLastError());
  }
bool EmitRow()
  {
   if(ServerNow()>=g_pendingBar+300+InpValiditySec) return false;
   if(!InpEmitCsv) { AlertPublishedSignal(true); return true; }
   string name="Signals_"+InpSourceTag+"_"+NyDate(g_pendingBar)+".csv";
   ResetLastError();
   int h=FileOpen(name,FILE_READ|FILE_WRITE|FILE_CSV|FILE_ANSI|FILE_SHARE_READ,',',CP_UTF8);
   if(h==INVALID_HANDLE) { Print("H4_CSV_OPEN_FAILED ",GetLastError()); return false; }
   if(FileSize(h)==0)
     {
      if(FileWrite(h,"schema_ver","signal_id","event_time","bar_time","symbol","tf","strategy","source_tag","direction","status","score","entry","sl","tp","valid_until")==0)
        { FileClose(h); return false; }
     }
   FileSeek(h,0,SEEK_END);
   string id=g_symbol+"|"+InpStrategyId+"|"+IntegerToString((long)g_pendingBar)+"|"+g_pendingDirection;
   int digits=(int)SymbolInfoInteger(g_symbol,SYMBOL_DIGITS);
   string status=g_pendingScore>=78?"PRIME":g_pendingScore>=60?"GOOD":"WATCH";
   uint bytes=FileWrite(h,"2",id,Stamp(TimeCurrent()),Stamp(g_pendingBar),g_symbol,"M5",InpStrategyId,
                        InpSourceTag,g_pendingDirection,status,g_pendingScore,
                        DoubleToString(g_pendingEntry,digits),DoubleToString(g_pendingSl,digits),
                        DoubleToString(g_pendingTp,digits),Stamp(g_pendingBar+300+InpValiditySec));
   FileFlush(h); int err=GetLastError(); FileClose(h);
   if(bytes==0 || err!=0) { PrintFormat("H4_CSV_WRITE_FAILED id=%s err=%d",id,err); return false; }
   AlertPublishedSignal(false);
   PrintFormat("H4_SIGNAL_PUBLISHED id=%s score=%d entry=%.8f sl=%.8f tp=%.8f",id,g_pendingScore,g_pendingEntry,g_pendingSl,g_pendingTp);
   return true;
  }

bool ClosedH1Bias(const datetime barClose,int &direction)
  {
   direction=0;
   int shift=iBarShift(g_symbol,PERIOD_H1,barClose,false);
   if(shift<0) return false;
   datetime open=iTime(g_symbol,PERIOD_H1,shift);
   if(open<=0) return false;
   if(open+3600>barClose) shift++;
   if(BarsCalculated(g_ema)<shift+2) return false;
   MqlRates current[],previous[];
   double emaNow[],emaPrevious[];
   if(CopyRates(g_symbol,PERIOD_H1,shift,1,current)!=1 ||
      CopyRates(g_symbol,PERIOD_H1,shift+1,1,previous)!=1 ||
      current[0].time+3600>barClose || previous[0].time>=current[0].time ||
      CopyBuffer(g_ema,0,shift,1,emaNow)!=1 || CopyBuffer(g_ema,0,shift+1,1,emaPrevious)!=1 ||
      iTime(g_symbol,PERIOD_H1,shift)!=current[0].time ||
      iTime(g_symbol,PERIOD_H1,shift+1)!=previous[0].time) return false;
   if(emaNow[0]==EMPTY_VALUE || emaPrevious[0]==EMPTY_VALUE ||
      !MathIsValidNumber(emaNow[0]) || !MathIsValidNumber(emaPrevious[0])) return false;
   direction=current[0].close>emaNow[0] && emaNow[0]>emaPrevious[0]?1:
             current[0].close<emaNow[0] && emaNow[0]<emaPrevious[0]?-1:0;
   return true;
  }

void CheckClosedM5Bar()
  {
   datetime now=ServerNow();
   if(g_pending)
     {
      if(now>=g_pendingBar+300+InpValiditySec)
        { g_reason="PUBLISH_EXPIRED"; g_lastBar=g_pendingBar; g_pending=false; }
      else if(EmitRow()) { g_reason="PUBLISHED"; g_lastBar=g_pendingBar; g_pending=false; }
      else { g_reason="CSV_WRITE_RETRY"; return; }
     }
   MqlRates latest[];
   if(CopyRates(g_symbol,PERIOD_M5,1,1,latest)!=1) { g_reason="M5_NOT_READY"; return; }
   datetime bar=latest[0].time;
   if(bar<=g_lastBar) return;
   if(now<bar+300 || now>=bar+300+InpValiditySec) { g_reason="BAR_EXPIRED_OR_NOT_CLOSED"; return; }
   MqlTick quote;
   if(!SymbolInfoTick(g_symbol,quote) || quote.bid<=0 || quote.ask<quote.bid ||
      now-quote.time>InpMaxQuoteAgeSec || quote.time>now+5) { g_reason="QUOTE_STALE_OR_MISSING"; return; }
   datetime ny=Ny(now),day=StartOfDay(ny),cutoff=day+4*3600;
   MqlDateTime date; TimeToStruct(ny,date);
   // Preserve the original weekday rule, including for BTC; do not import scanner weekend exemptions.
   if(date.day_of_week==0 || date.day_of_week==6 || ny<cutoff || ny>=day+16*3600)
     { g_reason="OUTSIDE_V100_SESSION"; g_lastBar=bar; return; }
   datetime start=FromNy(day),end=FromNy(cutoff);
   if(bar<end || StartOfDay(Ny(bar))!=day) { g_reason="PRE_RANGE_BAR"; return; }
   double hi=-DBL_MAX,lo=DBL_MAX;
   for(int i=0;i<4;i++)
     {
      MqlRates hour[];
      datetime expectedOpen=start+i*3600;
      if(CopyRates(g_symbol,PERIOD_H1,expectedOpen,1,hour)!=1) { g_reason="H1_RANGE_NOT_READY"; return; }
      if(hour[0].time!=expectedOpen || hour[0].time+3600>now) { g_reason="H1_RANGE_GAP"; return; }
      hi=MathMax(hi,hour[0].high); lo=MathMin(lo,hour[0].low);
     }
   if(hi<=lo) { g_reason="INVALID_RANGE"; return; }
   MqlRates bars[];
   int count=CopyRates(g_symbol,PERIOD_M5,end,bar,bars);
   int expected=(int)((bar-end)/300)+1;
   if(count!=expected || count<1) { g_reason="SESSION_HISTORY_NOT_READY"; return; }
   H4BusState state; ResetH4(state); int direction=0;
   for(int i=0;i<count;i++)
     {
      if(bars[i].time!=end+i*300) { g_reason="M5_SESSION_GAP"; return; }
      direction=StepH4(state,bars[i].high,bars[i].low,bars[i].close,hi,lo);
     }
   if(direction==0) { g_reason="NO_SETUP"; g_lastBar=bar; return; }
   int h1=0;
   if(!ClosedH1Bias(bar+300,h1)) { g_reason="BIAS_NOT_READY"; return; }
   double atr[];
   int atrShift=iBarShift(g_symbol,PERIOD_M5,bar,true);
   if(atrShift<1) { g_reason="ATR_BAR_NOT_READY"; return; }
   if(CopyBuffer(g_atr,0,atrShift,1,atr)!=1) { g_reason="INDICATORS_NOT_READY"; return; }
   if(atr[0]==EMPTY_VALUE || !MathIsValidNumber(atr[0]) || atr[0]<=0)
     { g_reason="INDICATORS_INVALID"; return; }
   if(h1!=direction) { g_reason="H1_DIRECTION_OR_SLOPE"; g_lastBar=bar; return; }
   double tick=SymbolInfoDouble(g_symbol,SYMBOL_TRADE_TICK_SIZE),entry=0,sl=0,tp=0;
   int digits=(int)SymbolInfoInteger(g_symbol,SYMBOL_DIGITS);
   if(!H4Prices(direction,state.signalExtreme,atr[0],quote.bid,quote.ask,tick,InpATRBuffer,digits,entry,sl,tp))
     { g_reason="INVALID_LEVELS"; g_lastBar=bar; return; }
   g_pendingEntry=NormalizeDouble(entry,digits); g_pendingSl=NormalizeDouble(sl,digits); g_pendingTp=NormalizeDouble(tp,digits);
   g_pendingScore=H4Score(quote.ask-quote.bid,MathAbs(entry-sl));
   g_pendingBar=bar; g_pendingDirection=direction>0?"BUY":"SELL"; g_pending=true;
   if(EmitRow()) { g_reason="PUBLISHED"; g_lastBar=bar; g_pending=false; }
   else g_reason="CSV_WRITE_RETRY";
  }

int OnInit()
  {
   g_symbol=InpSymbol==""?_Symbol:InpSymbol;
   if(g_symbol!="BTCUSD" || InpSourceTag!="BTC_H4RCL" || InpStrategyId!="H4_RCL" ||
      InpValiditySec<1 || InpValiditySec>90 || InpHeartbeatTimerSec<1 || InpHeartbeatTimerSec>60 ||
      InpMaxQuoteAgeSec<1 || InpNYServerShift< -18 || InpNYServerShift>18 ||
      !MathIsValidNumber(InpATRBuffer) || InpATRBuffer<0 || !SymbolSelect(g_symbol,true))
      return INIT_PARAMETERS_INCORRECT;
   // Participate in the scanner's source-tag lock namespace as well as the adapter-specific lock.
   g_writerLock=FileOpen("Writer_"+InpSourceTag+".lock",FILE_READ|FILE_WRITE|FILE_BIN);
   if(g_writerLock==INVALID_HANDLE) { Print("Duplicate producer writer detected for ",InpSourceTag); return INIT_FAILED; }
   g_lock=FileOpen("Lock_"+InpSourceTag+".lck",FILE_READ|FILE_WRITE|FILE_BIN);
   if(g_lock==INVALID_HANDLE) { Print("Duplicate producer writer detected for ",InpSourceTag); return INIT_FAILED; }
   g_ema=iMA(g_symbol,PERIOD_H1,50,0,MODE_EMA,PRICE_CLOSE); g_atr=iATR(g_symbol,PERIOD_M5,14);
   if(g_ema==INVALID_HANDLE || g_atr==INVALID_HANDLE || !EventSetTimer(InpHeartbeatTimerSec)) return INIT_FAILED;
   Heartbeat(); Print("BTC_H4RCL signal-only adapter initialized; registry activation remains separate.");
   return INIT_SUCCEEDED;
  }
void OnDeinit(const int reason)
  {
   EventKillTimer();
   if(g_ema!=INVALID_HANDLE) IndicatorRelease(g_ema);
   if(g_atr!=INVALID_HANDLE) IndicatorRelease(g_atr);
   if(g_lock!=INVALID_HANDLE) { FileClose(g_lock); g_lock=INVALID_HANDLE; }
   if(g_writerLock!=INVALID_HANDLE) { FileClose(g_writerLock); g_writerLock=INVALID_HANDLE; }
  }
void OnTick() { CheckClosedM5Bar(); }
void OnTimer()
  {
   Heartbeat(); CheckClosedM5Bar();
   static datetime last=0;
   if(TimeLocal()-last>=60)
     { PrintFormat("H4_PRODUCER_HEALTH reason=%s server=%s local=%s last_bar=%s",g_reason,Stamp(ServerNow()),Stamp(TimeLocal()),Stamp(g_lastBar)); last=TimeLocal(); }
  }
