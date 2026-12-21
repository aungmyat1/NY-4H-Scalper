//+------------------------------------------------------------------+
//|                    SuperScalp_Pro_Mode1_Signals.mq5              |
//|   Read-only signal replica of "SuperScalp Pro Auto Trader" Mode 1|
//|                                                                  |
//|   The MQL5 Market EA "SuperScalp Pro Auto Trader" (product       |
//|   176681) ships as a compiled .ex5 with no published source, so  |
//|   it cannot be converted into an indicator. This file reproduces  |
//|   its documented Mode-1 signal logic (Supertrend trigger + EMA +  |
//|   higher-timeframe EMA + RSI filters + ATR SL/TP) as a purely    |
//|   read-only indicator that shows the same style of buy/sell      |
//|   arrows and ATR stop-loss / take-profit levels on the chart.    |
//|                                                                  |
//|   THIS INDICATOR NEVER TRADES. It only draws signals.            |
//+------------------------------------------------------------------+
#property copyright "MetaTrader Assistant"
#property version   "1.11"
#property description "Read-only replica of the Mode-1 signal logic of 'SuperScalp Pro Auto Trader'."
#property description "Supertrend trigger + EMA trend + higher-timeframe EMA + RSI filters + ATR SL/TP."
#property description "v1.11: independent Supertrend ATR period, completed HTF filter, explicit indexing and data validation."
#property description "This indicator never trades."
#property indicator_chart_window
#property indicator_buffers 7
#property indicator_plots   4

#property indicator_label1  "SSP Buy"
#property indicator_type1   DRAW_ARROW
#property indicator_color1  clrLime
#property indicator_width1  2
#property indicator_label2  "SSP Sell"
#property indicator_type2   DRAW_ARROW
#property indicator_color2  clrRed
#property indicator_width2  2
#property indicator_label3  "SSP Stop Loss"
#property indicator_type3   DRAW_LINE
#property indicator_color3  clrTomato
#property indicator_style3  STYLE_DOT
#property indicator_width3  1
#property indicator_label4  "SSP Take Profit"
#property indicator_type4   DRAW_LINE
#property indicator_color4  clrDodgerBlue
#property indicator_style4  STYLE_DOT
#property indicator_width4  1

//--- Mode 1 signal engine
input group "=== Mode 1 signal engine (Supertrend) ==="
input int    InpSupertrendPeriod = 14;      // Supertrend ATR period
input double InpSupertrendMult   = 1.0;     // Supertrend multiplier

input group "=== ATR for SL / TP ==="
input int    InpAtrPeriod       = 14;       // ATR period
input double InpAtrSlMult       = 1.5;      // Stop loss = entry -/+ this * ATR
input double InpAtrTpMult       = 6.0;      // Take profit = entry +/- this * ATR

input group "=== EMA trend filter (current timeframe) ==="
input bool   InpUseEmaFilter    = true;     // Enable EMA trend filter
input int    InpEmaFast         = 50;       // Fast EMA period
input int    InpEmaSlow         = 200;      // Slow EMA period

input group "=== Higher-timeframe trend filter ==="
input bool             InpUseHtfFilter = true;        // Enable higher-timeframe EMA filter
input ENUM_TIMEFRAMES  InpHtfTimeframe = PERIOD_D1;   // Higher timeframe
input int              InpHtfEmaPeriod = 200;         // Higher-timeframe EMA period

input group "=== RSI filter ==="
input bool   InpUseRsi          = true;     // Enable RSI filter
input int    InpRsiPeriod       = 14;       // RSI period
input double InpRsiOverbought   = 70.0;     // Do not buy at/above this RSI
input double InpRsiOversold     = 30.0;     // Do not sell at/below this RSI

//--- direction selector for the measured filter below
enum ENUM_SSP_DIR
  {
   SSP_DIR_BOTH       = 0,   // Both directions
   SSP_DIR_LONG_ONLY  = 1,   // Long (buy) arrows only
   SSP_DIR_SHORT_ONLY = 2    // Short (sell) arrows only
  };

input group "=== Signal filters (measured on BTCUSD M5) ==="
input ENUM_SSP_DIR InpTradeDirection = SSP_DIR_BOTH;  // Allowed arrow direction
input double       InpMinDistHtfAtr  = 20.0;          // Min |distance from HTF EMA| in ATR (0 = off)

input group "=== Confirmation ==="
input bool   InpConfirmOnClosedBar = true;  // Only signal on closed bars

input group "=== Display ==="
input bool   InpShowSlTp           = true;  // Draw ATR stop-loss / take-profit lines
input int    InpArrowShiftPoints   = 10;    // Arrow offset from the bar extreme (points)
input bool   InpEnableAlerts       = true;  // Pop-up alert on a new closed-bar signal

//--- plotted buffers
double g_buy[];
double g_sell[];
double g_sl[];
double g_tp[];
//--- internal calculation buffers
double g_up[];
double g_dn[];
double g_dir[];

//--- indicator handles
int h_stAtr   = INVALID_HANDLE;
int h_atr     = INVALID_HANDLE;
int h_emaFast = INVALID_HANDLE;
int h_emaSlow = INVALID_HANDLE;
int h_htf     = INVALID_HANDLE;
int h_rsi     = INVALID_HANDLE;

double g_point = 0.0;
datetime g_lastAlertBarTime = 0;   // guards exactly one alert per newly closed bar

// SSP_KERNEL_BEGIN -- production decisions exercised by regression tests.
bool SSPValue(double value)
  { return MathIsValidNumber(value) && value!=EMPTY_VALUE && value>0; }
int SSPClosedShift(int shift,long barOpen,int seconds,long decisionTime)
  {
   if(shift<0 || barOpen<=0 || seconds<=0 || decisionTime<barOpen) return -1;
   return barOpen+seconds>decisionTime ? shift+1 : shift;
  }
bool SSPHtfPass(int side,double price,double ema,double atr,double minDistance)
  {
   return (side==1 || side==-1) && SSPValue(price) && SSPValue(ema) && SSPValue(atr) &&
          minDistance>=0 && side*(price-ema)>0 && MathAbs(price-ema)/atr>=minDistance;
  }
// SSP_KERNEL_END

//+------------------------------------------------------------------+
//| Initialization                                                   |
//+------------------------------------------------------------------+
int OnInit()
  {
   if(InpSupertrendPeriod<1 || InpAtrPeriod<1 || InpEmaFast<1 || InpEmaSlow<1 ||
      InpHtfEmaPeriod<1 || InpRsiPeriod<1 || InpArrowShiftPoints<0 ||
      !SSPValue(InpSupertrendMult) || !SSPValue(InpAtrSlMult) || !SSPValue(InpAtrTpMult) ||
      !MathIsValidNumber(InpMinDistHtfAtr) || InpMinDistHtfAtr<0 ||
      InpRsiOversold<0 || InpRsiOverbought>100 || InpRsiOversold>=InpRsiOverbought ||
      !MathIsValidNumber(InpRsiOversold) || !MathIsValidNumber(InpRsiOverbought) ||
      (InpTradeDirection!=SSP_DIR_BOTH && InpTradeDirection!=SSP_DIR_LONG_ONLY && InpTradeDirection!=SSP_DIR_SHORT_ONLY))
      return INIT_PARAMETERS_INCORRECT;
   SetIndexBuffer(0, g_buy,  INDICATOR_DATA);
   SetIndexBuffer(1, g_sell, INDICATOR_DATA);
   SetIndexBuffer(2, g_sl,   INDICATOR_DATA);
   SetIndexBuffer(3, g_tp,   INDICATOR_DATA);
   SetIndexBuffer(4, g_up,   INDICATOR_CALCULATIONS);
   SetIndexBuffer(5, g_dn,   INDICATOR_CALCULATIONS);
   SetIndexBuffer(6, g_dir,  INDICATOR_CALCULATIONS);

   PlotIndexSetInteger(0, PLOT_ARROW, 233);
   PlotIndexSetInteger(1, PLOT_ARROW, 234);
   PlotIndexSetDouble(0, PLOT_EMPTY_VALUE, EMPTY_VALUE);
   PlotIndexSetDouble(1, PLOT_EMPTY_VALUE, EMPTY_VALUE);
   PlotIndexSetDouble(2, PLOT_EMPTY_VALUE, EMPTY_VALUE);
   PlotIndexSetDouble(3, PLOT_EMPTY_VALUE, EMPTY_VALUE);
   IndicatorSetString(INDICATOR_SHORTNAME, "SuperScalp Pro Mode1 (read-only)");
   IndicatorSetInteger(INDICATOR_DIGITS, _Digits);

   g_point = _Point;

   h_atr = iATR(_Symbol, PERIOD_CURRENT, InpAtrPeriod);
   h_stAtr = iATR(_Symbol, PERIOD_CURRENT, InpSupertrendPeriod);
   if(h_atr == INVALID_HANDLE || h_stAtr == INVALID_HANDLE)
      return INIT_FAILED;

   if(InpUseEmaFilter)
     {
      h_emaFast = iMA(_Symbol, PERIOD_CURRENT, InpEmaFast, 0, MODE_EMA, PRICE_CLOSE);
      h_emaSlow = iMA(_Symbol, PERIOD_CURRENT, InpEmaSlow, 0, MODE_EMA, PRICE_CLOSE);
      if(h_emaFast == INVALID_HANDLE || h_emaSlow == INVALID_HANDLE)
         return INIT_FAILED;
     }

   if(InpUseHtfFilter)
     {
      h_htf = iMA(_Symbol, InpHtfTimeframe, InpHtfEmaPeriod, 0, MODE_EMA, PRICE_CLOSE);
      if(h_htf == INVALID_HANDLE)
         return INIT_FAILED;
     }

   //--- the distance filter measures price against the higher-timeframe EMA,
   //--- so it cannot run without that filter's handle
   if(InpMinDistHtfAtr > 0.0 && !InpUseHtfFilter)
     {
      Print("SuperScalp Pro Mode1 (read-only): InpMinDistHtfAtr requires InpUseHtfFilter=true");
      return INIT_PARAMETERS_INCORRECT;
     }
   if(InpMinDistHtfAtr < 0.0)
      return INIT_PARAMETERS_INCORRECT;

   if(InpUseRsi)
     {
      h_rsi = iRSI(_Symbol, PERIOD_CURRENT, InpRsiPeriod, PRICE_CLOSE);
      if(h_rsi == INVALID_HANDLE)
         return INIT_FAILED;
     }

   return INIT_SUCCEEDED;
  }

//+------------------------------------------------------------------+
//| Deinitialization                                                 |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
   if(h_stAtr   != INVALID_HANDLE)
      IndicatorRelease(h_stAtr);
   if(h_atr     != INVALID_HANDLE)
      IndicatorRelease(h_atr);
   if(h_emaFast != INVALID_HANDLE)
      IndicatorRelease(h_emaFast);
   if(h_emaSlow != INVALID_HANDLE)
      IndicatorRelease(h_emaSlow);
   if(h_htf     != INVALID_HANDLE)
      IndicatorRelease(h_htf);
   if(h_rsi     != INVALID_HANDLE)
      IndicatorRelease(h_rsi);
  }

//+------------------------------------------------------------------+
//| Calculation                                                      |
//|                                                                  |
//| Indexing note: OnCalculate price arrays are non-series, so        |
//| index 0 = oldest bar and index rates_total-1 = newest bar.        |
//| CopyBuffer positions are counted from the newest bar, so copying  |
//| cnt elements from position 0 fills dest[0] with chart index       |
//| start (the oldest element of the window) down to the newest.      |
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
   // Never depend on the terminal's default array direction.
   ArraySetAsSeries(time,false); ArraySetAsSeries(high,false);
   ArraySetAsSeries(low,false); ArraySetAsSeries(close,false);
   int warmup=(int)MathMax(InpSupertrendPeriod,InpAtrPeriod)+1;
   if(InpUseEmaFilter) warmup=(int)MathMax(warmup,MathMax(InpEmaFast,InpEmaSlow));
   if(InpUseRsi) warmup=(int)MathMax(warmup,InpRsiPeriod+1);
   int minBars = warmup + 2;
   if(rates_total <= minBars)
      return 0;

   //--- seed the very first bar once
   if(prev_calculated == 0)
     {
      ArrayInitialize(g_buy,EMPTY_VALUE); ArrayInitialize(g_sell,EMPTY_VALUE);
      ArrayInitialize(g_sl,EMPTY_VALUE); ArrayInitialize(g_tp,EMPTY_VALUE);
      ArrayInitialize(g_up,0); ArrayInitialize(g_dn,0); ArrayInitialize(g_dir,0);
      g_up[warmup-1]=high[warmup-1]; g_dn[warmup-1]=low[warmup-1];
      g_dir[warmup-1]=1;
      //--- mark the newest already-closed bar, so loading the chart does not
      //--- replay alerts for signals that existed before this instance started
      g_lastAlertBarTime = time[rates_total - 2];
     }

   int start = (prev_calculated > warmup) ? prev_calculated - 1 : warmup;
   if(start < 1)
      start = 1;
   if(start >= rates_total)
      return rates_total;

   int cnt = rates_total - start;         // bars to (re)compute
   int pos = 0;                           // newest bar of the copied window

   //--- ATR window
   double atr[],stAtr[];
   if(CopyBuffer(h_atr, 0, pos, cnt, atr) < cnt)
      return prev_calculated;             // indicator not ready yet: retry next call

   if(CopyBuffer(h_stAtr,0,pos,cnt,stAtr)<cnt) return prev_calculated;
   double emaF[], emaS[], rsi[];
   if(InpUseEmaFilter)
     {
      if(CopyBuffer(h_emaFast, 0, pos, cnt, emaF) < cnt)
         return prev_calculated;
      if(CopyBuffer(h_emaSlow, 0, pos, cnt, emaS) < cnt)
         return prev_calculated;
     }
   if(InpUseRsi)
     {
      if(CopyBuffer(h_rsi, 0, pos, cnt, rsi) < cnt)
         return prev_calculated;
     }

   //--- higher-timeframe EMA, kept as a time series (index 0 = newest HTF bar)
   double htf[];
   if(InpUseHtfFilter)
     {
      int htfBars = Bars(_Symbol, InpHtfTimeframe);
      if(htfBars <= InpHtfEmaPeriod + 1)
         return prev_calculated;
      ArraySetAsSeries(htf, true);
      if(CopyBuffer(h_htf, 0, 0, htfBars, htf) < htfBars)
         return prev_calculated;
     }

   double offset = InpArrowShiftPoints * g_point;
   int buyCount = 0;
   int sellCount = 0;
   int blockedByDist = 0;   // flips rejected by the measured distance filter

   for(int j = 0; j < cnt; j++)
     {
      int i = start + j;

      if(!SSPValue(atr[j]) || !SSPValue(stAtr[j])) return prev_calculated;
      //--- Supertrend (independent period from SL/TP ATR)
      double hl2 = (high[i] + low[i]) / 2.0;
      double up  = hl2 + InpSupertrendMult * stAtr[j];
      double dn  = hl2 - InpSupertrendMult * stAtr[j];

      double fup = g_up[i - 1];
      double fdn = g_dn[i - 1];

      double newUp = (up < fup || close[i - 1] > fup) ? up : fup;
      double newDn = (dn > fdn || close[i - 1] < fdn) ? dn : fdn;

      double prevDir = g_dir[i - 1];
      double dir;
      if(prevDir > 0.0)
         dir = (close[i] < newDn) ? -1.0 : 1.0;
      else
         dir = (close[i] > newUp) ? 1.0 : -1.0;

      g_up[i]  = newUp;
      g_dn[i]  = newDn;
      g_dir[i] = dir;

      bool flipUp   = (prevDir < 0.0 && dir > 0.0);
      bool flipDown = (prevDir > 0.0 && dir < 0.0);

      //--- filters
      bool buyOk  = true;
      bool sellOk = true;

      if(InpUseEmaFilter)
        {
         buyOk  = buyOk  && (SSPValue(emaF[j]) && SSPValue(emaS[j]) && emaF[j] > emaS[j]);
         sellOk = sellOk && (SSPValue(emaF[j]) && SSPValue(emaS[j]) && emaF[j] < emaS[j]);
        }

      if(InpUseHtfFilter)
        {
         // Select only the HTF bar fully completed at this signal's decision time.
         // A forming signal uses the current time, never a future nominal close.
         datetime decisionTime=time[i]+PeriodSeconds(PERIOD_CURRENT);
         if(i==rates_total-1) decisionTime=TimeCurrent();
         int hi=iBarShift(_Symbol,InpHtfTimeframe,decisionTime,false);
         hi=SSPClosedShift(hi,iTime(_Symbol,InpHtfTimeframe,hi),PeriodSeconds(InpHtfTimeframe),decisionTime);
         double value=(hi>=0 && hi+InpHtfEmaPeriod<=ArraySize(htf)) ? htf[hi] : EMPTY_VALUE;
         bool distanceBlocked=SSPValue(value) && MathAbs(close[i]-value)/atr[j]<InpMinDistHtfAtr;
         if(distanceBlocked) blockedByDist++;
         buyOk=buyOk && SSPHtfPass(1,close[i],value,atr[j],InpMinDistHtfAtr);
         sellOk=sellOk && SSPHtfPass(-1,close[i],value,atr[j],InpMinDistHtfAtr);
        }

      if(InpUseRsi)
        {
         buyOk  = buyOk  && (MathIsValidNumber(rsi[j]) && rsi[j]>=0 && rsi[j] < InpRsiOverbought);
         sellOk = sellOk && (MathIsValidNumber(rsi[j]) && rsi[j]<=100 && rsi[j] > InpRsiOversold);
        }

      //--- allowed-direction gate (measured: shorts carried the edge in the
      //--- tested window; the switch lets you follow the prevailing regime)
      if(InpTradeDirection == SSP_DIR_LONG_ONLY)
         sellOk = false;
      else
         if(InpTradeDirection == SSP_DIR_SHORT_ONLY)
            buyOk = false;

      bool isLastBar = (i == rates_total - 1);
      bool barReady  = (!InpConfirmOnClosedBar) || (!isLastBar);

      bool buySignal  = flipUp   && buyOk  && barReady;
      bool sellSignal = flipDown && sellOk && barReady;

      //--- arrows
      g_buy[i]  = buySignal  ? (low[i]  - offset) : EMPTY_VALUE;
      g_sell[i] = sellSignal ? (high[i] + offset) : EMPTY_VALUE;

      if(buySignal)
         buyCount++;
      if(sellSignal)
         sellCount++;

      //--- ATR stop-loss / take-profit, entry-anchored and carried forward
      if(buySignal)
        {
         g_sl[i] = InpShowSlTp ? (close[i] - InpAtrSlMult * atr[j]) : EMPTY_VALUE;
         g_tp[i] = InpShowSlTp ? (close[i] + InpAtrTpMult * atr[j]) : EMPTY_VALUE;
        }
      else
         if(sellSignal)
           {
            g_sl[i] = InpShowSlTp ? (close[i] + InpAtrSlMult * atr[j]) : EMPTY_VALUE;
            g_tp[i] = InpShowSlTp ? (close[i] - InpAtrTpMult * atr[j]) : EMPTY_VALUE;
           }
         else
           {
            double psl = g_sl[i - 1];
            double ptp = g_tp[i - 1];
            g_sl[i] = (InpShowSlTp && psl != EMPTY_VALUE) ? psl : EMPTY_VALUE;
            g_tp[i] = (InpShowSlTp && ptp != EMPTY_VALUE) ? ptp : EMPTY_VALUE;
           }

      //--- alert only once, and only for the signal on the most recently closed bar.
      //--- Without this guard a full history recalculation would fire thousands of pop-ups.
      int alertBar = InpConfirmOnClosedBar ? (rates_total - 2) : (rates_total - 1);
      if((buySignal || sellSignal) && i == alertBar && time[i] != g_lastAlertBarTime)
        {
         g_lastAlertBarTime = time[i];
         string side = buySignal ? "BUY" : "SELL";
         double alertSl = buySignal ? (close[i] - InpAtrSlMult * atr[j]) : (close[i] + InpAtrSlMult * atr[j]);
         double alertTp = buySignal ? (close[i] + InpAtrTpMult * atr[j]) : (close[i] - InpAtrTpMult * atr[j]);
         if(InpEnableAlerts) Alert("SuperScalp Pro Mode1: ", _Symbol, " ", EnumToString((ENUM_TIMEFRAMES)Period()), " ", side,
               " @ ", DoubleToString(close[i], _Digits),
               "  SL ", DoubleToString(alertSl, _Digits),
               "  TP ", DoubleToString(alertTp, _Digits));
         PrintFormat("SuperScalp Pro Mode1 (read-only): %s %s %s %s signal, close=%s SL=%s TP=%s",
                     _Symbol, EnumToString((ENUM_TIMEFRAMES)Period()), InpConfirmOnClosedBar?"closed-bar":"PROVISIONAL", side,
                     DoubleToString(close[i], _Digits), DoubleToString(alertSl, _Digits), DoubleToString(alertTp, _Digits));
        }
     }

   //--- one quiet status line after a full recalculation only
   if(prev_calculated == 0)
      PrintFormat("SuperScalp Pro Mode1 (read-only) ready on %s %s: %d bars, %d buy / %d sell signals"
                  " (dir=%s, minDist=%.2f ATR, %d flips blocked by distance filter)",
                  _Symbol, EnumToString((ENUM_TIMEFRAMES)Period()), rates_total, buyCount, sellCount,
                  EnumToString(InpTradeDirection), InpMinDistHtfAtr, blockedByDist);

   return rates_total;
  }
//+------------------------------------------------------------------+
