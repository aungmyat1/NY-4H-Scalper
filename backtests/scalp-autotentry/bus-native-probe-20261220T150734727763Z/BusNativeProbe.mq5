#property strict




input string InpSymbol="BTCUSD";             // Empty uses chart symbol; this adapter requires BTCUSD.
input string InpSourceTag="BTC_H4RCL";        // Fixed bus identity, validated at initialization.
input string InpStrategyId="H4_RCL";
input int InpValiditySec=90;                  // Seconds after closed M5 candle ends.
input int InpHeartbeatTimerSec=10;
bool InpEmitCsv=true;
input bool InpAutoDstNY=false;                // false preserves the measured v1.00 fixed-offset baseline.
input int InpNYServerShift=-7;
input double InpATRBuffer=0.30;               // v1.00 structural buffer plus current spread.
input int InpMaxQuoteAgeSec=120;

string a_g_symbol;
int a_g_lock=INVALID_HANDLE,a_g_writerLock=INVALID_HANDLE,a_g_ema=INVALID_HANDLE,a_g_atr=INVALID_HANDLE;
datetime a_g_lastBar=0;
bool a_g_pending=false;
string a_g_pendingDirection,a_g_reason="INITIALIZING";
datetime a_g_pendingBar=0;
double a_g_pendingEntry=0,a_g_pendingSl=0,a_g_pendingTp=0;
int a_g_pendingScore=0;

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
bool EmitRow()
  {
   if(ServerNow()>=a_g_pendingBar+300+InpValiditySec) return false;
   if(!InpEmitCsv) { Print("H4_SIGNAL_PREVIEW ",Stamp(a_g_pendingBar)); return true; }
   string name="Signals_"+InpSourceTag+"_"+NyDate(a_g_pendingBar)+".csv";
   ResetLastError();
   int h=FileOpen(name,FILE_READ|FILE_WRITE|FILE_CSV|FILE_ANSI|FILE_SHARE_READ,',',CP_UTF8);
   if(h==INVALID_HANDLE) { Print("H4_CSV_OPEN_FAILED ",GetLastError()); return false; }
   if(FileSize(h)==0)
     {
      if(FileWrite(h,"schema_ver","signal_id","event_time","bar_time","symbol","tf","strategy","source_tag","direction","status","score","entry","sl","tp","valid_until")==0)
        { FileClose(h); return false; }
     }
   FileSeek(h,0,SEEK_END);
   string id=a_g_symbol+"|"+InpStrategyId+"|"+IntegerToString((long)a_g_pendingBar)+"|"+a_g_pendingDirection;
   int digits=(int)SymbolInfoInteger(a_g_symbol,SYMBOL_DIGITS);
   string status=a_g_pendingScore>=78?"PRIME":a_g_pendingScore>=60?"GOOD":"WATCH";
   uint bytes=FileWrite(h,"2",id,Stamp(TimeCurrent()),Stamp(a_g_pendingBar),a_g_symbol,"M5",InpStrategyId,
                        InpSourceTag,a_g_pendingDirection,status,a_g_pendingScore,
                        DoubleToString(a_g_pendingEntry,digits),DoubleToString(a_g_pendingSl,digits),
                        DoubleToString(a_g_pendingTp,digits),Stamp(a_g_pendingBar+300+InpValiditySec));
   FileFlush(h); int err=GetLastError(); FileClose(h);
   if(bytes==0 || err!=0) { PrintFormat("H4_CSV_WRITE_FAILED id=%s err=%d",id,err); return false; }
   PrintFormat("H4_SIGNAL_PUBLISHED id=%s score=%d entry=%.8f sl=%.8f tp=%.8f",id,a_g_pendingScore,a_g_pendingEntry,a_g_pendingSl,a_g_pendingTp);
   return true;
  }

bool ClosedH1Bias(const datetime barClose,int &direction)
  {
   direction=0;
   int shift=iBarShift(a_g_symbol,PERIOD_H1,barClose,false);
   if(shift<0) return false;
   datetime open=iTime(a_g_symbol,PERIOD_H1,shift);
   if(open<=0) return false;
   if(open+3600>barClose) shift++;
   if(BarsCalculated(a_g_ema)<shift+2) return false;
   MqlRates current[],previous[];
   double emaNow[],emaPrevious[];
   if(CopyRates(a_g_symbol,PERIOD_H1,shift,1,current)!=1 ||
      CopyRates(a_g_symbol,PERIOD_H1,shift+1,1,previous)!=1 ||
      current[0].time+3600>barClose || previous[0].time>=current[0].time ||
      CopyBuffer(a_g_ema,0,shift,1,emaNow)!=1 || CopyBuffer(a_g_ema,0,shift+1,1,emaPrevious)!=1 ||
      iTime(a_g_symbol,PERIOD_H1,shift)!=current[0].time ||
      iTime(a_g_symbol,PERIOD_H1,shift+1)!=previous[0].time) return false;
   if(emaNow[0]==EMPTY_VALUE || emaPrevious[0]==EMPTY_VALUE ||
      !MathIsValidNumber(emaNow[0]) || !MathIsValidNumber(emaPrevious[0])) return false;
   direction=current[0].close>emaNow[0] && emaNow[0]>emaPrevious[0]?1:
             current[0].close<emaNow[0] && emaNow[0]<emaPrevious[0]?-1:0;
   return true;
  }

void CheckClosedM5Bar()
  {
   datetime now=ServerNow();
   if(a_g_pending)
     {
      if(now>=a_g_pendingBar+300+InpValiditySec)
        { a_g_reason="PUBLISH_EXPIRED"; a_g_lastBar=a_g_pendingBar; a_g_pending=false; }
      else if(EmitRow()) { a_g_reason="PUBLISHED"; a_g_lastBar=a_g_pendingBar; a_g_pending=false; }
      else { a_g_reason="CSV_WRITE_RETRY"; return; }
     }
   MqlRates latest[];
   if(CopyRates(a_g_symbol,PERIOD_M5,1,1,latest)!=1) { a_g_reason="M5_NOT_READY"; return; }
   datetime bar=latest[0].time;
   if(bar<=a_g_lastBar) return;
   if(now<bar+300 || now>=bar+300+InpValiditySec) { a_g_reason="BAR_EXPIRED_OR_NOT_CLOSED"; return; }
   MqlTick quote;
   if(!SymbolInfoTick(a_g_symbol,quote) || quote.bid<=0 || quote.ask<quote.bid ||
      now-quote.time>InpMaxQuoteAgeSec || quote.time>now+5) { a_g_reason="QUOTE_STALE_OR_MISSING"; return; }
   datetime ny=Ny(now),day=StartOfDay(ny),cutoff=day+4*3600;
   MqlDateTime date; TimeToStruct(ny,date);
   // Preserve the original weekday rule, including for BTC; do not import scanner weekend exemptions.
   if(date.day_of_week==0 || date.day_of_week==6 || ny<cutoff || ny>=day+16*3600)
     { a_g_reason="OUTSIDE_V100_SESSION"; a_g_lastBar=bar; return; }
   datetime start=FromNy(day),end=FromNy(cutoff);
   if(bar<end || StartOfDay(Ny(bar))!=day) { a_g_reason="PRE_RANGE_BAR"; return; }
   double hi=-DBL_MAX,lo=DBL_MAX;
   for(int i=0;i<4;i++)
     {
      MqlRates hour[];
      datetime expectedOpen=start+i*3600;
      if(CopyRates(a_g_symbol,PERIOD_H1,expectedOpen,1,hour)!=1) { a_g_reason="H1_RANGE_NOT_READY"; return; }
      if(hour[0].time!=expectedOpen || hour[0].time+3600>now) { a_g_reason="H1_RANGE_GAP"; return; }
      hi=MathMax(hi,hour[0].high); lo=MathMin(lo,hour[0].low);
     }
   if(hi<=lo) { a_g_reason="INVALID_RANGE"; return; }
   MqlRates bars[];
   int count=CopyRates(a_g_symbol,PERIOD_M5,end,bar,bars);
   int expected=(int)((bar-end)/300)+1;
   if(count!=expected || count<1) { a_g_reason="SESSION_HISTORY_NOT_READY"; return; }
   H4BusState state; ResetH4(state); int direction=0;
   for(int i=0;i<count;i++)
     {
      if(bars[i].time!=end+i*300) { a_g_reason="M5_SESSION_GAP"; return; }
      direction=StepH4(state,bars[i].high,bars[i].low,bars[i].close,hi,lo);
     }
   if(direction==0) { a_g_reason="NO_SETUP"; a_g_lastBar=bar; return; }
   int h1=0;
   if(!ClosedH1Bias(bar+300,h1)) { a_g_reason="BIAS_NOT_READY"; return; }
   double atr[];
   int atrShift=iBarShift(a_g_symbol,PERIOD_M5,bar,true);
   if(atrShift<1) { a_g_reason="ATR_BAR_NOT_READY"; return; }
   if(CopyBuffer(a_g_atr,0,atrShift,1,atr)!=1) { a_g_reason="INDICATORS_NOT_READY"; return; }
   if(atr[0]==EMPTY_VALUE || !MathIsValidNumber(atr[0]) || atr[0]<=0)
     { a_g_reason="INDICATORS_INVALID"; return; }
   if(h1!=direction) { a_g_reason="H1_DIRECTION_OR_SLOPE"; a_g_lastBar=bar; return; }
   double tick=SymbolInfoDouble(a_g_symbol,SYMBOL_TRADE_TICK_SIZE),entry=0,sl=0,tp=0;
   int digits=(int)SymbolInfoInteger(a_g_symbol,SYMBOL_DIGITS);
   if(!H4Prices(direction,state.signalExtreme,atr[0],quote.bid,quote.ask,tick,InpATRBuffer,digits,entry,sl,tp))
     { a_g_reason="INVALID_LEVELS"; a_g_lastBar=bar; return; }
   a_g_pendingEntry=NormalizeDouble(entry,digits); a_g_pendingSl=NormalizeDouble(sl,digits); a_g_pendingTp=NormalizeDouble(tp,digits);
   a_g_pendingScore=H4Score(quote.ask-quote.bid,MathAbs(entry-sl));
   a_g_pendingBar=bar; a_g_pendingDirection=direction>0?"BUY":"SELL"; a_g_pending=true;
   if(EmitRow()) { a_g_reason="PUBLISHED"; a_g_lastBar=bar; a_g_pending=false; }
   else a_g_reason="CSV_WRITE_RETRY";
  }

int AdapterOnInit()
  {
   a_g_symbol=InpSymbol==""?_Symbol:InpSymbol;
   if(a_g_symbol!="BTCUSD" || InpSourceTag!="BTC_H4RCL" || InpStrategyId!="H4_RCL" ||
      InpValiditySec<1 || InpValiditySec>300 || InpHeartbeatTimerSec<1 || InpHeartbeatTimerSec>60 ||
      InpMaxQuoteAgeSec<1 || InpNYServerShift< -18 || InpNYServerShift>18 ||
      !MathIsValidNumber(InpATRBuffer) || InpATRBuffer<0 || !SymbolSelect(a_g_symbol,true))
      return INIT_PARAMETERS_INCORRECT;
   // Participate in the scanner's source-tag lock namespace as well as the adapter-specific lock.
   a_g_writerLock=FileOpen("Writer_"+InpSourceTag+".lock",FILE_READ|FILE_WRITE|FILE_BIN);
   if(a_g_writerLock==INVALID_HANDLE) { Print("Duplicate producer writer detected for ",InpSourceTag); return INIT_FAILED; }
   a_g_lock=FileOpen("Lock_"+InpSourceTag+".lck",FILE_READ|FILE_WRITE|FILE_BIN);
   if(a_g_lock==INVALID_HANDLE) { Print("Duplicate producer writer detected for ",InpSourceTag); return INIT_FAILED; }
   a_g_ema=iMA(a_g_symbol,PERIOD_H1,50,0,MODE_EMA,PRICE_CLOSE); a_g_atr=iATR(a_g_symbol,PERIOD_M5,14);
   if(a_g_ema==INVALID_HANDLE || a_g_atr==INVALID_HANDLE || !EventSetTimer(InpHeartbeatTimerSec)) return INIT_FAILED;
   Heartbeat(); Print("BTC_H4RCL signal-only adapter initialized; registry activation remains separate.");
   return INIT_SUCCEEDED;
  }
void AdapterOnDeinit(const int reason)
  {
   EventKillTimer();
   if(a_g_ema!=INVALID_HANDLE) IndicatorRelease(a_g_ema);
   if(a_g_atr!=INVALID_HANDLE) IndicatorRelease(a_g_atr);
   if(a_g_lock!=INVALID_HANDLE) { FileClose(a_g_lock); a_g_lock=INVALID_HANDLE; }
   if(a_g_writerLock!=INVALID_HANDLE) { FileClose(a_g_writerLock); a_g_writerLock=INVALID_HANDLE; }
  }
void AdapterOnTick() { CheckClosedM5Bar(); }
void AdapterOnTimer()
  {
   Heartbeat(); CheckClosedM5Bar();
   static datetime last=0;
   if(TimeLocal()-last>=60)
     { PrintFormat("H4_PRODUCER_HEALTH reason=%s server=%s local=%s last_bar=%s",a_g_reason,Stamp(ServerNow()),Stamp(TimeLocal()),Stamp(a_g_lastBar)); last=TimeLocal(); }
  }

//+------------------------------------------------------------------+
//|                                    Scalp_AutoEntry_100USD_EA.mq5 |
//|   Auto-execution companion for Scalp_MultiSymbol_Scanner signals  |
//|   Reads the scanner's NY-dated CSV, risk-sizes, and places orders |
//|   Sizing/guards tuned for a $100 account at 1:100 leverage        |
//|                                                                  |
//|   Exit path is a 3-phase 100% trailing model:                     |
//|     1. initial protection  - scanner SL untouched below +1R       |
//|     2. arming gate at +1R  - optional partial, SL to BE + buffer, |
//|                              trailArmed latched in GV state       |
//|     3. runner phase        - closed-M5-bar ATR trail on the full  |
//|                              remaining position                   |
//+------------------------------------------------------------------+




#include <Trade\Trade.mqh>

//--- Signal source: Scalp_MultiSymbol_Scanner CSV (MQL5\Files)
input bool InpUseProducerRegistry = true;
input string InpProducerRegistry = "Signal_Producers.csv";
input bool InpUseExternalGate = false; // Gate_<symbol>=1 plus explicit Gate_<symbol>_updated epoch.
input int InpHeartbeatMaxAgeSec = 120;

input group "=== Signal Source (Scalp_MultiSymbol_Scanner CSV) ==="
input string InpCsvBaseName     = "Scalp_Scanner_Signals.csv"; // Base CSV name (matches scanner InpCsvFileName)
input bool   InpCsvCommonFolder = false;                        // Read from the terminal Common folder instead
input int    InpCsvPollSec      = 2;                            // Re-read the CSV at most this often (seconds)
input string InpSymbolFilter    = "";                           // Only these symbols (empty = all in CSV)
input string InpStrategyFilter  = "";                           // Only these strategies (empty = all)
input string InpAllowedStatus   = "PRIME,GOOD";                 // Accept only these scanner status tiers
input int    InpMinScore        = 70;                           // Minimum scanner score to execute
input int    InpMaxSignalAgeSec = 0;                            // Skip signals older than this (0 = off)
input bool   InpFunnelLogCsv    = true;                         // Log every evaluated signal + guard outcome to CSV
input int    InpMaxSignalRetries = 3;                           // Re-try transient failures (guard/margin/spread) this many times
input int    InpRetryMaxAgeSec   = 90;                          // Stop re-trying once the signal is this old (0 = no time limit)
input int    InpWatermarkFutureTolSec = 60;                     // Ignore watermark/row timestamps ahead of server time by more than this
input bool   InpFunnelTestOnInit = false;                       // Emit one synthetic row on init to verify the funnel log

input group "=== Account & Risk (baseline $100 @ 1:100) ==="
input double InpAccountBaselineUsd = 100.0;  // Fallback equity reference for risk sizing
input double InpRiskPercent        = 0.50;   // Risk per trade (% of equity; 0.50% of $100 = $0.50)
input double InpMaxMarginPct       = 30.0;   // Max required margin as % of free margin
input double InpMaxMinLotRiskPct   = 5.0;    // Skip if min-lot clamp risk exceeds this % of equity
input double InpStrictMaxRiskUsd   = 1.00;   // Hard per-trade risk cap in $ (0 = off). Applies to min-lot risk too.
input double InpMaxDailyLossUsd    = 3.00;   // Daily equity drawdown circuit breaker ($)
input int    InpMaxDailyTrades     = 4;      // Max auto entries per NY day
input bool   InpDailyLossEaOnly    = true;   // Measure daily loss from this EA's own closed P/L only

input group "=== Execution Guards ==="
input ulong  InpMagicNumber        = 1144985; // Magic number (isolates this EA's trades)
input int    InpSlippagePoints     = 15;      // Max deviation (points)
input int    InpMaxSpreadPoints    = 0;       // Absolute spread cap in points (0 = off)
input int    InpMaxOpenPositions   = 2;       // Max concurrent positions owned by this EA
input int    InpMaxPositionsPerSymbol = 1;    // Max positions per symbol (0 = unlimited)
input bool   InpCountPendingOrders = true;    // Count pending orders toward the per-symbol cap
const bool InpAllowAutoTrading=false;   // SAFETY ARM SWITCH - set true only when ready

input group "=== Trade Management (1:1 Partial & Breakeven) ==="
input bool   InpEnablePartial1R    = true;    // Close 50% at 1:1 R:R (when volume permits)
input bool   InpUsePartialAt1R     = false;   // 100% trailing mode: false keeps the full position (no 50% partial)
input double InpPartialClosePct    = 50.0;    // Percent of initial position to close at 1:1
input bool   InpEnableBreakeven1R  = true;    // Move SL to entry + buffer at 1:1 R:R
input int    InpBreakevenBufferPts = 5;       // Extra points beyond entry for spread/commission buffer

input group "=== Runner ATR Trailing (Post-1:1 BE) ==="
input bool   InpEnableRunnerAtrTrail = true;  // Trail SL with M5 ATR after 1:1 breakeven is done
input bool   InpClearTpOnTrailArm  = false;   // Clear TP when trailing arms (uncapped runner)
input int    InpTrailAtrPeriod     = 14;      // ATR period on M5 for runner trailing stop
input double InpTrailAtrMult       = 1.25;    // Trailing distance in ATR multiples (e.g. 1.25 * ATR)
input int    InpTrailStepPoints    = 5;       // Minimum improvement in points before sending PositionModify
input double InpTrailMinDeltaAtr   = 0.25;    // Min SL improvement as an ATR fraction (ratchet guard)
input int    InpTrailMinDeltaTicks = 5;       // Min SL improvement in tick sizes (ratchet guard)
input bool   InpAutoSymbolProfile  = true;    // Auto-scale spread cap, BE buffer and trail step per symbol

ulong g_activeMagic;
double g_activeRisk;
double g_spreadLimit = 15.0;
bool g_producerShadow = true;
const int BUS_REPLAY_DAYS=14; // Must remain shorter than the maintenance ledger retention (21 days).

datetime BusServerNow()
  { datetime now=TimeTradeServer(); return now>0?now:TimeCurrent(); }
CTrade   g_trade;

//--- Daily counters
datetime g_lastDayStart    = 0;
double   g_dayStartEquity  = 0.0;
int      g_dailyTrades     = 0;

//--- CSV polling state
datetime g_lastCsvRead     = 0;
datetime g_csvWatermark    = 0;   // last processed server_time (append-only file)

//+------------------------------------------------------------------+
//| Signal row parsed from the scanner CSV                           |
//+------------------------------------------------------------------+
struct SignalRow
  {
   datetime validUntil;
   string signalId;
   datetime serverTime;
   datetime barTime;
   string   sourceTag;   // which scanner instance produced the row
   string   symbol;
   string   strategy;
   string   direction;   // BUY / SELL
   int      score;
   string   status;
   string   regime;
   double   spreadPct;
   double   entry;
   double   sl;
   double   tp;
  };

//--- Transient-failure retry ledger: a guard/margin/spread rejection is not
//--- permanent, so the signal is re-evaluated until it succeeds or the
//--- retry budget is exhausted.
struct PendingSignal
  {
   SignalRow row;
   int       attempts;
  };

PendingSignal g_pending[];

//+------------------------------------------------------------------+
//| Symbol digits with a safe fallback                               |
//+------------------------------------------------------------------+
int GetDigits(const string sym)
  {
   int d = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
   return (d > 0) ? d : 5;
  }

//+------------------------------------------------------------------+
//| Round a price to the symbol's trade tick size                    |
//|                                                                  |
//| _Digits alone is not enough: a broker can quote 5 digits while   |
//| accepting stops only on a coarser tick, which the server rejects |
//| with 10016 INVALID_STOPS.                                        |
//+------------------------------------------------------------------+
double NormalizeToTick(const string sym, const double price)
  {
   double tick = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_SIZE);
   if(tick <= 0.0)
      tick = SymbolInfoDouble(sym, SYMBOL_POINT);
   if(tick <= 0.0)
      return price;
   return NormalizeDouble(MathRound(price / tick) * tick, GetDigits(sym));
  }

//+------------------------------------------------------------------+
//| Clamp a raw lot to the symbol's min / max / step                 |
//+------------------------------------------------------------------+
double NormalizeLot(const string sym, double rawLot)
  {
   double minLot  = SymbolInfoDouble(sym, SYMBOL_VOLUME_MIN);
   double maxLot  = SymbolInfoDouble(sym, SYMBOL_VOLUME_MAX);
   double stepLot = SymbolInfoDouble(sym, SYMBOL_VOLUME_STEP);
   if(stepLot <= 0.0)
      stepLot = 0.01;
   if(minLot <= 0.0)
      minLot = stepLot;

   double clamped = MathMax(minLot, MathMin(maxLot, rawLot));
   double steps   = MathFloor((clamped - minLot) / stepLot + 1e-9);
   double normLot = minLot + steps * stepLot;

   int digits = 2;
   if(stepLot >= 1.0)
      digits = 0;
   else if(stepLot >= 0.1)
      digits = 1;
   else if(stepLot >= 0.01)
      digits = 2;
   else
      digits = 3;

   return NormalizeDouble(MathMax(minLot, MathMin(maxLot, normLot)), digits);
  }

//+------------------------------------------------------------------+
//| Floor a raw volume down to the symbol's volume step              |
//+------------------------------------------------------------------+
double FloorToVolumeStep(const string sym, double rawVol)
  {
   double stepLot = SymbolInfoDouble(sym, SYMBOL_VOLUME_STEP);
   if(stepLot <= 0.0)
      stepLot = 0.01;
   int digits = 2;
   if(stepLot >= 1.0)
      digits = 0;
   else if(stepLot >= 0.1)
      digits = 1;
   else if(stepLot >= 0.01)
      digits = 2;
   else
      digits = 3;
   return NormalizeDouble(MathFloor(rawVol / stepLot + 1e-9) * stepLot, digits);
  }

//+------------------------------------------------------------------+
//| Money risked per 1.0 lot if price travels entry -> slPrice        |
//+------------------------------------------------------------------+
double LossPerLot(const string sym, const ENUM_ORDER_TYPE orderType,
                  const double entryPrice, const double slPrice)
  {
   double profit = 0.0;
   if(!OrderCalcProfit(orderType, sym, 1.0, entryPrice, slPrice, profit))
      return 0.0;
   return MathAbs(profit);
  }

//+------------------------------------------------------------------+
//| Risk-based lot, margin-checked and min-lot-risk-checked          |
//+------------------------------------------------------------------+
double CalcRiskBasedLot(const string sym, const ENUM_ORDER_TYPE orderType,
                        const double entryPrice, const double slPrice)
  {
   double equity = AccountInfoDouble(ACCOUNT_EQUITY);
   if(equity <= 0.0)
      equity = InpAccountBaselineUsd;

   double riskMoney = equity * (g_activeRisk / 100.0);
   if(riskMoney <= 0.0)
      return 0.0;

   double lossPerLot = LossPerLot(sym, orderType, entryPrice, slPrice);
   if(lossPerLot <= 1e-9)
      return 0.0;

   //--- Strict hard dollar cap: applies to the ACTUAL min-lot risk, so a wide
   //--- stop on a small account cannot slip through at oversized real risk.
   if(InpStrictMaxRiskUsd > 0.0)
     {
      double minLotHard = SymbolInfoDouble(sym, SYMBOL_VOLUME_MIN);
      if(minLotHard <= 0.0)
         minLotHard = 0.01;
      double minLotRiskHard = LossPerLot(sym, orderType, entryPrice, slPrice) * minLotHard;
      if(minLotRiskHard > InpStrictMaxRiskUsd)
        {
         PrintFormat("SKIP %s: min-lot %.2f risks %.2f USD > strict cap %.2f USD",
                     sym, minLotHard, minLotRiskHard, InpStrictMaxRiskUsd);
         return 0.0;
        }
     }

   //--- Min-lot clamp guard: never let the broker minimum exceed the risk budget
   double minLot      = SymbolInfoDouble(sym, SYMBOL_VOLUME_MIN);
   double minLotRisk  = LossPerLot(sym, orderType, entryPrice, slPrice) * minLot;
   double maxMinRisk  = equity * (MathMin(InpMaxMinLotRiskPct, g_activeRisk) / 100.0);
   if(minLotRisk > maxMinRisk)
     {
      PrintFormat("SKIP %s: min-lot %.2f would risk %.2f (%.1f%% of equity) > cap %.1f%%",
                  sym, minLot, minLotRisk, (minLotRisk / equity) * 100.0, InpMaxMinLotRiskPct);
      return 0.0;
     }

   double rawLot = riskMoney / lossPerLot;
   double lot    = NormalizeLot(sym, rawLot);
   if(lot <= 0.0)
      return 0.0;

   //--- Margin guard at the account's actual leverage
   double reqMargin = 0.0;
   if(!OrderCalcMargin(orderType, sym, lot, entryPrice, reqMargin))
      return 0.0;

   double freeMargin       = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
   double maxAllowedMargin = freeMargin * (InpMaxMarginPct / 100.0);
   if(reqMargin <= 0.0 || reqMargin > maxAllowedMargin)
     {
      PrintFormat("SKIP %s: margin %.2f > allowed %.2f (free %.2f)",
                  sym, reqMargin, maxAllowedMargin, freeMargin);
      return 0.0;
     }

   return lot;
  }

//+------------------------------------------------------------------+
//| Count open positions owned by this EA                            |
//+------------------------------------------------------------------+
int OwnedPositions(const string sym = "")
  {
   int count = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0)
         continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != g_activeMagic)
         continue;
      if(StringLen(sym) > 0 && PositionGetString(POSITION_SYMBOL) != sym)
         continue;
      count++;
     }
   return count;
  }

//+------------------------------------------------------------------+
//| Per-ticket management state for 1:1 partial / breakeven          |
//+------------------------------------------------------------------+
struct ManagedPosState
  {
   ulong  ticket;
   double entryPrice;    // Original fill price, persisted so R is measurable after restart
   double initialRisk;   // Original |entry - initialSL|
   bool   partialDone;
   bool   beDone;
   bool   trailArmed;    // Latched once +1R is reached; never cleared on pullback
   datetime lastTrailBar; // Last closed M5 bar already evaluated for trailing
   double lastSlSent;    // Last SL actually accepted by the broker
  };

ManagedPosState g_posStates[];

//+------------------------------------------------------------------+
//| Durable per-position state                                       |
//|                                                                  |
//| In-memory state is lost on EA/terminal restart, which would      |
//| re-trigger a partial close or mis-measure R multiples. State is  |
//| mirrored into GlobalVariables keyed by account + magic +         |
//| POSITION_IDENTIFIER so it survives a restart.                    |
//+------------------------------------------------------------------+
string GvPrefix(const ulong posId)
  {
   long login = AccountInfoInteger(ACCOUNT_LOGIN);
   return StringFormat("SA100_%I64d_%I64u_%I64u_", login, g_activeMagic, posId);
  }

void SavePosState(const ulong posId, const ManagedPosState &st)
  {
   string p = GvPrefix(posId);
   GlobalVariableSet(p + "px",    st.entryPrice);
   GlobalVariableSet(p + "entry", st.initialRisk > 0.0 ? st.initialRisk : 0.0);
   GlobalVariableSet(p + "part",  st.partialDone ? 1.0 : 0.0);
   GlobalVariableSet(p + "be",    st.beDone ? 1.0 : 0.0);
   GlobalVariableSet(p + "armed", st.trailArmed ? 1.0 : 0.0);
   GlobalVariableSet(p + "bar",   (double)(long)st.lastTrailBar);
   GlobalVariableSet(p + "sl",    st.lastSlSent);
  }

//--- Returns true when persisted state was found and applied.
bool LoadPosState(const ulong posId, const double fallbackEntry, const double fallbackRisk,
                  const double currentSl, ManagedPosState &st)
  {
   string p = GvPrefix(posId);
   if(!GlobalVariableCheck(p + "entry"))
     {
      st.entryPrice   = fallbackEntry;
      st.initialRisk  = fallbackRisk;
      st.partialDone  = false;
      st.beDone       = false;
      st.trailArmed   = false;
      st.lastTrailBar = 0;
      st.lastSlSent   = currentSl;
      return false;
     }

   double px   = GlobalVariableGet(p + "px");
   double risk = GlobalVariableGet(p + "entry");
   st.entryPrice   = (px > 0.0) ? px : fallbackEntry;
   st.initialRisk  = (risk > 0.0) ? risk : fallbackRisk;
   st.partialDone  = (GlobalVariableGet(p + "part")  > 0.5);
   st.beDone       = (GlobalVariableGet(p + "be")    > 0.5);
   st.trailArmed   = (GlobalVariableGet(p + "armed") > 0.5);
   st.lastTrailBar = (datetime)(long)GlobalVariableGet(p + "bar");
   st.lastSlSent   = GlobalVariableGet(p + "sl");
   return true;
  }

//--- Drop persisted state for tickets that are no longer open.
void PruneClosedGvStates()
  {
   string prefix = StringFormat("SA100_%I64d_%I64u_", (long)AccountInfoInteger(ACCOUNT_LOGIN), g_activeMagic);
   for(int i = GlobalVariablesTotal() - 1; i >= 0; i--)
     {
      string name = GlobalVariableName(i);
      if(StringFind(name, prefix) != 0)
         continue;

      string rest = StringSubstr(name, StringLen(prefix));
      int sep = StringFind(rest, "_");
      if(sep <= 0)
         continue;

      ulong posId = (ulong)StringToInteger(StringSubstr(rest, 0, sep));
      bool stillOpen = false;
      for(int p = PositionsTotal() - 1; p >= 0; p--)
        {
         ulong ticket = PositionGetTicket(p);
         if(ticket == 0)
            continue;
         if((ulong)PositionGetInteger(POSITION_MAGIC) == g_activeMagic &&
            (ulong)PositionGetInteger(POSITION_IDENTIFIER) == posId)
           {
            stillOpen = true;
            break;
           }
        }
      if(!stillOpen)
         GlobalVariableDel(name);
     }
  }

//+------------------------------------------------------------------+
//| Runner ATR multiplier, widened for metals and crypto             |
//|                                                                  |
//| The preset value acts as a floor per symbol class, so the trail  |
//| distance stays at or above a sane minimum:                       |
//|   major FX  1.25 x M5 ATR(14)                                    |
//|   gold      1.50 x M5 ATR(14)                                    |
//|   crypto    1.60 x M5 ATR(14)                                    |
//+------------------------------------------------------------------+
double RunnerAtrMultForSymbol(const string sym)
  {
   double base = MathMax(0.1, InpTrailAtrMult);
   if(!InpAutoSymbolProfile)
      return base;

   switch(SymbolClass(sym))
     {
      case 1:  return MathMax(base, 1.50);   // gold
      case 2:  return MathMax(base, 1.60);   // crypto
      default: return MathMax(base, 1.25);   // FX
     }
  }

//+------------------------------------------------------------------+
//| Minimum SL improvement before a PositionModify is worth sending  |
//|                                                                  |
//| A one-way ratchet that only fires on a real improvement avoids   |
//| 10025 NO_CHANGES journal spam and pointless server round-trips.  |
//| The floor is the larger of the ATR fraction, the tick multiple   |
//| and the per-symbol trail step already used by the presets.       |
//+------------------------------------------------------------------+
double MinTrailDelta(const string sym, const double atr)
  {
   double tick = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_SIZE);
   if(tick <= 0.0)
      tick = SymbolInfoDouble(sym, SYMBOL_POINT);
   if(tick <= 0.0)
      tick = _Point;

   double pt = SymbolInfoDouble(sym, SYMBOL_POINT);
   if(pt <= 0.0)
      pt = _Point;

   double byAtr   = MathMax(0.0, InpTrailMinDeltaAtr) * MathMax(0.0, atr);
   double byTicks = MathMax(0, InpTrailMinDeltaTicks) * tick;
   double byStep  = EffTrailStepPoints(sym) * pt;
   return MathMax(byAtr, MathMax(byTicks, byStep));
  }

int FindOrCreatePosState(const ulong ticket, const double entry, const double currentSl)
  {
   for(int i = 0; i < ArraySize(g_posStates); i++)
     {
      if(g_posStates[i].ticket == ticket)
         return i;
     }

   int idx = ArraySize(g_posStates);
   ArrayResize(g_posStates, idx + 1);
   g_posStates[idx].ticket      = ticket;
   g_posStates[idx].entryPrice  = entry;
   g_posStates[idx].initialRisk = (currentSl > 0.0) ? MathAbs(entry - currentSl) : 0.0;
   g_posStates[idx].partialDone = false;
   g_posStates[idx].beDone      = false;
   g_posStates[idx].trailArmed  = false;
   g_posStates[idx].lastTrailBar = 0;
   g_posStates[idx].lastSlSent  = currentSl;

   //--- restore anything persisted from a previous session
   ulong posId = (ulong)PositionGetInteger(POSITION_IDENTIFIER);
   LoadPosState(posId, entry, g_posStates[idx].initialRisk, currentSl, g_posStates[idx]);
   g_posStates[idx].ticket = ticket;
   return idx;
  }

void PruneClosedPosStates()
  {
   int n = ArraySize(g_posStates);
   for(int i = n - 1; i >= 0; i--)
     {
      if(!PositionSelectByTicket(g_posStates[i].ticket))
        {
         for(int j = i; j < n - 1; j++)
            g_posStates[j] = g_posStates[j + 1];
         n--;
         ArrayResize(g_posStates, n);
        }
     }
  }

//+------------------------------------------------------------------+
//| Per-symbol M5 ATR handle cache for runner trailing               |
//+------------------------------------------------------------------+
struct SymTrailHandle
  {
   string symbol;
   int    atrHandle;
  };

SymTrailHandle g_trailHandles[];

int GetRunnerAtrHandle(const string sym)
  {
   if(!InpEnableRunnerAtrTrail)
      return INVALID_HANDLE;

   for(int i = 0; i < ArraySize(g_trailHandles); i++)
     {
      if(g_trailHandles[i].symbol == sym)
         return g_trailHandles[i].atrHandle;
     }

   int h = iATR(sym, PERIOD_M5, MathMax(1, InpTrailAtrPeriod));
   int idx = ArraySize(g_trailHandles);
   ArrayResize(g_trailHandles, idx + 1);
   g_trailHandles[idx].symbol    = sym;
   g_trailHandles[idx].atrHandle = h;
   return h;
  }

void ReleaseRunnerAtrHandles()
  {
   for(int i = 0; i < ArraySize(g_trailHandles); i++)
     {
      if(g_trailHandles[i].atrHandle != INVALID_HANDLE)
         IndicatorRelease(g_trailHandles[i].atrHandle);
     }
   ArrayResize(g_trailHandles, 0);
  }

//+------------------------------------------------------------------+
//| 1:1 management: optional 50% partial, breakeven, then 100% trail |
//|                                                                  |
//| Three phases, all gated on the same +1R trigger:                 |
//|   1. initial protection - the scanner SL is left untouched       |
//|   2. arming gate       - at +1R: optional partial, SL to BE +    |
//|                          buffer, trailArmed latched in GV state  |
//|   3. runner phase      - closed-M5-bar ATR trail on the full     |
//|                          remaining position                      |
//| Applies strictly to positions carrying g_activeMagic            |
//+------------------------------------------------------------------+
void ManageOpenPositions1R()
  {
   if(!InpEnablePartial1R && !InpEnableBreakeven1R && !InpEnableRunnerAtrTrail)
      return;

   PruneClosedPosStates();

   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PositionSelectByTicket(ticket))
         continue;

      if((ulong)PositionGetInteger(POSITION_MAGIC) != g_activeMagic)
         continue;

      string sym     = PositionGetString(POSITION_SYMBOL);
      long   posType = PositionGetInteger(POSITION_TYPE);
      double entry   = PositionGetDouble(POSITION_PRICE_OPEN);
      double sl      = PositionGetDouble(POSITION_SL);
      double vol     = PositionGetDouble(POSITION_VOLUME);

      int idx = FindOrCreatePosState(ticket, entry, sl);
      if(g_posStates[idx].initialRisk <= 0.0)
         continue;

      double pt = SymbolInfoDouble(sym, SYMBOL_POINT);
      if(pt <= 0.0)
         pt = _Point;
      int digits = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
      if(digits <= 0)
         digits = 5;

      double bid = SymbolInfoDouble(sym, SYMBOL_BID);
      double ask = SymbolInfoDouble(sym, SYMBOL_ASK);
      if(bid <= 0.0 || ask <= 0.0)
         continue;

      bool   isBuy    = (posType == POSITION_TYPE_BUY);
      double riskDist = g_posStates[idx].initialRisk;
      double favMove  = isBuy ? (bid - entry) : (entry - ask);

      //--- Phase 1: below +1R the initial scanner SL is left alone, so normal
      //--- M5 noise cannot scratch a valid setup.
      if(favMove + 1e-9 < riskDist)
         continue;

      g_trade.SetExpertMagicNumber(g_activeMagic);
      g_trade.SetDeviationInPoints(InpSlippagePoints);
      g_trade.SetTypeFillingBySymbol(sym);

      //--- Phase 2a: partial close, only when the volume can be split legally.
      //--- InpUsePartialAt1R=false keeps 100% of the position riding, which is
      //--- what already happens on 0.01-lot trades that cannot be split.
      if(InpEnablePartial1R && InpUsePartialAt1R && !g_posStates[idx].partialDone)
        {
         double minLot = SymbolInfoDouble(sym, SYMBOL_VOLUME_MIN);
         if(minLot <= 0.0)
            minLot = 0.01;

         double targetClose = vol * (InpPartialClosePct / 100.0);
         double closeVol    = FloorToVolumeStep(sym, targetClose);
         double remainVol   = vol - closeVol;

         if(closeVol >= minLot && remainVol >= minLot)
           {
            if(g_trade.PositionClosePartial(ticket, closeVol, InpSlippagePoints))
              {
               g_posStates[idx].partialDone = true;
               SavePosState((ulong)PositionGetInteger(POSITION_IDENTIFIER), g_posStates[idx]);
               PrintFormat("PARTIAL_1R %s #%I64u closed %.2f lots (remain %.2f)",
                           sym, ticket, closeVol, remainVol);
              }
            else
              {
               PrintFormat("PARTIAL_1R FAILED %s #%I64u ret=%d (%s)",
                           sym, ticket, g_trade.ResultRetcode(), g_trade.ResultRetcodeDescription());
              }
           }
         else
           {
            //--- min lot cannot be split (e.g. 0.01); skip cleanly, still allow breakeven
            g_posStates[idx].partialDone = true;
            SavePosState((ulong)PositionGetInteger(POSITION_IDENTIFIER), g_posStates[idx]);
            PrintFormat("PARTIAL_1R_SKIP %s #%I64u vol=%.2f too small for %.0f%% split; BE only",
                        sym, ticket, vol, InpPartialClosePct);
           }
        }

      //--- Phase 2b: stop-loss to breakeven + symbol-adjusted buffer
      if(InpEnableBreakeven1R && !g_posStates[idx].beDone)
        {
         if(!PositionSelectByTicket(ticket))
            continue;

         double curSl = PositionGetDouble(POSITION_SL);
         double curTp = PositionGetDouble(POSITION_TP);
         double beSl  = isBuy
                                 ? NormalizeToTick(sym, entry + EffBreakevenBufferPts(sym) * pt)
                                 : NormalizeToTick(sym, entry - EffBreakevenBufferPts(sym) * pt);

         //--- respect the broker's minimum stop distance
         int    stopsLevel = (int)SymbolInfoInteger(sym, SYMBOL_TRADE_STOPS_LEVEL);
         double minDist    = stopsLevel * pt;
         if(minDist > 0.0)
           {
            double curPrice = isBuy ? bid : ask;
            if(isBuy && (curPrice - beSl) < minDist)
               beSl = NormalizeToTick(sym, curPrice - minDist);
            if(!isBuy && (beSl - curPrice) < minDist)
               beSl = NormalizeToTick(sym, curPrice + minDist);
           }

         bool needModify = isBuy ? (curSl < beSl - pt * 0.5) : (curSl == 0.0 || curSl > beSl + pt * 0.5);
         if(needModify)
           {
            if(g_trade.PositionModify(ticket, beSl, curTp))
              {
               g_posStates[idx].beDone = true;
               g_posStates[idx].lastSlSent = beSl;
               SavePosState((ulong)PositionGetInteger(POSITION_IDENTIFIER), g_posStates[idx]);
               PrintFormat("BE_1R %s #%I64u SL moved to %s", sym, ticket, DoubleToString(beSl, digits));
              }
            else
              {
               PrintFormat("BE_1R FAILED %s #%I64u ret=%d (%s)",
                           sym, ticket, g_trade.ResultRetcode(), g_trade.ResultRetcodeDescription());
              }
           }
         else
           {
            g_posStates[idx].beDone = true;
           }
        }

      //--- Phase 3: ATR trailing stop for the runner, only after 1:1 BE
      if(InpEnableRunnerAtrTrail && (!InpEnableBreakeven1R || g_posStates[idx].beDone))
        {
         if(PositionSelectByTicket(ticket))
           {
            //--- Latch trailing once +1R is reached. Without the latch a fast
            //--- spike that tags +1R and pulls back stops being trailed. The
            //--- latch is set before the ATR read so a missing ATR buffer
            //--- cannot leave the position permanently untrailed.
            double reach1R = isBuy ? (bid - entry) : (entry - ask);
            if(reach1R >= g_posStates[idx].initialRisk)
               g_posStates[idx].trailArmed = true;

            int atrH = GetRunnerAtrHandle(sym);
            double atrBuf[];
            ArraySetAsSeries(atrBuf, true);

            if(atrH != INVALID_HANDLE && CopyBuffer(atrH, 0, 1, 1, atrBuf) > 0 && atrBuf[0] > 0.0)
              {
               double atr          = atrBuf[0];
               double curSl        = PositionGetDouble(POSITION_SL);
               double curTp        = PositionGetDouble(POSITION_TP);
               long   stopsLvlPts  = SymbolInfoInteger(sym, SYMBOL_TRADE_STOPS_LEVEL);
               long   freezeLvlPts = SymbolInfoInteger(sym, SYMBOL_TRADE_FREEZE_LEVEL);
               double spreadNow    = MathMax(0.0, ask - bid);
               //--- MT5 validates a SELL stop against ask and a BUY stop against
               //--- bid, so the required clearance is stops + spread, not the max.
               double minStopDist  = (double)stopsLvlPts * pt + spreadNow + pt;
               double minDelta     = MinTrailDelta(sym, atr);
               double trailDist    = atr * RunnerAtrMultForSymbol(sym);
               double effDist      = MathMax(trailDist, minStopDist);

               //--- Evaluate only on a newly closed M5 bar to avoid modify churn.
               datetime closedBar = iTime(sym, PERIOD_M5, 1);
               bool newBar = (closedBar > 0 && closedBar != g_posStates[idx].lastTrailBar);

               if(g_posStates[idx].trailArmed && newBar)
                 {
                  g_posStates[idx].lastTrailBar = closedBar;
                  double lastSent = g_posStates[idx].lastSlSent;
                  bool   tighten  = false;
                  double candidateSl = curSl;

                  if(isBuy)
                    {
                     double rawTrail     = bid - effDist;
                     double maxAllowedSl = bid - minStopDist;
                     candidateSl = NormalizeToTick(sym, MathMin(rawTrail, maxAllowedSl));
                     bool movesEnough = (lastSent <= 0.0) || ((candidateSl - lastSent) >= minDelta);
                     if(candidateSl > curSl && movesEnough)
                        tighten = true;
                    }
                  else
                    {
                     double rawTrail     = ask + effDist;
                     double minAllowedSl = ask + minStopDist;
                     candidateSl = NormalizeToTick(sym, MathMax(rawTrail, minAllowedSl));
                     bool movesEnough = (lastSent <= 0.0) || ((lastSent - candidateSl) >= minDelta);
                     if((curSl <= 0.0 || candidateSl < curSl) && movesEnough)
                        tighten = true;
                    }

                  //--- Inside the freeze zone the server rejects the modify with
                  //--- 10029 FROZEN; skip the tick instead of retrying into it.
                  double freezeDist = (double)freezeLvlPts * pt;
                  bool   frozen     = (freezeDist > 0.0)
                                      && (isBuy ? (bid - candidateSl) : (candidateSl - ask)) < freezeDist;

                  if(tighten && frozen)
                    {
                     PrintFormat("TRAIL_SKIP_FROZEN %s #%I64u cand=%s freeze=%.*f",
                                 sym, ticket, DoubleToString(candidateSl, digits), digits, freezeDist);
                    }
                  else if(tighten)
                    {
                     //--- InpClearTpOnTrailArm=true turns the runner into an
                     //--- uncapped position; false keeps the scanner TP intact.
                     double newTp = (InpClearTpOnTrailArm ? 0.0 : curTp);
                     if(g_trade.PositionModify(ticket, candidateSl, newTp))
                       {
                        g_posStates[idx].lastSlSent = candidateSl;
                        PrintFormat("TRAIL_1R_%s %s #%I64u SL -> %s (ATR=%.5f mult=%.2f tp=%s)",
                                    (isBuy ? "BUY" : "SELL"), sym, ticket,
                                    DoubleToString(candidateSl, digits), atr,
                                    RunnerAtrMultForSymbol(sym),
                                    (newTp > 0.0 ? DoubleToString(newTp, digits) : "none"));
                       }
                     else
                       {
                        PrintFormat("TRAIL_1R FAILED %s #%I64u ret=%d (%s)",
                                    sym, ticket, g_trade.ResultRetcode(), g_trade.ResultRetcodeDescription());
                       }
                    }
                 }

               SavePosState((ulong)PositionGetInteger(POSITION_IDENTIFIER), g_posStates[idx]);
              }
           }
        }
     }
  }

//+------------------------------------------------------------------+
//| Count pending orders owned by this EA (optionally one symbol)    |
//+------------------------------------------------------------------+
int OwnedPendingOrders(const string sym = "")
  {
   int count = 0;
   for(int i = OrdersTotal() - 1; i >= 0; i--)
     {
      ulong ticket = OrderGetTicket(i);
      if(ticket == 0)
         continue;
      if((ulong)OrderGetInteger(ORDER_MAGIC) != g_activeMagic)
         continue;
      if(StringLen(sym) > 0 && OrderGetString(ORDER_SYMBOL) != sym)
         continue;
      count++;
     }
   return count;
  }

//+------------------------------------------------------------------+
//| Count this EA's exposure on one symbol (positions + pending)     |
//+------------------------------------------------------------------+
int SymbolExposure(const string sym)
  {
   int count = OwnedPositions(sym);
   if(InpCountPendingOrders)
      count += OwnedPendingOrders(sym);
   return count;
  }

//+------------------------------------------------------------------+
//| This EA's own realized loss since local midnight (magic-filtered) |
//+------------------------------------------------------------------+
double EaRealizedPnlToday()
  {
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   dt.hour = 0;
   dt.min  = 0;
   dt.sec  = 0;
   datetime dayStart = StructToTime(dt);

   if(!HistorySelect(dayStart, TimeCurrent() + 86400))
      return 0.0;

   double pnl = 0.0;
   int deals = HistoryDealsTotal();
   for(int i = 0; i < deals; i++)
     {
      ulong ticket = HistoryDealGetTicket(i);
      if(ticket == 0)
         continue;
      if((ulong)HistoryDealGetInteger(ticket, DEAL_MAGIC) != g_activeMagic)
         continue;
      if(HistoryDealGetInteger(ticket, DEAL_ENTRY) != DEAL_ENTRY_OUT
         && HistoryDealGetInteger(ticket, DEAL_ENTRY) != DEAL_ENTRY_OUT_BY)
         continue;
      pnl += HistoryDealGetDouble(ticket, DEAL_PROFIT)
           + HistoryDealGetDouble(ticket, DEAL_SWAP)
           + HistoryDealGetDouble(ticket, DEAL_COMMISSION);
     }
   return pnl;
  }

//+------------------------------------------------------------------+
//| Reset daily counters when the NY day rolls over                  |
//+------------------------------------------------------------------+
void RefreshDailyCounters()
  {
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   dt.hour = 0;
   dt.min  = 0;
   dt.sec  = 0;
   datetime dayStart = StructToTime(dt);

   if(dayStart != g_lastDayStart)
     {
      g_lastDayStart   = dayStart;
      g_dayStartEquity = AccountInfoDouble(ACCOUNT_EQUITY);
      g_dailyTrades    = 0;
     }
  }

//+------------------------------------------------------------------+
//| Account-level guards evaluated before every entry                |
//+------------------------------------------------------------------+
//+------------------------------------------------------------------+
//| PassesAccountGuards with an explicit first-failure reason        |
//+------------------------------------------------------------------+
bool PassesAccountGuards(const string sym, const double entryPrice, const double slPrice,
                         string &reason)
  {
   reason = "";
   if(!InpAllowAutoTrading || (InpUseProducerRegistry && g_producerShadow))
     {
      reason = "DISARMED";
      return false;
     }
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED))
     {
      reason = "TERMINAL_TRADE_DISABLED";
      return false;
     }
   if(!MQLInfoInteger(MQL_TRADE_ALLOWED))
     {
      reason = "EA_TRADE_DISABLED";
      return false;
     }
   if(!AccountInfoInteger(ACCOUNT_TRADE_ALLOWED) || !AccountInfoInteger(ACCOUNT_TRADE_EXPERT))
     {
      reason = "ACCOUNT_TRADE_DISABLED";
      return false;
     }

   RefreshDailyCounters();
   if(g_dailyTrades >= InpMaxDailyTrades)
     {
      reason = StringFormat("DAILY_TRADE_CAP(%d)", InpMaxDailyTrades);
      return false;
     }

   if(InpDailyLossEaOnly)
     {
      //--- Only this EA's own closed P/L counts, so manual trades cannot
      //--- trip the breaker (and cannot mask an EA losing streak either).
      double eaPnl = EaRealizedPnlToday();
      if(eaPnl <= -InpMaxDailyLossUsd)
        {
         reason = StringFormat("DAILY_LOSS_HALT_EA(%.2f)", eaPnl);
         return false;
        }
     }
   else
     {
      double eqNow = AccountInfoDouble(ACCOUNT_EQUITY);
      if((g_dayStartEquity - eqNow) >= InpMaxDailyLossUsd)
        {
         reason = StringFormat("DAILY_LOSS_HALT(%.2f)", g_dayStartEquity - eqNow);
         return false;
        }
     }

   if(InpMaxOpenPositions > 0 && OwnedPositions() >= InpMaxOpenPositions)
     {
      reason = StringFormat("MAX_OPEN_POSITIONS(%d)", InpMaxOpenPositions);
      return false;
     }
   if(InpMaxPositionsPerSymbol > 0 && SymbolExposure(sym) >= InpMaxPositionsPerSymbol)
     {
      reason = StringFormat("MAX_PER_SYMBOL(%d)", InpMaxPositionsPerSymbol);
      return false;
     }

   double point  = SymbolInfoDouble(sym, SYMBOL_POINT);
   double slDist = MathAbs(entryPrice - slPrice);
   if(point <= 0.0 || slDist <= point)
     {
      reason = "SL_TOO_TIGHT";
      return false;
     }

   double ask    = SymbolInfoDouble(sym, SYMBOL_ASK);
   double bid    = SymbolInfoDouble(sym, SYMBOL_BID);
   double spread = MathMax(0.0, ask - bid);
   if(EffMaxSpreadPoints(sym) > 0 && spread > EffMaxSpreadPoints(sym) * point)
     {
      reason = StringFormat("SPREAD_CAP(%.1fpts)", spread / point);
      return false;
     }

   return true;
  }

//--- kept for callers that don't need the reason
bool PassesAccountGuards(const string sym, const double entryPrice, const double slPrice)
  {
   string ignored;
   return PassesAccountGuards(sym, entryPrice, slPrice, ignored);
  }

//+------------------------------------------------------------------+
//| Place one market order with SL/TP                                |
//+------------------------------------------------------------------+
bool TryPlaceSignalOrder(const string sym, const int dir, const double slPriceIn,
                         const double tpPriceIn, const string commentTag,
                         string &outcome)
  {
   outcome = "";
   if(InpUseProducerRegistry && AccountInfoInteger(ACCOUNT_MARGIN_MODE)!=ACCOUNT_MARGIN_MODE_RETAIL_HEDGING && PositionSelect(sym))
     { outcome="GUARD:netting_symbol_owned"; return false; }
   if(dir != +1 && dir != -1)
     {
      outcome = "BAD_DIRECTION";
      return false;
     }
   if(!SymbolSelect(sym, true))
     {
      outcome = "SYMBOL_UNAVAILABLE";
      return false;
     }

   double ask = SymbolInfoDouble(sym, SYMBOL_ASK);
   double bid = SymbolInfoDouble(sym, SYMBOL_BID);
   if(ask <= 0.0 || bid <= 0.0)
     {
      outcome = "NO_QUOTE";
      return false;
     }

   ENUM_ORDER_TYPE ordType = (dir > 0) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   double entry   = (dir > 0) ? ask : bid;
   int    digits  = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
   double point   = SymbolInfoDouble(sym, SYMBOL_POINT);
   double tick    = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_SIZE);
   if(tick <= 0.0)
      tick = point;

   //--- Respect the broker's minimum stop distance by widening the stop,
   //--- then let risk-based sizing absorb the wider distance.
      //--- A stops level of 0 does not mean "no distance": MT5 validates a SELL
      //--- stop against the ASK and a BUY stop against the BID, while the entry
      //--- price is the opposite quote. The required clearance is therefore
      //--- stopsLevel + spread (not the larger of the two), otherwise gold/crypto
      //--- entries are rejected with ret=10016 as soon as the spread is wide.
   int    stopsLevel = (int)SymbolInfoInteger(sym, SYMBOL_TRADE_STOPS_LEVEL);
      double spreadNow  = MathMax(0.0, ask - bid);
      double minDist    = stopsLevel * point + spreadNow + point;
   double slPrice    = slPriceIn;

      //--- A stale or inverted SL (wrong side of entry) must be pulled to the
      //--- valid side instead of being sent as-is.
      if(dir > 0 && slPrice >= entry)
         slPrice = entry - minDist;
      else if(dir < 0 && slPrice <= entry)
         slPrice = entry + minDist;

   double slDist     = MathAbs(entry - slPrice);
   if(minDist > 0.0 && slDist < minDist)
     {
      slPrice = entry - dir * minDist;
      slDist  = minDist;
     }
   if(slDist <= 0.0)
     {
      outcome = "SL_ZERO_DISTANCE";
      return false;
     }

   double tpPrice = tpPriceIn;
      //--- Same side check for TP: an inverted TP is silently dropped rather
      //--- than failing the whole entry.
      if(tpPrice > 0.0)
        {
         if((dir > 0 && tpPrice <= entry) || (dir < 0 && tpPrice >= entry))
            tpPrice = 0.0;
         else if(minDist > 0.0 && MathAbs(tpPrice - entry) < minDist)
            tpPrice = 0.0;   // too close to be accepted; drop TP rather than fail the entry
        }

   if(spreadNow / slDist * 100.0 > g_spreadLimit)
     { outcome="GUARD:spread_to_sl"; return false; }
   string guardReason = "";
   if(!PassesAccountGuards(sym, entry, slPrice, guardReason))
     {
      outcome = "GUARD:" + guardReason;
      return false;
     }

   double lot = CalcRiskBasedLot(sym, ordType, entry, slPrice);
   if(lot <= 0.0)
     {
      outcome = "SIZE_REJECTED";
      return false;
     }

   double slNorm = NormalizeDouble(MathRound(slPrice / tick) * tick, digits);
   double tpNorm = (tpPrice > 0.0) ? NormalizeDouble(MathRound(tpPrice / tick) * tick, digits) : 0.0;

      //--- Rounding to tick can push a stop back onto the invalid side; re-validate.
      if((dir > 0 && slNorm >= entry) || (dir < 0 && slNorm <= entry))
         slNorm = NormalizeDouble(entry - dir * (minDist + tick), digits);
      if(tpNorm > 0.0 && ((dir > 0 && tpNorm <= entry) || (dir < 0 && tpNorm >= entry)))
         tpNorm = 0.0;

   g_trade.SetExpertMagicNumber(g_activeMagic);
   g_trade.SetDeviationInPoints(InpSlippagePoints);
   g_trade.SetTypeFillingBySymbol(sym);

   bool ok = (dir > 0)
             ? g_trade.Buy(lot, sym, 0.0, slNorm, tpNorm, commentTag)
             : g_trade.Sell(lot, sym, 0.0, slNorm, tpNorm, commentTag);

      //--- A stop-distance rejection is usually a quote that moved between
      //--- validation and send; retry once with a fresh quote before giving up.
      if(!ok && g_trade.ResultRetcode() == TRADE_RETCODE_INVALID_STOPS)
        {
         MqlTick rt;
         if(SymbolInfoTick(sym, rt) && rt.ask > 0.0 && rt.bid > 0.0)
           {
            double entry2   = (dir > 0) ? rt.ask : rt.bid;
            double retryDst = (double)stopsLevel * point + MathMax(0.0, rt.ask - rt.bid) + point;
            double sl2      = NormalizeDouble(entry2 - dir * retryDst, digits);
            double tp2      = (tpNorm > 0.0 && MathAbs(tpNorm - entry2) >= retryDst)
                              ? tpNorm : 0.0;
            PrintFormat("ORDER RETRY %s %s after 10016 with stopDist=%.*f", sym, (dir > 0 ? "BUY" : "SELL"), digits, retryDst);
            ok = (dir > 0) ? g_trade.Buy(lot, sym, 0.0, sl2, tp2, commentTag)
                           : g_trade.Sell(lot, sym, 0.0, sl2, tp2, commentTag);
            if(ok)
              {
               slNorm = sl2;
               tpNorm = tp2;
               entry  = entry2;
               slPrice = entry2 - dir * retryDst;
              }
           }
        }

   if(ok)
     {
      g_dailyTrades++;
      double riskMoney = LossPerLot(sym, ordType, entry, slPrice) * lot;
      double slipPts   = (dir > 0) ? (g_trade.ResultPrice() - ask) / point
                                   : (bid - g_trade.ResultPrice()) / point;
      outcome = "EXECUTED";
      PrintFormat("ENTRY %s %s lot=%.2f entry=%.*f sl=%.*f tp=%.*f risk=%.2f slip=%.1fpts %s",
                  sym, (dir > 0 ? "BUY" : "SELL"), lot,
                  digits, entry, digits, slNorm, digits, tpNorm, riskMoney, slipPts, commentTag);
     }
   else
     {
      outcome = StringFormat("ORDER_FAILED:%d", g_trade.ResultRetcode());
      PrintFormat("ORDER FAILED %s %s ret=%d (%s)",
                  sym, (dir > 0 ? "BUY" : "SELL"),
                  g_trade.ResultRetcode(), g_trade.ResultRetcodeDescription());
     }

   return ok;
  }

//+------------------------------------------------------------------+
//| True when a timestamp is implausibly ahead of server time.       |
//| Guards against clock jumps and mis-stamped rows, which would     |
//| otherwise advance the watermark past live signals and skip them. |
//+------------------------------------------------------------------+
bool IsPlausibleStamp(const datetime stamp)
  {
   if(stamp <= 0)
      return false;
   if(InpWatermarkFutureTolSec <= 0)
      return true;
   return (stamp <= (InpUseProducerRegistry?BusServerNow():TimeCurrent()) + InpWatermarkFutureTolSec);
  }

//+------------------------------------------------------------------+
//| Watermark persistence so a restart cannot replay old signals     |
//+------------------------------------------------------------------+
string StateFileName()
  {
   return "Scalp_AutoEntry_State.csv";
  }

void LoadWatermark()
  {
   g_csvWatermark = 0;
   int commonFlag = (InpCsvCommonFolder ? FILE_COMMON : 0);
   int h = FileOpen(StateFileName(), FILE_READ | FILE_TXT | FILE_ANSI | FILE_SHARE_READ | commonFlag, ';', CP_UTF8);
   if(h == INVALID_HANDLE)
      return;
   string line = FileReadString(h);
   FileClose(h);
   if(StringLen(line) > 0)
     {
      datetime loaded = (datetime)StringToInteger(line);
      if(IsPlausibleStamp(loaded))
         g_csvWatermark = loaded;
      else
         PrintFormat("Watermark reset: stored value %s is implausibly ahead of server time; ignoring",
                     TimeToString(loaded, TIME_DATE | TIME_SECONDS));
     }
  }

void SaveWatermark(const datetime stamp)
  {
   int commonFlag = (InpCsvCommonFolder ? FILE_COMMON : 0);
   int h = FileOpen(StateFileName(), FILE_WRITE | FILE_TXT | FILE_ANSI | commonFlag, ';', CP_UTF8);
   if(h == INVALID_HANDLE)
      return;
   FileWriteString(h, IntegerToString((long)stamp));
   FileClose(h);
  }

//+------------------------------------------------------------------+
//| Build the glob pattern for the NY-dated scanner CSV              |
//+------------------------------------------------------------------+
string CsvPattern()
  {
   string base = InpCsvBaseName;
   StringTrimLeft(base);
   StringTrimRight(base);
   if(StringLen(base) == 0)
      base = "Scalp_Scanner_Signals.csv";
   int len = StringLen(base);
   if(len >= 4 && StringCompare(StringSubstr(base, len - 4, 4), ".csv", false) == 0)
      base = StringSubstr(base, 0, len - 4);
   return base + "_*.csv";
  }

//+------------------------------------------------------------------+
//| Collect the newest scanner CSVs (name sort = date sort)          |
//+------------------------------------------------------------------+
int CollectCsvFiles(string &names[], const int maxFiles)
  {
   ArrayResize(names, 0);
   int commonFlag = (InpCsvCommonFolder ? FILE_COMMON : 0);

   string found[];
   int count = 0;
   string fname = "";
   long search = FileFindFirst(CsvPattern(), fname, commonFlag);
   if(search == INVALID_HANDLE)
      return 0;

   do
     {
      if(StringLen(fname) == 0)
         continue;
      ArrayResize(found, count + 1);
      found[count++] = fname;
     }
   while(FileFindNext(search, fname));

   FileFindClose(search);

   //--- newest first (YYYY-MM-DD suffix sorts correctly as text)
   for(int i = 0; i < count - 1; i++)
      for(int j = i + 1; j < count; j++)
         if(StringCompare(found[j], found[i], false) > 0)
           {
            string tmp = found[i];
            found[i] = found[j];
            found[j] = tmp;
           }

   int take = MathMin(maxFiles, count);
   ArrayResize(names, take);
   for(int k = 0; k < take; k++)
      names[k] = found[k];

   return take;
  }

//+------------------------------------------------------------------+
//| Parse one CSV line into a SignalRow                              |
//+------------------------------------------------------------------+
bool ParseRow(const string line, SignalRow &row)
  {
   if(StringLen(line) == 0)
      return false;

   string parts[];
   int n = StringSplit(line, ',', parts);
   ZeroMemory(row);
   if(n == 15 && parts[0] == "2")
     {
      if(!RegistryNumber(parts[10],false) || StringLen(parts[10])>3 ||
         !RegistryNumber(parts[11],true) || !RegistryNumber(parts[12],true) || !RegistryNumber(parts[13],true)) return false;
      row.signalId=parts[1]; row.serverTime=StringToTime(parts[2]);
      row.barTime=StringToTime(parts[3]); row.symbol=parts[4];
      row.strategy=parts[6]; row.sourceTag=parts[7]; row.direction=parts[8];
      row.status=parts[9]; row.score=(int)StringToInteger(parts[10]);
      row.entry=StringToDouble(parts[11]); row.sl=StringToDouble(parts[12]);
      row.tp=StringToDouble(parts[13]); row.validUntil=StringToTime(parts[14]);
      string key=row.symbol+"|"+row.strategy+"|"+IntegerToString((long)row.barTime)+"|"+row.direction;
      bool buy=row.direction=="BUY",sell=row.direction=="SELL";
      return row.signalId==key && row.barTime>0 && IsPlausibleStamp(row.serverTime) && row.serverTime>=row.barTime &&
             row.validUntil>row.barTime && row.symbol!="" && row.strategy!="" && row.sourceTag!="" &&
             row.score>=0 && row.score<=100 && MathIsValidNumber(row.entry) && MathIsValidNumber(row.sl) &&
             MathIsValidNumber(row.tp) && row.entry>0 && row.sl>0 && row.tp>=0 &&
             ((buy && row.sl<row.entry && (row.tp==0 || row.tp>row.entry)) ||
              (sell && row.sl>row.entry && (row.tp==0 || row.tp<row.entry)));
     }
   if(n < 15)
      return false;
   if(StringCompare(parts[0], "server_time", false) == 0)
      return false;   // header

   //--- v16 adds source_tag at index 4, shifting symbol..tp by one.
   //--- Older 15-column rows have no tag and are still parsed.
   int o = (n >= 16) ? 1 : 0;

   row.serverTime = StringToTime(parts[0]);
   row.barTime    = StringToTime(parts[3]);
   row.sourceTag  = (o == 1) ? parts[4] : "";
   row.symbol     = parts[4 + o];
   row.strategy   = parts[5 + o];
   row.direction  = parts[6 + o];
   row.score      = (int)StringToInteger(parts[7 + o]);
   row.status     = parts[8 + o];
   row.regime     = parts[9 + o];
   row.spreadPct  = StringToDouble(parts[11 + o]);
   row.entry      = StringToDouble(parts[12 + o]);
   row.sl         = StringToDouble(parts[13 + o]);
   row.tp         = StringToDouble(parts[14 + o]);

   if(row.serverTime <= 0 || row.barTime <= 0)
      return false;
   if(!IsPlausibleStamp(row.serverTime))
     {
      //--- This runs on every poll (every InpCsvPollSec), and a future-stamped
      //--- row is never consumed, so an unguarded PrintFormat floods the journal
      //--- with tens of thousands of identical lines. Warn once per distinct
      //--- timestamp using a small ring, since several rows can alternate.
      static datetime warned[8];
      static int      warnedCount = 0;
      bool alreadyWarned = false;
      for(int w = 0; w < warnedCount; w++)
        {
         if(warned[w] == row.serverTime)
           {
            alreadyWarned = true;
            break;
           }
        }
      if(!alreadyWarned)
        {
         if(warnedCount < 8)
            warned[warnedCount++] = row.serverTime;
         else
           {
            for(int w = 0; w < 7; w++)
               warned[w] = warned[w + 1];
            warned[7] = row.serverTime;
           }
         PrintFormat("Skipped row with implausible timestamp %s (symbol=%s)",
                     TimeToString(row.serverTime, TIME_DATE | TIME_SECONDS), row.symbol);
        }
      return false;
     }
   if(StringLen(row.symbol) == 0)
      return false;
   if(row.direction != "BUY" && row.direction != "SELL")
      return false;
   if(row.sl <= 0.0)
      return false;

   return true;
  }

//+------------------------------------------------------------------+
//| CSV token list helpers                                           |
//+------------------------------------------------------------------+
bool ListContains(const string csvList, const string token)
  {
   string cleaned = csvList;
   StringTrimLeft(cleaned);
   StringTrimRight(cleaned);
   if(StringLen(cleaned) == 0)
      return true;   // empty filter = accept all

   //--- semicolon and pipe also accepted so lists survive contexts that reserve commas
   StringReplace(cleaned, ";", ",");
   StringReplace(cleaned, "|", ",");

   string parts[];
   int n = StringSplit(cleaned, ',', parts);
   for(int i = 0; i < n; i++)
     {
      string item = parts[i];
      StringTrimLeft(item);
      StringTrimRight(item);
      if(StringCompare(item, token, false) == 0)
         return true;
     }
   return false;
  }

//+------------------------------------------------------------------+
   //| Symbol class: 0 = FX, 1 = gold/metal, 2 = crypto                 |
   //| Drives per-symbol spread cap, BE buffer and trail step scaling.  |
   //+------------------------------------------------------------------+
   int SymbolClass(const string sym)
     {
      string s = sym;
      StringToUpper(s);
      if(StringFind(s, "XAU") == 0 || StringFind(s, "XAG") == 0 || StringFind(s, "XPT") == 0)
         return 1;
      if(StringFind(s, "BTC") == 0 || StringFind(s, "ETH") == 0 || StringFind(s, "XRP") == 0 ||
         StringFind(s, "LTC") == 0 || StringFind(s, "SOL") == 0 || StringFind(s, "DOGE") == 0)
         return 2;
      return 0;
     }

   //+------------------------------------------------------------------+
   //| Auto-scaled spread cap (points). 0 = input value is used as-is.   |
   //| Calibrated against live VT Markets ticks: FX ~1.3-2.0 pips,       |
   //| gold ~25-40 pts, BTCUSD ~1,700 pts, ETHUSD ~250 pts.             |
   //+------------------------------------------------------------------+
   int EffMaxSpreadPoints(const string sym)
     {
      if(!InpAutoSymbolProfile)
         return InpMaxSpreadPoints;

      if(InpMaxSpreadPoints > 0)
        {
         //--- caller set an explicit cap: only widen it when the symbol needs more room
         int floorPts = 0;
         switch(SymbolClass(sym))
           {
            case 1:  floorPts = 60;   break;
            case 2:  floorPts = (StringFind(sym, "BTC") == 0) ? 3000 : 600; break;
            default: floorPts = 25;   break;
           }
         return MathMax(InpMaxSpreadPoints, floorPts);
        }

      switch(SymbolClass(sym))
        {
         case 1:  return 60;
         case 2:  return (StringFind(sym, "BTC") == 0) ? 3000 : 600;
         default: return 25;
        }
     }

   //+------------------------------------------------------------------+
   //| Auto-scaled breakeven buffer.                                    |
   //| A buffer in raw points is unfair across instruments: 5 pts is    |
   //| 0.5 pip on 5-digit FX but only $0.05 on gold.                    |
   //+------------------------------------------------------------------+
   double EffBreakevenBufferPts(const string sym)
     {
      if(!InpAutoSymbolProfile)
         return (double)InpBreakevenBufferPts;

      switch(SymbolClass(sym))
        {
         case 1:  return MathMax(20.0, (double)InpBreakevenBufferPts);
         case 2:  return MathMax(100.0, (double)InpBreakevenBufferPts);
         default: return MathMax(8.0, (double)InpBreakevenBufferPts);
        }
     }

   //+------------------------------------------------------------------+
   //| Auto-scaled minimum trail step, so PositionModify is not spammed  |
   //| on instruments whose point size is tiny relative to volatility.   |
   //+------------------------------------------------------------------+
   double EffTrailStepPoints(const string sym)
     {
      if(!InpAutoSymbolProfile)
         return (double)MathMax(1, InpTrailStepPoints);

      switch(SymbolClass(sym))
        {
         case 1:  return MathMax(20.0, (double)InpTrailStepPoints);
         case 2:  return MathMax(100.0, (double)InpTrailStepPoints);
         default: return MathMax(8.0, (double)InpTrailStepPoints);
        }
     }
//+------------------------------------------------------------------+
bool IsTerminalOutcome(const string outcome)
  {
   return (StringFind(outcome, "FILTER:")   == 0
        || StringFind(outcome, "STALE")     == 0
        || StringFind(outcome, "EXECUTED")  == 0
        || StringFind(outcome, "ORDER_FAILED") == 0
        || outcome == "BAD_DIRECTION"
        || outcome == "SYMBOL_UNAVAILABLE"
        || outcome == "NO_QUOTE"
        || outcome == "SL_ZERO_DISTANCE");
  }

//+------------------------------------------------------------------+
//| Queue a signal for re-evaluation while it still has retries left |
//+------------------------------------------------------------------+
void QueuePending(const SignalRow &row)
  {
   if(InpUseProducerRegistry || InpMaxSignalRetries <= 0)
      return;
   for(int i = 0; i < ArraySize(g_pending); i++)
      if(g_pending[i].row.serverTime == row.serverTime
         && g_pending[i].row.symbol == row.symbol
         && g_pending[i].row.strategy == row.strategy)
         return;   // already queued
   int idx = ArraySize(g_pending);
   ArrayResize(g_pending, idx + 1);
   g_pending[idx].row      = row;
   g_pending[idx].attempts = 1;
  }

//+------------------------------------------------------------------+
//| Re-evaluate queued signals; drop any that ran out of retries     |
//+------------------------------------------------------------------+
void ProcessPending()
  {
   int n = ArraySize(g_pending);
   if(n == 0)
      return;

   for(int i = n - 1; i >= 0; i--)
     {
      //--- Age guard: a transient guard clearing after price has already run
      //--- past the setup is no longer a valid entry, so expire the signal.
      if(InpRetryMaxAgeSec > 0
         && (TimeCurrent() - g_pending[i].row.serverTime) > InpRetryMaxAgeSec)
        {
         AppendFunnelCsv(g_pending[i].row,
                         StringFormat("RETRY_EXPIRED(%ds)",
                                      (int)(TimeCurrent() - g_pending[i].row.serverTime)));
         for(int j = i; j < ArraySize(g_pending) - 1; j++)
            g_pending[j] = g_pending[j + 1];
         ArrayResize(g_pending, ArraySize(g_pending) - 1);
         continue;
        }

      string outcome = "";
      TryPlaceSignalOrder(g_pending[i].row.symbol,
                          (g_pending[i].row.direction == "BUY") ? +1 : -1,
                          g_pending[i].row.sl, g_pending[i].row.tp,
                          g_pending[i].row.strategy + " retry", outcome);
      g_pending[i].attempts++;
      AppendFunnelCsv(g_pending[i].row, StringFormat("RETRY%d:%s", g_pending[i].attempts, outcome));

      bool done = IsTerminalOutcome(outcome) || g_pending[i].attempts > InpMaxSignalRetries;
      if(!done)
         continue;

      for(int j = i; j < ArraySize(g_pending) - 1; j++)
         g_pending[j] = g_pending[j + 1];
      ArrayResize(g_pending, ArraySize(g_pending) - 1);
     }
  }

//+------------------------------------------------------------------+
//| Append one funnel row: every evaluated signal + its outcome      |
//+------------------------------------------------------------------+
void AppendFunnelCsv(const SignalRow &row, const string outcome)
  {
   if(!InpFunnelLogCsv)
      return;

   int h = FileOpen("Scalp_AutoEntry_Funnel.csv",
                    FILE_READ | FILE_WRITE | FILE_CSV | FILE_ANSI | FILE_SHARE_READ, ',', CP_UTF8);
   if(h == INVALID_HANDLE)
      return;

   bool isEmpty = (FileSize(h) == 0);
   FileSeek(h, 0, SEEK_END);

   if(isEmpty)
      FileWrite(h, "eval_server_time", "signal_server_time", "source_tag", "symbol", "strategy",
                "direction", "score", "status", "regime", "spread_pct",
                "signal_entry", "signal_sl", "signal_tp", "outcome");

   int dg = GetDigits(row.symbol);
   FileWrite(h,
             TimeToString(InpUseProducerRegistry?BusServerNow():TimeCurrent(), TIME_DATE | TIME_SECONDS),
             TimeToString(row.serverTime, TIME_DATE | TIME_SECONDS),
             row.sourceTag,
             row.symbol, row.strategy, row.direction,
             IntegerToString(row.score), row.status, row.regime,
             DoubleToString(row.spreadPct, 2),
             DoubleToString(row.entry, dg),
             DoubleToString(row.sl, dg),
             DoubleToString(row.tp, dg),
             outcome);

   FileClose(h);
  }

//+------------------------------------------------------------------+
//| Evaluate one parsed signal row                                   |
//+------------------------------------------------------------------+
void EvaluateSignal(const SignalRow &row)
  {
   if(!ListContains(InpSymbolFilter, row.symbol))
     {
      AppendFunnelCsv(row, "FILTER:symbol");
      return;
     }
   if(!ListContains(InpStrategyFilter, row.strategy))
     {
      AppendFunnelCsv(row, "FILTER:strategy");
      return;
     }
   if(!ListContains(InpAllowedStatus, row.status))
     {
      AppendFunnelCsv(row, "FILTER:status(" + row.status + ")");
      return;
     }
   if(row.score < InpMinScore)
     {
      AppendFunnelCsv(row, StringFormat("FILTER:score(%d<%d)", row.score, InpMinScore));
      return;
     }

   if(InpMaxSignalAgeSec > 0 && (TimeCurrent() - row.serverTime) > InpMaxSignalAgeSec)
     {
      AppendFunnelCsv(row, StringFormat("STALE(%ds)", (int)(TimeCurrent() - row.serverTime)));
      PrintFormat("STALE %s %s bar=%s age=%ds", row.symbol, row.strategy,
                  TimeToString(row.barTime, TIME_DATE | TIME_MINUTES),
                  (int)(TimeCurrent() - row.serverTime));
      return;
     }

   int dir = (row.direction == "BUY") ? +1 : -1;
   string tag = row.strategy + " " + row.status + " s" + IntegerToString(row.score);

   string outcome = "";
   TryPlaceSignalOrder(row.symbol, dir, row.sl, row.tp, tag, outcome);
   AppendFunnelCsv(row, outcome);

   //--- a transient rejection is not permanent: keep it queued for retry
   if(!IsTerminalOutcome(outcome))
      QueuePending(row);
  }

//+------------------------------------------------------------------+
//| Read the newest scanner CSVs and act on unseen rows              |
//+------------------------------------------------------------------+
void PollScannerCsv()
  {
   if(InpCsvPollSec > 0 && (TimeCurrent() - g_lastCsvRead) < InpCsvPollSec)
      return;
   g_lastCsvRead = TimeCurrent();

   //--- re-evaluate anything queued for retry before reading new rows
   ProcessPending();

   string files[];
   int fileCount = CollectCsvFiles(files, 2);
   if(fileCount == 0)
      return;

   int commonFlag = (InpCsvCommonFolder ? FILE_COMMON : 0);
   datetime newest = g_csvWatermark;

   //--- oldest file first so the watermark advances monotonically
   for(int f = fileCount - 1; f >= 0; f--)
     {
      int h = FileOpen(files[f], FILE_READ | FILE_TXT | FILE_ANSI | FILE_SHARE_READ | FILE_SHARE_WRITE | commonFlag, ';', CP_UTF8);
      if(h == INVALID_HANDLE)
         continue;

      while(!FileIsEnding(h))
        {
         string line = FileReadString(h);
         SignalRow row;
         if(!ParseRow(line, row))
            continue;
         if(row.serverTime <= g_csvWatermark)
            continue;
         if(row.serverTime > newest && IsPlausibleStamp(row.serverTime))
            newest = row.serverTime;
         EvaluateSignal(row);
        }

      FileClose(h);
     }

   if(newest > g_csvWatermark)
     {
      g_csvWatermark = newest;
      SaveWatermark(g_csvWatermark);
     }
  }

//+------------------------------------------------------------------+
//| Initialization                                                   |
//+------------------------------------------------------------------+
int ConsumerOnInit()
  {
   if(InpUseProducerRegistry && (InpMagicNumber==0 || InpHeartbeatMaxAgeSec<1))
      return INIT_PARAMETERS_INCORRECT;
   if(InpRiskPercent <= 0.0 || InpRiskPercent > 100.0)
      return INIT_PARAMETERS_INCORRECT;
   if(InpMaxMarginPct <= 0.0 || InpMaxMarginPct > 100.0)
      return INIT_PARAMETERS_INCORRECT;
   if(InpMaxDailyLossUsd <= 0.0 || InpMaxDailyTrades < 1)
      return INIT_PARAMETERS_INCORRECT;
   if(InpStrictMaxRiskUsd < 0.0)
      return INIT_PARAMETERS_INCORRECT;
   if(InpMaxOpenPositions < 0)
      return INIT_PARAMETERS_INCORRECT;
   if(InpMaxPositionsPerSymbol < 0)
      return INIT_PARAMETERS_INCORRECT;
   if(InpMaxSignalRetries < 0)
      return INIT_PARAMETERS_INCORRECT;
   if(InpRetryMaxAgeSec < 0)
      return INIT_PARAMETERS_INCORRECT;
   if(InpWatermarkFutureTolSec < 0)
      return INIT_PARAMETERS_INCORRECT;
   if(InpPartialClosePct <= 0.0 || InpPartialClosePct >= 100.0)
      return INIT_PARAMETERS_INCORRECT;
   if(InpBreakevenBufferPts < 0)
      return INIT_PARAMETERS_INCORRECT;
   if(InpTrailAtrPeriod < 1 || InpTrailAtrMult <= 0.0 || InpTrailStepPoints < 1)
      return INIT_PARAMETERS_INCORRECT;
   if(InpTrailMinDeltaAtr < 0.0 || InpTrailMinDeltaTicks < 0)
      return INIT_PARAMETERS_INCORRECT;

   g_activeMagic=InpMagicNumber;
   g_activeRisk=InpRiskPercent;
   EventSetTimer(MathMax(1,InpCsvPollSec));
   g_lastDayStart   = 0;
   g_dayStartEquity = AccountInfoDouble(ACCOUNT_EQUITY);
   g_dailyTrades    = 0;
   g_lastCsvRead    = 0;

   LoadWatermark();

   //--- Drop persisted per-position state for tickets that are no longer open,
   //--- so a restart cannot re-trigger a partial close or mis-measure R.
   PruneClosedGvStates();

   g_trade.SetExpertMagicNumber(g_activeMagic);
   g_trade.SetDeviationInPoints(InpSlippagePoints);
   g_trade.SetMarginMode();

   PrintFormat("Scalp_AutoEntry ready | magic=%I64u armed=%s risk=%.2f%% watermark=%s",
               g_activeMagic, (InpAllowAutoTrading ? "YES" : "NO"), g_activeRisk,
               (g_csvWatermark > 0 ? TimeToString(g_csvWatermark, TIME_DATE | TIME_SECONDS) : "none"));

   PrintFormat("EXIT MODE | partial=%s(%.0f%%) be=%s trail=%s clearTpOnArm=%s minDelta=%.2fATR/%dticks",
               (InpEnablePartial1R && InpUsePartialAt1R ? "ON" : "OFF"), InpPartialClosePct,
               (InpEnableBreakeven1R ? "ON" : "OFF"),
               (InpEnableRunnerAtrTrail ? "ON" : "OFF"),
               (InpClearTpOnTrailArm ? "YES" : "NO"),
               InpTrailMinDeltaAtr, InpTrailMinDeltaTicks);

   if(!InpAllowAutoTrading || (InpUseProducerRegistry && g_producerShadow))
      Print("SAFETY: InpAllowAutoTrading=false - signals will be evaluated but no orders sent.");

   if(InpFunnelTestOnInit)
     {
      SignalRow t;
      t.serverTime = TimeCurrent();
      t.barTime    = TimeCurrent();
      t.sourceTag  = "SELFTEST";
      t.symbol     = _Symbol;
      t.strategy   = "SELFTEST";
      t.direction  = "BUY";
      t.score      = 0;
      t.status     = "SELFTEST";
      t.regime     = "N/A";
      t.spreadPct  = 0.0;
      t.entry      = 0.0;
      t.sl         = 0.0;
      t.tp         = 0.0;
      AppendFunnelCsv(t, "SELFTEST_OK");
      Print("Funnel self-test row written to Scalp_AutoEntry_Funnel.csv");
     }

   return INIT_SUCCEEDED;
  }

//+------------------------------------------------------------------+
//| Deinitialization                                                 |
//+------------------------------------------------------------------+
void ConsumerOnDeinit(const int reason)
  {
   EventKillTimer();
   SaveWatermark(g_csvWatermark);
   ReleaseRunnerAtrHandles();
   ArrayResize(g_pending, 0);
  }

//+------------------------------------------------------------------+
//| Tick                                                             |
//+------------------------------------------------------------------+
void ConsumerOnTick()
  {
   if(InpUseProducerRegistry) { PollProducerRegistry(); return; }
   g_activeMagic=InpMagicNumber; g_activeRisk=InpRiskPercent;
   ManageOpenPositions1R();
   PollScannerCsv();
  }
//+------------------------------------------------------------------+

void ConsumerOnTimer() { ConsumerOnTick(); }

// Exclusive ledger claim before evaluation: fail closed, at-most-once even after crash.
bool ClaimBusSignal(const SignalRow &row)
  {
   int h=FileOpen("SignalBus_Seen_"+IntegerToString(AccountInfoInteger(ACCOUNT_LOGIN))+".txt",
                  FILE_READ|FILE_WRITE|FILE_TXT|FILE_ANSI|(InpCsvCommonFolder?FILE_COMMON:0));
   if(h==INVALID_HANDLE) return false;
   while(!FileIsEnding(h))
      if(FileReadString(h)==row.signalId) { FileClose(h); return false; }
   ResetLastError();
   FileSeek(h,0,SEEK_END);
   string record=row.signalId+"\r\n";
   uint written=FileWriteString(h,record);
   FileFlush(h); int err=GetLastError(); FileClose(h);
   if(written!=(uint)StringLen(record) || err!=0)
     { Print("SIGNAL_LEDGER_WRITE_FAILED: entries blocked for ",row.signalId); return false; }
   return true;
  }

bool BusGateAllows(const string symbol,const datetime now)
  {
   string key="Gate_"+symbol;
   double first=0,last=0,flag=0;
   // GlobalVariableTime tracks access, including our own reads; never use it for freshness.
   if(!GlobalVariableGet(key+"_updated",first) || !GlobalVariableGet(key,flag) ||
      !GlobalVariableGet(key+"_updated",last)) return false;
   return flag==1 && first==last && MathIsValidNumber(last) && last>0 && last<=now+5 && now-last<=60;
  }

bool RegistryNumber(const string value,const bool decimal)
  {
   int digits=0,dots=0;
   for(int i=0;i<StringLen(value);i++)
     {
      ushort c=StringGetCharacter(value,i);
      if(c>='0' && c<='9') digits++;
      else if(c=='.' && decimal) dots++;
      else return false;
     }
   return digits>0 && dots<=1;
  }
bool ValidateProducerRegistry(const int handle)
  {
   string header=FileReadString(handle);
   if(header!="enabled,source_tag,file_pattern,symbols,allowed_strategies,min_score,producer_version,allowed_status,magic_offset,risk_pct_override,max_spread_sl_pct,shadow") return false;
   string tags[]; long offsets[];
   while(!FileIsEnding(handle))
     {
      string line=FileReadString(handle),v[];
      if(line=="") continue;
      if(StringSplit(line,',',v)!=12) return false;
      if((v[0]!="0" && v[0]!="1") || (v[11]!="0" && v[11]!="1") || v[1]=="" ||
         v[3]=="" || v[4]=="" || v[7]=="" || !RegistryNumber(v[5],false) ||
         !RegistryNumber(v[8],false) || !RegistryNumber(v[9],true) || !RegistryNumber(v[10],true)) return false;
      for(int i=0;i<StringLen(v[1]);i++)
        {
         ushort c=StringGetCharacter(v[1],i);
         if(!((c>='A' && c<='Z') || (c>='a' && c<='z') || (c>='0' && c<='9') || c=='_' || c=='-')) return false;
        }
      if(v[2]!="Signals_"+v[1]+"_*.csv") return false;
      long offset=StringToInteger(v[8]); double risk=StringToDouble(v[9]),spread=StringToDouble(v[10]);
      if(StringLen(v[5])>3 || StringToInteger(v[5])>100 || StringLen(v[8])>9 || offset>999999999 ||
         (double)InpMagicNumber+(double)offset>9007199254740991.0 ||
         !MathIsValidNumber(risk) || risk<=0 || risk>100 || !MathIsValidNumber(spread) || spread<=0 || spread>15) return false;
      int count=ArraySize(tags);
      for(int i=0;i<count;i++) if(tags[i]==v[1] || offsets[i]==offset) return false;
      ArrayResize(tags,count+1); ArrayResize(offsets,count+1); tags[count]=v[1]; offsets[count]=offset;
     }
   return FileSeek(handle,0,SEEK_SET);
  }

void PollProducerRegistry()
  {
   static ulong last=0;
   static ulong healthLog=0;
   datetime now=TimeLocal();
   ulong monotonic=GetTickCount64();
   if(last!=0 && monotonic-last<(ulong)MathMax(1,InpCsvPollSec)*1000) return;
   last=monotonic;
   bool healthDue=(healthLog==0 || monotonic-healthLog>=60000);
   int common=(InpCsvCommonFolder?FILE_COMMON:0);
   string ownerPrefix="SB_OWNER_"+IntegerToString(AccountInfoInteger(ACCOUNT_LOGIN))+"_"+IntegerToString((long)InpMagicNumber)+"_";
   for(int n=GlobalVariablesTotal()-1;n>=0;n--)
     {
      string gv=GlobalVariableName(n);
      if(StringFind(gv,ownerPrefix)!=0) continue;
      g_activeMagic=(ulong)GlobalVariableGet(gv);
      ManageOpenPositions1R();
     }
   int c=FileOpen(InpProducerRegistry,FILE_READ|FILE_TXT|FILE_ANSI|FILE_SHARE_READ|common);
   if(c==INVALID_HANDLE) { Print("REGISTRY_UNAVAILABLE: entries blocked"); return; }
   // Validate the entire locked file before evaluating its first enabled row.
   if(!ValidateProducerRegistry(c)) { FileClose(c); Print("REGISTRY_INVALID: all new entries blocked"); return; }
   string tags[]; ulong magics[];
   while(!FileIsEnding(c))
     {
      string line=FileReadString(c), v[];
      if(StringSplit(line,',',v)!=12 || v[0]=="enabled") continue;
      long offset=StringToInteger(v[8]);
      double risk=StringToDouble(v[9]), spread=StringToDouble(v[10]);
      if(offset<0 || risk<=0 || risk>100 || spread<=0 || spread>15) continue;
      g_activeMagic=InpMagicNumber+(ulong)offset; g_activeRisk=risk;
      g_spreadLimit=spread; g_producerShadow=(v[11]!="0");
      bool duplicate=false;
      for(int k=0;k<ArraySize(tags);k++)
         if(tags[k]==v[1] || magics[k]==g_activeMagic) duplicate=true;
      if(duplicate) { Print("REGISTRY_DUPLICATE: ",v[1]); continue; }
      int k=ArraySize(tags); ArrayResize(tags,k+1); ArrayResize(magics,k+1);
      tags[k]=v[1]; magics[k]=g_activeMagic;
      // Disabled rows still retain management of existing positions.
      GlobalVariableSet(ownerPrefix+IntegerToString((long)g_activeMagic),(double)g_activeMagic);
      ManageOpenPositions1R();
      if(v[0]!="1") continue;
      if(healthDue)
        {
         int hb=FileOpen("Heartbeat_"+v[1]+".csv",FILE_READ|FILE_TXT|FILE_ANSI|FILE_SHARE_READ|FILE_SHARE_WRITE|common);
         datetime stamp=0;
         if(hb!=INVALID_HANDLE) { stamp=(datetime)StringToInteger(FileReadString(hb)); FileClose(hb); }
         SignalRow health; ZeroMemory(health); health.sourceTag=v[1]; health.serverTime=BusServerNow();
         string heartbeat=(stamp>now+5)?"HEARTBEAT:CLOCK_SKEW":
                           (stamp<=0 || now-stamp>InpHeartbeatMaxAgeSec)?"HEARTBEAT:STALLED_OR_MISSING":"HEARTBEAT:ALIVE_NO_SIGNAL";
         AppendFunnelCsv(health,heartbeat);
         PrintFormat("BUS_TIME_HEALTH source=%s server=%s local=%s last_tick_age_sec=%d heartbeat_age_sec=%d",
                     v[1],TimeToString(BusServerNow(),TIME_DATE|TIME_SECONDS),
                     TimeToString(now,TIME_DATE|TIME_SECONDS),(int)(BusServerNow()-TimeCurrent()),(int)(now-stamp));
        }
      string name; long search=FileFindFirst(v[2],name,common);
      if(search==INVALID_HANDLE) continue;
      do
        {
         int h=FileOpen(name,FILE_READ|FILE_TXT|FILE_ANSI|FILE_SHARE_READ|FILE_SHARE_WRITE|common);
         if(h==INVALID_HANDLE) continue;
         while(!FileIsEnding(h))
           {
            SignalRow row;
            if(!ParseRow(FileReadString(h),row) || row.signalId=="" || row.sourceTag!=v[1]) continue;
            // Reject outside the replay horizon BEFORE claiming: archived/compacted IDs cannot re-fire.
            datetime serverNow=BusServerNow();
            if(row.barTime<serverNow-BUS_REPLAY_DAYS*86400 || row.barTime>serverNow+InpWatermarkFutureTolSec) continue;
            if(!ClaimBusSignal(row)) continue;
            string outcome="";
            if(!ListContains(v[3],row.symbol)) outcome="FILTER:symbol";
            else if(!ListContains(v[4],row.strategy)) outcome="FILTER:strategy";
            else if(!ListContains(v[7],row.status) || !ListContains(InpAllowedStatus,row.status)) outcome="FILTER:status";
            else if(row.score<MathMax(InpMinScore,(int)StringToInteger(v[5]))) outcome="FILTER:score";
            else if(row.validUntil<=serverNow) outcome="EXPIRED";
            else if(InpUseExternalGate && !BusGateAllows(row.symbol,now)) outcome="GATE:VETO";
            else TryPlaceSignalOrder(row.symbol,row.direction=="BUY"?1:-1,row.sl,row.tp,row.strategy,outcome);
            AppendFunnelCsv(row,outcome+" id="+row.signalId+" remaining_sec="+IntegerToString((long)(row.validUntil-serverNow))+
                           " event_age_sec="+IntegerToString((long)(serverNow-row.serverTime)));
           }
         FileClose(h);
        }
      while(FileFindNext(search,name));
      FileFindClose(search);
     }
   FileClose(c);
   if(healthDue) healthLog=monotonic;
   // Rate limit health logging across all rows, using a separate minute latch.
  }


int probeFile=INVALID_HANDLE;
int probeFailures=0;
bool probeDone=false;
void CheckProbe(bool passed,string name,string detail="") {
 StringReplace(detail,",",";"); StringReplace(detail,"\r"," "); StringReplace(detail,"\n"," ");
 FileWrite(probeFile,name,passed?1:0,detail); FileFlush(probeFile);
 Print("BUS_NATIVE_PROBE ",name," ",passed?"PASS":"FAIL"," ",detail);
 if(!passed) probeFailures++;
}
void RunProbe(datetime bar) {
 probeFile=FileOpen("Probe_Results.csv",FILE_WRITE|FILE_CSV|FILE_ANSI,',',CP_UTF8);
 if(probeFile==INVALID_HANDLE) { Print("BUS_NATIVE_PROBE_RESULT_OPEN_FAILED"); return; }
 FileWrite(probeFile,"case","passed","detail");
 CheckProbe(AdapterOnInit()==INIT_SUCCEEDED,"producer_init");
 ResetLastError();
 int second=FileOpen("Writer_BTC_H4RCL.lock",FILE_READ|FILE_WRITE|FILE_BIN);
 CheckProbe(second==INVALID_HANDLE,"exclusive_writer_contender",IntegerToString(GetLastError()));
 if(second!=INVALID_HANDLE) FileClose(second);
 second=FileOpen("Lock_BTC_H4RCL.lck",FILE_READ|FILE_WRITE|FILE_BIN);
 CheckProbe(second==INVALID_HANDLE,"exclusive_adapter_contender");
 if(second!=INVALID_HANDLE) FileClose(second);
 MqlTick tick; SymbolInfoTick("BTCUSD",tick);
 double distance=MathMax(SymbolInfoDouble("BTCUSD",SYMBOL_TRADE_TICK_SIZE)*100,(tick.ask-tick.bid)*20);
 a_g_pendingBar=bar; a_g_pendingDirection="BUY"; a_g_pendingScore=100;
 a_g_pendingEntry=tick.ask; a_g_pendingSl=tick.ask-distance; a_g_pendingTp=tick.ask+2*distance;
 string bus="Signals_BTC_H4RCL_"+NyDate(bar)+".csv";
 CheckProbe(!FileIsExist(bus),"clean_bus_sandbox");
 InpEmitCsv=false;
 CheckProbe(EmitRow() && !FileIsExist(bus),"preview_without_bus_mutation");
 InpEmitCsv=true;
 CheckProbe(EmitRow(),"production_emit_row");
 int h=FileOpen(bus,FILE_READ|FILE_TXT|FILE_ANSI|FILE_SHARE_READ,',',CP_UTF8);
 string header="",line="";
 if(h!=INVALID_HANDLE) { header=FileReadString(h); line=FileReadString(h); FileClose(h); }
 string fields[];
 CheckProbe(StringSplit(line,',',fields)==15 && StringFind(line,"\"")<0,"native_csv_15_unquoted_fields",line);
 SignalRow parsed;
 bool parsedOk=ParseRow(line,parsed);
 CheckProbe(parsedOk && parsed.sourceTag=="BTC_H4RCL" && parsed.strategy=="H4_RCL" && parsed.direction=="BUY", "production_consumer_parser");
 AdapterOnDeinit(REASON_REMOVE);
 h=FileOpen("Writer_BTC_H4RCL.lock",FILE_READ|FILE_WRITE|FILE_BIN);
 CheckProbe(h!=INVALID_HANDLE,"writer_reopen_after_deinit"); if(h!=INVALID_HANDLE) FileClose(h);
 h=FileOpen("Lock_BTC_H4RCL.lck",FILE_READ|FILE_WRITE|FILE_BIN);
 CheckProbe(h!=INVALID_HANDLE,"adapter_reopen_after_deinit"); if(h!=INVALID_HANDLE) FileClose(h);
 h=FileOpen("Signal_Producers.csv",FILE_WRITE|FILE_TXT|FILE_ANSI,',',CP_UTF8);
 if(h!=INVALID_HANDLE) {
  FileWriteString(h,"enabled,source_tag,file_pattern,symbols,allowed_strategies,min_score,producer_version,allowed_status,magic_offset,risk_pct_override,max_spread_sl_pct,shadow\r\n");
  FileWriteString(h,"1,BTC_H4RCL,Signals_BTC_H4RCL_*.csv,BTCUSD,H4_RCL,70,test,PRIME;GOOD,10000,0.25,15,1\r\n");
  FileClose(h);
 }
 CheckProbe(ConsumerOnInit()==INIT_SUCCEEDED,"consumer_init_hard_disarmed");
 PollProducerRegistry();
 CheckProbe(g_activeMagic==InpMagicNumber+10000 && MathAbs(g_activeRisk-0.25)<0.000001,"consumer_magic_and_risk_context");
 h=FileOpen("Scalp_AutoEntry_Funnel.csv",FILE_READ|FILE_TXT|FILE_ANSI,',',CP_UTF8);
 string funnel="";
 if(h!=INVALID_HANDLE) { while(!FileIsEnding(h)) funnel+=FileReadString(h)+"\n"; FileClose(h); }
 CheckProbe(StringFind(funnel,"BTC_H4RCL,BTCUSD,H4_RCL,BUY")>=0 && StringFind(funnel,"DISARMED")>=0,"funnel_attribution_disarmed",funnel);
 CheckProbe(parsedOk && !ClaimBusSignal(parsed),"durable_duplicate_claim_rejected");
 CheckProbe(PositionsTotal()==0 && OrdersTotal()==0,"no_orders_or_positions");
 ConsumerOnDeinit(REASON_REMOVE);
 FileClose(probeFile); probeFile=INVALID_HANDLE;
 Print("BUS_NATIVE_PROBE_COMPLETE failures=",probeFailures);
}
int OnInit() { return MQLInfoInteger(MQL_TESTER)?INIT_SUCCEEDED:INIT_FAILED; }
void OnTimer() {}
void OnTick() {
 if(probeDone) return;
 datetime bar=iTime("BTCUSD",PERIOD_M5,1);
 if(bar<=0 || ServerNow()<bar+300 || ServerNow()>=bar+390) return;
 probeDone=true; RunProbe(bar); ExpertRemove();
}
void OnDeinit(const int reason) {
 AdapterOnDeinit(reason); ConsumerOnDeinit(reason);
 if(probeFile!=INVALID_HANDLE) FileClose(probeFile);
}
