//+------------------------------------------------------------------+
//|                                   Scalp_MultiSymbol_Scanner.mq5 |
//|  24/7 multi-symbol scalping condition ranker: Spread/SL, ATR     |
//|  baseline health, H1 EMA bias, ADX regime & tick pulse.          |
//+------------------------------------------------------------------+
#property copyright "Scalp Scanner"
#property link      ""
#property version   "1.10"
#property indicator_chart_window
#property indicator_plots 0

//--- Input parameters
input string          InpSymbols        = "EURUSD-VIP,GBPUSD-VIP,USDJPY-VIP,XAUUSD-VIP,BTCUSD"; // Watchlist (comma-separated)
input ENUM_TIMEFRAMES InpExecTf         = PERIOD_M5;                      // Execution TF for Spread & ATR
input int             InpAtrPeriod      = 14;                             // ATR period on execution TF
input int             InpAtrBaselineBars= 20;                             // Rolling bars for ATR baseline
input double          InpSlAtrMult      = 1.0;                            // Stop-loss multiple of ATR (SL = Mult * ATR)
input double          InpMaxSpreadRatio = 0.15;                           // Max allowed Spread / SL ratio (0.15 = 15%)
input ENUM_TIMEFRAMES InpBiasTf         = PERIOD_H1;                      // Bias timeframe
input int             InpEmaPeriod      = 50;                             // Bias EMA period
input ENUM_TIMEFRAMES InpAdxTf          = PERIOD_M15;                     // Regime timeframe for ADX
input int             InpAdxPeriod      = 14;                             // ADX period
input double          InpAdxTrendMin    = 22.0;                           // ADX threshold for TREND regime
input double          InpAdxRangeMax    = 18.0;                           // ADX threshold for RANGE regime
input int             InpTickWindowSec  = 60;                             // Recent tick activity window (seconds)
input int             InpTickBaseMult   = 5;                              // Baseline window multiplier (5 * 60s = 5m avg/min)
input int             InpRefreshSec     = 2;                              // Minimum dashboard redraw interval (sec)
input int             InpCornerX        = 16;                             // Panel X offset (px)
input int             InpCornerY        = 28;                             // Panel Y offset (px)
input int             InpFontSize       = 9;                              // Panel font size

//--- Symbol state structure
struct SymbolScanRow
  {
   string symbol;
   bool   valid;
   int    score;         // 0..100 composite condition score
   double spreadRatio;   // Spread / SL distance
   double atrRatio;      // Current ATR / Baseline ATR
   string biasLabel;     // BULL / BEAR / FLAT
   double adxValue;      // Current ADX
   string regimeLabel;   // TREND / RANGE / MID
   double tickRatio;     // Recent tick rate / baseline tick rate
   string statusLabel;   // PRIME / GOOD / WATCH / SKIP
   color  rowColor;
  };

//--- Global handles & state
string        g_symbols[];
int           g_atrHandles[];
int           g_emaHandles[];
int           g_adxHandles[];
datetime      g_lastDrawTime = 0;
string        g_prefix       = "SCALP_SCAN_";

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
//| Clamp helper                                                     |
//+------------------------------------------------------------------+
double ClampDouble(const double v, const double lo, const double hi)
  {
   if(v < lo)
      return lo;
   if(v > hi)
      return hi;
   return v;
  }

//+------------------------------------------------------------------+
//| Compute rolling baseline SMA of ATR buffer (index 0 = newest)    |
//+------------------------------------------------------------------+
double CalcAtrBaseline(const int atrHandle, const int bars)
  {
   if(atrHandle == INVALID_HANDLE || bars <= 0)
      return 0.0;

   double buf[];
   ArraySetAsSeries(buf, true);
   int copied = CopyBuffer(atrHandle, 0, 1, bars, buf);
   if(copied <= 0)
      return 0.0;

   double sum = 0.0;
   for(int i = 0; i < copied; i++)
      sum += buf[i];
   return sum / copied;
  }

//+------------------------------------------------------------------+
//| Compute recent vs baseline tick activity ratio                   |
//+------------------------------------------------------------------+
double CalcTickActivityRatio(const string sym, const datetime nowServer)
  {
   int winSec = MathMax(10, InpTickWindowSec);
   int mult   = MathMax(2, InpTickBaseMult);

   ulong recentFromMs = (ulong)(nowServer - winSec) * 1000;
   ulong toMs         = (ulong)nowServer * 1000 + 999;
   ulong baseFromMs   = (ulong)(nowServer - (winSec * mult)) * 1000;

   MqlTick recentTicks[];
   MqlTick baseTicks[];

   int recentCount = CopyTicksRange(sym, recentTicks, COPY_TICKS_ALL, recentFromMs, toMs);
   int baseCount   = CopyTicksRange(sym, baseTicks, COPY_TICKS_ALL, baseFromMs, recentFromMs - 1);

   if(recentCount < 0)
      recentCount = 0;
   if(baseCount <= 0)
      return (recentCount > 0) ? 1.0 : 0.0;

   double avgBaseWindowTicks = (double)baseCount / (double)(mult - 1);
   if(avgBaseWindowTicks <= 0.0)
      return (recentCount > 0) ? 1.0 : 0.0;

   return (double)recentCount / avgBaseWindowTicks;
  }

//+------------------------------------------------------------------+
//| Parse comma-separated symbols and initialize indicator handles   |
//+------------------------------------------------------------------+
int OnInit()
  {
   string raw[];
   int count = StringSplit(InpSymbols, ',', raw);
   if(count <= 0)
     {
      ArrayResize(g_symbols, 1);
      g_symbols[0] = _Symbol;
      count = 1;
     }
   else
     {
      ArrayResize(g_symbols, 0);
      for(int i = 0; i < count; i++)
        {
         string s = raw[i];
         StringTrimLeft(s);
         StringTrimRight(s);
         if(StringLen(s) == 0)
            continue;

         if(!SymbolSelect(s, true))
            PrintFormat("Warning: SymbolSelect failed for '%s' (err=%d)", s, GetLastError());

         int idx = ArraySize(g_symbols);
         ArrayResize(g_symbols, idx + 1);
         g_symbols[idx] = s;
        }
      count = ArraySize(g_symbols);
      if(count == 0)
        {
         ArrayResize(g_symbols, 1);
         g_symbols[0] = _Symbol;
         count = 1;
        }
     }

   ArrayResize(g_atrHandles, count);
   ArrayResize(g_emaHandles, count);
   ArrayResize(g_adxHandles, count);

   for(int i = 0; i < count; i++)
     {
      g_atrHandles[i] = iATR(g_symbols[i], InpExecTf, InpAtrPeriod);
      g_emaHandles[i] = iMA(g_symbols[i], InpBiasTf, InpEmaPeriod, 0, MODE_EMA, PRICE_CLOSE);
      g_adxHandles[i] = iADX(g_symbols[i], InpAdxTf, InpAdxPeriod);
     }

   g_lastDrawTime = 0;
   EventSetTimer(MathMax(1, InpRefreshSec));
   ScanAndRender();
   return(INIT_SUCCEEDED);
  }

//+------------------------------------------------------------------+
//| Release indicator handles and remove chart objects               |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
   EventKillTimer();
   int n = ArraySize(g_symbols);
   for(int i = 0; i < n; i++)
     {
      if(g_atrHandles[i] != INVALID_HANDLE)
         IndicatorRelease(g_atrHandles[i]);
      if(g_emaHandles[i] != INVALID_HANDLE)
         IndicatorRelease(g_emaHandles[i]);
      if(g_adxHandles[i] != INVALID_HANDLE)
         IndicatorRelease(g_adxHandles[i]);
     }
   ObjectsDeleteAll(0, g_prefix);
  }

//+------------------------------------------------------------------+
//| Periodic 24/7 scan & rank loop                                   |
//+------------------------------------------------------------------+
void OnTimer()
  {
   datetime now = TimeCurrent();
   if(now <= 0)
      return;
   if(g_lastDrawTime > 0 && (now - g_lastDrawTime) < InpRefreshSec)
      return;

   g_lastDrawTime = now;
   ScanAndRender();
  }

//+------------------------------------------------------------------+
//| Indicator calculation entry point                                |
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
   OnTimer();
   return(rates_total);
  }
//+------------------------------------------------------------------+
//| Evaluate a single symbol across all scanner rules                |
//+------------------------------------------------------------------+
SymbolScanRow EvaluateSymbol(const int idx, const datetime nowServer)
  {
   SymbolScanRow row;
   row.symbol      = g_symbols[idx];
   row.valid       = false;
   row.score       = 0;
   row.spreadRatio = 999.0;
   row.atrRatio    = 0.0;
   row.biasLabel   = "N/A";
   row.adxValue    = 0.0;
   row.regimeLabel = "N/A";
   row.tickRatio   = 0.0;
   row.statusLabel = "SKIP";
   row.rowColor    = clrSilver;

   double point = SymbolInfoDouble(row.symbol, SYMBOL_POINT);
   long spreadPts = SymbolInfoInteger(row.symbol, SYMBOL_SPREAD);
   if(point <= 0.0 || spreadPts < 0)
      return row;

   double atrBuf[];
   double emaBuf[];
   double adxBuf[];
   ArraySetAsSeries(atrBuf, true);
   ArraySetAsSeries(emaBuf, true);
   ArraySetAsSeries(adxBuf, true);

   if(g_atrHandles[idx] == INVALID_HANDLE || CopyBuffer(g_atrHandles[idx], 0, 0, 2, atrBuf) < 1)
      return row;
   if(g_emaHandles[idx] == INVALID_HANDLE || CopyBuffer(g_emaHandles[idx], 0, 0, 2, emaBuf) < 1)
      return row;
   if(g_adxHandles[idx] == INVALID_HANDLE || CopyBuffer(g_adxHandles[idx], 0, 0, 2, adxBuf) < 1)
      return row;

   double atr = atrBuf[0];
   double slDist = atr * InpSlAtrMult;
   double spreadPrice = (double)spreadPts * point;

   if(atr <= 0.0 || slDist <= 0.0)
      return row;

   row.valid       = true;
   row.spreadRatio = spreadPrice / slDist;
   double atrBase  = CalcAtrBaseline(g_atrHandles[idx], InpAtrBaselineBars);
   row.atrRatio    = (atrBase > 0.0) ? (atr / atrBase) : 1.0;
   row.tickRatio   = CalcTickActivityRatio(row.symbol, nowServer);

   //--- H1 50 EMA bias
   double h1Close = iClose(row.symbol, InpBiasTf, 0);
   double ema50   = emaBuf[0];
   if(h1Close > ema50)
      row.biasLabel = "BULL";
   else if(h1Close < ema50)
      row.biasLabel = "BEAR";
   else
      row.biasLabel = "FLAT";

   //--- ADX regime
   row.adxValue = adxBuf[0];
   if(row.adxValue >= InpAdxTrendMin)
      row.regimeLabel = "TREND";
   else if(row.adxValue <= InpAdxRangeMax)
      row.regimeLabel = "RANGE";
   else
      row.regimeLabel = "MID";

   //--- 1. Spread-to-SL score (0..35 pts)
   double sprPts = 0.0;
   if(InpMaxSpreadRatio <= 0.0)
     {
      sprPts = 35.0;
     }
   else if(row.spreadRatio <= InpMaxSpreadRatio)
     {
      double ratioNorm = ClampDouble(row.spreadRatio / InpMaxSpreadRatio, 0.0, 1.0);
      sprPts = 35.0 * (1.0 - 0.5 * ratioNorm); // 35 at 0%, ~17.5 at cap
     }
   else
     {
      double over = ClampDouble((row.spreadRatio - InpMaxSpreadRatio) / InpMaxSpreadRatio, 0.0, 1.0);
      sprPts = 10.0 * (1.0 - over);
     }

   //--- 2. ATR baseline health score (0..25 pts)
   double atrPts = 0.0;
   if(row.atrRatio < 0.70)
     {
      atrPts = 25.0 * ClampDouble(row.atrRatio / 0.70, 0.0, 1.0); // dead/compressed
     }
   else if(row.atrRatio <= 2.50)
     {
      atrPts = 25.0; // healthy active range/expansion
     }
   else
     {
      double spikePenalty = ClampDouble((row.atrRatio - 2.50) / 2.50, 0.0, 1.0);
      atrPts = 25.0 * (1.0 - 0.7 * spikePenalty);
     }

   //--- 3. ADX regime score (0..20 pts)
   double adxPts = 0.0;
   if(row.regimeLabel == "TREND")
      adxPts = 20.0;
   else if(row.regimeLabel == "RANGE")
      adxPts = 18.0;
   else
      adxPts = 9.0;

   //--- 4. Tick activity score (0..20 pts)
   double tickPts = 20.0 * ClampDouble(row.tickRatio / 1.0, 0.0, 1.25) / 1.25;
   if(row.tickRatio < 0.25)
      tickPts *= 0.4; // very quiet / stale feed

   row.score = (int)MathRound(ClampDouble(sprPts + atrPts + adxPts + tickPts, 0.0, 100.0));

   //--- Status gate: spread & tick pulse are hard requirements
   bool spreadOk = (InpMaxSpreadRatio <= 0.0 || row.spreadRatio <= InpMaxSpreadRatio);
   if(!spreadOk || row.tickRatio < 0.20)
     {
      row.statusLabel = "SKIP";
      row.rowColor    = clrTomato;
     }
   else if(row.score >= 78)
     {
      row.statusLabel = "PRIME";
      row.rowColor    = clrLimeGreen;
     }
   else if(row.score >= 60)
     {
      row.statusLabel = "GOOD";
      row.rowColor    = clrDodgerBlue;
     }
   else
     {
      row.statusLabel = "WATCH";
      row.rowColor    = clrGold;
     }

   return row;
  }

//+------------------------------------------------------------------+
//| Sort rows descending by composite scalping score                 |
//+------------------------------------------------------------------+
void SortRowsByScore(SymbolScanRow &rows[])
  {
   int n = ArraySize(rows);
   for(int i = 0; i < n - 1; i++)
     {
      int bestIdx = i;
      for(int j = i + 1; j < n; j++)
        {
         if(rows[j].score > rows[bestIdx].score)
            bestIdx = j;
        }
      if(bestIdx != i)
        {
         SymbolScanRow tmp = rows[i];
         rows[i] = rows[bestIdx];
         rows[bestIdx] = tmp;
        }
     }
  }

//+------------------------------------------------------------------+
//| Create or update a label object on chart                         |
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
//| Scan all watchlist symbols, rank by score and draw the board     |
//+------------------------------------------------------------------+
void ScanAndRender()
  {
   datetime now = TimeCurrent();
   if(now <= 0)
      return;

   int n = ArraySize(g_symbols);
   int lineStep = InpFontSize + 7;

   SymbolScanRow rows[];
   ArrayResize(rows, n);
   for(int i = 0; i < n; i++)
      rows[i] = EvaluateSymbol(i, now);

   SortRowsByScore(rows);

   string title = StringFormat("24/7 SCALP RANKER | %s EMA%d %s | ADX%d %s | Spr<=%.0f%% | %s",
                               ShortTf(InpExecTf),
                               InpEmaPeriod,
                               ShortTf(InpBiasTf),
                               InpAdxPeriod,
                               ShortTf(InpAdxTf),
                               InpMaxSpreadRatio * 100.0,
                               TimeToString(now, TIME_MINUTES));
   UpsertLabel("TITLE", InpCornerX, InpCornerY, title, clrWhite, true);

   string header = StringFormat("%-2s %-10s %4s %6s %5s %5s %10s %5s %-5s",
                                "#", "SYMBOL", "SCORE", "SPR/SL", "ATR/B", "BIAS", "ADX(REG)", "TCK/B", "STATE");
   UpsertLabel("HEADER", InpCornerX, InpCornerY + lineStep, header, clrAqua, true);

   for(int i = 0; i < n; i++)
     {
      string sprText = rows[i].valid ? StringFormat("%6.1f%%", rows[i].spreadRatio * 100.0) : "   N/A ";
      string atrText = rows[i].valid ? StringFormat("%5.2fx", rows[i].atrRatio) : "  N/A ";
      string adxText = rows[i].valid ? StringFormat("%4.1f %-5s", rows[i].adxValue, rows[i].regimeLabel) : "  N/A    ";
      string tckText = rows[i].valid ? StringFormat("%5.2fx", rows[i].tickRatio) : "  N/A ";
      string line    = StringFormat("%-2d %-10s %4d %6s %5s %5s %10s %5s %-5s",
                                    i + 1, rows[i].symbol, rows[i].score,
                                    sprText, atrText, rows[i].biasLabel,
                                    adxText, tckText, rows[i].statusLabel);

      int y = InpCornerY + lineStep * (i + 2);
      UpsertLabel("ROW_" + IntegerToString(i), InpCornerX, y, line, rows[i].rowColor,
                  (i == 0 && rows[i].score >= 78));
     }

   ChartRedraw(0);
  }
//+------------------------------------------------------------------+
