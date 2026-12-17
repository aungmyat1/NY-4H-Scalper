//+------------------------------------------------------------------+
//|                                    Scalp_AutoEntry_100USD_EA.mq5 |
//|   Auto-execution companion for Scalp_MultiSymbol_Scanner signals  |
//|   Reads the scanner's NY-dated CSV, risk-sizes, and places orders |
//|   Sizing/guards tuned for a $100 account at 1:100 leverage        |
//+------------------------------------------------------------------+
#property copyright "AG EdgeLab / Trading Workstation"
#property version   "1.00"
#property strict

#include <Trade\Trade.mqh>

//--- Signal source: Scalp_MultiSymbol_Scanner CSV (MQL5\Files)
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
input double InpMaxMinLotRiskPct   = 35.0;   // Skip if min-lot clamp risk exceeds this % of equity
input double InpMaxDailyLossUsd    = 3.00;   // Daily equity drawdown circuit breaker ($)
input int    InpMaxDailyTrades     = 4;      // Max auto entries per NY day

input group "=== Execution Guards ==="
input ulong  InpMagicNumber        = 1144985; // Magic number (isolates this EA's trades)
input int    InpSlippagePoints     = 15;      // Max deviation (points)
input int    InpMaxSpreadPoints    = 0;       // Absolute spread cap in points (0 = off)
input int    InpMaxOpenPositions   = 2;       // Max concurrent positions owned by this EA
input int    InpMaxPositionsPerSymbol = 1;    // Max positions per symbol (0 = unlimited)
input bool   InpCountPendingOrders = true;    // Count pending orders toward the per-symbol cap
input bool   InpAllowAutoTrading   = false;   // SAFETY ARM SWITCH - set true only when ready

input group "=== Trade Management (1:1 Partial & Breakeven) ==="
input bool   InpEnablePartial1R    = true;    // Close 50% at 1:1 R:R (when volume permits)
input double InpPartialClosePct    = 50.0;    // Percent of initial position to close at 1:1
input bool   InpEnableBreakeven1R  = true;    // Move SL to entry + buffer at 1:1 R:R
input int    InpBreakevenBufferPts = 5;       // Extra points beyond entry for spread/commission buffer

input group "=== Runner ATR Trailing (Post-1:1 BE) ==="
input bool   InpEnableRunnerAtrTrail = true;  // Trail SL with M5 ATR after 1:1 breakeven is done
input int    InpTrailAtrPeriod     = 14;      // ATR period on M5 for runner trailing stop
input double InpTrailAtrMult       = 1.25;    // Trailing distance in ATR multiples (e.g. 1.25 * ATR)
input int    InpTrailStepPoints    = 5;       // Minimum improvement in points before sending PositionModify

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

   double riskMoney = equity * (InpRiskPercent / 100.0);
   if(riskMoney <= 0.0)
      return 0.0;

   double lossPerLot = LossPerLot(sym, orderType, entryPrice, slPrice);
   if(lossPerLot <= 1e-9)
      return 0.0;

   //--- Min-lot clamp guard: never let the broker minimum exceed the risk budget
   double minLot      = SymbolInfoDouble(sym, SYMBOL_VOLUME_MIN);
   double minLotRisk  = LossPerLot(sym, orderType, entryPrice, slPrice) * minLot;
   double maxMinRisk  = equity * (InpMaxMinLotRiskPct / 100.0);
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
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber)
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
   double initialRisk;   // Original |entry - initialSL|
   bool   partialDone;
   bool   beDone;
  };

ManagedPosState g_posStates[];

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
   g_posStates[idx].initialRisk = (currentSl > 0.0) ? MathAbs(entry - currentSl) : 0.0;
   g_posStates[idx].partialDone = false;
   g_posStates[idx].beDone      = false;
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
//| 50% partial close + breakeven move once price reaches 1:1 R:R   |
//| Applies strictly to positions carrying InpMagicNumber            |
//+------------------------------------------------------------------+
void ManageOpenPositions1R()
  {
   if(!InpEnablePartial1R && !InpEnableBreakeven1R)
      return;

   PruneClosedPosStates();

   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PositionSelectByTicket(ticket))
         continue;

      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber)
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

      if(favMove + 1e-9 < riskDist)
         continue;   // not at 1:1 yet

      g_trade.SetExpertMagicNumber(InpMagicNumber);
      g_trade.SetDeviationInPoints(InpSlippagePoints);
      g_trade.SetTypeFillingBySymbol(sym);

      //--- 1) partial close, only when the volume can be split legally
      if(InpEnablePartial1R && !g_posStates[idx].partialDone)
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
            PrintFormat("PARTIAL_1R_SKIP %s #%I64u vol=%.2f too small for %.0f%% split; BE only",
                        sym, ticket, vol, InpPartialClosePct);
           }
        }

      //--- 2) stop-loss to breakeven + buffer
      if(InpEnableBreakeven1R && !g_posStates[idx].beDone)
        {
         if(!PositionSelectByTicket(ticket))
            continue;

         double curSl = PositionGetDouble(POSITION_SL);
         double curTp = PositionGetDouble(POSITION_TP);
         double beSl  = isBuy
                        ? NormalizeDouble(entry + InpBreakevenBufferPts * pt, digits)
                        : NormalizeDouble(entry - InpBreakevenBufferPts * pt, digits);

         //--- respect the broker's minimum stop distance
         int    stopsLevel = (int)SymbolInfoInteger(sym, SYMBOL_TRADE_STOPS_LEVEL);
         double minDist    = stopsLevel * pt;
         if(minDist > 0.0)
           {
            double curPrice = isBuy ? bid : ask;
            if(isBuy && (curPrice - beSl) < minDist)
               beSl = NormalizeDouble(curPrice - minDist, digits);
            if(!isBuy && (beSl - curPrice) < minDist)
               beSl = NormalizeDouble(curPrice + minDist, digits);
           }

         bool needModify = isBuy ? (curSl < beSl - pt * 0.5) : (curSl == 0.0 || curSl > beSl + pt * 0.5);
         if(needModify)
           {
            if(g_trade.PositionModify(ticket, beSl, curTp))
              {
               g_posStates[idx].beDone = true;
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

      //--- 3) optional ATR trailing stop for the runner, only after 1:1 BE
      if(InpEnableRunnerAtrTrail && (!InpEnableBreakeven1R || g_posStates[idx].beDone))
        {
         if(PositionSelectByTicket(ticket))
           {
            int atrH = GetRunnerAtrHandle(sym);
            double atrBuf[];
            ArraySetAsSeries(atrBuf, true);

            if(atrH != INVALID_HANDLE && CopyBuffer(atrH, 0, 1, 1, atrBuf) > 0 && atrBuf[0] > 0.0)
              {
               double trailDist    = atrBuf[0] * MathMax(0.1, InpTrailAtrMult);
               double curSl        = PositionGetDouble(POSITION_SL);
               double curTp        = PositionGetDouble(POSITION_TP);
               long   stopsLvlPts  = SymbolInfoInteger(sym, SYMBOL_TRADE_STOPS_LEVEL);
               double minStopDist  = MathMax(pt, (double)stopsLvlPts * pt);
               double stepMin      = MathMax(pt, (double)MathMax(1, InpTrailStepPoints) * pt);

               if(isBuy)
                 {
                  double rawTrail     = bid - trailDist;
                  double maxAllowedSl = bid - minStopDist;
                  double candidateSl  = NormalizeDouble(MathMin(rawTrail, maxAllowedSl), digits);

                  if(candidateSl > entry && candidateSl > (curSl + stepMin - 1e-9))
                    {
                     if(g_trade.PositionModify(ticket, candidateSl, curTp))
                        PrintFormat("TRAIL_1R_BUY %s #%I64u SL -> %s (ATR=%.5f)",
                                    sym, ticket, DoubleToString(candidateSl, digits), atrBuf[0]);
                    }
                 }
               else
                 {
                  double rawTrail      = ask + trailDist;
                  double minAllowedSl  = ask + minStopDist;
                  double candidateSl   = NormalizeDouble(MathMax(rawTrail, minAllowedSl), digits);

                  if(candidateSl < entry && (curSl == 0.0 || candidateSl < (curSl - stepMin + 1e-9)))
                    {
                     if(g_trade.PositionModify(ticket, candidateSl, curTp))
                        PrintFormat("TRAIL_1R_SELL %s #%I64u SL -> %s (ATR=%.5f)",
                                    sym, ticket, DoubleToString(candidateSl, digits), atrBuf[0]);
                    }
                 }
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
      if((ulong)OrderGetInteger(ORDER_MAGIC) != InpMagicNumber)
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
   if(!InpAllowAutoTrading)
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

   double eqNow = AccountInfoDouble(ACCOUNT_EQUITY);
   if((g_dayStartEquity - eqNow) >= InpMaxDailyLossUsd)
     {
      reason = StringFormat("DAILY_LOSS_HALT(%.2f)", g_dayStartEquity - eqNow);
      return false;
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
   if(InpMaxSpreadPoints > 0 && spread > InpMaxSpreadPoints * point)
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
   int    stopsLevel = (int)SymbolInfoInteger(sym, SYMBOL_TRADE_STOPS_LEVEL);
   double minDist    = stopsLevel * point;
   double slPrice    = slPriceIn;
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
   if(tpPrice > 0.0 && minDist > 0.0 && MathAbs(tpPrice - entry) < minDist)
      tpPrice = 0.0;   // too close to be accepted; drop TP rather than fail the entry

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

   g_trade.SetExpertMagicNumber(InpMagicNumber);
   g_trade.SetDeviationInPoints(InpSlippagePoints);
   g_trade.SetTypeFillingBySymbol(sym);

   bool ok = (dir > 0)
             ? g_trade.Buy(lot, sym, 0.0, slNorm, tpNorm, commentTag)
             : g_trade.Sell(lot, sym, 0.0, slNorm, tpNorm, commentTag);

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
   return (stamp <= TimeCurrent() + InpWatermarkFutureTolSec);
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
      PrintFormat("Skipped row with implausible timestamp %s (symbol=%s)",
                  TimeToString(row.serverTime, TIME_DATE | TIME_SECONDS), row.symbol);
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
//| True when an outcome is permanent (never worth re-trying)        |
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
   if(InpMaxSignalRetries <= 0)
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
             TimeToString(TimeCurrent(), TIME_DATE | TIME_SECONDS),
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
      int h = FileOpen(files[f], FILE_READ | FILE_TXT | FILE_ANSI | FILE_SHARE_READ | FILE_SHARE_WRITE, ';', CP_UTF8);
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
int OnInit()
  {
   if(InpRiskPercent <= 0.0 || InpRiskPercent > 100.0)
      return INIT_PARAMETERS_INCORRECT;
   if(InpMaxMarginPct <= 0.0 || InpMaxMarginPct > 100.0)
      return INIT_PARAMETERS_INCORRECT;
   if(InpMaxDailyLossUsd <= 0.0 || InpMaxDailyTrades < 1)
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

   g_lastDayStart   = 0;
   g_dayStartEquity = AccountInfoDouble(ACCOUNT_EQUITY);
   g_dailyTrades    = 0;
   g_lastCsvRead    = 0;

   LoadWatermark();

   g_trade.SetExpertMagicNumber(InpMagicNumber);
   g_trade.SetDeviationInPoints(InpSlippagePoints);
   g_trade.SetMarginMode();

   PrintFormat("Scalp_AutoEntry ready | magic=%I64u armed=%s risk=%.2f%% watermark=%s",
               InpMagicNumber, (InpAllowAutoTrading ? "YES" : "NO"), InpRiskPercent,
               (g_csvWatermark > 0 ? TimeToString(g_csvWatermark, TIME_DATE | TIME_SECONDS) : "none"));

   if(!InpAllowAutoTrading)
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
void OnDeinit(const int reason)
  {
   SaveWatermark(g_csvWatermark);
   ReleaseRunnerAtrHandles();
   ArrayResize(g_pending, 0);
  }

//+------------------------------------------------------------------+
//| Tick                                                             |
//+------------------------------------------------------------------+
void OnTick()
  {
   //--- manage 1:1 partial / breakeven on every tick, before any bar gate
   ManageOpenPositions1R();

   PollScannerCsv();
  }
//+------------------------------------------------------------------+
