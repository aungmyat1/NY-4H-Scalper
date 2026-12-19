//+------------------------------------------------------------------+
//|                                        NY4H_M5_RangeVisual.mq5   |
//|                                            MetaTrader Assistant  |
//+------------------------------------------------------------------+
#property copyright "MetaTrader Assistant"
#property link      ""
#property version   "1.00"
#property description "Deterministic New York 00:00-04:00 reference range with closed-bar"
#property description "M5 sweep-and-reclaim markers. Closed bars only, no repainting."
#property indicator_chart_window
#property indicator_buffers 0
#property indicator_plots   0

//====================================================================
//  Enumerations
//====================================================================
enum ENUM_RECLAIM_MODE
  {
   RECLAIM_OUTSIDE_CLOSE = 0,   // 0 - Outside close, then reclaim close
   RECLAIM_WICK_SEQUENCE = 1    // 1 - Wick sweep, reclaim on same or later bar
  };

enum ENUM_BIAS_MODE
  {
   BIAS_CURRENT    = 0,         // Latest closed H1 bar (current bias)
   BIAS_PER_SIGNAL = 1          // H1 bar closed at/before the signal bar
  };

enum ENUM_BIAS_STATE
  {
   BIAS_NEUTRAL =  0,           // No directional bias
   BIAS_BULL    =  1,           // Close above EMA, EMA rising
   BIAS_BEAR    = -1            // Close below EMA, EMA falling
  };

//====================================================================
//  Inputs
//====================================================================
input group "=== Time base & range ==="
input int   InpNyServerShift     = -7;        // Broker server -> New York hour offset
input int   InpSessionEndHourNY  = 16;        // Session cutoff hour, New York (5..23)
input int   InpHistoryDays       = 10;        // New York days to render (>= 1)
input bool  InpSkipNyWeekend      = true;     // Skip Sat/Sun NY days (off for 24/7 crypto)

input group "=== Sweep / reclaim detection ==="
input ENUM_RECLAIM_MODE InpReclaimMode = RECLAIM_OUTSIDE_CLOSE; // Detection mode
input int   InpMaxReclaimBars    = 12;        // Max M5 bars sweep -> reclaim (0 = unlimited)
input int   InpAtrPeriod         = 14;        // ATR period on closed M5 bars
input double InpStopBufferAtr    = 0.3;       // Stop buffer = x * ATR + current spread
input double InpTargetR          = 2.0;       // Target as a multiple of risk (R)
input int   InpRefTickBars       = 6;         // Stop/target reference tick length in M5 bars

input group "=== Optional H1 bias filter ==="
input bool  InpUseH1BiasFilter   = false;     // Enable the H1 EMA bias filter
input int   InpH1EmaPeriod       = 50;        // H1 EMA period
input ENUM_BIAS_MODE InpBiasMode = BIAS_PER_SIGNAL; // Bias evaluation point

input group "=== Visuals ==="
input bool  InpShowFormationBox  = true;      // Shade the 00:00-04:00 NY formation box
input bool  InpShowHud           = true;      // Show the corner HUD
input string InpObjectPrefix     = "NY4H_VIS_";       // Chart object name prefix
input color InpColorRangeHigh    = clrDodgerBlue;     // Range high colour
input color InpColorRangeLow     = clrTomato;         // Range low colour
input color InpColorBox          = clrDarkSlateGray;  // Formation box colour (near background)
input color InpColorBuy          = clrLime;           // BUY marker colour
input color InpColorSell         = clrRed;            // SELL marker colour
input color InpColorStop         = clrOrangeRed;      // Stop reference colour
input color InpColorTarget       = clrMediumSeaGreen; // Target reference colour
input int   InpHudFontSize       = 9;         // HUD font size
input color InpHudColor          = clrSilver; // HUD text colour

//====================================================================
//  Globals
//====================================================================
string   g_prefix        = "NY4H_VIS_";
int      g_emaHandle     = INVALID_HANDLE;
datetime g_lastM5BarTime = 0;
bool     g_drawn         = false;
bool     g_dataOk        = false;
bool     g_reportedLoad  = false;
uint     g_lastAttemptMs = 0;

//====================================================================
//  Time mapping helpers (explicit offset, no hidden DST logic)
//====================================================================
datetime NyFromServer(const datetime serverTime)
  {
   return((datetime)((long)serverTime + (long)InpNyServerShift * 3600));
  }

datetime ServerFromNy(const datetime nyTime)
  {
   return((datetime)((long)nyTime - (long)InpNyServerShift * 3600));
  }

// New York midnight of the day containing 'nyTime' (NY clock day, no DST).
datetime NyMidnight(const datetime nyTime)
  {
   return((datetime)(((long)nyTime / 86400) * 86400));
  }

datetime NyNow()
  {
   return(NyFromServer(TimeCurrent()));
  }

// Compact, filesystem/object-name safe timestamp tag.
string TimeTag(const datetime t)
  {
   MqlDateTime s;
   TimeToStruct(t, s);
   return(StringFormat("%04d%02d%02d%02d%02d", s.year, s.mon, s.day, s.hour, s.min));
  }

//====================================================================
//  Rate-array helpers (arrays are kept oldest-first)
//====================================================================
void EnsureAscending(MqlRates &rates[])
  {
   const int n = ArraySize(rates);
   if(n < 2)
      return;
   if(rates[0].time < rates[n - 1].time)
      return;                                   // already oldest-first

   MqlRates tmp;
   for(int i = 0, j = n - 1; i < j; i++, j--)
     {
      tmp      = rates[i];
      rates[i] = rates[j];
      rates[j] = tmp;
     }
  }

// First index with rates[i].time >= t, or ArraySize when none.
int LowerBoundIndex(const MqlRates &rates[], const datetime t)
  {
   int lo = 0;
   int hi = ArraySize(rates) - 1;
   int res = ArraySize(rates);

   while(lo <= hi)
     {
      const int mid = (lo + hi) / 2;
      if(rates[mid].time >= t)
        {
         res = mid;
         hi  = mid - 1;
        }
      else
         lo = mid + 1;
     }
   return(res);
  }

// Last index with rates[i].time <= t, or -1 when none.
int UpperBoundIndex(const MqlRates &rates[], const datetime t)
  {
   int lo = 0;
   int hi = ArraySize(rates) - 1;
   int res = -1;

   while(lo <= hi)
     {
      const int mid = (lo + hi) / 2;
      if(rates[mid].time <= t)
        {
         res = mid;
         lo  = mid + 1;
        }
      else
         hi = mid - 1;
     }
   return(res);
  }

// Index of the bar whose interval [time, time + barSeconds) contains 't'.
// Returns -1 when the grid has a hole at 't' (a constituent bar is missing).
int FindBarContaining(const MqlRates &rates[], const datetime t, const int barSeconds)
  {
   const int idx = UpperBoundIndex(rates, t);
   if(idx < 0)
      return(-1);
   if((long)rates[idx].time + barSeconds <= (long)t)
      return(-1);
   return(idx);
  }

// Closed-bar test for M5 data: a bar is closed when a newer bar exists, or when
// its own interval has fully elapsed. Never true for the forming bar.
bool IsClosedBar(const datetime barOpen, const datetime lastBarOpen, const datetime serverNow)
  {
   if(lastBarOpen > 0 && barOpen < lastBarOpen)
      return(true);
   if((long)barOpen + 300 <= (long)serverNow)
      return(true);
   return(false);
  }

//====================================================================
//  Volatility helpers (closed M5 bars only)
//====================================================================
void BuildTrueRange(const MqlRates &rates[], double &tr[])
  {
   const int n = ArraySize(rates);
   ArrayResize(tr, n);

   for(int i = 0; i < n; i++)
     {
      const double hl = rates[i].high - rates[i].low;
      if(i == 0)
        {
         tr[i] = hl;
         continue;
        }
      const double hc = MathAbs(rates[i].high - rates[i - 1].close);
      const double lc = MathAbs(rates[i].low  - rates[i - 1].close);
      tr[i] = MathMax(hl, MathMax(hc, lc));
     }
  }

// Simple ATR over 'period' true-range values ending at index 'idx'.
double AtrAt(const double &tr[], const int idx, const int period)
  {
   if(period < 1 || idx < period - 1 || idx >= ArraySize(tr))
      return(0.0);

   double sum = 0.0;
   for(int k = idx - period + 1; k <= idx; k++)
      sum += tr[k];
   return(sum / (double)period);
  }

//====================================================================
//  Chart object helpers (all objects carry the program prefix)
//====================================================================
void DeleteOwnedObjects()
  {
   ObjectsDeleteAll(0, g_prefix);
  }

bool CreateTrendLine(const string name, const datetime t1, const double p1,
                     const datetime t2, const double p2, const color clr,
                     const int width, const int style, const bool background)
  {
   if(ObjectFind(0, name) < 0)
     {
      if(!ObjectCreate(0, name, OBJ_TREND, 0, t1, p1, t2, p2))
         return(false);
     }
   ObjectMove(0, name, 0, t1, p1);
   ObjectMove(0, name, 1, t2, p2);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, name, OBJPROP_WIDTH, width);
   ObjectSetInteger(0, name, OBJPROP_STYLE, style);
   ObjectSetInteger(0, name, OBJPROP_RAY_LEFT, false);
   ObjectSetInteger(0, name, OBJPROP_RAY_RIGHT, false);
   ObjectSetInteger(0, name, OBJPROP_BACK, background);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_SELECTED, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
   return(true);
  }

bool CreateBox(const string name, const datetime t1, const double p1,
               const datetime t2, const double p2, const color clr)
  {
   if(ObjectFind(0, name) < 0)
     {
      if(!ObjectCreate(0, name, OBJ_RECTANGLE, 0, t1, p1, t2, p2))
         return(false);
     }
   ObjectMove(0, name, 0, t1, p1);
   ObjectMove(0, name, 1, t2, p2);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, name, OBJPROP_STYLE, STYLE_SOLID);
   ObjectSetInteger(0, name, OBJPROP_WIDTH, 1);
   ObjectSetInteger(0, name, OBJPROP_BACK, true);
   ObjectSetInteger(0, name, OBJPROP_FILL, true);   // shaded box for shading-capable builds
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_SELECTED, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
   return(true);
  }

bool CreateArrow(const string name, const datetime t, const double p,
                 const int code, const color clr)
  {
   if(ObjectFind(0, name) < 0)
     {
      if(!ObjectCreate(0, name, OBJ_ARROW, 0, t, p))
         return(false);
     }
   ObjectMove(0, name, 0, t, p);
   ObjectSetInteger(0, name, OBJPROP_ARROWCODE, code);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, name, OBJPROP_WIDTH, 1);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_SELECTED, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
   return(true);
  }

bool CreateLabel(const string name, const int x, const int y, const string text,
                 const color clr, const int fontSize)
  {
   if(ObjectFind(0, name) < 0)
     {
      if(!ObjectCreate(0, name, OBJ_LABEL, 0, 0, 0))
         return(false);
     }
   ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, fontSize);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, name, OBJPROP_BACK, false);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_SELECTED, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
   ObjectSetString(0, name, OBJPROP_TEXT, text);
   return(true);
  }

//====================================================================
//  H1 EMA bias
//====================================================================
// Bias of the last H1 bar that had already closed at 'cutoff' (server time).
ENUM_BIAS_STATE BiasStateFromCutoff(const datetime cutoff, const MqlRates &h1[],
                                    const double &ema[], const int nEma)
  {
   if(nEma <= 0)
      return(BIAS_NEUTRAL);

   const int i = UpperBoundIndex(h1, cutoff);
   if(i < 1)
      return(BIAS_NEUTRAL);

   const int off   = ArraySize(h1) - nEma;   // ema[] holds the newest nEma H1 bars
   const int eNow  = i - off;
   const int ePrev = i - 1 - off;
   if(eNow < 0 || ePrev < 0 || eNow >= nEma || ePrev >= nEma)
      return(BIAS_NEUTRAL);

   const double emaNow  = ema[eNow];
   const double emaPrev = ema[ePrev];
   if(emaNow == EMPTY_VALUE || emaPrev == EMPTY_VALUE)
      return(BIAS_NEUTRAL);

   const double cl = h1[i].close;
   if(cl > emaNow && emaNow > emaPrev)
      return(BIAS_BULL);
   if(cl < emaNow && emaNow < emaPrev)
      return(BIAS_BEAR);
   return(BIAS_NEUTRAL);
  }

// Bias used to filter one specific closed M5 signal bar.
ENUM_BIAS_STATE BiasStateAtSignal(const MqlRates &m5[], const int barIdx,
                                  const MqlRates &h1[], const double &ema[], const int nEma)
  {
   if(InpBiasMode == BIAS_CURRENT)
      return(BiasStateFromCutoff((datetime)((long)TimeCurrent() - 3600), h1, ema, nEma));

   // Last H1 bar whose close is at or before the signal bar's close.
   const datetime cutoff = (datetime)((long)m5[barIdx].time + 300 - 3600);
   return(BiasStateFromCutoff(cutoff, h1, ema, nEma));
  }

bool BiasAllows(const int dir, const MqlRates &m5[], const int barIdx,
                const MqlRates &h1[], const double &ema[], const int nEma)
  {
   if(!InpUseH1BiasFilter)
      return(true);

   const ENUM_BIAS_STATE st = BiasStateAtSignal(m5, barIdx, h1, ema, nEma);
   if(dir > 0)
      return(st == BIAS_BULL);
   return(st == BIAS_BEAR);
  }

//====================================================================
//  Signal rendering
//====================================================================
// dir: +1 = SELL (range high swept then reclaimed), -1 = BUY (range low swept).
bool EmitSignal(const int dir, const MqlRates &m5[], const int barIdx, const double extreme,
                const double rangeHigh, const double rangeLow, const double &tr[],
                const string dayTag)
  {
   const double entry  = m5[barIdx].close;
   const double atr    = AtrAt(tr, barIdx, InpAtrPeriod);
   const double spread = (double)SymbolInfoInteger(_Symbol, SYMBOL_SPREAD) * _Point;
   const double buffer = InpStopBufferAtr * atr + spread;

   const double stopRaw = (dir > 0) ? (extreme + buffer) : (extreme - buffer);
   const double risk    = (dir > 0) ? (stopRaw - entry) : (entry - stopRaw);
   if(!(risk > 0.0))
      return(false);                              // degenerate geometry: no marker

   const double targetRaw = (dir > 0) ? (entry - InpTargetR * risk)
                                      : (entry + InpTargetR * risk);
   const double stop    = NormalizeDouble(stopRaw,   _Digits);
   const double target  = NormalizeDouble(targetRaw, _Digits);

   const datetime t0 = m5[barIdx].time;
   const string tag  = dayTag + "_" + (dir > 0 ? "S" : "B") + "_" + TimeTag(t0);

   const double pad = 0.5 * atr + spread;
   const double arrowPrice = (dir > 0) ? (m5[barIdx].high + pad) : (m5[barIdx].low - pad);
   CreateArrow(g_prefix + "ARW_" + tag, t0, NormalizeDouble(arrowPrice, _Digits),
               (dir > 0 ? 234 : 233), (dir > 0 ? InpColorSell : InpColorBuy));

   const datetime t1 = (datetime)((long)t0 + (long)InpRefTickBars * 300);
   CreateTrendLine(g_prefix + "SL_" + tag, t0, stop,   t1, stop,   InpColorStop,   1, STYLE_DOT, false);
   CreateTrendLine(g_prefix + "TP_" + tag, t0, target, t1, target, InpColorTarget, 1, STYLE_DOT, false);
   return(true);
  }

//====================================================================
//  M5 sweep & reclaim detection (closed bars inside 04:00-16:00 NY)
//====================================================================
int DetectSweeps(const MqlRates &m5[], const double &tr[], const MqlRates &h1[],
                 const double &ema[], const int nEma, const double rangeHigh,
                 const double rangeLow, const datetime srvStart, const datetime srvEnd,
                 const string dayTag, const datetime serverNow, const datetime lastM5Bar)
  {
   const int n        = ArraySize(m5);
   const int startIdx = LowerBoundIndex(m5, srvStart);
   if(startIdx >= n)
      return(0);

   const bool sameBarReclaim = (InpReclaimMode == RECLAIM_WICK_SEQUENCE);

   int    pending  = 0;      // 0 = none, +1 = swept above, -1 = swept below
   double extreme  = 0.0;
   int    sweepIdx = -1;
   int    emitted  = 0;

   for(int i = startIdx; i < n; i++)
     {
      const datetime bt = m5[i].time;
      if(bt >= srvEnd)
         break;
      if(!IsClosedBar(bt, lastM5Bar, serverNow))
         break;

      const double hi = m5[i].high;
      const double lo = m5[i].low;
      const double cl = m5[i].close;

      // A bar sweeping both boundaries is ambiguous: cancel and do not re-arm here.
      if(hi > rangeHigh && lo < rangeLow)
        {
         pending  = 0;
         sweepIdx = -1;
         continue;
        }

      // Expire a stale sweep/reclaim sequence.
      if(pending != 0 && InpMaxReclaimBars > 0 && (i - sweepIdx) > InpMaxReclaimBars)
        {
         pending  = 0;
         sweepIdx = -1;
        }

      const bool trigAbove  = (InpReclaimMode == RECLAIM_OUTSIDE_CLOSE) ? (cl > rangeHigh) : (hi > rangeHigh);
      const bool trigBelow  = (InpReclaimMode == RECLAIM_OUTSIDE_CLOSE) ? (cl < rangeLow)  : (lo < rangeLow);
      const bool backInside = (cl > rangeLow && cl < rangeHigh);

      if(pending == 0)
        {
         if(trigAbove)
           {
            pending  = 1;
            extreme  = hi;
            sweepIdx = i;
            if(sameBarReclaim && backInside)
              {
               if(BiasAllows(1, m5, i, h1, ema, nEma) &&
                  EmitSignal(1, m5, i, extreme, rangeHigh, rangeLow, tr, dayTag))
                  emitted++;
               pending  = 0;
               sweepIdx = -1;
              }
           }
         else if(trigBelow)
           {
            pending  = -1;
            extreme  = lo;
            sweepIdx = i;
            if(sameBarReclaim && backInside)
              {
               if(BiasAllows(-1, m5, i, h1, ema, nEma) &&
                  EmitSignal(-1, m5, i, extreme, rangeHigh, rangeLow, tr, dayTag))
                  emitted++;
               pending  = 0;
               sweepIdx = -1;
              }
           }
         continue;
        }

      if(pending > 0)
        {
         if(hi > extreme)
            extreme = hi;

         if(backInside)
           {
            if(BiasAllows(1, m5, i, h1, ema, nEma) &&
               EmitSignal(1, m5, i, extreme, rangeHigh, rangeLow, tr, dayTag))
               emitted++;
            pending  = 0;
            sweepIdx = -1;
           }
         else if(trigBelow)                        // flipped straight through the range
           {
            pending  = -1;
            extreme  = lo;
            sweepIdx = i;
           }
         continue;
        }

      // pending < 0 : swept below the range low
      if(lo < extreme)
         extreme = lo;

      if(backInside)
        {
         if(BiasAllows(-1, m5, i, h1, ema, nEma) &&
            EmitSignal(-1, m5, i, extreme, rangeHigh, rangeLow, tr, dayTag))
            emitted++;
         pending  = 0;
         sweepIdx = -1;
        }
      else if(trigAbove)
        {
         pending  = 1;
         extreme  = hi;
         sweepIdx = i;
        }
     }

   return(emitted);
  }

//====================================================================
//  HUD
//====================================================================
void DrawHud(const datetime nyNow, const bool haveRange, const datetime rangeDay,
             const double rangeHigh, const double rangeLow, const double atrLast,
             const ENUM_BIAS_STATE bias, const int signals, const string note)
  {
   if(!InpShowHud)
      return;

   string biasText = "OFF";
   if(InpUseH1BiasFilter)
     {
      if(bias == BIAS_BULL)
         biasText = "BULL";
      else if(bias == BIAS_BEAR)
         biasText = "BEAR";
      else
         biasText = "NEUTRAL";
     }

   string lines[5];
   lines[0] = "NY4H M5 Range  |  NY " + TimeToString(nyNow, TIME_DATE | TIME_MINUTES);

   if(haveRange)
     {
      const double width = rangeHigh - rangeLow;
      const double ratio = (atrLast > 0.0) ? (width / atrLast) : 0.0;
      lines[1] = "Range " + TimeToString(rangeDay, TIME_DATE) +
                 "   High " + DoubleToString(rangeHigh, _Digits) +
                 "   Low "  + DoubleToString(rangeLow, _Digits);
      lines[2] = "Width " + DoubleToString(width / _Point, 1) + " pts  |  " +
                 DoubleToString(ratio, 2) + " x ATR(" + IntegerToString(InpAtrPeriod) + ")";
     }
   else
     {
      lines[1] = "Range: no completed NY 00:00-04:00 session in view";
      lines[2] = "Width: n/a";
     }

   lines[3] = "H1 EMA" + IntegerToString(InpH1EmaPeriod) + " bias: " + biasText +
              (StringLen(note) > 0 ? "   (" + note + ")" : "");
   lines[4] = "M5 sweep signals drawn: " + IntegerToString(signals);

   const int step = InpHudFontSize + 6;
   for(int i = 0; i < 5; i++)
      CreateLabel(g_prefix + "HUD_" + IntegerToString(i + 1), 10, 16 + i * step,
                  lines[i], InpHudColor, InpHudFontSize);
  }

//====================================================================
//  Full redraw (called on load and on each new M5 bar only)
//====================================================================
void RedrawAll()
  {
   DeleteOwnedObjects();

   const datetime serverNow = TimeCurrent();
   const datetime lastM5Bar = (datetime)SeriesInfoInteger(_Symbol, PERIOD_M5, SERIES_LASTBAR_DATE);
   const datetime nyNow     = NyFromServer(serverNow);

   const int histDays = (InpHistoryDays > 0) ? InpHistoryDays : 1;

   // Count-based copies: unlike the datetime-range variant, these request the
   // missing history from the server on a freshly loaded chart or symbol.
   const int h1Need = (histDays + 9) * 24 + 64;
   const int m5Need = (histDays + 8) * 288 + 64;

   MqlRates h1[];
   MqlRates m5[];
   const int nH1 = CopyRates(_Symbol, PERIOD_H1, 0, h1Need, h1);
   const int nM5 = CopyRates(_Symbol, PERIOD_M5, 0, m5Need, m5);

   g_dataOk = (nH1 > 0 && nM5 > 0);

   if(!g_dataOk)
     {
      if(!g_reportedLoad)
        {
         Print("NY4H_M5_RangeVisual: waiting for ", _Symbol,
               " history (H1 bars=", nH1, ", M5 bars=", nM5, ").");
         g_reportedLoad = true;
        }
      DrawHud(nyNow, false, 0, 0.0, 0.0, 0.0, BIAS_NEUTRAL, 0, "loading H1/M5 history");
      ChartRedraw();
      return;
     }
   g_reportedLoad = false;

   EnsureAscending(h1);
   EnsureAscending(m5);

   double tr[];
   BuildTrueRange(m5, tr);

   double ema[];
   int    nEma = 0;
   if(InpUseH1BiasFilter && g_emaHandle != INVALID_HANDLE)
     {
      nEma = CopyBuffer(g_emaHandle, 0, 0, nH1, ema);
      if(nEma < 0)
         nEma = 0;
     }

   const datetime nyMidNow  = NyMidnight(nyNow);
   const datetime oldestMid = (datetime)((long)nyMidNow - (long)histDays * 86400);

   bool     haveRange = false;
   datetime hudDay    = 0;
   double   hudHigh   = 0.0;
   double   hudLow    = 0.0;
   int      signals   = 0;

   for(datetime mid = oldestMid; mid <= nyMidNow; mid = (datetime)((long)mid + 86400))
     {
      MqlDateTime ds;
      TimeToStruct(mid, ds);
      if(InpSkipNyWeekend && (ds.day_of_week == 0 || ds.day_of_week == 6))
         continue;                                // NY weekend: no session

      const datetime srvMid   = ServerFromNy(mid);
      const datetime srvStart = (datetime)((long)srvMid + 4 * 3600);

      // --- Range construction from the four completed H1 candles 00:00-03:00 NY
      double   rh        = -DBL_MAX;
      double   rl        =  DBL_MAX;
      datetime lastClose = 0;
      bool     complete  = true;

      for(int k = 0; k < 4; k++)
        {
         const datetime want = (datetime)((long)srvMid + (long)k * 3600);
         const int      idx  = FindBarContaining(h1, want, 3600);
         if(idx < 0)
           {
            complete = false;
            break;
           }
         if(h1[idx].high > rh)
            rh = h1[idx].high;
         if(h1[idx].low < rl)
            rl = h1[idx].low;
         lastClose = (datetime)((long)h1[idx].time + 3600);
        }

      if(!complete || rh <= rl)
         continue;
      if(lastClose > serverNow)
         continue;                                // range not locked yet (04:00 NY not reached)

      // --- Render the locked session range
      const datetime srvEnd = ServerFromNy((datetime)((long)mid + (long)InpSessionEndHourNY * 3600));
      const string   dayTag = TimeTag(mid);

      CreateTrendLine(g_prefix + "RH_" + dayTag, srvStart, rh, srvEnd, rh,
                      InpColorRangeHigh, 1, STYLE_SOLID, true);
      CreateTrendLine(g_prefix + "RL_" + dayTag, srvStart, rl, srvEnd, rl,
                      InpColorRangeLow, 1, STYLE_SOLID, true);

      if(InpShowFormationBox)
         CreateBox(g_prefix + "BOX_" + dayTag, srvMid, rh, srvStart, rl, InpColorBox);

      hudDay    = mid;
      hudHigh   = rh;
      hudLow    = rl;
      haveRange = true;

      // --- Closed M5 sweep/reclaim markers inside 04:00-16:00 NY
      signals += DetectSweeps(m5, tr, h1, ema, nEma, rh, rl, srvStart, srvEnd,
                              dayTag, serverNow, lastM5Bar);
     }

   double atrLast = 0.0;
   int    atrIdx  = nM5 - 1;
   if(atrIdx >= 0 && !IsClosedBar(m5[atrIdx].time, lastM5Bar, serverNow))
      atrIdx--;
   if(atrIdx >= 0)
      atrLast = AtrAt(tr, atrIdx, InpAtrPeriod);

   const ENUM_BIAS_STATE bias = InpUseH1BiasFilter
                                ? BiasStateFromCutoff((datetime)((long)serverNow - 3600), h1, ema, nEma)
                                : BIAS_NEUTRAL;

   DrawHud(nyNow, haveRange, hudDay, hudHigh, hudLow, atrLast, bias, signals, "");
   ChartRedraw();
  }

//====================================================================
//  Recompute guard: only on load and when a new M5 bar has formed
//====================================================================
void MaybeRedraw()
  {
   const datetime t     = (datetime)SeriesInfoInteger(_Symbol, PERIOD_M5, SERIES_LASTBAR_DATE);
   const uint     nowMs = GetTickCount();

   // Recompute on load, on every new M5 bar, and retry while history is missing.
   const bool firstOrNewBar = (!g_drawn || (t > 0 && t != g_lastM5BarTime));
   const bool retryMissing  = (!g_dataOk && (nowMs - g_lastAttemptMs) >= 5000);
   if(!firstOrNewBar && !retryMissing)
      return;

   g_lastAttemptMs = nowMs;
   if(t > 0)
      g_lastM5BarTime = t;
   g_drawn = true;
   RedrawAll();
  }

// Keep only the HUD clock live between redraws.
void RefreshHudClock()
  {
   if(!InpShowHud)
      return;

   const string name = g_prefix + "HUD_1";
   if(ObjectFind(0, name) < 0)
      return;

   const string text = "NY4H M5 Range  |  NY " + TimeToString(NyNow(), TIME_DATE | TIME_MINUTES);
   if(ObjectGetString(0, name, OBJPROP_TEXT) != text)
     {
      ObjectSetString(0, name, OBJPROP_TEXT, text);
      ChartRedraw();
     }
  }

//====================================================================
//  Lifecycle
//====================================================================
int OnInit()
  {
   g_prefix = (StringLen(InpObjectPrefix) > 0) ? InpObjectPrefix : "NY4H_VIS_";

   if(InpSessionEndHourNY < 5 || InpSessionEndHourNY > 23)
     {
      Print("NY4H_M5_RangeVisual: InpSessionEndHourNY must be between 5 and 23.");
      return(INIT_PARAMETERS_INCORRECT);
     }
   if(InpHistoryDays < 1)
     {
      Print("NY4H_M5_RangeVisual: InpHistoryDays must be at least 1.");
      return(INIT_PARAMETERS_INCORRECT);
     }
   if(InpAtrPeriod < 1)
     {
      Print("NY4H_M5_RangeVisual: InpAtrPeriod must be at least 1.");
      return(INIT_PARAMETERS_INCORRECT);
     }
   if(InpH1EmaPeriod < 2)
     {
      Print("NY4H_M5_RangeVisual: InpH1EmaPeriod must be at least 2.");
      return(INIT_PARAMETERS_INCORRECT);
     }

   if(InpUseH1BiasFilter)
     {
      g_emaHandle = iMA(_Symbol, PERIOD_H1, InpH1EmaPeriod, 0, MODE_EMA, PRICE_CLOSE);
      if(g_emaHandle == INVALID_HANDLE)
        {
         Print("NY4H_M5_RangeVisual: failed to create the H1 EMA indicator handle.");
         return(INIT_FAILED);
        }
     }

   g_lastM5BarTime = 0;
   g_drawn         = false;
   g_dataOk        = false;
   g_reportedLoad  = false;
   g_lastAttemptMs = 0;
   DeleteOwnedObjects();
   EventSetTimer(1);
   return(INIT_SUCCEEDED);
  }

void OnDeinit(const int reason)
  {
   EventKillTimer();
   DeleteOwnedObjects();
   ChartRedraw();

   if(g_emaHandle != INVALID_HANDLE)
     {
      IndicatorRelease(g_emaHandle);
      g_emaHandle = INVALID_HANDLE;
     }
  }

void OnTimer()
  {
   MaybeRedraw();
   RefreshHudClock();
  }

int OnCalculate(const int rates_total, const int prev_calculated,
                const datetime &time[], const double &open[], const double &high[],
                const double &low[], const double &close[], const long &tick_volume[],
                const long &volume[], const int &spread[])
  {
   if(rates_total < 2)
      return(0);

   if(prev_calculated == 0)
      g_drawn = false;                          // first calculation after load/reload

   MaybeRedraw();
   return(rates_total);
  }
//+------------------------------------------------------------------+
