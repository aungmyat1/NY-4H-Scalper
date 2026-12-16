//+------------------------------------------------------------------+
//|                                   Scalp_MultiSymbol_Scanner.mq5 |
//|     Multi-symbol scanner: Spread/SL ratio, H1 50 EMA, ADX regime |
//+------------------------------------------------------------------+
#property copyright "Scalp Scanner"
#property link      ""
#property version   "1.00"
#property indicator_chart_window
#property indicator_plots 0

//--- Input parameters
input string          InpSymbols        = "EURUSD-VIP,GBPUSD-VIP,USDJPY-VIP,XAUUSD-VIP,BTCUSD"; // Watchlist (comma-separated)
input ENUM_TIMEFRAMES InpExecTf         = PERIOD_M5;                      // Execution TF for Spread & ATR
input int             InpAtrPeriod      = 14;                             // ATR period on execution TF
input double          InpSlAtrMult      = 1.0;                            // Stop-loss multiple of ATR (SL = Mult * ATR)
input double          InpMaxSpreadRatio = 0.15;                           // Max allowed Spread / SL ratio (0.15 = 15%)
input ENUM_TIMEFRAMES InpBiasTf         = PERIOD_H1;                      // Bias timeframe
input int             InpEmaPeriod      = 50;                             // Bias EMA period
input ENUM_TIMEFRAMES InpAdxTf          = PERIOD_M15;                     // Regime timeframe for ADX
input int             InpAdxPeriod      = 14;                             // ADX period
input double          InpAdxTrendMin    = 22.0;                           // ADX threshold for TREND regime
input double          InpAdxRangeMax    = 18.0;                           // ADX threshold for RANGE regime
input int             InpRefreshSec     = 2;                              // Minimum dashboard redraw interval (sec)
input int             InpCornerX        = 16;                             // Panel X offset (px)
input int             InpCornerY        = 28;                             // Panel Y offset (px)
input int             InpFontSize       = 9;                              // Panel font size

//--- Symbol state structure
struct SymbolScanRow
  {
   string symbol;
   bool   valid;
   double spreadRatio;
   string biasLabel;
   double adxValue;
   string regimeLabel;
   string statusLabel;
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
   ScanAndRender();
   return(INIT_SUCCEEDED);
  }

//+------------------------------------------------------------------+
//| Release indicator handles and remove chart objects               |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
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
   datetime now = TimeCurrent();
   if(now - g_lastDrawTime >= InpRefreshSec)
     {
      ScanAndRender();
      g_lastDrawTime = now;
     }
   return(rates_total);
  }

//+------------------------------------------------------------------+
//| Evaluate a single symbol across all scanner rules                |
//+------------------------------------------------------------------+
SymbolScanRow EvaluateSymbol(const int idx)
  {
   SymbolScanRow row;
   row.symbol      = g_symbols[idx];
   row.valid       = false;
   row.spreadRatio = 999.0;
   row.biasLabel   = "N/A";
   row.adxValue    = 0.0;
   row.regimeLabel = "N/A";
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

   if(slDist <= 0.0)
      return row;

   row.spreadRatio = spreadPrice / slDist;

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

   //--- Overall gate check
   bool spreadOk = (row.spreadRatio <= InpMaxSpreadRatio);
   bool biasOk   = (row.biasLabel == "BULL" || row.biasLabel == "BEAR");
   bool regimeOk = (row.regimeLabel == "TREND" || row.regimeLabel == "RANGE");

   row.valid = true;
   if(spreadOk && biasOk && regimeOk)
     {
      row.statusLabel = "READY";
      row.rowColor    = clrLimeGreen;
     }
   else if(!spreadOk)
     {
      row.statusLabel = "WIDE_SPR";
      row.rowColor    = clrTomato;
     }
   else
     {
      row.statusLabel = "CHOP";
      row.rowColor    = clrGold;
     }

   return row;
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
//| Scan all watchlist symbols and draw compact table                |
//+------------------------------------------------------------------+
void ScanAndRender()
  {
   int n = ArraySize(g_symbols);
   int lineStep = InpFontSize + 7;

   string title = StringFormat("SCALP SCANNER [%s | EMA%d %s | ADX(%d) %s | MaxSpr %.0f%%]",
                               EnumToString(InpExecTf),
                               InpEmaPeriod,
                               EnumToString(InpBiasTf),
                               InpAdxPeriod,
                               EnumToString(InpAdxTf),
                               InpMaxSpreadRatio * 100.0);
   UpsertLabel("TITLE", InpCornerX, InpCornerY, title, clrWhite, true);

   string header = StringFormat("%-10s %-8s %-6s %-11s %-8s",
                                "SYMBOL", "SPR/SL", "BIAS", "ADX(REG)", "SIGNAL");
   UpsertLabel("HEADER", InpCornerX, InpCornerY + lineStep, header, clrAqua, true);

   for(int i = 0; i < n; i++)
     {
      SymbolScanRow r = EvaluateSymbol(i);
      string sprText = r.valid ? StringFormat("%5.1f%%", r.spreadRatio * 100.0) : "  N/A ";
      string adxText = r.valid ? StringFormat("%4.1f(%-5s)", r.adxValue, r.regimeLabel) : "   N/A   ";
      string line    = StringFormat("%-10s %-8s %-6s %-11s %-8s",
                                    r.symbol, sprText, r.biasLabel, adxText, r.statusLabel);

      int y = InpCornerY + lineStep * (i + 2);
      UpsertLabel("ROW_" + IntegerToString(i), InpCornerX, y, line, r.rowColor, false);
     }

   ChartRedraw(0);
  }
//+------------------------------------------------------------------+
