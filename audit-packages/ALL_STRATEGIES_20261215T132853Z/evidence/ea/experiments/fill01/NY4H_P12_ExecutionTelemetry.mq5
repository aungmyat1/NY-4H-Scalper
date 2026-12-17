// Isolated NY4H priorities1/2 experiment. Baseline source is preserved. Tester only.
//+------------------------------------------------------------------+
//|                                    NY_4H_Range_5M_Reentry_EA.mq5 |
//|   First 4H NY-Time Range Breakout & 5M Re-Entry Scalping EA      |
//+------------------------------------------------------------------+
#property copyright "Generated for MQL5 Strategy Testing"
#property version   "1.11"
#property strict

#include <Trade\Trade.mqh>
#include "FillBacktestControls.mqh"
#include "NY4H_P12_Rules.mqh"

enum ENUM_NY_TIME_MODE
  {
   NY_TIME_AUTO_GMT_DST = 0, // Auto NY Time via Broker GMT Offset + US DST
   NY_TIME_MANUAL_SHIFT = 1  // Manual Hour Shift (NY Time = Server Time + Shift)
  };

enum ENUM_BREAKOUT_STATE
  {
   BO_IDLE      = 0, // Waiting for 5M close outside 4H range
   BO_OUTSIDE   = 1  // 5M closed outside; waiting for 5M close back inside
  };

//--- Execution & Safety Inputs
input group "=== Execution & Safety ==="
input bool             InpDryRun                  = true;             // Dry-run mode (log signals without live/demo orders)
input ulong            InpMagicNumber             = 114498502;        // Magic number
input double           InpRiskPercent             = 0.25;             // Risk per trade (% of account equity)
input double           InpFallbackFixedLots       = 0.01;             // Fallback lot size if risk calc < min lot
input double           InpMaxSpreadToSLPct        = 15.0;             // Max spread as % of SL distance (0 = disabled)
input int              InpMaxOpenPositions        = 1;                // Max concurrent positions for this EA
input int              InpMaxTradesPerDay         = 3;                // Max trades per NY day (0 = unlimited)
input bool             InpDrawRangeLines          = true;             // Draw 4H range high/low lines on chart

//--- New York Time Alignment Inputs
input group "=== New York Timezone Alignment ==="
input ENUM_NY_TIME_MODE InpNYTimeMode             = NY_TIME_AUTO_GMT_DST; // NY time calculation mode
input int              InpBrokerGMTOffsetWinter   = 2;                // Broker server GMT offset in winter (e.g., +2 for EET)
input int              InpManualNYShiftHours      = -7;               // Used if NY_TIME_MANUAL_SHIFT (e.g., NY = EET - 7)

//--- Strategy & Risk/Reward Inputs
input group "=== 4H Range & 5M Re-Entry Rules ==="
input double           InpRewardToRisk            = 2.0;              // Take-Profit R:R multiple (video default = 2.0)
input double           InpSLBufferPoints          = 10.0;             // Extra buffer beyond breakout extreme (points)
input double           InpMinRangePoints          = 20.0;             // Minimum valid 4H range height (points)
input bool             InpUseWideBreakoutCap      = true;             // Cap oversized breakout SL using swing/ATR fallback
input double           InpMaxBreakoutATRMult      = 2.5;              // Max breakout excursion in M5 ATR(14) before swing fallback
input int              InpSwingLookbackBars       = 12;               // Lookback bars for nearby swing SL when breakout is wide
input int              InpStopTradingNYHour       = 22;               // Stop taking new entries after this NY hour (0..23)

input group "=== Isolated priorities 1 and 2 ==="
input bool InpP12RegimeGate=true;
input bool InpP12BufferedStop=true;
input double InpP12ATRBuffer=0.3;
input double InpP12RangeSlopeMax=0.1;
input double InpP12RangeATRExpansionMax=1.1;
input bool InpP12RiskSizing=true;
int g_p12Ema=INVALID_HANDLE,g_p12Atr=INVALID_HANDLE;
int g_p12RegimeBlocks=0,g_p12RiskBlocks=0;

#include "FillTelemetry.mqh"
CTrade              g_trade;
int                 g_atrHandle       = INVALID_HANDLE;
datetime            g_lastBarTime     = 0;

//--- Daily 4H Range State (keyed by NY date YYYYMMDD)
int                 g_activeNYDate    = 0;
double              g_rangeHigh       = -DBL_MAX;
double              g_rangeLow        = DBL_MAX;
bool                g_rangeHasBars    = false;
bool                g_rangeLocked     = false;
int                 g_dailyTradeCount = 0;

//--- Breakout Tracking State
ENUM_BREAKOUT_STATE g_highState       = BO_IDLE;
double              g_highExtreme     = -DBL_MAX;

ENUM_BREAKOUT_STATE g_lowState        = BO_IDLE;
double              g_lowExtreme      = DBL_MAX;

//+------------------------------------------------------------------+
//| Helper: Check if a UTC/GMT date falls inside US Daylight Saving  |
//| (2nd Sunday in March 07:00 UTC to 1st Sunday in Nov 06:00 UTC)    |
//+------------------------------------------------------------------+
bool IsUSDST(datetime utcTime)
  {
   MqlDateTime dt;
   TimeToStruct(utcTime, dt);

   if(dt.mon < 3 || dt.mon > 11)
      return false;
   if(dt.mon > 3 && dt.mon < 11)
      return true;

   // Calculate day of month of 1st Sunday
   // day_of_week: 0=Sunday, 1=Monday, ..., 6=Saturday
   int firstDayDow = (dt.day_of_week - ((dt.day - 1) % 7) + 7) % 7;
   int firstSunday = (firstDayDow == 0) ? 1 : (8 - firstDayDow);

   if(dt.mon == 3)
     {
      int secondSunday = firstSunday + 7;
      if(dt.day > secondSunday)
         return true;
      if(dt.day < secondSunday)
         return false;
      return (dt.hour >= 7);
     }
   else // dt.mon == 11
     {
      if(dt.day < firstSunday)
         return true;
      if(dt.day > firstSunday)
         return false;
      return (dt.hour < 6);
     }
  }

//+------------------------------------------------------------------+
//| Convert broker server time to New York local time                |
//+------------------------------------------------------------------+
datetime ServerToNewYorkTime(datetime serverTime)
  {
   if(InpNYTimeMode == NY_TIME_MANUAL_SHIFT)
      return (serverTime + InpManualNYShiftHours * 3600);

   // Derive the broker's actual server-to-UTC offset from the terminal clock
   // instead of assuming the broker follows the US DST schedule. Assuming a
   // shared DST boolean made the automatic conversion a constant shift.
   datetime nowServer = TimeCurrent();
   datetime nowGmt    = TimeGMT();
   int brokerOffsetSec = (int)(nowServer - nowGmt);
   // Round to the nearest 15 minutes to absorb clock/tick jitter.
   brokerOffsetSec = (int)MathRound(brokerOffsetSec / 900.0) * 900;

   // Fall back to the configured winter offset if the derived value is implausible.
   if(brokerOffsetSec < -12 * 3600 || brokerOffsetSec > 14 * 3600)
      brokerOffsetSec = InpBrokerGMTOffsetWinter * 3600;

   datetime utcTime = serverTime - brokerOffsetSec;
   bool dst = IsUSDST(utcTime);

   int nyOffsetFromUTC = dst ? -4 : -5; // EDT = UTC-4, EST = UTC-5
   return (utcTime + nyOffsetFromUTC * 3600);
  }

//+------------------------------------------------------------------+
//| Format YYYYMMDD integer from MqlDateTime                         |
//+------------------------------------------------------------------+
int MakeDateKey(const MqlDateTime &dt)
  {
   return (dt.year * 10000 + dt.mon * 100 + dt.day);
  }

//+------------------------------------------------------------------+
//| Expert initialization function                                   |
//+------------------------------------------------------------------+
int OnInit()
  {
   if(!MQLInfoInteger(MQL_TESTER)) { Print("P12 research: tester only"); return INIT_FAILED; }
   if(!BTValidConfiguration() || InpNYTimeMode!=NY_TIME_MANUAL_SHIFT || InpManualNYShiftHours!=InpBTDayNYShiftHours || InpP12ATRBuffer<0 || InpP12RangeSlopeMax<0 || InpP12RangeATRExpansionMax<1)
      return INIT_PARAMETERS_INCORRECT;
   g_p12Ema=iMA(_Symbol,PERIOD_H1,50,0,MODE_EMA,PRICE_CLOSE);
   g_p12Atr=iATR(_Symbol,PERIOD_H1,14);
   if(g_p12Ema==INVALID_HANDLE || g_p12Atr==INVALID_HANDLE) return INIT_FAILED;
   g_trade.SetTypeFillingBySymbol(_Symbol);
   g_trade.SetExpertMagicNumber(InpMagicNumber);
   g_trade.SetDeviationInPoints(20);

   g_atrHandle = iATR(_Symbol, PERIOD_M5, 14);
   if(g_atrHandle == INVALID_HANDLE)
     {
      Print("Failed to create M5 ATR handle.");
      return(INIT_FAILED);
     }

   if(!FTInit()) return INIT_FAILED;
   return(INIT_SUCCEEDED);
  }

//+------------------------------------------------------------------+
//| Expert deinitialization function                                 |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
   FTDeinit(InpMagicNumber);
   PrintFormat("P12_SUMMARY regime_blocks=%d risk_blocks=%d",g_p12RegimeBlocks,g_p12RiskBlocks);
   if(g_p12Ema!=INVALID_HANDLE) IndicatorRelease(g_p12Ema);
   if(g_p12Atr!=INVALID_HANDLE) IndicatorRelease(g_p12Atr);
   if(g_atrHandle != INVALID_HANDLE)
      IndicatorRelease(g_atrHandle);

   ObjectsDeleteAll(0, "NY4H_");
  }

//+------------------------------------------------------------------+
//| Reset daily state for a new NY trading date                      |
//+------------------------------------------------------------------+
void ResetForNewNYDay(int nyDateKey)
  {
   g_activeNYDate    = nyDateKey;
   g_rangeHigh       = -DBL_MAX;
   g_rangeLow        = DBL_MAX;
   g_rangeHasBars    = false;
   g_rangeLocked     = false;
   g_dailyTradeCount = 0;

   g_highState       = BO_IDLE;
   g_highExtreme     = -DBL_MAX;
   g_lowState        = BO_IDLE;
   g_lowExtreme      = DBL_MAX;
  }

//+------------------------------------------------------------------+
//| Draw or update horizontal range lines on chart                   |
//+------------------------------------------------------------------+
void UpdateChartLines(datetime barTime)
  {
   if(!InpDrawRangeLines || !g_rangeLocked)
      return;

   string highName = "NY4H_High_" + IntegerToString(g_activeNYDate);
   string lowName  = "NY4H_Low_"  + IntegerToString(g_activeNYDate);

   if(ObjectFind(0, highName) < 0)
     {
      ObjectCreate(0, highName, OBJ_HLINE, 0, barTime, g_rangeHigh);
      ObjectSetInteger(0, highName, OBJPROP_COLOR, clrDodgerBlue);
      ObjectSetInteger(0, highName, OBJPROP_STYLE, STYLE_SOLID);
      ObjectSetInteger(0, highName, OBJPROP_WIDTH, 1);
     }
   else
     {
      ObjectSetDouble(0, highName, OBJPROP_PRICE, g_rangeHigh);
     }

   if(ObjectFind(0, lowName) < 0)
     {
      ObjectCreate(0, lowName, OBJ_HLINE, 0, barTime, g_rangeLow);
      ObjectSetInteger(0, lowName, OBJPROP_COLOR, clrOrangeRed);
      ObjectSetInteger(0, lowName, OBJPROP_STYLE, STYLE_SOLID);
      ObjectSetInteger(0, lowName, OBJPROP_WIDTH, 1);
     }
   else
     {
      ObjectSetDouble(0, lowName, OBJPROP_PRICE, g_rangeLow);
     }
  }

//+------------------------------------------------------------------+
//| Reconstruct today's 00:00-04:00 NY range from M5 history         |
//+------------------------------------------------------------------+
void SyncFirst4HRange(const MqlRates &rates[], int count)
  {
   // rates[1] is the latest closed M5 candle
   datetime latestNY = ServerToNewYorkTime(rates[1].time);
   MqlDateTime nyDt;
   TimeToStruct(latestNY, nyDt);
   int todayNYKey = MakeDateKey(nyDt);

   if(todayNYKey != g_activeNYDate)
      ResetForNewNYDay(todayNYKey);

   if(g_rangeLocked)
      return;

   double hi = -DBL_MAX;
   double lo = DBL_MAX;
   bool foundWindowBar = false;
   bool passed0400NY   = (nyDt.hour >= 4);
   int  windowBars     = 0;
   bool sawWindowStart = false;

   // Scan closed bars from oldest to newest within today's NY date
   for(int i = count - 1; i >= 1; i--)
     {
      datetime bNY = ServerToNewYorkTime(rates[i].time);
      MqlDateTime bDt;
      TimeToStruct(bNY, bDt);
      if(MakeDateKey(bDt) != todayNYKey)
         continue;

      // First 4-hour candle in NY time covers 00:00 <= NY time < 04:00
      if(bDt.hour >= 0 && bDt.hour < 4)
        {
         if(rates[i].high > hi)
            hi = rates[i].high;
         if(rates[i].low < lo)
            lo = rates[i].low;
         foundWindowBar = true;
         windowBars++;
         if(bDt.hour == 0 && bDt.min == 0)
            sawWindowStart = true;
        }
      else if(bDt.hour >= 4)
        {
         passed0400NY = true;
        }
     }

   if(foundWindowBar)
     {
      g_rangeHigh    = hi;
      g_rangeLow     = lo;
      g_rangeHasBars = true;
     }

   // Lock range only after 04:00 NY so the first 4H candle is completely closed.
   // Require complete 00:00-04:00 coverage (48 M5 bars starting at 00:00 NY);
   // a partial window must not silently define the reference range.
   const int expectedWindowBars = 48;
   bool completeWindow = sawWindowStart && (windowBars >= expectedWindowBars);
   if(g_rangeHasBars && passed0400NY && completeWindow)
     {
      double heightPts = (g_rangeHigh - g_rangeLow) / _Point;
      if(heightPts >= InpMinRangePoints)
        {
         g_rangeLocked = true;
         UpdateChartLines(rates[1].time);
         PrintFormat("Locked NY 4H Range [%d]: High=%.5f | Low=%.5f | Height=%.1f pts | Bars=%d",
                     g_activeNYDate, g_rangeHigh, g_rangeLow, heightPts, windowBars);
        }
     }
   else if(g_rangeHasBars && passed0400NY && !completeWindow)
     {
      static int warnedDate = 0;
      if(warnedDate != g_activeNYDate)
        {
         warnedDate = g_activeNYDate;
         PrintFormat("NY 4H range not locked [%d]: incomplete 00:00-04:00 coverage (%d/%d bars, start=%s).",
                     g_activeNYDate, windowBars, expectedWindowBars,
                     (sawWindowStart ? "yes" : "no"));
        }
     }
  }

//+------------------------------------------------------------------+
//| Count EA open positions on current symbol                        |
//+------------------------------------------------------------------+
int CountMyPositions()
  {
   int total = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0)
         continue;
      if(PositionGetString(POSITION_SYMBOL) == _Symbol &&
         PositionGetInteger(POSITION_MAGIC) == (long)InpMagicNumber)
        {
         total++;
        }
     }
   return total;
  }

//+------------------------------------------------------------------+
//| Normalize volume to broker limits                                |
//+------------------------------------------------------------------+
double NormalizeLot(double lots)
  {
   double minLot  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double maxLot  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double stepLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(stepLot <= 0.0)
      stepLot = 0.01;

   double clamped = MathMax(minLot, MathMin(maxLot, lots));
   double steps   = MathFloor((clamped - minLot) / stepLot + 1e-9);
   double norm    = minLot + steps * stepLot;
   int volDigits  = (int)MathMax(-MathFloor(MathLog10(stepLot)), 0);
   return NormalizeDouble(MathMax(minLot, MathMin(maxLot, norm)), volDigits);
  }

//+------------------------------------------------------------------+
//| Compute fractional equity lot size                              |
//+------------------------------------------------------------------+
double CalculateLotSize(double slDistancePrice,int direction,double entry,double stop)
  {
   if(BTEnabled() && !InpP12RiskSizing) return BTFixedVolume();
   if(InpP12RiskSizing)
     {
      // Verified broker loss calculation; never increase to minimum volume.
      double minimum=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN);
      double step=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP);
      double maximum=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MAX);
      double loss=0;
      double budget=AccountInfoDouble(ACCOUNT_EQUITY)*InpRiskPercent/100.0;
      if(minimum<=0 || step<=0 || entry<=0 || budget<=0 ||
         !OrderCalcProfit(direction>0 ? ORDER_TYPE_BUY : ORDER_TYPE_SELL,_Symbol,minimum,entry,stop,loss) || loss>=0 || -loss>budget)
      { g_p12RiskBlocks++; PrintFormat("P12_BLOCK minimum risk/calculation: minimum_loss=%.8f budget=%.8f",-loss,budget); return 0; }
      double volume=NormalizeDouble(MathFloor(MathMin(maximum,budget/(-loss)*minimum)/step+1e-9)*step,8);
      return volume>=minimum ? volume : 0;
     }
   if(slDistancePrice <= _Point || InpRiskPercent <= 0.0)
      return NormalizeLot(InpFallbackFixedLots);

   double equity    = AccountInfoDouble(ACCOUNT_EQUITY);
   double riskCash  = equity * (InpRiskPercent / 100.0);
   double tickValue = BTTickValue();
   double tickSize  = BTTickSize();

   if(tickValue <= 0.0 || tickSize <= 0.0)
      return NormalizeLot(InpFallbackFixedLots);

   double lossPerLot = (slDistancePrice / tickSize) * tickValue;
   if(lossPerLot <= 0.0)
      return NormalizeLot(InpFallbackFixedLots);

   double rawLots = riskCash / lossPerLot;
   double minLot  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   if(rawLots < minLot)
      return NormalizeLot(InpFallbackFixedLots);

   return NormalizeLot(rawLots);
  }

//+------------------------------------------------------------------+
//| Resolve SL price with optional wide-breakout swing fallback      |
//+------------------------------------------------------------------+
double ResolveStopLoss(const MqlRates &rates[], int dir, double entryEst, double extremePrice)
  {
   if(InpP12BufferedStop)
     {
      double atr[1]; MqlTick quote;
      double tick=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE);
      if(CopyBuffer(g_atrHandle,0,1,1,atr)!=1 || atr[0]<=0 ||
         !SymbolInfoTick(_Symbol,quote) || quote.ask<quote.bid || tick<=0)
      { Print("P12_BLOCK buffered-stop data unavailable"); return 0; }
      double stop=P12SweepStop(dir,extremePrice,atr[0],quote.ask-quote.bid,InpP12ATRBuffer);
      if(stop<=0) return 0;
      return NormalizeDouble((dir>0 ? MathFloor(stop/tick) : MathCeil(stop/tick))*tick,_Digits);
     }
   double buffer = InpSLBufferPoints * _Point;
   double rawSL  = (dir > 0) ? (extremePrice - buffer) : (extremePrice + buffer);
   double rawDist = MathAbs(entryEst - rawSL);

   if(!InpUseWideBreakoutCap)
      return rawSL;

   double atrBuf[];
   ArraySetAsSeries(atrBuf, true);
   if(CopyBuffer(g_atrHandle, 0, 1, 1, atrBuf) <= 0 || atrBuf[0] <= 0.0)
      return rawSL;

   double maxAllowedDist = atrBuf[0] * InpMaxBreakoutATRMult;
   if(rawDist <= maxAllowedDist)
      return rawSL;

   // Wide breakout fallback: use nearest recent swing inside lookback
   int lookEnd = MathMin(ArraySize(rates) - 1, InpSwingLookbackBars);
   if(dir > 0)
     {
      double swingLow = DBL_MAX;
      for(int i = 1; i <= lookEnd; i++)
        {
         if(rates[i].low < entryEst && rates[i].low < swingLow)
            swingLow = rates[i].low;
        }
      if(swingLow < entryEst && (entryEst - swingLow) < rawDist)
         return (swingLow - buffer);
     }
   else
     {
      double swingHigh = -DBL_MAX;
      for(int i = 1; i <= lookEnd; i++)
        {
         if(rates[i].high > entryEst && rates[i].high > swingHigh)
            swingHigh = rates[i].high;
        }
      if(swingHigh > entryEst && (swingHigh - entryEst) < rawDist)
         return (swingHigh + buffer);
     }

   return rawSL;
  }

//+------------------------------------------------------------------+
//| Submit or dry-run log trade                                      |
//+------------------------------------------------------------------+
void ExecuteReentryTrade(int dir, double slPrice)
  {
   FTAudit(dir,slPrice);
   FTAttempt(dir);
   if(!BTCanEnter(InpMagicNumber)) { FTBlock("SESSION_OR_HALT",dir); return; }
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   if(ask <= 0.0 || bid <= 0.0)
      return;

   if(slPrice<=0 || (dir>0 ? slPrice>=ask : slPrice<=bid))
     { Print("P12_BLOCK invalid structural stop"); return; }
   if(InpP12RegimeGate)
     {
      double ema[4],atr[4];
      double close=iClose(_Symbol,PERIOD_H1,1);
      if(CopyBuffer(g_p12Ema,0,1,4,ema)!=4 || CopyBuffer(g_p12Atr,0,1,4,atr)!=4 ||
         !P12RegimeAllowed(dir,close,ema[3],ema[0],atr[3],atr[0],InpP12RangeSlopeMax,InpP12RangeATRExpansionMax))
        {
         g_p12RegimeBlocks++; FTBlock("REGIME",dir);
         PrintFormat("P12_BLOCK H1 regime dir=%d closed_H1=%.2f",dir,close); return;
        }
      PrintFormat("P12_REGIME_PASS dir=%d H1close=%.2f EMA=%.2f slope_ATR=%.4f ATR_ratio=%.4f",
                  dir,close,ema[3],(ema[3]-ema[0])/atr[3],atr[3]/atr[0]);
     }
   double entryPrice = (dir > 0) ? ask : bid;
   double slDist     = MathAbs(entryPrice - slPrice);
   if(slDist <= 2 * _Point)
      return;

   int spreadPts      = (int)SymbolInfoInteger(_Symbol, SYMBOL_SPREAD);
   double spreadPrice = spreadPts * _Point;
   if(InpMaxSpreadToSLPct > 0.0)
     {
      double spreadPct = (spreadPrice / slDist) * 100.0;
      if(spreadPct > InpMaxSpreadToSLPct)
        {
         FTBlock("SPREAD",dir);
         PrintFormat("Skipped %s: spread %.1f%% of SL exceeds %.1f%% limit.",
                     (dir > 0 ? "BUY" : "SELL"), spreadPct, InpMaxSpreadToSLPct);
         return;
        }
     }

   double tpDist  = slDist * InpRewardToRisk;
   double tpPrice = (dir > 0) ? (entryPrice + tpDist) : (entryPrice - tpDist);

   double normSL  = NormalizeDouble(slPrice, _Digits);
   double normTP  = NormalizeDouble(tpPrice, _Digits);
   double lots    = CalculateLotSize(slDist,dir,entryPrice,normSL);
   if(lots<=0) { FTBlock("RISK",dir); return; }
   if(!BTCheckMargin(dir>0,lots,entryPrice)) { FTBlock("MARGIN",dir); return; }
   if(InpP12RiskSizing)
     {
      double modeled=0,budget=AccountInfoDouble(ACCOUNT_EQUITY)*InpRiskPercent/100.0;
      if(!OrderCalcProfit(dir>0 ? ORDER_TYPE_BUY : ORDER_TYPE_SELL,_Symbol,lots,entryPrice,normSL,modeled) ||
         modeled>=0 || -modeled>budget+1e-8)
        { g_p12RiskBlocks++; FTBlock("RISK",dir); PrintFormat("P12_BLOCK actual-side risk %.8f exceeds budget %.8f",-modeled,budget); return; }
     }

   if(InpDryRun)
     {
      PrintFormat("[DRY_RUN] %s | 4H_Range=[%.5f..%.5f] | Entry=%.5f | SL=%.5f | TP=%.5f (%.1fR) | Lots=%.2f | SpreadPts=%d",
                  (dir > 0 ? "BUY" : "SELL"), g_rangeLow, g_rangeHigh, entryPrice, normSL, normTP,
                  InpRewardToRisk, lots, spreadPts);
      g_dailyTradeCount++;
      return;
     }

   FTPrepare(dir,entryPrice,normSL,normTP,lots,ask-bid);
   bool sent = false;
   if(dir > 0)
      sent = g_trade.Buy(lots, _Symbol, ask, normSL, normTP, "NY4H_5M_Long");
   else
      sent = g_trade.Sell(lots, _Symbol, bid, normSL, normTP, "NY4H_5M_Short");

   // A true CTrade return only means the request was accepted. Confirm the
   // retcode and a real deal ticket before counting a filled trade.
   uint retcode = g_trade.ResultRetcode();
   ulong deal   = g_trade.ResultDeal();
   bool filled  = sent && (retcode == TRADE_RETCODE_DONE ||
                           retcode == TRADE_RETCODE_PLACED ||
                           retcode == TRADE_RETCODE_DONE_PARTIAL) && deal != 0;

   FTResult(g_trade,filled,InpMagicNumber);
   if(filled)
     {
      g_dailyTradeCount++;
      PrintFormat("Order executed: %s | Entry=%.5f | SL=%.5f | TP=%.5f | Lots=%.2f | retcode=%u deal=%I64u",
                  (dir > 0 ? "BUY" : "SELL"), entryPrice, normSL, normTP, lots, retcode, deal);
     }
   else
     {
      PrintFormat("Order not confirmed (%d): retcode=%u deal=%I64u %s",
                  GetLastError(), retcode, deal, g_trade.ResultRetcodeDescription());
     }
  }

//+------------------------------------------------------------------+
//| Closed-bar M5 strategy evaluation                                |
//+------------------------------------------------------------------+
void OnClosedM5Bar()
  {
   MqlRates rates[];
   ArraySetAsSeries(rates, true);
   // Copy enough M5 bars to cover a full 24h day (288 bars) + buffer
   int copied = CopyRates(_Symbol, PERIOD_M5, 0, 320, rates);
   if(copied < 60)
      return;

   SyncFirst4HRange(rates, copied);
   if(!g_rangeLocked)
      return;

   MqlRates bar1 = rates[1]; // Most recently closed M5 bar
   datetime bar1NY = ServerToNewYorkTime(bar1.time);
   MqlDateTime nyDt;
   TimeToStruct(bar1NY, nyDt);

   // Only evaluate after 04:00 NY (post-4H candle close) and before daily cutoff
   if(nyDt.hour < 4 || nyDt.hour >= InpStopTradingNYHour)
      return;

   FTContext(g_rangeHigh,g_rangeLow,g_rangeLocked,g_dailyTradeCount);
   bool closedAboveHigh = (bar1.close > g_rangeHigh);
   bool closedBelowLow  = (bar1.close < g_rangeLow);
   bool closedInside    = (bar1.close <= g_rangeHigh && bar1.close >= g_rangeLow);

   bool canTrade = (CountMyPositions() < InpMaxOpenPositions) &&
                   (InpMaxTradesPerDay == 0 || g_dailyTradeCount < InpMaxTradesPerDay);

   //--- 1. Track Range High Breakout -> Re-Entry (Short Setup)
   if(closedAboveHigh)
     {
      if(g_highState == BO_IDLE)
        {
         g_highState   = BO_OUTSIDE;
         g_highExtreme = bar1.high;
        }
      else if(g_highState == BO_OUTSIDE)
        {
         if(bar1.high > g_highExtreme)
            g_highExtreme = bar1.high;
        }
      // If price surged straight from below low to above high, reset low breakout state
      g_lowState   = BO_IDLE;
      g_lowExtreme = DBL_MAX;
     }
   else if(g_highState == BO_OUTSIDE && closedInside)
     {
      // Update extreme if bar1 poked higher before closing back inside
      if(bar1.high > g_highExtreme)
         g_highExtreme = bar1.high;

      g_highState = BO_IDLE;
      FTSetup(-1,canTrade,CountMyPositions(),g_dailyTradeCount);
      if(canTrade)
        {
         double sl = ResolveStopLoss(rates, -1, bar1.close, g_highExtreme);
         ExecuteReentryTrade(-1, sl);
         canTrade = false;
        }
      g_highExtreme = -DBL_MAX;
     }

   //--- 2. Track Range Low Breakout -> Re-Entry (Long Setup)
   if(closedBelowLow)
     {
      if(g_lowState == BO_IDLE)
        {
         g_lowState   = BO_OUTSIDE;
         g_lowExtreme = bar1.low;
        }
      else if(g_lowState == BO_OUTSIDE)
        {
         if(bar1.low < g_lowExtreme)
            g_lowExtreme = bar1.low;
        }
      g_highState   = BO_IDLE;
      g_highExtreme = -DBL_MAX;
     }
   else if(g_lowState == BO_OUTSIDE && closedInside)
     {
      if(bar1.low < g_lowExtreme)
         g_lowExtreme = bar1.low;

      g_lowState = BO_IDLE;
      FTSetup(1,canTrade,CountMyPositions(),g_dailyTradeCount);
      if(canTrade)
        {
         double sl = ResolveStopLoss(rates, +1, bar1.close, g_lowExtreme);
         ExecuteReentryTrade(+1, sl);
        }
      g_lowExtreme = DBL_MAX;
     }
  }

//+------------------------------------------------------------------+
//| Expert tick function                                             |
//+------------------------------------------------------------------+
void OnTick()
  {
   FTOnTick(InpMagicNumber);
   BTCloseAtWindowEnd(g_trade,InpMagicNumber);
   if(_Period != PERIOD_M5)
      return;

   datetime currentBarTime = iTime(_Symbol, PERIOD_M5, 0);
   if(currentBarTime == 0 || currentBarTime == g_lastBarTime)
      return;

   if(g_lastBarTime != 0)
      OnClosedM5Bar();

   MqlDateTime ftNY; TimeToStruct(ServerToNewYorkTime(TimeCurrent()),ftNY);
   bool ftToday=g_activeNYDate==MakeDateKey(ftNY);
   FTContext(g_rangeHigh,g_rangeLow,g_rangeLocked && ftToday,ftToday ? g_dailyTradeCount : 0);
   FTLifecycle();
   g_lastBarTime = currentBarTime;
  }
//+------------------------------------------------------------------+
