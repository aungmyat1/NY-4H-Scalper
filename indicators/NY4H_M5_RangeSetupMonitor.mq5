//+------------------------------------------------------------------+
//|                                    NY4H_M5_RangeSetupMonitor.mq5 |
//|     Multi-symbol NY 00-04H range + M5 sweep-reclaim setup monitor |
//|     v1.11: M5/H1 range builder, bias toggle, auto US EST/EDT,     |
//|     per-symbol signal-bar alert dedup, throttled redraw + HUD     |
//+------------------------------------------------------------------+
#property copyright "NY4H M5 RangeSetupMonitor"
#property link      ""
#property version   "1.11"
#property indicator_chart_window
#property indicator_plots 0

enum ENUM_RECLAIM_MODE
  {
   RECLAIM_OUTSIDE_CLOSE = 0, // Arm on M5 close outside range
   RECLAIM_WICK_SEQUENCE = 1  // Arm on M5 wick sweep outside range
  };

enum ENUM_BIAS_MODE
  {
   BIAS_AT_CUTOFF = 0, // Check H1 EMA at 04:00 NY range lock
   BIAS_AT_SIGNAL = 1  // Check H1 EMA on reclaim bar
  };

//--- Inputs
input string            InpSymbols          = "EURUSD-VIP,GBPUSD-VIP,USDJPY-VIP,USDCHF-VIP,XAUUSD-VIP,BTCUSD,ETHUSD"; // Watchlist (comma-separated)
input bool              InpAutoDstNY        = true;   // Compute US EST/EDT offset dynamically
input int               InpNyServerShift    = -7;     // Fallback NY offset from server (hours) when AutoDst=off
input int               InpRangeStartMin    = 0;      // Range start, minutes from 00:00 NY
input int               InpRangeEndMin      = 240;    // Range end, minutes from 00:00 NY (240 = 04:00)
input int               InpSessionEndHourNY = 16;     // Session window end hour in NY (0..23)
input bool              InpSkipNyWeekend    = true;   // Skip Sat/Sun for FX/metals (crypto is always exempt)
input bool              InpBuildRangeFromM5 = true;   // true = 48x M5 bars, false = 4x H1 bars
input ENUM_RECLAIM_MODE InpReclaimMode      = RECLAIM_OUTSIDE_CLOSE; // Sweep arming mode
input int               InpMaxReclaimBars   = 12;     // Max M5 bars allowed to reclaim after arming
input int               InpAtrPeriod        = 14;     // M5 ATR period for stop buffer
input double            InpStopBufferAtr    = 0.25;   // Stop buffer = extreme +/- (BufferAtr * ATR + spread)
input double            InpTargetR          = 2.0;    // TP = entry +/- TargetR * risk
input double            InpMaxSpreadRatio   = 0.15;   // Max allowed Spread / Risk ratio (0.15 = 15%, 0 = off)
input bool              InpUseH1Bias        = false;  // Filter reclaims by H1 EMA bias (false = pure M5)
input int               InpEmaPeriod        = 50;     // H1 EMA period
input ENUM_BIAS_MODE    InpBiasMode         = BIAS_AT_SIGNAL; // When to evaluate H1 EMA bias
input int               InpLookbackM5Bars   = 600;    // M5 bars fetched per symbol
input int               InpScanIntervalSec  = 3;      // Min seconds between watchlist scans
input int               InpRedrawGuardSec   = 3;      // Min seconds between ChartRedraw calls
input bool              InpPopupAlert       = true;   // Trigger MT5 popup Alert() on new reclaim
input bool              InpPushAlert        = false;  // Trigger MT5 mobile push notification on new reclaim
input int               InpCornerX          = 16;     // Dashboard X offset
input int               InpCornerY          = 28;     // Dashboard Y offset
input int               InpFontSize         = 9;      // Dashboard font size

//--- Per-symbol runtime state
struct SymbolScannerState
  {
   string   symbol;
   int      emaHandle;
   datetime lastAlertBarTime;
   string   lastSignalText;
   string   stateLabel;
   double   rangeHigh;
   double   rangeLow;
   bool     rangeLocked;
   double   spreadToRisk;
   color    rowColor;
  };

//--- Most recent alert, rendered as a HUD line
struct LastAlertSnapshot
  {
   datetime alertTime;
   string   symbol;
   string   state;
   double   entry;
   double   sl;
   double   tp;
   int      digits;
  };

//--- Globals
SymbolScannerState g_states[];
LastAlertSnapshot  g_lastAlert;
datetime           g_lastScanTime = 0;
ulong              g_lastRedrawMs = 0;
string             g_prefix       = "NY4H_SCAN_";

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
//| NY <-> server offset in seconds                                  |
//| Manual mode uses InpNyServerShift hours; auto mode derives the    |
//| broker's GMT offset from TimeCurrent/TimeGMT then applies NY.     |
//+------------------------------------------------------------------+
long NyShiftSeconds(const datetime anchorServerTime)
  {
   if(!InpAutoDstNY)
      return (long)InpNyServerShift * 3600;

   datetime nowSrv = TimeCurrent();
   datetime nowGmt = TimeGMT();
   if(nowSrv <= 0 || nowGmt <= 0)
      return (long)InpNyServerShift * 3600;

   long srvMinusGmt = (long)nowSrv - (long)nowGmt;
   datetime anchor  = (anchorServerTime > 0) ? anchorServerTime : nowSrv;
   // NY offset vs broker server, expressed on the GMT-aligned timeline
   long nyMinusGmt  = (long)UsEasternOffsetSec((datetime)((long)anchor - srvMinusGmt));
   return nyMinusGmt - srvMinusGmt;
  }

//+------------------------------------------------------------------+
//| Convert server datetime to NY datetime                           |
//+------------------------------------------------------------------+
datetime NyFromServer(const datetime serverTime)
  {
   return (datetime)((long)serverTime + NyShiftSeconds(serverTime));
  }

//+------------------------------------------------------------------+
//| Convert NY datetime to server datetime                           |
//+------------------------------------------------------------------+
datetime ServerFromNy(const datetime nyTime)
  {
   datetime provisional = (datetime)((long)nyTime - NyShiftSeconds(TimeCurrent()));
   return (datetime)((long)nyTime - NyShiftSeconds(provisional));
  }

//+------------------------------------------------------------------+
//| Anchor datetime to 00:00:00 of its own calendar day              |
//+------------------------------------------------------------------+
datetime DayStart(const datetime t)
  {
   MqlDateTime dt;
   TimeToStruct(t, dt);
   dt.hour = 0;
   dt.min  = 0;
   dt.sec  = 0;
   return StructToTime(dt);
  }

//+------------------------------------------------------------------+
//| Check weekend filter on NY timestamp                             |
//+------------------------------------------------------------------+
bool IsCryptoSymbol(const string sym)
  {
   return (ENUM_SYMBOL_SECTOR)SymbolInfoInteger(sym, SYMBOL_SECTOR) == SECTOR_CURRENCY_CRYPTO;
  }

bool IsSkippedWeekend(const datetime nyTime, const string sym)
  {
   if(!InpSkipNyWeekend || IsCryptoSymbol(sym))
      return false;
   MqlDateTime dt;
   TimeToStruct(nyTime, dt);
   return (dt.day_of_week == 0 || dt.day_of_week == 6);
  }

//+------------------------------------------------------------------+
//| Aggregate highs/lows of bars whose NY timestamp falls in the      |
//| requested [rangeStartNy, rangeEndNy) window. Returns false when   |
//| coverage is short or the window is still forming.                |
//+------------------------------------------------------------------+
bool BuildRangeFromRates(const MqlRates &rates[], const int count, const int tfSec,
                         const datetime rangeStartNy, const datetime rangeEndNy,
                         const datetime serverNow, const int minBars,
                         double &outHigh, double &outLow, string &reason)
  {
   outHigh = 0.0;
   outLow  = 0.0;
   reason  = "RNG_INVAL";

   if(count <= 0)
     {
      reason = "NO_RATES";
      return false;
     }

   double hi = -DBL_MAX;
   double lo = DBL_MAX;
   int used = 0;

   for(int i = 0; i < count; i++)
     {
      datetime barNy = NyFromServer(rates[i].time);
      if(barNy < rangeStartNy)
         continue;
      if(barNy >= rangeEndNy)
         break;
      if(rates[i].time + tfSec > serverNow) // bar still forming
        {
         reason = "RANGE_FORMING";
         return false;
        }
      if(rates[i].high > hi)
         hi = rates[i].high;
      if(rates[i].low < lo)
         lo = rates[i].low;
      used++;
     }

   if(used < minBars || hi <= lo)
     {
      reason = "RNG_INCOMPLETE";
      return false;
     }

   outHigh = hi;
   outLow  = lo;
   reason  = "OK";
   return true;
  }

//+------------------------------------------------------------------+
//| Compute Wilder ATR from chronological MqlRates array (0=oldest)  |
//+------------------------------------------------------------------+
double CalcWilderAtrAt(const MqlRates &rates[], const int count, const int idx, const int period)
  {
   if(period <= 0 || idx <= 0 || count < 2)
      return 0.0;

   int startIdx = MathMax(1, idx - period * 3);
   double tr = MathMax(rates[startIdx].high - rates[startIdx].low,
               MathMax(MathAbs(rates[startIdx].high - rates[startIdx - 1].close),
                       MathAbs(rates[startIdx].low - rates[startIdx - 1].close)));
   double atr = tr;

   for(int i = startIdx + 1; i <= idx; i++)
     {
      double curTr = MathMax(rates[i].high - rates[i].low,
                     MathMax(MathAbs(rates[i].high - rates[i - 1].close),
                             MathAbs(rates[i].low - rates[i - 1].close)));
      if(i - startIdx < period)
         atr = ((atr * (i - startIdx)) + curTr) / (i - startIdx + 1);
      else
         atr = ((atr * (period - 1)) + curTr) / period;
     }
   return atr;
  }

//+------------------------------------------------------------------+
//| Evaluate H1 EMA bias (+1 BULL, -1 BEAR, 0 NEUTRAL)               |
//+------------------------------------------------------------------+
int GetSymbolH1Bias(const string sym, const int emaHandle, const datetime targetServerTime)
  {
   if(!InpUseH1Bias || emaHandle == INVALID_HANDLE)
      return 0;

   double emaBuf[];
   MqlRates h1Rates[];
   ArraySetAsSeries(emaBuf, true);
   ArraySetAsSeries(h1Rates, true);

   if(CopyBuffer(emaHandle, 0, targetServerTime, 2, emaBuf) < 1)
      return 0;
   if(CopyRates(sym, PERIOD_H1, targetServerTime, 2, h1Rates) < 1)
      return 0;

   double closeVal = h1Rates[0].close;
   double emaVal   = emaBuf[0];
   if(closeVal > emaVal)
      return 1;
   if(closeVal < emaVal)
      return -1;
   return 0;
  }

//+------------------------------------------------------------------+
//| Dispatch alert once per closed M5 bar of the SIGNAL symbol       |
//| (not the host chart symbol), and record it for the HUD.          |
//+------------------------------------------------------------------+
void FireNewReclaimAlert(SymbolScannerState &st, const string dirText, const datetime barServerTime,
                         const double entryPrice, const double slPrice, const double tpPrice, const double spreadRatio)
  {
   // Dedup on the SIGNAL bar of the signal symbol (not the current clock bar),
   // so a stale reclaim bar cannot re-alert on every subsequent scan cycle.
   if(barServerTime <= 0)
      return;
   if(barServerTime <= st.lastAlertBarTime)
      return;

   st.lastAlertBarTime = barServerTime;
   int digits = (int)SymbolInfoInteger(st.symbol, SYMBOL_DIGITS);
   if(digits <= 0)
      digits = 5;

   g_lastAlert.alertTime = TimeCurrent();
   g_lastAlert.symbol    = st.symbol;
   g_lastAlert.state     = dirText;
   g_lastAlert.entry     = entryPrice;
   g_lastAlert.sl        = slPrice;
   g_lastAlert.tp        = tpPrice;
   g_lastAlert.digits    = digits;

   string nyStr = TimeToString(NyFromServer(barServerTime), TIME_DATE | TIME_MINUTES);
   string msg = StringFormat("[%s] NY4H M5 %s | NY %s | Entry %s SL %s TP %s | Spr/Risk %.1f%%",
                             st.symbol,
                             dirText,
                             nyStr,
                             DoubleToString(entryPrice, digits),
                             DoubleToString(slPrice, digits),
                             DoubleToString(tpPrice, digits),
                             spreadRatio * 100.0);
   st.lastSignalText = msg;

   if(InpPopupAlert)
      Alert(msg);
   if(InpPushAlert)
      SendNotification(msg);
  }

//+------------------------------------------------------------------+
//| Scan one symbol for latest NY 4H range & closed M5 sweep-reclaim |
//+------------------------------------------------------------------+
void ScanSymbol(SymbolScannerState &st, const datetime serverNow)
  {
   st.rangeLocked  = false;
   st.rangeHigh    = 0.0;
   st.rangeLow     = 0.0;
   st.spreadToRisk = 0.0;
   st.stateLabel   = "NO_DATA";
   st.rowColor     = clrSilver;

   double point = SymbolInfoDouble(st.symbol, SYMBOL_POINT);
   if(point <= 0.0)
      return;

   MqlRates m5[];
   MqlRates h1[];
   ArraySetAsSeries(m5, false); // chronological: 0 = oldest, last = newest
   ArraySetAsSeries(h1, false);

   int m5Count = CopyRates(st.symbol, PERIOD_M5, 0, InpLookbackM5Bars, m5);
      int h1Count = InpBuildRangeFromM5 ? 0 : CopyRates(st.symbol, PERIOD_H1, 0, 240, h1);
      if(InpBuildRangeFromM5 ? (m5Count < 30) : (h1Count < 6))
      return;

   datetime nyNow = NyFromServer(serverNow);
   datetime nyTodayStart = DayStart(nyNow);
      datetime rangeStartNy = nyTodayStart + (datetime)((long)InpRangeStartMin * 60);
      datetime cutoffNy     = nyTodayStart + (datetime)((long)InpRangeEndMin * 60);
      datetime sessionEndNy = nyTodayStart + (datetime)((long)InpSessionEndHourNY * 3600);

   if(IsSkippedWeekend(nyTodayStart, st.symbol))
     {
      st.stateLabel = "WEEKEND";
      st.rowColor   = clrSilver;
      return;
     }

   if(nyNow < cutoffNy)
     {
         st.stateLabel = StringFormat("WAIT_%02d%02dNY", InpRangeEndMin / 60, InpRangeEndMin % 60);
      st.rowColor   = clrGold;
      return;
     }

      //--- Build the NY range from M5 (48 bars) or H1 (4 bars) per InpBuildRangeFromM5
      double rh = 0.0;
      double rl = 0.0;
      string rngReason = "OK";
      bool rngOk = false;

      if(InpBuildRangeFromM5)
     {
         int expectedBars = MathMax(1, (InpRangeEndMin - InpRangeStartMin) / 5);
         int minBars      = MathMax(1, (int)MathFloor(expectedBars * 0.80));
         rngOk = BuildRangeFromRates(m5, m5Count, 300, rangeStartNy, cutoffNy,
                                     serverNow, minBars, rh, rl, rngReason);
     }
      else
         rngOk = BuildRangeFromRates(h1, h1Count, 3600, rangeStartNy, cutoffNy,
                                     serverNow, 4, rh, rl, rngReason);

      if(!rngOk)
     {
         st.stateLabel = rngReason;
      st.rowColor   = clrSilver;
      return;
     }

   st.rangeLocked = true;
   st.rangeHigh   = rh;
   st.rangeLow    = rl;

   long spreadPts = SymbolInfoInteger(st.symbol, SYMBOL_SPREAD);
   double spreadPrice = (spreadPts > 0) ? ((double)spreadPts * point) : 0.0;
   int cutoffBias = GetSymbolH1Bias(st.symbol, st.emaHandle, ServerFromNy(cutoffNy));

   //--- Sweep -> reclaim state machine on closed M5 bars in [04:00 NY, sessionEndNy)
   // pending: 0 = flat, +1 = swept above rangeHigh, -1 = swept below rangeLow
   int pending = 0;
   int sweepIdx = -1;
   double extremePrice = 0.0;

   // Only evaluate closed M5 bars (last bar in CopyRates may still be forming)
   int lastClosedIdx = m5Count - 1;
   if(m5[lastClosedIdx].time + 300 > serverNow)
      lastClosedIdx--;

   for(int i = 0; i <= lastClosedIdx; i++)
     {
      datetime barNy = NyFromServer(m5[i].time);
      if(barNy < cutoffNy)
         continue;
      if(barNy >= sessionEndNy)
         break;

      if(pending != 0 && (i - sweepIdx) > InpMaxReclaimBars)
        {
         pending = 0;
         sweepIdx = -1;
         extremePrice = 0.0;
        }

      bool sweptHigh = (m5[i].high > rh);
      bool sweptLow  = (m5[i].low < rl);

      // Both boundaries breached on same bar -> cancel without re-arming
      if(sweptHigh && sweptLow)
        {
         pending = 0;
         sweepIdx = -1;
         extremePrice = 0.0;
         continue;
        }

      // Check reclaim if already armed
      if(pending == +1 && m5[i].close <= rh)
        {
         double atrVal = CalcWilderAtrAt(m5, m5Count, i, InpAtrPeriod);
         double slPrice = extremePrice + (InpStopBufferAtr * atrVal) + spreadPrice;
         double entryPrice = m5[i].close;
         double risk = slPrice - entryPrice;
         double sprRatio = (risk > 0.0) ? (spreadPrice / risk) : 999.0;
         st.spreadToRisk = sprRatio;

         int sigBias = (InpBiasMode == BIAS_AT_CUTOFF) ? cutoffBias : GetSymbolH1Bias(st.symbol, st.emaHandle, m5[i].time);
         bool biasOk = (!InpUseH1Bias || sigBias == -1);
         bool sprOk  = (InpMaxSpreadRatio <= 0.0 || sprRatio <= InpMaxSpreadRatio);

         if(risk > 0.0 && biasOk && sprOk)
           {
            double tpPrice = entryPrice - (InpTargetR * risk);
            st.stateLabel = "SELL_RECLAIM";
            st.rowColor   = clrLimeGreen;
            FireNewReclaimAlert(st, "SELL_RECLAIM", m5[i].time, entryPrice, slPrice, tpPrice, sprRatio);
           }
         else if(!sprOk)
           {
            st.stateLabel = "SKIP_SPREAD";
            st.rowColor   = clrTomato;
           }
         else
           {
            st.stateLabel = "SKIP_BIAS";
            st.rowColor   = clrGold;
           }

         pending = 0;
         sweepIdx = -1;
         extremePrice = 0.0;
         continue;
        }

      if(pending == -1 && m5[i].close >= rl)
        {
         double atrVal = CalcWilderAtrAt(m5, m5Count, i, InpAtrPeriod);
         double slPrice = extremePrice - (InpStopBufferAtr * atrVal) - spreadPrice;
         double entryPrice = m5[i].close;
         double risk = entryPrice - slPrice;
         double sprRatio = (risk > 0.0) ? (spreadPrice / risk) : 999.0;
         st.spreadToRisk = sprRatio;

         int sigBias = (InpBiasMode == BIAS_AT_CUTOFF) ? cutoffBias : GetSymbolH1Bias(st.symbol, st.emaHandle, m5[i].time);
         bool biasOk = (!InpUseH1Bias || sigBias == +1);
         bool sprOk  = (InpMaxSpreadRatio <= 0.0 || sprRatio <= InpMaxSpreadRatio);

         if(risk > 0.0 && biasOk && sprOk)
           {
            double tpPrice = entryPrice + (InpTargetR * risk);
            st.stateLabel = "BUY_RECLAIM";
            st.rowColor   = clrLimeGreen;
            FireNewReclaimAlert(st, "BUY_RECLAIM", m5[i].time, entryPrice, slPrice, tpPrice, sprRatio);
           }
         else if(!sprOk)
           {
            st.stateLabel = "SKIP_SPREAD";
            st.rowColor   = clrTomato;
           }
         else
           {
            st.stateLabel = "SKIP_BIAS";
            st.rowColor   = clrGold;
           }

         pending = 0;
         sweepIdx = -1;
         extremePrice = 0.0;
         continue;
        }

      // Update armed extreme if continuing in swept direction
      if(pending == +1 && m5[i].high > extremePrice)
         extremePrice = m5[i].high;
      if(pending == -1 && m5[i].low < extremePrice)
         extremePrice = m5[i].low;

      // Arm new sweep
      bool armHigh = (InpReclaimMode == RECLAIM_OUTSIDE_CLOSE) ? (m5[i].close > rh) : sweptHigh;
      bool armLow  = (InpReclaimMode == RECLAIM_OUTSIDE_CLOSE) ? (m5[i].close < rl) : sweptLow;

      if(armHigh)
        {
         pending = +1;
         sweepIdx = i;
         extremePrice = m5[i].high;
        }
      else if(armLow)
        {
         pending = -1;
         sweepIdx = i;
         extremePrice = m5[i].low;
        }
     }

   if(st.stateLabel == "NO_DATA")
     {
      if(pending == +1)
        {
         st.stateLabel = "ARMED_HI";
         st.rowColor   = clrDodgerBlue;
        }
      else if(pending == -1)
        {
         st.stateLabel = "ARMED_LO";
         st.rowColor   = clrDodgerBlue;
        }
      else if(nyNow >= sessionEndNy)
        {
         st.stateLabel = "SESSION_END";
         st.rowColor   = clrSilver;
        }
      else
        {
         st.stateLabel = "WATCHING";
         st.rowColor   = clrWhite;
        }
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
//| Upsert chart text label                                          |
//+------------------------------------------------------------------+
void UpsertLabel(const string name, const int x, const int y, const string text, const color clr, const bool bold = false)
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
string BuildLastAlertText()
  {
   if(g_lastAlert.alertTime <= 0 || g_lastAlert.symbol == "")
      return "Last Alert: NONE";

   MqlDateTime dt;
   TimeToStruct(g_lastAlert.alertTime, dt);
   int dig = (g_lastAlert.digits > 0) ? g_lastAlert.digits : 5;
   return StringFormat("Last Alert: %02d:%02d:%02d | %s %s @ %s",
                       dt.hour, dt.min, dt.sec,
                       g_lastAlert.symbol,
                       g_lastAlert.state,
                       DoubleToString(g_lastAlert.entry, dig));
  }

//+------------------------------------------------------------------+
//| Render watchlist status table                                    |
//+------------------------------------------------------------------+
void RenderDashboard(const datetime serverNow, const bool forceRedraw = false)
  {
   int n = ArraySize(g_states);
   int step = InpFontSize + 7;
   string nyClock = TimeToString(NyFromServer(serverNow), TIME_MINUTES);

   UpsertLabel("TITLE", InpCornerX, InpCornerY,
                  StringFormat("NY4H M5 RANGE SETUP | NY %s | Rng %02d:%02d-%02d:%02d | %s | Bias %s",
                               nyClock,
                               InpRangeStartMin / 60, InpRangeStartMin % 60,
                               InpRangeEndMin / 60, InpRangeEndMin % 60,
                               InpBuildRangeFromM5 ? "M5" : "H1",
                               InpUseH1Bias ? "H1" : "OFF"),
               clrWhite, true);
   UpsertLabel("HDR", InpCornerX, InpCornerY + step,
               StringFormat("%-12s %-14s %-10s %-10s", "SYMBOL", "STATE", "SPR/RISK", "LAST_ALERT"),
               clrAqua, true);

   for(int i = 0; i < n; i++)
     {
      string sprStr = (g_states[i].spreadToRisk > 0.0 && g_states[i].spreadToRisk < 900.0)
                      ? StringFormat("%5.1f%%", g_states[i].spreadToRisk * 100.0)
                      : "  -   ";
      string alertTimeStr = (g_states[i].lastAlertBarTime > 0)
                            ? TimeToString(NyFromServer(g_states[i].lastAlertBarTime), TIME_MINUTES)
                            : "none";
      string line = StringFormat("%-12s %-14s %-10s %-10s",
                                 g_states[i].symbol,
                                 g_states[i].stateLabel,
                                 sprStr,
                                 alertTimeStr);
      UpsertLabel("ROW_" + IntegerToString(i), InpCornerX, InpCornerY + step * (i + 2),
                  line, g_states[i].rowColor, false);
     }

   UpsertLabel("LAST_ALERT", InpCornerX, InpCornerY + step * (n + 2),
               BuildLastAlertText(),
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
//| Initialization                                                   |
//+------------------------------------------------------------------+
int OnInit()
  {
   string parts[];
   int rawCount = SplitSymbolList(InpSymbols, parts);
   ArrayResize(g_states, 0);

   for(int i = 0; i < rawCount; i++)
     {
      string s = parts[i];
      StringTrimLeft(s);
      StringTrimRight(s);
      if(StringLen(s) == 0)
         continue;

      SymbolSelect(s, true);
      int idx = ArraySize(g_states);
      ArrayResize(g_states, idx + 1);
      g_states[idx].symbol           = s;
      g_states[idx].emaHandle        = (InpUseH1Bias ? iMA(s, PERIOD_H1, InpEmaPeriod, 0, MODE_EMA, PRICE_CLOSE) : INVALID_HANDLE);
      g_states[idx].lastAlertBarTime = 0;
      g_states[idx].lastSignalText   = "";
      g_states[idx].stateLabel       = "INIT";
      g_states[idx].rangeHigh        = 0.0;
      g_states[idx].rangeLow         = 0.0;
      g_states[idx].spreadToRisk     = 0.0;
      g_states[idx].rowColor         = clrSilver;
     }

   if(ArraySize(g_states) == 0)
     {
      ArrayResize(g_states, 1);
      g_states[0].symbol           = _Symbol;
      g_states[0].emaHandle        = (InpUseH1Bias ? iMA(_Symbol, PERIOD_H1, InpEmaPeriod, 0, MODE_EMA, PRICE_CLOSE) : INVALID_HANDLE);
      g_states[0].lastAlertBarTime = 0;
      g_states[0].lastSignalText   = "";
      g_states[0].stateLabel       = "INIT";
      g_states[0].rangeHigh        = 0.0;
      g_states[0].rangeLow         = 0.0;
      g_states[0].spreadToRisk     = 0.0;
      g_states[0].rowColor         = clrSilver;
     }

   EventSetTimer(MathMax(1, InpScanIntervalSec));
   ZeroMemory(g_lastAlert);
   g_lastScanTime = 0;
   g_lastRedrawMs = 0;
   OnTimer();
   return(INIT_SUCCEEDED);
  }

//+------------------------------------------------------------------+
//| Deinitialization                                                 |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
   EventKillTimer();
   for(int i = 0; i < ArraySize(g_states); i++)
     {
      if(g_states[i].emaHandle != INVALID_HANDLE)
         IndicatorRelease(g_states[i].emaHandle);
     }
   ObjectsDeleteAll(0, g_prefix);
  }

//+------------------------------------------------------------------+
//| Periodic scan loop                                               |
//+------------------------------------------------------------------+
void OnTimer()
  {
   datetime now = TimeCurrent();
   if(now <= 0)
      return;
   if(g_lastScanTime > 0 && (now - g_lastScanTime) < InpScanIntervalSec)
      return;

   g_lastScanTime = now;
   for(int i = 0; i < ArraySize(g_states); i++)
      ScanSymbol(g_states[i], now);

   RenderDashboard(now);
  }

//+------------------------------------------------------------------+
//| Tick handler delegates to timer-throttled monitor                 |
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
      if(now > 0 && g_lastScanTime > 0 && (now - g_lastScanTime) < MathMax(1, InpScanIntervalSec))
         return(rates_total);
     }
   OnTimer();
   return(rates_total);
  }
//+------------------------------------------------------------------+
