//+------------------------------------------------------------------+
//|                                         BTCUSD_Scalp_Bias_EA.mq5 |
//|                             Copyright 2026, Systematic Strategy  |
//|                       BTCUSD Scalp Bias & Liquidity Sweep Engine |
//+------------------------------------------------------------------+
#property copyright   "Systematic Strategy"
#property link        "https://www.mql5.com"
#property version     "3.00"
#property description "Professional BTCUSD Automated Scalping EA."
#property description "Combines H1 EMA Directional Bias with 20-Bar Liquidity Sweep & Reclaim, ATR SL, 1.0R Partial TP, and BE Management."

#include <Trade\Trade.mqh>
#include "BacktestControls.mqh"

//--- Input Groups
input group "=== 1. Higher-Timeframe Directional Bias ==="
input bool              InpUseHtfBias        = true;        // Enable H1 EMA Directional Bias Filter
input ENUM_TIMEFRAMES   InpBiasTF            = PERIOD_H1;   // HTF Bias Timeframe
input int               InpBiasEmaPeriod     = 50;          // HTF Bias EMA Period
input ENUM_APPLIED_PRICE InpBiasAppliedPrice = PRICE_CLOSE; // HTF Bias Applied Price

input group "=== 2. Risk & Scalp Guardrails ==="
input double            InpRiskPercent       = 0.5;         // Risk per scalp (% equity)
input ulong             InpMagicNumber       = 20261205;    // Unique Scalper Magic
input int               InpMaxSpreadPoints   = 3500;        // Max Spread (Points, tuned to VT Markets BTCUSD)
input int               InpMaxPositions      = 1;           // Max concurrent EA positions
input double            InpDailyLossLimit    = 2.0;         // Daily max loss (% equity drawdown)
input bool              InpBlockWeekends     = true;        // Avoid thin weekend liquidity (Sat/Sun)

input group "=== 3. Liquidity Sweep & Trigger ==="
input int               InpLiquidityBars     = 20;          // Lookback bars for sweep high/low (from Bar 2)
input int               InpATRPeriod         = 14;          // ATR period for SL & BE buffer
input double            InpSL_ATR_Mult       = 1.0;         // Tighter scalp SL multiplier (ATR)
input double            InpMinSLPoints       = 500.0;       // Minimum Stop Loss (Points)

input group "=== 4. Scalp Exits & Order Management ==="
input double            InpPartialRR         = 1.0;         // R-multiple for 50% partial + BE
input double            InpPartialPct        = 0.50;        // Fraction closed at InpPartialRR (50%)
input double            InpBEBufferATR       = 0.15;        // Buffer past entry for fees/spread (ATR)
input double            InpFinalRR           = 2.5;         // Final TP target R-multiple (0 = open runner)

//--- Global Objects & Handles
CTrade   trade;
int      hATR = INVALID_HANDLE;
int      hBiasEma = INVALID_HANDLE;
datetime lastBarTime = 0;
double   dayStartEquity = 0.0;
datetime dayStart = 0;

//--- Global Variable Keys for Position State Tracking
string KeyTP1(ulong ticket) { return StringFormat("BTC_SCALP_TP1_%I64u", ticket); }
string KeyBE(ulong ticket)  { return StringFormat("BTC_SCALP_BE_%I64u", ticket); }

//+------------------------------------------------------------------+
//| Expert initialization function                                   |
//+------------------------------------------------------------------+
int OnInit()
  {
   if(!BTValidConfiguration()) return INIT_PARAMETERS_INCORRECT;
   trade.SetExpertMagicNumber(InpMagicNumber);
   trade.SetDeviationInPoints(100);
   trade.SetTypeFillingBySymbol(_Symbol);

   dayStart = iTime(_Symbol, PERIOD_D1, 0);
   dayStartEquity = AccountInfoDouble(ACCOUNT_EQUITY);

   // 1. Initialize ATR Indicator Handle
   hATR = iATR(_Symbol, _Period, InpATRPeriod);
   if(hATR == INVALID_HANDLE)
     {
      Print(__FUNCTION__, ": Error creating ATR handle. Err: ", GetLastError());
      return INIT_FAILED;
     }

   // 2. Initialize HTF EMA Bias Handle
   if(InpUseHtfBias)
     {
      hBiasEma = iMA(_Symbol, InpBiasTF, InpBiasEmaPeriod, 0, MODE_EMA, InpBiasAppliedPrice);
      if(hBiasEma == INVALID_HANDLE)
        {
         Print(__FUNCTION__, ": Error creating HTF Bias EMA handle. Err: ", GetLastError());
         return INIT_FAILED;
        }
     }

   PrintFormat("BTCUSD Scalp Bias EA v3.00 Initialized. Symbol: %s, Magic: %I64u, Risk: %.2f%%", 
               _Symbol, InpMagicNumber, InpRiskPercent);
   return INIT_SUCCEEDED;
  }

//+------------------------------------------------------------------+
//| Expert deinitialization function                                 |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
   if(hATR != INVALID_HANDLE)
      IndicatorRelease(hATR);
   if(hBiasEma != INVALID_HANDLE)
      IndicatorRelease(hBiasEma);
  }

//+------------------------------------------------------------------+
//| Helper: Get HTF Directional Bias (+1 Bull, -1 Bear, 0 Neutral)   |
//+------------------------------------------------------------------+
int GetHtfBias()
  {
   if(!InpUseHtfBias || hBiasEma == INVALID_HANDLE)
      return 0; // No filter: neutral admits both directions. Returning +1 here
                // silently blocked every short when the filter was disabled.

   double ema_val[2];
   if(CopyBuffer(hBiasEma, 0, 1, 2, ema_val) < 2)
      return 0;

   double htf_close = iClose(_Symbol, InpBiasTF, 1);
   if(htf_close <= 0.0) return 0;

   // Closed bar above EMA and EMA sloping up -> Bullish
   if(htf_close > ema_val[1] && ema_val[1] >= ema_val[0])
      return 1;
   // Closed bar below EMA and EMA sloping down -> Bearish
   if(htf_close < ema_val[1] && ema_val[1] <= ema_val[0])
      return -1;

   return 0; // Neutral / Chop
  }

//+------------------------------------------------------------------+
//| Expert tick function                                             |
//+------------------------------------------------------------------+
void OnTick()
  {
   BTCloseAtWindowEnd(trade,InpMagicNumber);
   // 1. Manage Active Open Scalp Positions (Partial TP at 1.0R & Breakeven)
   ManageScalpPositions();

   // 2. Bar Close Discipline: Only evaluate entry signals on newly formed bar
   datetime bar0 = iTime(_Symbol, _Period, 0);
   if(bar0 == lastBarTime)
      return;
   lastBarTime = bar0;

   // 3. Check Risk & Scalp Guardrails
   if(!ScalpGuardsPass())
      return;

   // 4. Read ATR value on closed Bar 1
   double atr[1];
   if(CopyBuffer(hATR, 0, 1, 1, atr) <= 0 || atr[0] <= 0.0)
      return;

   // 5. Query Price Action for Bar 1 (Closed Bar)
   double prevHigh = iHigh(_Symbol, _Period, 1);
   double prevLow  = iLow(_Symbol, _Period, 1);
   double close1   = iClose(_Symbol, _Period, 1);
   double open1    = iOpen(_Symbol, _Period, 1);

   // 6. Find 20-Bar Liquidity Pool (Bars 2 to InpLiquidityBars + 1)
   double liqHigh = -DBL_MAX;
   double liqLow  = DBL_MAX;

   for(int b = 2; b < InpLiquidityBars + 2; b++)
     {
      double h = iHigh(_Symbol, _Period, b);
      double l = iLow(_Symbol, _Period, b);
      if(h > liqHigh) liqHigh = h;
      if(l < liqLow)  liqLow  = l;
     }

   if(liqHigh <= 0.0 || liqLow == DBL_MAX)
      return;

   double slDist = MathMax(atr[0] * InpSL_ATR_Mult, InpMinSLPoints * _Point);
   int htfBias   = GetHtfBias();

   // --- Bullish Liquidity Sweep & Reclaim ---
   // Wick below liquidity low, close back above liquidity low with bullish candle body
   if(prevLow < liqLow && close1 > liqLow && close1 > open1)
     {
      if(htfBias >= 0) // Aligned with Bullish or Neutral Bias
        {
         double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
         double sl  = NormalizeDouble(ask - slDist, _Digits);
         double tp  = (InpFinalRR > 0.0) ? NormalizeDouble(ask + (slDist * InpFinalRR), _Digits) : 0.0;
         double lot = CalcLots(slDist);
         if(lot > 0.0 && BTCheckMargin(true,lot,ask))
           {
            bool ok = trade.Buy(lot, _Symbol, ask, sl, tp, "BTC_Sweep_Long");
            PrintFormat("BTC sweep LONG request: ok=%d retcode=%u deal=%I64u volume=%.3f",
                        ok, trade.ResultRetcode(), trade.ResultDeal(), lot);
           }
        }
     }
   // --- Bearish Liquidity Sweep & Reclaim ---
   // Wick above liquidity high, close back below liquidity high with bearish candle body
   else if(prevHigh > liqHigh && close1 < liqHigh && close1 < open1)
     {
      if(htfBias <= 0) // Aligned with Bearish or Neutral Bias
        {
         double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
         double sl  = NormalizeDouble(bid + slDist, _Digits);
         double tp  = (InpFinalRR > 0.0) ? NormalizeDouble(bid - (slDist * InpFinalRR), _Digits) : 0.0;
         double lot = CalcLots(slDist);
         if(lot > 0.0 && BTCheckMargin(false,lot,bid))
           {
            bool ok = trade.Sell(lot, _Symbol, bid, sl, tp, "BTC_Sweep_Short");
            PrintFormat("BTC sweep SHORT request: ok=%d retcode=%u deal=%I64u volume=%.3f",
                        ok, trade.ResultRetcode(), trade.ResultDeal(), lot);
           }
        }
     }
  }

//+------------------------------------------------------------------+
//| Manage Active Scalp Positions (Partial Close + Breakeven Shift)  |
//+------------------------------------------------------------------+
void ManageScalpPositions()
  {
   double atr[1];
   if(CopyBuffer(hATR, 0, 1, 1, atr) <= 0 || atr[0] <= 0.0)
      return;
   double buffer = MathMax(atr[0] * InpBEBufferATR, _Point * 20);

   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PositionSelectByTicket(ticket))
         continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol)
         continue;
      if(PositionGetInteger(POSITION_MAGIC) != (long)InpMagicNumber)
         continue;

      long   type   = PositionGetInteger(POSITION_TYPE);
      double entry  = PositionGetDouble(POSITION_PRICE_OPEN);
      double sl     = PositionGetDouble(POSITION_SL);
      double tp     = PositionGetDouble(POSITION_TP);
      double vol    = PositionGetDouble(POSITION_VOLUME);
      double minLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
      double step   = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);

      if(sl <= 0.0)
         continue;
      double oneR = MathAbs(entry - sl);
      if(oneR <= 0.0)
         continue;

      bool tp1Done = (GlobalVariableCheck(KeyTP1(ticket)) && GlobalVariableGet(KeyTP1(ticket)) > 0.5);
      bool beDone  = (GlobalVariableCheck(KeyBE(ticket))  && GlobalVariableGet(KeyBE(ticket))  > 0.5);

      if(type == POSITION_TYPE_BUY)
        {
         double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
         if((bid - entry) >= oneR * InpPartialRR)
           {
            // Execute 50% partial close at 1.0R
            if(!tp1Done)
              {
               double closeVol = MathFloor((vol * InpPartialPct) / step) * step;
               int volDigits = (int)MathMax(-MathFloor(MathLog10(step)), 0);
               closeVol = NormalizeDouble(closeVol, volDigits);
               if(closeVol >= minLot && (vol - closeVol) >= minLot)
                 {
                  if(trade.PositionClosePartial(ticket, closeVol))
                     GlobalVariableSet(KeyTP1(ticket), 1.0);
                 }
               else
                 {
                  GlobalVariableSet(KeyTP1(ticket), 1.0);
                 }
              }
            // Shift SL to Breakeven + buffer
            if(!beDone)
              {
               double newSL = NormalizeDouble(entry + buffer, _Digits);
               if(newSL > sl)
                 {
                  if(trade.PositionModify(ticket, newSL, tp))
                     GlobalVariableSet(KeyBE(ticket), 1.0);
                 }
              }
           }
        }
      else if(type == POSITION_TYPE_SELL)
        {
         double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
         if((entry - ask) >= oneR * InpPartialRR)
           {
            // Execute 50% partial close at 1.0R
            if(!tp1Done)
              {
               double closeVol = MathFloor((vol * InpPartialPct) / step) * step;
               int volDigits = (int)MathMax(-MathFloor(MathLog10(step)), 0);
               closeVol = NormalizeDouble(closeVol, volDigits);
               if(closeVol >= minLot && (vol - closeVol) >= minLot)
                 {
                  if(trade.PositionClosePartial(ticket, closeVol))
                     GlobalVariableSet(KeyTP1(ticket), 1.0);
                 }
               else
                 {
                  GlobalVariableSet(KeyTP1(ticket), 1.0);
                 }
              }
            // Shift SL to Breakeven - buffer
            if(!beDone)
              {
               double newSL = NormalizeDouble(entry - buffer, _Digits);
               if(newSL < sl || sl == 0.0)
                 {
                  if(trade.PositionModify(ticket, newSL, tp))
                     GlobalVariableSet(KeyBE(ticket), 1.0);
                 }
              }
           }
        }
     }
  }

//+------------------------------------------------------------------+
//| Calculate Lot Size based on % Account Risk & Stop Loss Distance  |
//+------------------------------------------------------------------+
double CalcLots(double slDist)
  {
   if(BTEnabled()) return BTFixedVolume();
   if(slDist <= 0.0)
      return 0.0;

   double equity = AccountInfoDouble(ACCOUNT_EQUITY);
   double risk_usd  = equity * (InpRiskPercent / 100.0);

   double tv     = BTTickValue();
   double ts     = BTTickSize();
   double minLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double maxLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double step   = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);

   // Fallback for crypto CFDs if tick value/size are unpopulated
   if(tv <= 0.0 || ts <= 0.0)
     {
      ts = _Point;
      tv = _Point; // 1 BTC = $1.00 per point move
     }

   double lossPerLot = (slDist / ts) * tv;
   if(lossPerLot <= 0.0)
      return 0.0;

   double rawLots = risk_usd / lossPerLot;
   double lots = MathFloor(rawLots / step) * step;

   if(lots < minLot)
      return 0.0;

   return NormalizeDouble(MathMin(maxLot, lots), 2);
  }

//+------------------------------------------------------------------+
//| Count Open Positions matching Symbol and Magic Number            |
//+------------------------------------------------------------------+
int CountOpenPositions()
  {
   int count = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong t = PositionGetTicket(i);
      if(t > 0 && PositionSelectByTicket(t))
        {
         if(PositionGetString(POSITION_SYMBOL) == _Symbol && PositionGetInteger(POSITION_MAGIC) == (long)InpMagicNumber)
            count++;
        }
     }
   return count;
  }

//+------------------------------------------------------------------+
//| Evaluate Risk & Scalp Guardrails                                 |
//+------------------------------------------------------------------+
bool ScalpGuardsPass()
  {
   if(!BTCanEnter(InpMagicNumber)) return false;
   // 1. Daily Loss Limit Guard
   datetime today = iTime(_Symbol, PERIOD_D1, 0);
   if(today != dayStart)
     {
      dayStart = today;
      dayStartEquity = AccountInfoDouble(ACCOUNT_EQUITY);
     }
   if(dayStartEquity > 0.0 && AccountInfoDouble(ACCOUNT_EQUITY) <= dayStartEquity * (1.0 - InpDailyLossLimit / 100.0))
      return false;

   // 2. Weekend Block Guard (Sat = 6, Sun = 0)
   if(InpBlockWeekends)
     {
      MqlDateTime tm;
      TimeToStruct(TimeCurrent(), tm);
      if(tm.day_of_week == 0 || tm.day_of_week == 6)
         return false;
     }

   // 3. Spread Gate Guard
   long spread = SymbolInfoInteger(_Symbol, SYMBOL_SPREAD);
   if(spread > InpMaxSpreadPoints)
      return false;

   // 4. Max Concurrent Positions Guard
   if(CountOpenPositions() >= InpMaxPositions)
      return false;

   return true;
  }
//+------------------------------------------------------------------+
