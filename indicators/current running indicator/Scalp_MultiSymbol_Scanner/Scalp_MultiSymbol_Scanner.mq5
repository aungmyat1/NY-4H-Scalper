//+------------------------------------------------------------------+
//|                                   Scalp_MultiSymbol_Scanner.mq5 |
//|  24/7 condition ranker + 4 closed-M5 strategy alert detectors:   |
//|  TREND_PB (trend pullback), RNG_FADE (range mean-reversion),      |
//|  NY4H_RECL (NY 00-04 range sweep & reclaim), BRK_EXP (breakout).  |
//+------------------------------------------------------------------+
#property copyright "Scalp Scanner"
#property link      ""
#property version   "1.27"
#include "Scalp_Scanner_Reclaim.mqh"
#include "AI_SnapshotWriter.mqh"
#property indicator_chart_window
#property indicator_plots 0

enum ENUM_STRAT_ID
  {
   STRAT_NONE     = -1,
   STRAT_TREND_PB = 0,
   STRAT_RNG_FADE = 1,
   STRAT_NY4H_RCL = 2,
   STRAT_BRK_EXP  = 3
  };

//--- Inputs: watchlist & ranker
input string          InpSymbols        = "EURUSD-VIP,GBPUSD-VIP,USDJPY-VIP,USDCHF-VIP,XAUUSD-VIP,BTCUSD,ETHUSD"; // Watchlist (comma-separated)
input ENUM_TIMEFRAMES InpExecTf         = PERIOD_M5;                      // Execution TF for spread, ATR & detectors
input int             InpAtrPeriod      = 14;                             // ATR period on execution TF
input int             InpAtrBaselineBars= 20;                             // Rolling bars for ATR baseline
input double          InpSlAtrMult      = 1.0;                            // Stop-loss multiple of ATR (SL = Mult * ATR)
input double          InpMaxSpreadRatio = 0.15;                           // Max allowed Spread / SL ratio (0.15 = 15%)
input double          InpMaxSpikeAtrMult= 3.0;                            // Skip bar if closed range > Mult * ATR (0 = off)
input ENUM_TIMEFRAMES InpBiasTf         = PERIOD_H1;                      // Bias timeframe
input int             InpEmaPeriod      = 50;                             // Bias EMA period on InpBiasTf
input ENUM_TIMEFRAMES InpAdxTf          = PERIOD_M15;                     // Regime timeframe for ADX
input int             InpAdxPeriod      = 14;                             // ADX period
input double          InpAdxTrendMin    = 22.0;                           // ADX threshold for TREND regime
input double          InpAdxRangeMax    = 18.0;                           // ADX threshold for RANGE regime
input int             InpTickWindowSec  = 60;                             // Recent tick activity window (seconds)
input int             InpTickBaseMult   = 5;                              // Baseline window multiplier (5 * 60s = 5m avg/min)

//--- Inputs: strategy parameters
input int             InpPbEmaPeriod    = 20;                             // M5 EMA period for Trend Pullback
input double          InpPbPullTolAtr   = 0.25;                           // Pullback tolerance = Mult * ATR
input double          InpPbAtrStopMult  = 0.25;                           // Trend Pullback SL buffer = Mult * ATR
input double          InpPbTargetR      = 2.0;                            // Trend Pullback target multiple of risk
input int             InpRangeBars      = 24;                             // Lookback M5 bars for Range Mean-Reversion
input double          InpMinRangeAtrMult= 1.50;                           // Min range width = Mult * ATR for RNG_FADE
input int             InpNyServerShift  = -7;                             // Fallback NY offset from server (hours) when AutoDst=off
input bool            InpAutoDstNY      = true;                           // Compute US EST/EDT offset dynamically
input int             InpSessionEndHourNY = 16;                           // NY session end hour for NY4H Sweep-Reclaim
input bool            InpSkipNyWeekend  = true;                           // Skip NY Sat/Sun for FX/metals (crypto exempt)
input int             InpMaxReclaimBars = 12;                             // Max M5 bars to reclaim after sweep
input bool            InpNy4hBuildRangeFromM5 = true;                     // NY4H range: true = 48x M5 bars, false = 4x H1
input bool            InpNy4hUseH1Bias  = false;                          // NY4H bias gate: false = pure M5 reclaim
input int             InpNy4hRangeStartMin = 0;                           // NY4H range start, minutes from 00:00 NY
input int             InpNy4hRangeEndMin = 240;                           // NY4H range end, minutes from 00:00 NY
input bool            InpNy4hArmOnWick  = false;                          // NY4H arming: true = wick sweep, false = M5 close
input double          InpNy4hAtrMult    = 0.25;                           // NY4H stop buffer = mult * ATR + spread
input double          InpNy4hTargetR    = 2.0;                            // NY4H target multiple of risk
input double          InpSqueezeAtrMult = 0.80;                           // Prior-bar compression: ATR_prev <= Mult * baseline
input int             InpBreakoutBars   = 12;                             // Lookback M5 bars for Breakout channel
input double          InpBreakoutRangeMult = 1.15;                        // Breakout bar range >= Mult * ATR
input double          InpBrkMinBodyAtrMult = 0.0;                         // Breakout body >= Mult * ATR (0 = off)
input double          InpBrkAtrStopMult = 1.0;                            // Breakout SL = Mult * ATR
input double          InpBrkTargetR     = 2.0;                            // Breakout target multiple of risk
input double          InpTargetR        = 2.0;                            // Target multiple of risk (RNG_FADE)

//--- Inputs: alerts & display
input int             InpScanIntervalSec= 2;                              // Timer scan interval (sec)
input int             InpRedrawGuardSec = 1;                              // Minimum seconds between chart redraws
input bool            InpPopupAlert     = true;                           // Popup Alert() on new closed-M5 trigger
input bool            InpPushAlert      = false;                          // Mobile SendNotification() on new trigger
input bool            InpLogCsv         = true;                           // Append triggered signals to CSV in MQL5/Files
input string          InpCsvFileName    = "Scalp_Scanner_Signals.csv";    // Legacy compatibility input; v2 uses Signals_<source_tag>_<date>.csv
input string          InpCsvSourceTag   = "GOLD";                             // Stable producer ID; letters/digits/underscore/hyphen only
input int             InpSignalValidSec = 90;                             // Validity after execution bar CLOSE, not after restart
input int             InpMaxQuoteAgeSec = 120;                            // Block stale quotes / market-closed replay
input int             InpCornerX        = 14;                             // Dashboard X offset (px)
input int             InpCornerY        = 26;                             // Dashboard Y offset (px)
input int             InpFontSize       = 9;                              // Dashboard font size

//--- Per-symbol runtime state
input bool   InpExportAiSnapshots = true; // Optional non-trading closed M5/H1 JSON telemetry
input string InpAiSignalDir = "AI_Agent\\signals"; // Relative to MQL5/Files

struct SymbolScanItem
  {
   string   symbol;
   int      atrHandle;
   int      adxHandle;
   int      h1EmaHandle;
   int      m5EmaHandle;
   bool     valid;
   int      score;         // 0..100 composite condition score
   double   spreadRatio;   // Spread / SL distance
   double   atrRatio;      // Current ATR / Baseline ATR
   double   adxValue;      // Current ADX
   string   regimeTag;     // TREND / RANGE / MID
   double   tickRatio;     // Recent tick rate / baseline tick rate
   string   statusTag;     // PRIME / GOOD / WATCH / SKIP
   string   lastStratTag;  // Last strategy that fired on a closed M5 bar
   string   lastDirTag;    // BUY / SELL for that strategy
   datetime lastSignalTime;// Timestamp of the last triggered signal
   datetime lastProcessedBar;
   bool publishFailed;
   AISnapshotData aiPending;
   bool aiPendingWrite;
   datetime aiFailedBar;
   string diagnostic;
   datetime lastAlertBar[4];
   color    rowColor;
  };

//--- Most recent alert, rendered as a HUD line
struct ScannerLastAlert
  {
   datetime alertTime;
   string   symbol;
   string   strategy;
   string   status;
   double   entry;
   double   sl;
   double   tp;
   int      digits;
  };

//--- Globals
SymbolScanItem   g_items[];
ScannerLastAlert g_lastAlert;
datetime         g_lastScanTime   = 0;
ulong            g_lastRedrawMs   = 0;
string           g_prefix         = "SCALP_SCAN_";

//+------------------------------------------------------------------+
//| Short timeframe name (PERIOD_M15 -> M15)                         |
//+------------------------------------------------------------------+
string ShortTf(const ENUM_TIMEFRAMES tf)
  {
   string s = EnumToString(tf);
   StringReplace(s, "PERIOD_", "");
   return s;
  }

//+------------------------------------------------------------------+
//| Timeframe duration in seconds                                    |
//+------------------------------------------------------------------+
int TfSeconds(const ENUM_TIMEFRAMES tf)
  {
   return PeriodSeconds(tf);
  }

//+------------------------------------------------------------------+
//| Format a datetime as HH:MM, or "--:--" when unset                |
//+------------------------------------------------------------------+
string FormatHhMm(const datetime t)
  {
   if(t <= 0)
      return "--:--";
   return TimeToString(t, TIME_MINUTES);
  }

//+------------------------------------------------------------------+
//| Clamp helper                                                     |
//+------------------------------------------------------------------+
double ClampDbl(const double v, const double lo, const double hi)
  {
   if(v < lo)
      return lo;
   if(v > hi)
      return hi;
   return v;
  }

//+------------------------------------------------------------------+
//| US Eastern offset (EST -5h / EDT -4h) for a UTC-referenced time  |
//+------------------------------------------------------------------+
int UsEasternOffsetSec(const datetime refTime)
  {
   MqlDateTime dt;
   TimeToStruct(refTime, dt);
   int year = dt.year;

   // DST starts 02:00 local EST on the second Sunday of March = 07:00 UTC
   MqlDateTime m;
   ZeroMemory(m);
   m.year = year; m.mon = 3; m.day = 1;
   TimeToStruct(StructToTime(m), m);
   m.day  = ((7 - m.day_of_week) % 7 + 1) + 7;
   m.hour = 7; m.min = 0; m.sec = 0;
   datetime dstStartUtc = StructToTime(m);

   // DST ends 02:00 local EDT on the first Sunday of November = 06:00 UTC
   ZeroMemory(m);
   m.year = year; m.mon = 11; m.day = 1;
   TimeToStruct(StructToTime(m), m);
   m.day  = (7 - m.day_of_week) % 7 + 1;
   m.hour = 6; m.min = 0; m.sec = 0;
   datetime dstEndUtc = StructToTime(m);

   return (refTime >= dstStartUtc && refTime < dstEndUtc) ? (-4 * 3600) : (-5 * 3600);
  }

//+------------------------------------------------------------------+
//| NY <-> server shift. Manual mode uses InpNyServerShift hours;     |
//| auto mode derives the broker GMT offset then applies US Eastern.  |
//+------------------------------------------------------------------+
long NyShiftSeconds(const datetime anchorServerTime)
  {
   if(!InpAutoDstNY)
      return (long)InpNyServerShift * 3600;

   if(MQLInfoInteger(MQL_TESTER)) return (long)InpNyServerShift * 3600;
   datetime nowSrv = TimeTradeServer();
   datetime nowGmt = TimeGMT();
   if(nowSrv <= 0 || nowGmt <= 0)
      return (long)InpNyServerShift * 3600;

   long srvMinusGmt = (long)MathRound((double)((long)nowSrv-(long)nowGmt)/900.0)*900;
   datetime anchor  = (anchorServerTime > 0) ? anchorServerTime : nowSrv;
   long nyMinusGmt  = (long)UsEasternOffsetSec((datetime)((long)anchor - srvMinusGmt));
   return nyMinusGmt - srvMinusGmt;
  }

datetime NyFromServer(const datetime t)
  {
   return (datetime)((long)t + NyShiftSeconds(t));
  }

datetime ServerFromNy(const datetime t)
  {
   datetime provisional = (datetime)((long)t - NyShiftSeconds(TimeCurrent()));
   return (datetime)((long)t - NyShiftSeconds(provisional));
  }

datetime DayStart(const datetime t)
  {
   MqlDateTime dt;
   TimeToStruct(t, dt);
   dt.hour = 0;
   dt.min  = 0;
   dt.sec  = 0;
   return StructToTime(dt);
  }

bool IsCryptoSymbol(const string sym)
  {
   if((ENUM_SYMBOL_SECTOR)SymbolInfoInteger(sym, SYMBOL_SECTOR)==SECTOR_CURRENCY_CRYPTO) return true;
   // Some brokers leave SYMBOL_SECTOR unspecified on CFD crypto symbols.
   string base=SymbolInfoString(sym,SYMBOL_CURRENCY_BASE);
   if(base=="BTC" || base=="ETH" || base=="XBT") return true;
   string name=sym; StringToUpper(name);
   return StringFind(name,"BTC")==0 || StringFind(name,"ETH")==0 || StringFind(name,"XBT")==0;
  }

bool IsNyWeekend(const datetime nyTime, const string sym)
  {
   if(!InpSkipNyWeekend || IsCryptoSymbol(sym))
      return false;
   MqlDateTime dt;
   TimeToStruct(nyTime, dt);
   return (dt.day_of_week == 0 || dt.day_of_week == 6);
  }

//+------------------------------------------------------------------+
//| Rolling ATR baseline from the execution-TF ATR handle (1..bars)  |
//+------------------------------------------------------------------+
double CalcAtrBaseline(const int atrHandle, const int bars)
  {
   if(atrHandle == INVALID_HANDLE || bars <= 0)
      return 0.0;

   double buf[];
   ArraySetAsSeries(buf, true);
   int n = CopyBuffer(atrHandle, 0, 1, bars, buf);
   if(n != bars)
      return 0.0;

   double sum = 0.0;
   for(int i = 0; i < n; i++)
      sum += buf[i];
   return sum / n;
  }

//+------------------------------------------------------------------+
//| Recent vs baseline tick activity ratio                           |
//+------------------------------------------------------------------+
double CalcTickRatio(const string sym, const datetime nowServer)
  {
   int winSec = MathMax(10, InpTickWindowSec);
   int mult   = MathMax(2, InpTickBaseMult);

   ulong recFrom = (ulong)((long)nowServer - winSec) * 1000;
   ulong toMs    = (ulong)nowServer * 1000 + 999;
   ulong basFrom = (ulong)((long)nowServer - (long)(winSec * mult)) * 1000;

   MqlTick recTicks[];
   MqlTick basTicks[];
   int recCnt = CopyTicksRange(sym, recTicks, COPY_TICKS_ALL, recFrom, toMs);
   int basCnt = CopyTicksRange(sym, basTicks, COPY_TICKS_ALL, basFrom, recFrom - 1);

   if(recCnt < 0)
      recCnt = 0;
   if(basCnt <= 0)
      return (recCnt > 0) ? 1.0 : 0.0;

   double avgBase = (double)basCnt / (double)(mult - 1);
   if(avgBase <= 0.0)
      return (recCnt > 0) ? 1.0 : 0.0;

   return (double)recCnt / avgBase;
  }

//+------------------------------------------------------------------+
//| Bias EMA vs close, anchored to the last COMPLETED bias-TF bar.   |
//| Using refTime directly would read a mid-bar forming candle and    |
//| flip the bias mid-hour. +1 BULL, -1 BEAR, 0 FLAT.                |
//+------------------------------------------------------------------+
int GetBiasAt(const string sym, const int emaHandle, const ENUM_TIMEFRAMES tf,
              const datetime refTime)
  {
   if(emaHandle == INVALID_HANDLE)
      return 0;

   int shift=iBarShift(sym,tf,refTime,false);
   if(shift<0) return 0;
   datetime open=iTime(sym,tf,shift);
   if(open+PeriodSeconds(tf)>refTime) shift++;
   double emaBuf[];
   MqlRates rates[];
   if(CopyBuffer(emaHandle,0,shift,1,emaBuf)!=1 || CopyRates(sym,tf,shift,1,rates)!=1)
      return 0;
   if(rates[0].close > emaBuf[0])
      return +1;
   if(rates[0].close < emaBuf[0])
      return -1;
   return 0;
  }

//+------------------------------------------------------------------+
//| Build the NY range window (default 00:00-04:00) from M5 or H1    |
//+------------------------------------------------------------------+
bool BuildNy4HRange(const string sym, const datetime nowServer,
                    double &outRh, double &outRl,
                    datetime &outCutoffNy, datetime &outEndNy)
  {
   outRh = 0.0;
   outRl = 0.0;

   datetime nyNow = NyFromServer(nowServer);
   datetime nyDay = DayStart(nyNow);
   outCutoffNy = nyDay + (datetime)((long)InpNy4hRangeEndMin * 60);
   outEndNy    = nyDay + (datetime)((long)InpSessionEndHourNY * 3600);

   if(IsNyWeekend(nyDay, sym) || nyNow < outCutoffNy)
      return false;

   datetime winStartNy = nyDay + (datetime)((long)InpNy4hRangeStartMin * 60);
   datetime winEndNy   = outCutoffNy;
   ENUM_TIMEFRAMES tf  = InpNy4hBuildRangeFromM5 ? PERIOD_M5 : PERIOD_H1;
   int tfSec           = PeriodSeconds(tf);

   MqlRates rates[];
   ArraySetAsSeries(rates, true);
   int cnt = CopyRates(sym, tf, ServerFromNy(winStartNy), ServerFromNy(winEndNy) - 1, rates);
   if(cnt <= 0)
      return false;

   double rh = -DBL_MAX;
   double rl = DBL_MAX;
   int matched = 0;

   for(int i = 0; i < cnt; i++)
     {
      datetime barNy = NyFromServer(rates[i].time);
      if(barNy < winStartNy || barNy >= winEndNy)
         continue;
      if((rates[i].time + tfSec) > nowServer) // bar not fully closed yet
         return false;
      if(rates[i].high > rh)
         rh = rates[i].high;
      if(rates[i].low < rl)
         rl = rates[i].low;
      matched++;
     }

   int minBars = InpNy4hBuildRangeFromM5
                 ? MathMax(1, (int)MathFloor(((InpNy4hRangeEndMin - InpNy4hRangeStartMin) / 5) * 0.80))
                 : MathMax(1,(int)MathCeil((double)(InpNy4hRangeEndMin-InpNy4hRangeStartMin)/60.0*0.80));

   if(matched < minBars || rh <= rl)
      return false;

   outRh = rh;
   outRl = rl;
   return true;
  }

//+------------------------------------------------------------------+
//| Format a datetime as YYYY-MM-DD                                  |
//+------------------------------------------------------------------+
string FormatYyyyMmDd(const datetime t)
  {
   MqlDateTime dt;
   TimeToStruct(t, dt);
   return StringFormat("%04d-%02d-%02d", dt.year, dt.mon, dt.day);
  }

//+------------------------------------------------------------------+
//| Build a NY-dated CSV path: <base>_YYYY-MM-DD.csv in MQL5/Files   |
//+------------------------------------------------------------------+
string BuildNyDailyCsvName(const string baseName, const datetime nyRefTime)
  {
   string cleanBase = baseName;
   StringTrimLeft(cleanBase);
   StringTrimRight(cleanBase);
   if(StringLen(cleanBase) == 0)
      cleanBase = "Scalp_Scanner_Signals.csv";

   string dateTag = FormatYyyyMmDd(nyRefTime);
   int len = StringLen(cleanBase);
   if(len >= 4 && StringCompare(StringSubstr(cleanBase, len - 4, 4), ".csv", false) == 0)
      return StringSubstr(cleanBase, 0, len - 4) + "_" + dateTag + ".csv";

   return cleanBase + "_" + dateTag + ".csv";
  }

//+------------------------------------------------------------------+
//| Append a triggered signal row to the NY-dated CSV                |
//+------------------------------------------------------------------+
bool AppendSignalCsv(const SymbolScanItem &it, const string stratTag, const string dirTag,
                     const datetime barTime, const double entry, const double sl, const double tp)
  {
   if(!InpLogCsv) return true;

   datetime nowSrv = TimeTradeServer();
   if(nowSrv<=0) nowSrv=TimeCurrent();
   datetime nyRef  = (barTime > 0) ? NyFromServer(barTime) : NyFromServer(nowSrv);
   string fileName = BuildNyDailyCsvName("Signals_"+InpCsvSourceTag+".csv", nyRef);

   ResetLastError();
   int handle = FileOpen(fileName, FILE_READ | FILE_WRITE | FILE_CSV | FILE_ANSI | FILE_SHARE_READ, ',', CP_UTF8);
   if(handle == INVALID_HANDLE)
     {
      PrintFormat("Warning: FileOpen failed for '%s' (err=%d)", fileName, GetLastError());
      return false;
     }

   bool isEmpty = (FileSize(handle) == 0);
   FileSeek(handle, 0, SEEK_END);

   if(isEmpty)
     {
      if(FileWrite(handle,"schema_ver","signal_id","event_time","bar_time","symbol","tf","strategy","source_tag","direction","status","score","entry","sl","tp","valid_until")==0) { FileClose(handle); return false; }
     }
   int digits=(int)SymbolInfoInteger(it.symbol,SYMBOL_DIGITS);
   string id=it.symbol+"|"+stratTag+"|"+IntegerToString((long)barTime)+"|"+dirTag;
   uint written=FileWrite(handle,"2",id,TimeToString(nowSrv,TIME_DATE|TIME_SECONDS),
             TimeToString(barTime,TIME_DATE|TIME_SECONDS),it.symbol,EnumToString(InpExecTf),stratTag,
             InpCsvSourceTag,dirTag,it.statusTag,it.score,DoubleToString(entry,digits),
             DoubleToString(sl,digits),DoubleToString(tp,digits),
             TimeToString(barTime+PeriodSeconds(InpExecTf)+InpSignalValidSec,TIME_DATE|TIME_SECONDS));
   FileFlush(handle);
   int err=GetLastError();
   FileClose(handle);
   if(written==0 || err!=0) { PrintFormat("SIGNAL_WRITE_FAILED %s err=%d",id,err); return false; }
   return true;
  }

//+------------------------------------------------------------------+
//| Emit an alert once per (strategy, closed M5 bar)                 |
//+------------------------------------------------------------------+
void MaybeEmitSignal(SymbolScanItem &it, const ENUM_STRAT_ID stratId, const string stratTag,
                     const string dirTag, const datetime barTime,
                     const double entry, const double sl, const double tp)
  {
   int sIdx = (int)stratId;
   if(sIdx < 0 || sIdx > 3)
      return;
   if(barTime <= it.lastAlertBar[sIdx])
      return;

   // Do not consume a strategy trigger when publication fails; retry this bar.
   if(!AppendSignalCsv(it,stratTag,dirTag,barTime,entry,sl,tp))
     { it.publishFailed=true; return; }
   it.lastAlertBar[sIdx] = barTime;
   it.lastStratTag       = stratTag;
   it.lastDirTag         = dirTag;
   it.lastSignalTime     = barTime;


   int digits = (int)SymbolInfoInteger(it.symbol, SYMBOL_DIGITS);
   if(digits <= 0)
      digits = 5;

   g_lastAlert.alertTime = TimeCurrent();
   g_lastAlert.symbol    = it.symbol;
   g_lastAlert.strategy  = stratTag;
   g_lastAlert.status    = dirTag;
   g_lastAlert.entry     = entry;
   g_lastAlert.sl        = sl;
   g_lastAlert.tp        = tp;
   g_lastAlert.digits    = digits;

   string msg=StringFormat("[%s] %s %s | score=%d status=%s | entry=%s SL=%s TP=%s | expires=%s",
                           it.symbol,stratTag,dirTag,it.score,it.statusTag,
                           DoubleToString(entry,digits),DoubleToString(sl,digits),DoubleToString(tp,digits),
                           TimeToString(barTime+PeriodSeconds(InpExecTf)+InpSignalValidSec,TIME_DATE|TIME_SECONDS));
   Print(msg);
   if(InpPopupAlert) Alert(msg);
   if(InpPushAlert && !SendNotification(msg)) PrintFormat("SIGNAL_NOTIFICATION_FAILED err=%d; CSV remains published",GetLastError());

  }

//+------------------------------------------------------------------+
//| Evaluate the four detectors on the last closed M5 bar            |
//+------------------------------------------------------------------+
// Snapshot retries use their own state and never gate CSV signals or bar state.
void RetryAiSnapshot(SymbolScanItem &it)
  {
   if(!InpExportAiSnapshots || !it.aiPendingWrite) return;
   if(AI_WriteSymbolSnapshot(InpAiSignalDir,it.aiPending))
     { it.aiPendingWrite=false; it.aiFailedBar=0; }
   else if(it.aiFailedBar!=it.aiPending.bar_time_broker)
     {
      PrintFormat("AI_SNAPSHOT_RETRY %s bar=%s; signal bus unaffected",it.symbol,
                  TimeToString(it.aiPending.bar_time_broker,TIME_DATE|TIME_SECONDS));
      it.aiFailedBar=it.aiPending.bar_time_broker;
     }
  }

void ExportSymbolSnapshotForAI(SymbolScanItem &it,const MqlRates &m5Closed)
  {
   if(!InpExportAiSnapshots) return;
   // Never label non-default timeframes/periods as H1 EMA50 / M5 ATR14.
   if(InpExecTf!=PERIOD_M5 || InpBiasTf!=PERIOD_H1 || InpEmaPeriod!=50 || InpAtrPeriod!=14) return;
   datetime cutoff=m5Closed.time+300;
   int shift=iBarShift(it.symbol,PERIOD_H1,cutoff,false);
   if(shift<0) return;
   datetime h1Time=iTime(it.symbol,PERIOD_H1,shift);
   if(h1Time+3600>cutoff) h1Time=iTime(it.symbol,PERIOD_H1,++shift);
   if(h1Time<=0 || h1Time+3600>cutoff) return;
   MqlRates h1[],confirmH1[],confirmM5[];
   double ema[],atr[];
   // Pin every read to its broker bar-open time, not a moving shift index.
   if(CopyRates(it.symbol,PERIOD_H1,h1Time,h1Time,h1)!=1 ||
      CopyBuffer(it.h1EmaHandle,0,h1Time,h1Time,ema)!=1 ||
      CopyBuffer(it.atrHandle,0,m5Closed.time,m5Closed.time,atr)!=1 ||
      CopyRates(it.symbol,PERIOD_H1,h1Time,h1Time,confirmH1)!=1 ||
      CopyRates(it.symbol,PERIOD_M5,m5Closed.time,m5Closed.time,confirmM5)!=1) return;
   if(h1[0].time!=h1Time || confirmH1[0].time!=h1Time ||
      confirmM5[0].time!=m5Closed.time || confirmM5[0].open!=m5Closed.open ||
      confirmM5[0].high!=m5Closed.high || confirmM5[0].low!=m5Closed.low ||
      confirmM5[0].close!=m5Closed.close || confirmH1[0].open!=h1[0].open ||
      confirmH1[0].high!=h1[0].high || confirmH1[0].low!=h1[0].low ||
      confirmH1[0].close!=h1[0].close) return;
   if(!AI_IsFinitePositive(h1[0].open) || !AI_IsFinitePositive(h1[0].high) ||
      !AI_IsFinitePositive(h1[0].low) || h1[0].high<MathMax(h1[0].open,h1[0].close) ||
      h1[0].low>MathMin(h1[0].open,h1[0].close)) return;
   MqlTick quote;
   long spread,digits;
   if(!SymbolInfoTick(it.symbol,quote) || !AI_IsFinitePositive(quote.bid) ||
      !AI_IsFinitePositive(quote.ask) || quote.ask<quote.bid ||
      !SymbolInfoInteger(it.symbol,SYMBOL_SPREAD,spread) ||
      !SymbolInfoInteger(it.symbol,SYMBOL_DIGITS,digits)) return;
   AISnapshotData snap; ZeroMemory(snap);
   snap.broker_symbol=it.symbol;
   snap.scanner_name=MQLInfoString(MQL_PROGRAM_NAME);
   snap.bar_time_broker=m5Closed.time; snap.h1_bar_time_broker=h1Time;
   snap.tick_time=quote.time; snap.server_time=TimeTradeServer(); snap.gmt_time=TimeGMT();
   snap.digits=(int)digits; snap.max_tick_age_sec=InpMaxQuoteAgeSec;
   snap.spread_points=spread; snap.h1_close=h1[0].close; snap.h1_ema50=ema[0];
   snap.h1_bias=h1[0].close>ema[0] ? "BULLISH" : h1[0].close<ema[0] ? "BEARISH" : "NEUTRAL";
   snap.m5_open=m5Closed.open; snap.m5_high=m5Closed.high;
   snap.m5_low=m5Closed.low; snap.m5_close=m5Closed.close; snap.m5_atr14=atr[0];
   snap.verdict_tag="EVALUATED";
   snap.notes="Existing scanner context; not an order or approved entry. Current offset is estimated, historical UTC unverified. Commission and funding unavailable.";
   if(!AI_ValidSnapshot(snap)) return;
   it.aiPending=snap; it.aiPendingWrite=true; // Latest completed evaluation supersedes an older failed export.
   RetryAiSnapshot(it);
  }

void EvaluateClosedM5Strategies(SymbolScanItem &it, const datetime nowServer,
                                const double atrCur, const double atrBase, const double spreadPrice)
  {
   MqlRates m5[];
   ArraySetAsSeries(m5, true); // index 0 = forming bar, index 1 = latest closed bar
   int lookback = MathMax(MathMax(InpRangeBars+2,InpBreakoutBars+2),86400/PeriodSeconds(InpExecTf)+2);

   int cnt = CopyRates(it.symbol, InpExecTf, 0, lookback, m5);
   if(cnt != lookback || atrCur <= 0.0)
     { it.diagnostic="EXECUTION_HISTORY_NOT_READY"; return; }

   datetime closedBarTime = m5[1].time;
   if(closedBarTime <= it.lastProcessedBar)
      return;
   datetime closeTime=closedBarTime+PeriodSeconds(InpExecTf);
   if(nowServer<closeTime || nowServer>=closeTime+InpSignalValidSec)
     { it.diagnostic="BAR_EXPIRED_OR_NOT_CLOSED"; return; }
   int biasShift=iBarShift(it.symbol,InpBiasTf,closeTime,false);
   if(biasShift<0) return;
   if(iTime(it.symbol,InpBiasTf,biasShift)+PeriodSeconds(InpBiasTf)>closeTime) biasShift++;
   double biasReady[],pbEmaBuf[];
   if(CopyBuffer(it.h1EmaHandle,0,biasShift,1,biasReady)!=1 ||
      CopyBuffer(it.m5EmaHandle,0,1,1,pbEmaBuf)!=1) return;
   if(biasReady[0]==EMPTY_VALUE || pbEmaBuf[0]==EMPTY_VALUE ||
      !MathIsValidNumber(biasReady[0]) || !MathIsValidNumber(pbEmaBuf[0])) return;
   it.publishFailed=false;

   //--- Spike guard on the closed bar
   double barRange = m5[1].high - m5[1].low;
   if(InpMaxSpikeAtrMult > 0.0 && barRange > (InpMaxSpikeAtrMult * atrCur))
     { it.lastProcessedBar=closedBarTime; it.diagnostic="SPIKE_GATE"; return; }

   double riskDist = atrCur * InpSlAtrMult;
   if(riskDist <= 0.0)
      return;

   int h1Bias = GetBiasAt(it.symbol, it.h1EmaHandle, InpBiasTf, closeTime);

   //--- 1. TREND_PB: pullback into M5 EMA + directional confirmation close
   if(ArraySize(pbEmaBuf)==1)
     {
      double emaPb     = pbEmaBuf[0];
      double pullTol   = InpPbPullTolAtr * atrCur;
      bool   bullClose = (m5[1].close > m5[1].open);
      bool   bearClose = (m5[1].close < m5[1].open);

      if(it.regimeTag == "TREND" && h1Bias == +1 && bullClose &&
         m5[1].close > emaPb && m5[1].low <= (emaPb + pullTol))
        {
               double sl    = MathMin(m5[1].low, emaPb) - (InpPbAtrStopMult * atrCur) - spreadPrice;
         double entry = m5[1].close;
         double risk  = entry - sl;
         if(risk > 0.0)
            MaybeEmitSignal(it, STRAT_TREND_PB, "TREND_PB", "BUY", closedBarTime,
                                  entry, sl, entry + InpPbTargetR * risk);
        }
      else if(it.regimeTag == "TREND" && h1Bias == -1 && bearClose &&
              m5[1].close < emaPb && m5[1].high >= (emaPb - pullTol))
        {
               double sl    = MathMax(m5[1].high, emaPb) + (InpPbAtrStopMult * atrCur) + spreadPrice;
         double entry = m5[1].close;
         double risk  = sl - entry;
         if(risk > 0.0)
            MaybeEmitSignal(it, STRAT_TREND_PB, "TREND_PB", "SELL", closedBarTime,
                                  entry, sl, entry - InpPbTargetR * risk);
        }
     }

   //--- 2. RNG_FADE: fade a boundary probe in a sufficiently wide range
   int rBars = MathMin(InpRangeBars, cnt - 2);
   if(it.regimeTag == "RANGE" && rBars >= 5)
     {
      double rHi = -DBL_MAX;
      double rLo = DBL_MAX;
      for(int i = 2; i < 2 + rBars; i++)
        {
         if(m5[i].high > rHi)
            rHi = m5[i].high;
         if(m5[i].low < rLo)
            rLo = m5[i].low;
        }

      double rangeWidth = rHi - rLo;
      double minWidth   = InpMinRangeAtrMult * atrCur;

      if(rHi > rLo && rangeWidth >= minWidth)
        {
         if(m5[1].low <= rLo && m5[1].close > rLo && m5[1].close < rHi && m5[1].close > m5[1].open)
           {
            double sl    = m5[1].low - (0.25 * atrCur) - spreadPrice;
            double entry = m5[1].close;
            double risk  = entry - sl;
            if(risk > 0.0)
               MaybeEmitSignal(it, STRAT_RNG_FADE, "RNG_FADE", "BUY", closedBarTime,
                               entry, sl, entry + InpTargetR * risk);
           }
         else if(m5[1].high >= rHi && m5[1].close < rHi && m5[1].close > rLo && m5[1].close < m5[1].open)
           {
            double sl    = m5[1].high + (0.25 * atrCur) + spreadPrice;
            double entry = m5[1].close;
            double risk  = sl - entry;
            if(risk > 0.0)
               MaybeEmitSignal(it, STRAT_RNG_FADE, "RNG_FADE", "SELL", closedBarTime,
                               entry, sl, entry - InpTargetR * risk);
           }
        }
     }

   //--- 3. NY4H_RECL: NY range sweep, then a closed M5 reclaim back inside
   double rh = 0.0, rl = 0.0;
   datetime cutoffNy = 0, endNy = 0;
   bool rangeReady=BuildNy4HRange(it.symbol,nowServer,rh,rl,cutoffNy,endNy);
   datetime signalNy=NyFromServer(closedBarTime);
   if(!rangeReady && !IsNyWeekend(signalNy,it.symbol) && signalNy>=cutoffNy && signalNy<endNy)
     { it.diagnostic="NY_RANGE_NOT_READY"; return; }
   if(rangeReady && m5[cnt-1].time<=ServerFromNy(cutoffNy))
     {
      ReclaimState state; ResetReclaim(state);
      // Full-session chronological replay: consumed reclaims never re-arm the same bar.
      for(int i=cnt-1;i>=1;i--)
        {
         datetime barNy=NyFromServer(m5[i].time);
         if(barNy<cutoffNy || barNy>=endNy) continue;
         int direction=StepReclaim(state,m5[i].high,m5[i].low,m5[i].close,
                                   rh,rl,InpMaxReclaimBars,InpNy4hArmOnWick);
         if(i!=1 || direction==0) continue;
         if(InpNy4hUseH1Bias && h1Bias!=direction) continue;
         double entry=m5[i].close;
         double sl=direction>0 ? state.signalExtreme-InpNy4hAtrMult*atrCur-spreadPrice
                               : state.signalExtreme+InpNy4hAtrMult*atrCur+spreadPrice;
         double risk=MathAbs(entry-sl);
         if(risk>0)
            MaybeEmitSignal(it,STRAT_NY4H_RCL,"NY4H_RECL",direction>0?"BUY":"SELL",
                            closedBarTime,entry,sl,entry+direction*InpNy4hTargetR*risk);
        }
     }

   //--- 4. BRK_EXP: prior squeeze + first clean close outside the channel
   int bBars = MathMin(InpBreakoutBars, cnt - 3);
   double atrPrevBuf[];
   ArraySetAsSeries(atrPrevBuf, true);
   double atrPrev = (it.atrHandle != INVALID_HANDLE && CopyBuffer(it.atrHandle, 0, 2, 1, atrPrevBuf) == 1)
                    ? atrPrevBuf[0]
                    : atrCur;

   bool squeezedBefore = (atrBase > 0.0 && atrPrev <= (InpSqueezeAtrMult * atrBase));

      double brkRisk = atrCur * InpBrkAtrStopMult;
      double brkBody = MathAbs(m5[1].close - m5[1].open);
      bool   bodyOk  = (InpBrkMinBodyAtrMult <= 0.0 || brkBody >= (InpBrkMinBodyAtrMult * atrCur));

      if(bBars >= 5 && squeezedBefore && bodyOk && brkRisk > 0.0 &&
         barRange >= (InpBreakoutRangeMult * atrCur))
     {
      double bHi = -DBL_MAX;
      double bLo = DBL_MAX;
      for(int i = 2; i < 2 + bBars; i++)
        {
         if(m5[i].high > bHi)
            bHi = m5[i].high;
         if(m5[i].low < bLo)
            bLo = m5[i].low;
        }

      if(bHi > bLo)
        {
         if(m5[2].close <= bHi && m5[1].close > bHi && (h1Bias == +1 || h1Bias == 0))
           {
            double entry = m5[1].close;
                     double sl    = entry - brkRisk;
            MaybeEmitSignal(it, STRAT_BRK_EXP, "BRK_EXP", "BUY", closedBarTime,
                                     entry, sl, entry + InpBrkTargetR * brkRisk);
           }
         else if(m5[2].close >= bLo && m5[1].close < bLo && (h1Bias == -1 || h1Bias == 0))
           {
            double entry = m5[1].close;
                     double sl    = entry + brkRisk;
            MaybeEmitSignal(it, STRAT_BRK_EXP, "BRK_EXP", "SELL", closedBarTime,
                                     entry, sl, entry - InpBrkTargetR * brkRisk);
           }
        }
     }
   if(!it.publishFailed)
     {
      ExportSymbolSnapshotForAI(it,m5[1]);
      it.lastProcessedBar=closedBarTime; it.diagnostic="EVALUATED";
     }
   else it.diagnostic="CSV_WRITE_RETRY";
  }

//+------------------------------------------------------------------+
//| Score a symbol, then run the strategy detectors                  |
//+------------------------------------------------------------------+
void ScoreAndScanSymbol(SymbolScanItem &it, const datetime nowServer)
  {
   RetryAiSnapshot(it);
   it.diagnostic  = "DATA_NOT_READY";
   it.valid       = false;
   it.score       = 0;
   it.spreadRatio = 999.0;
   it.atrRatio    = 0.0;
   it.adxValue    = 0.0;
   it.regimeTag   = "N/A";
   it.tickRatio   = 0.0;
   it.statusTag   = "SKIP";
   it.rowColor    = clrSilver;

   double point   = SymbolInfoDouble(it.symbol, SYMBOL_POINT);
   MqlTick quote;
   if(!SymbolInfoTick(it.symbol,quote) || quote.bid<=0 || quote.ask<quote.bid ||
      nowServer-quote.time>InpMaxQuoteAgeSec || quote.time>nowServer+5)
     { it.diagnostic="QUOTE_MISSING_OR_STALE"; return; }
   if(point <= 0.0)
      return;

   double atrBuf[];
   double adxBuf[];
   ArraySetAsSeries(atrBuf, true);
   ArraySetAsSeries(adxBuf, true);

   if(it.atrHandle == INVALID_HANDLE || CopyBuffer(it.atrHandle, 0, 1, 1, atrBuf) != 1)
      return;
   datetime executionClose=iTime(it.symbol,InpExecTf,1)+PeriodSeconds(InpExecTf);
   int adxShift=iBarShift(it.symbol,InpAdxTf,executionClose,false);
   if(adxShift<0) return;
   if(iTime(it.symbol,InpAdxTf,adxShift)+PeriodSeconds(InpAdxTf)>executionClose) adxShift++;
   if(it.adxHandle == INVALID_HANDLE || CopyBuffer(it.adxHandle, 0, adxShift, 1, adxBuf) != 1)
      return;

   if(atrBuf[0]==EMPTY_VALUE || adxBuf[0]==EMPTY_VALUE || !MathIsValidNumber(atrBuf[0]) || !MathIsValidNumber(adxBuf[0])) return;
   double atrCur   = atrBuf[0];
   double atrBase  = CalcAtrBaseline(it.atrHandle, InpAtrBaselineBars);
   double slDist   = atrCur * InpSlAtrMult;
   double sprPrice = quote.ask-quote.bid;
   if(atrCur <= 0.0 || atrBase<=0.0 || slDist <= 0.0)
      return;

   it.valid       = true;
   it.spreadRatio = sprPrice / slDist;
   it.atrRatio    = (atrBase > 0.0) ? (atrCur / atrBase) : 1.0;
   it.adxValue    = adxBuf[0];
   it.tickRatio   = CalcTickRatio(it.symbol, nowServer);

   //--- 1. Spread-to-SL score (0..35 pts)
   double sprPtsScore = 0.0;
   if(InpMaxSpreadRatio <= 0.0)
      sprPtsScore = 35.0;
   else if(it.spreadRatio <= InpMaxSpreadRatio)
      sprPtsScore = 35.0 * (1.0 - 0.5 * ClampDbl(it.spreadRatio / InpMaxSpreadRatio, 0.0, 1.0));
   else
      sprPtsScore = 10.0 * (1.0 - ClampDbl((it.spreadRatio - InpMaxSpreadRatio) / InpMaxSpreadRatio, 0.0, 1.0));

   //--- 2. ATR baseline health score (0..25 pts)
   double atrPtsScore = 25.0;
   if(it.atrRatio < 0.70)
      atrPtsScore = 25.0 * ClampDbl(it.atrRatio / 0.70, 0.0, 1.0);
   else if(it.atrRatio > 2.50)
      atrPtsScore = 25.0 * (1.0 - 0.7 * ClampDbl((it.atrRatio - 2.50) / 2.50, 0.0, 1.0));

   //--- 3. ADX regime score (0..20 pts)
   double adxPtsScore = 9.0;
   if(it.adxValue >= InpAdxTrendMin)
     {
      it.regimeTag = "TREND";
      adxPtsScore  = 20.0;
     }
   else if(it.adxValue <= InpAdxRangeMax)
     {
      it.regimeTag = "RANGE";
      adxPtsScore  = 18.0;
     }
   else
     {
      it.regimeTag = "MID";
     }

   //--- 4. Tick activity score (0..20 pts)
   double tickPtsScore = 20.0 * ClampDbl(it.tickRatio / 1.0, 0.0, 1.25) / 1.25;
   if(it.tickRatio < 0.25)
      tickPtsScore *= 0.4;

   it.score = (int)MathRound(ClampDbl(sprPtsScore + atrPtsScore + adxPtsScore + tickPtsScore, 0.0, 100.0));

   //--- Status gate: spread & tick pulse are hard requirements
   bool spreadPass = (InpMaxSpreadRatio <= 0.0 || it.spreadRatio <= InpMaxSpreadRatio);
   if(!spreadPass || it.tickRatio < 0.20)
     {
      it.diagnostic= !spreadPass ? "SPREAD_GATE" : "TICK_ACTIVITY_GATE";
      it.statusTag = "SKIP";
      it.rowColor  = clrTomato;
      return;
     }

   if(it.score >= 78)
     {
      it.statusTag = "PRIME";
      it.rowColor  = clrLimeGreen;
     }
   else if(it.score >= 60)
     {
      it.statusTag = "GOOD";
      it.rowColor  = clrDodgerBlue;
     }
   else
     {
      it.statusTag = "WATCH";
      it.rowColor  = clrGold;
     }

   it.diagnostic="WAITING_FOR_FRESH_CLOSED_BAR";
   EvaluateClosedM5Strategies(it, nowServer, atrCur, atrBase, sprPrice);
  }

//+------------------------------------------------------------------+
//| Status priority: tradable tiers rank above SKIP                  |
//+------------------------------------------------------------------+
int StatusSortRank(const string statusTag)
  {
   if(statusTag == "PRIME")
      return 3;
   if(statusTag == "GOOD")
      return 2;
   if(statusTag == "WATCH")
      return 1;
   return 0; // SKIP or uninitialized
  }

//+------------------------------------------------------------------+
//| Ordering: tier first, then score desc, then symbol for stability |
//+------------------------------------------------------------------+
bool ShouldRankBefore(const SymbolScanItem &a, const SymbolScanItem &b)
  {
   int rankA = StatusSortRank(a.statusTag);
   int rankB = StatusSortRank(b.statusTag);
   if(rankA != rankB)
      return (rankA > rankB);

   if(a.score != b.score)
      return (a.score > b.score);

   return (StringCompare(a.symbol, b.symbol) < 0);
  }

//+------------------------------------------------------------------+
//| Sort items: tradable tiers above SKIP, then descending by score  |
//+------------------------------------------------------------------+
void SortItems()
  {
   int n = ArraySize(g_items);
   for(int i = 0; i < n - 1; i++)
     {
      int best = i;
      for(int j = i + 1; j < n; j++)
        {
         if(ShouldRankBefore(g_items[j], g_items[best]))
            best = j;
        }
      if(best != i)
        {
         SymbolScanItem tmp = g_items[i];
         g_items[i]    = g_items[best];
         g_items[best] = tmp;
        }
     }
  }

//+------------------------------------------------------------------+
//| Create or update a chart label                                   |
//+------------------------------------------------------------------+
void UpsertLabel(const string name, const int x, const int y, const string text,
                 const color clr, const bool bold = false)
  {
   string objName = g_prefix + name;
   if(ObjectFind(0, objName) < 0)
     {
      ObjectCreate(0, objName, OBJ_LABEL, 0, 0, 0);
      ObjectSetInteger(0, objName, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, objName, OBJPROP_ANCHOR, ANCHOR_LEFT_UPPER);
      ObjectSetString(0, objName, OBJPROP_FONT, bold ? "Consolas Bold" : "Consolas");
      ObjectSetInteger(0, objName, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, objName, OBJPROP_HIDDEN, true);
     }
   ObjectSetInteger(0, objName, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, objName, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, objName, OBJPROP_FONTSIZE, InpFontSize);
   ObjectSetInteger(0, objName, OBJPROP_COLOR, clr);
   ObjectSetString(0, objName, OBJPROP_TEXT, text);
  }

//+------------------------------------------------------------------+
//| Most recent alert as a single HUD line                           |
//+------------------------------------------------------------------+
string BuildLastAlertLine()
  {
   if(g_lastAlert.alertTime <= 0 || g_lastAlert.symbol == "")
      return "Last Alert: NONE";

   MqlDateTime dt;
   TimeToStruct(g_lastAlert.alertTime, dt);
   int dig = (g_lastAlert.digits > 0) ? g_lastAlert.digits : 5;
   return StringFormat("Last Alert: %02d:%02d:%02d | %s [%s] %s @ %s",
                       dt.hour, dt.min, dt.sec,
                       g_lastAlert.symbol,
                       g_lastAlert.strategy,
                       g_lastAlert.status,
                       DoubleToString(g_lastAlert.entry, dig));
  }

//+------------------------------------------------------------------+
//| Render the dashboard (every line kept under MT5's 63-char cap)   |
//+------------------------------------------------------------------+
void RenderBoard(const datetime nowServer, const bool forceRedraw = false)
  {
   int n    = ArraySize(g_items);
   int step = InpFontSize + 7;

   UpsertLabel("TITLE", InpCornerX, InpCornerY,
               StringFormat("4-STRAT SCANNER | %s %s | Spr<=%.0f%%",
                            ShortTf(InpExecTf),
                            TimeToString(nowServer, TIME_MINUTES),
                            InpMaxSpreadRatio * 100.0),
               clrWhite, true);

   UpsertLabel("HEADER", InpCornerX, InpCornerY + step,
               StringFormat("%-2s %-10s %4s %6s %5s %5s %-9s %-4s %-5s",
                            "#", "SYMBOL", "SCR", "SPR/SL", "REG", "ADX", "LAST_STR", "DIR", "TIME"),
               clrAqua, true);

   for(int i = 0; i < n; i++)
     {
      string sprStr  = g_items[i].valid ? StringFormat("%6.1f%%", g_items[i].spreadRatio * 100.0) : "   N/A ";
      string adxStr  = g_items[i].valid ? StringFormat("%5.1f", g_items[i].adxValue) : "  N/A ";
      string regStr  = g_items[i].valid ? StringFormat("%-5s", g_items[i].regimeTag) : "N/A  ";
      string timeStr = FormatHhMm(g_items[i].lastSignalTime);
      string line    = StringFormat("%-2d %-10s %4d %6s %5s %5s %-9s %-4s %-5s",
                                    i + 1, g_items[i].symbol, g_items[i].score,
                                    sprStr, regStr, adxStr,
                                    g_items[i].lastStratTag, g_items[i].lastDirTag, timeStr);

      UpsertLabel("ROW_" + IntegerToString(i), InpCornerX, InpCornerY + step * (i + 2),
                  line, g_items[i].rowColor,
                  (g_items[i].lastStratTag != "-" && g_items[i].statusTag != "SKIP"));
     }

   UpsertLabel("LAST_ALERT", InpCornerX, InpCornerY + step * (n + 2),
               BuildLastAlertLine(),
               (g_lastAlert.alertTime > 0 ? clrYellow : clrGray), false);

   ulong nowMs   = GetTickCount64();
   ulong guardMs = (ulong)MathMax(1, InpRedrawGuardSec) * 1000ULL;
   if(forceRedraw || (nowMs - g_lastRedrawMs) >= guardMs)
     {
      g_lastRedrawMs = nowMs;
      ChartRedraw(0);
     }
  }

//+------------------------------------------------------------------+
//| Split a symbol CSV list. Semicolon or pipe also accepted so the   |
//| list can be passed through contexts that reserve commas.          |
//+------------------------------------------------------------------+
int SplitSymbolList(const string csv, string &parts[])
  {
   string normalized = csv;
   StringReplace(normalized, ";", ",");
   StringReplace(normalized, "|", ",");
   return StringSplit(normalized, ',', parts);
  }

//+------------------------------------------------------------------+
//| Initialize one watchlist item                                    |
//+------------------------------------------------------------------+
void InitItem(SymbolScanItem &it, const string sym)
  {
   it.symbol           = sym;
   it.atrHandle        = iATR(sym, InpExecTf, InpAtrPeriod);
   it.adxHandle        = iADX(sym, InpAdxTf, InpAdxPeriod);
   it.h1EmaHandle      = iMA(sym, InpBiasTf, InpEmaPeriod, 0, MODE_EMA, PRICE_CLOSE);
   it.m5EmaHandle      = iMA(sym, InpExecTf, InpPbEmaPeriod, 0, MODE_EMA, PRICE_CLOSE);
   it.valid            = false;
   it.score            = 0;
   it.spreadRatio      = 999.0;
   it.atrRatio         = 0.0;
   it.adxValue         = 0.0;
   it.regimeTag        = "N/A";
   it.tickRatio        = 0.0;
   it.statusTag        = "SKIP";
   it.lastStratTag     = "-";
   it.lastDirTag       = "-";
   it.lastSignalTime   = 0;
   it.lastProcessedBar = 0;
   it.publishFailed = false;
   it.aiPendingWrite=false; it.aiFailedBar=0;
   it.diagnostic = "INITIALIZING";
   it.rowColor         = clrSilver;
   for(int k = 0; k < 4; k++)
      it.lastAlertBar[k] = 0;
  }

//+------------------------------------------------------------------+
//| Initialization                                                   |
//+------------------------------------------------------------------+
int g_busWriter=INVALID_HANDLE;
int OnInit()
  {
   if(InpExportAiSnapshots && !AI_ValidSignalDir(InpAiSignalDir)) return INIT_PARAMETERS_INCORRECT;
   if(InpExportAiSnapshots && (InpExecTf!=PERIOD_M5 || InpBiasTf!=PERIOD_H1 || InpEmaPeriod!=50 || InpAtrPeriod!=14))
      Print("AI snapshots disabled for non-M5/H1 EMA50/ATR14 configuration; scanner unchanged.");
   if(PeriodSeconds(InpExecTf)<=0 || InpAtrPeriod<1 || InpAtrBaselineBars<2 ||
      InpEmaPeriod<1 || InpAdxPeriod<1 || InpPbEmaPeriod<1 || InpRangeBars<5 ||
      InpBreakoutBars<5 || InpMaxReclaimBars<1 || InpSignalValidSec<1 || InpSignalValidSec>90 ||
      InpMaxQuoteAgeSec<1 || PeriodSeconds(InpBiasTf)<=0 || PeriodSeconds(InpAdxTf)<=0 ||
      InpAdxRangeMax>=InpAdxTrendMin || InpSlAtrMult<=0 || InpPbAtrStopMult<0 ||
      InpNy4hAtrMult<0 || InpBrkAtrStopMult<=0 || InpPbTargetR<=0 ||
      InpTargetR<=0 || InpNy4hTargetR<=0 || InpBrkTargetR<=0 ||
      InpNy4hRangeStartMin<0 || InpNy4hRangeEndMin>1440 ||
      InpNy4hRangeStartMin>=InpNy4hRangeEndMin ||
      InpSessionEndHourNY*60<=InpNy4hRangeEndMin || InpSessionEndHourNY>24)
      return INIT_PARAMETERS_INCORRECT;
   if(InpLogCsv)
     {
      for(int c=0;c<StringLen(InpCsvSourceTag);c++)
        {
         ushort ch=StringGetCharacter(InpCsvSourceTag,c);
         if(!((ch>='A' && ch<='Z') || (ch>='a' && ch<='z') ||
              (ch>='0' && ch<='9') || ch=='_' || ch=='-')) return INIT_PARAMETERS_INCORRECT;
        }
      if(InpCsvSourceTag=="" || StringFind(InpCsvSourceTag,":")>=0 || StringFind(InpCsvSourceTag,"/")>=0 || StringFind(InpCsvSourceTag,"\\")>=0)
         return INIT_PARAMETERS_INCORRECT;
      g_busWriter=FileOpen("Writer_"+InpCsvSourceTag+".lock",FILE_READ|FILE_WRITE|FILE_BIN);
      if(g_busWriter==INVALID_HANDLE) { Print("Duplicate producer writer: ",InpCsvSourceTag); return INIT_FAILED; }
     }
   string parts[];
   int rawCnt = SplitSymbolList(InpSymbols, parts);
   ArrayResize(g_items, 0);

   for(int i = 0; i < rawCnt; i++)
     {
      string s = parts[i];
      StringTrimLeft(s);
      StringTrimRight(s);
      if(StringLen(s) == 0)
         continue;

      bool duplicate=false;
      for(int k=0;k<ArraySize(g_items);k++) if(g_items[k].symbol==s) duplicate=true;
      if(duplicate) continue;
      if(!SymbolSelect(s,true)) { Print("Unknown watchlist symbol: ",s); return INIT_PARAMETERS_INCORRECT; }

      int idx = ArraySize(g_items);
      ArrayResize(g_items, idx + 1);
      InitItem(g_items[idx], s);
      if(g_items[idx].atrHandle==INVALID_HANDLE || g_items[idx].adxHandle==INVALID_HANDLE ||
         g_items[idx].h1EmaHandle==INVALID_HANDLE || g_items[idx].m5EmaHandle==INVALID_HANDLE)
         return INIT_FAILED;
     }

   if(ArraySize(g_items) == 0)
     {
      ArrayResize(g_items, 1);
      InitItem(g_items[0], _Symbol);
     }

   ZeroMemory(g_lastAlert);
   g_lastScanTime   = 0;
   g_lastRedrawMs   = 0;
   if(!EventSetTimer(MathMax(1, InpScanIntervalSec))) return INIT_FAILED;
   OnTimer();
   return(INIT_SUCCEEDED);
  }

//+------------------------------------------------------------------+
//| Deinitialization                                                 |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
   if(g_busWriter!=INVALID_HANDLE) FileClose(g_busWriter);
   EventKillTimer();
   for(int i = 0; i < ArraySize(g_items); i++)
     {
      if(g_items[i].atrHandle != INVALID_HANDLE)
         IndicatorRelease(g_items[i].atrHandle);
      if(g_items[i].adxHandle != INVALID_HANDLE)
         IndicatorRelease(g_items[i].adxHandle);
      if(g_items[i].h1EmaHandle != INVALID_HANDLE)
         IndicatorRelease(g_items[i].h1EmaHandle);
      if(g_items[i].m5EmaHandle != INVALID_HANDLE)
         IndicatorRelease(g_items[i].m5EmaHandle);
     }
   ObjectsDeleteAll(0, g_prefix);
  }

//+------------------------------------------------------------------+
//| Periodic 24/7 scan, rank & strategy loop                         |
//+------------------------------------------------------------------+
void OnTimer()
  {
   if(InpLogCsv && g_busWriter!=INVALID_HANDLE)
     {
      int hb=FileOpen("Heartbeat_"+InpCsvSourceTag+".csv",FILE_WRITE|FILE_TXT|FILE_ANSI|FILE_SHARE_READ);
      if(hb!=INVALID_HANDLE) { FileWriteString(hb,IntegerToString((long)TimeLocal())); FileClose(hb); }
     }
   datetime now = TimeTradeServer();
   if(now<=0) now=TimeCurrent();
   if(now <= 0)
      return;
   if(g_lastScanTime > 0 && ((long)now - (long)g_lastScanTime) < InpScanIntervalSec)
      return;

   g_lastScanTime = now;
   for(int i = 0; i < ArraySize(g_items); i++)
      ScoreAndScanSymbol(g_items[i], now);

   static datetime lastDiagnostic=0;
   if(TimeLocal()-lastDiagnostic>=60)
     {
      int log=FileOpen("Scanner_Diagnostics_"+InpCsvSourceTag+".csv",FILE_WRITE|FILE_CSV|FILE_ANSI|FILE_SHARE_READ,',',CP_UTF8);
      if(log!=INVALID_HANDLE)
        {
         FileWrite(log,"local_time","symbol","status","score","regime","reason","last_evaluated_bar","last_signal_bar");
         for(int k=0;k<ArraySize(g_items);k++)
            FileWrite(log,TimeToString(TimeLocal(),TIME_DATE|TIME_SECONDS),g_items[k].symbol,
                      g_items[k].statusTag,g_items[k].score,g_items[k].regimeTag,g_items[k].diagnostic,
                      TimeToString(g_items[k].lastProcessedBar,TIME_DATE|TIME_SECONDS),
                      TimeToString(g_items[k].lastSignalTime,TIME_DATE|TIME_SECONDS));
         FileClose(log); lastDiagnostic=TimeLocal();
        }
     }
   SortItems();
   RenderBoard(now);
  }

//+------------------------------------------------------------------+
//| Tick handler                                                     |
//+------------------------------------------------------------------+
int OnCalculate(const int rates_total,
                const int prev_calculated,
                const datetime &time[],
                const double &open[],
                const double &high[],
                const double &low[],
                const double &close[],
                const long &tick_volume[],
                const long &volume[],
                const int &spread[])
  {
   if(prev_calculated > 0)
     {
      datetime now = TimeCurrent();
      if(now > 0 && g_lastScanTime > 0 && ((long)now - (long)g_lastScanTime) < MathMax(1, InpScanIntervalSec))
         return(rates_total);
     }
   OnTimer();
   return(rates_total);
  }
//+------------------------------------------------------------------+
