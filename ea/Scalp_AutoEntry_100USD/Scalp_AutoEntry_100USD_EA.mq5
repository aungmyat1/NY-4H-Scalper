//+------------------------------------------------------------------+
//|                                    Scalp_AutoEntry_100USD_EA.mq5 |
//|   Auto-execution companion for Scalp_MultiSymbol_Scanner signals  |
//|   Reads the scanner's NY-dated CSV, risk-sizes, and places orders |
//|   Sizing/guards tuned for a $100 account at 1:100 leverage        |
//|                                                                  |
//|   Exit path uses the canonical TM100 management core:                     |
//|     1. initial protection  - scanner SL untouched below +1R       |
//|     2. virtual +1R gate - full volume, SL to BE + buffer, |
//|                              trailArmed latched in GV state       |
//|     3. runner phase - configured closed-bar ATR trail on the full  |
//|                              remaining position                   |
//+------------------------------------------------------------------+
#property copyright "AG EdgeLab / Trading Workstation"
#property version   "2.00"
#property strict

#include <Trade\Trade.mqh>
#include "../TradeMgmt_Core.mqh"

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
input bool   InpAllowAutoTrading   = false;   // SAFETY ARM SWITCH - set true only when ready

input group "=== Shared TM100 Management (100% volume) ==="
input bool InpManagementDryRun=true; // Must be false before entries can be armed.
input bool InpAdoptExisting=false;
input double InpHardTpR=2.0;
input bool InpPreserveExistingTP=true;
input double InpBreakevenBufferPts=5;
input ENUM_TIMEFRAMES InpTrailTf=PERIOD_M5;
input int InpAtrPeriod=14;
input double InpTrailAtrMult=1.25;
input int InpTrailFallbackPts=150;
input double InpTrailMinDeltaPts=5;
input double InpTrailMinDeltaAtr=0.25;
input int InpMaxQuoteAgeSec=10;
input int InpRetrySeconds=3;
input int InpPruneIntervalSec=300;
input bool InpCostTargetEnabled=true;
input double InpCommissionPerLotRT=6.0;
input bool InpIncludeSpreadInTP=true;
input double InpMaxSpreadCashForTP=1.50;
input string InpSymbolSpreadCapMap="";
input bool InpAutoSymbolProfile=true; // Entry spread guards only; shared trailing uses the explicit preset.

CTradeMgmtCore g_management;
bool g_managementReady=false;
string g_managementSource="AUTO";
ulong g_managementMagics[];
string g_managementTags[];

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
   datetime barCloseTime;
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
bool InitSharedManagement()
  {
   STM_Config cfg; TMDefaultConfig(cfg); cfg.base_magic=InpMagicNumber; cfg.initial_cash_risk=0;
   cfg.adopt_existing=InpAdoptExisting; cfg.hard_tp_r=InpHardTpR; cfg.preserve_existing_tp=InpPreserveExistingTP;
   cfg.be_buffer_points=InpBreakevenBufferPts; cfg.atr_tf=InpTrailTf; cfg.atr_period=InpAtrPeriod;
   cfg.atr_mult=InpTrailAtrMult; cfg.fallback_points=InpTrailFallbackPts; cfg.min_delta_points=InpTrailMinDeltaPts;
   cfg.min_delta_atr=InpTrailMinDeltaAtr; cfg.quote_age_seconds=InpMaxQuoteAgeSec;
   cfg.retry_seconds=InpRetrySeconds; cfg.prune_seconds=InpPruneIntervalSec;
   cfg.cost_target_enabled=InpCostTargetEnabled; cfg.commission_per_lot_rt=InpCommissionPerLotRT;
   cfg.include_spread_in_tp=InpIncludeSpreadInTP; cfg.max_spread_cash_tp=InpMaxSpreadCashForTP;
   cfg.symbol_spread_cap_map=InpSymbolSpreadCapMap;
   g_managementReady=g_management.Init(cfg); return g_managementReady;
  }
void ManageOpenPositions1R()
  {
   if(g_managementReady) g_management.ProcessScope(g_activeMagic,g_managementSource,InpManagementDryRun);
  }
void RememberManagementScope(ulong magic,string tag)
  {
   for(int i=0;i<ArraySize(g_managementMagics);i++)
      if(g_managementMagics[i]==magic) { g_managementTags[i]=tag; return; }
   int n=ArraySize(g_managementMagics); ArrayResize(g_managementMagics,n+1); ArrayResize(g_managementTags,n+1);
   g_managementMagics[n]=magic; g_managementTags[n]=tag;
  }
void ServiceOwnedManagement()
  {
   string owner="SB_OWNER_"+(string)AccountInfoInteger(ACCOUNT_LOGIN)+"_"+(string)InpMagicNumber+"_";
   ulong serviced[];
   for(int i=PositionsTotal()-1;i>=0;i--)
     {
      if(PositionGetTicket(i)==0) continue;
      ulong magic=(ulong)PositionGetInteger(POSITION_MAGIC);
      if(magic<InpMagicNumber || magic-InpMagicNumber>29999 || !GlobalVariableCheck(owner+(string)magic)) continue;
      bool seen=false; for(int j=0;j<ArraySize(serviced);j++) if(serviced[j]==magic) seen=true;
      if(seen) continue;
      int n=ArraySize(serviced); ArrayResize(serviced,n+1); serviced[n]=magic;
      g_activeMagic=magic; g_managementSource="AUTO_"+(string)magic;
      for(int j=0;j<ArraySize(g_managementMagics);j++) if(g_managementMagics[j]==magic) g_managementSource=g_managementTags[j];
      ManageOpenPositions1R();
     }
  }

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
   if(InpAllowAutoTrading && (!InpUseProducerRegistry || !g_producerShadow) &&
      (InpManagementDryRun || !g_managementReady || !g_management.AcquireScope(g_activeMagic)))
     { outcome="GUARD:MANAGEMENT_NOT_ARMED"; return false; }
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
int BusTfSeconds(string name)
  {
   StringReplace(name,"PERIOD_","");
   ENUM_TIMEFRAMES frames[]={PERIOD_M1,PERIOD_M2,PERIOD_M3,PERIOD_M4,PERIOD_M5,PERIOD_M6,
      PERIOD_M10,PERIOD_M12,PERIOD_M15,PERIOD_M20,PERIOD_M30,PERIOD_H1,PERIOD_H2,
      PERIOD_H3,PERIOD_H4,PERIOD_H6,PERIOD_H8,PERIOD_H12,PERIOD_D1,PERIOD_W1,PERIOD_MN1};
   for(int i=0;i<ArraySize(frames);i++)
     { string label=EnumToString(frames[i]); StringReplace(label,"PERIOD_",""); if(name==label) return PeriodSeconds(frames[i]); }
   return 0;
  }
bool BusSignalFresh(const SignalRow &row,const datetime now)
  { return row.barCloseTime>0 && now>=row.barCloseTime && now<row.validUntil; }
bool ParseRow(const string line, SignalRow &row)
  {
   if(StringLen(line) == 0)
      return false;

   string parts[];
   int n = StringSplit(line, ',', parts);
   ZeroMemory(row);
   if(n == 15 && parts[0] == "2")
     {
      int tfSeconds=BusTfSeconds(parts[5]); if(tfSeconds<=0) return false;
      if(!RegistryNumber(parts[10],false) || StringLen(parts[10])>3 ||
         !RegistryNumber(parts[11],true) || !RegistryNumber(parts[12],true) || !RegistryNumber(parts[13],true)) return false;
      row.signalId=parts[1]; row.serverTime=StringToTime(parts[2]);
      row.barTime=StringToTime(parts[3]); row.symbol=parts[4];
      row.strategy=parts[6]; row.sourceTag=parts[7]; row.direction=parts[8];
      row.status=parts[9]; row.score=(int)StringToInteger(parts[10]);
      row.entry=StringToDouble(parts[11]); row.sl=StringToDouble(parts[12]);
      row.tp=StringToDouble(parts[13]); row.validUntil=StringToTime(parts[14]);
      row.barCloseTime=row.barTime+tfSeconds;
      row.validUntil=(datetime)MathMin((long)row.validUntil,(long)row.barCloseTime+90);
      string key=row.symbol+"|"+row.strategy+"|"+IntegerToString((long)row.barTime)+"|"+row.direction;
      bool buy=row.direction=="BUY",sell=row.direction=="SELL";
      return row.signalId==key && row.barTime>0 && IsPlausibleStamp(row.serverTime) && row.serverTime>=row.barCloseTime &&
             row.validUntil>row.barCloseTime && row.symbol!="" && row.strategy!="" && row.sourceTag!="" &&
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
int OnInit()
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
   g_activeMagic=InpMagicNumber;
   g_activeRisk=InpRiskPercent;
   EventSetTimer(1); // Management cadence is independent of slower monotonic CSV polling.
   g_lastDayStart   = 0;
   g_dayStartEquity = AccountInfoDouble(ACCOUNT_EQUITY);
   g_dailyTrades    = 0;
   g_lastCsvRead    = 0;

   LoadWatermark();

   //--- Drop persisted per-position state for tickets that are no longer open,
   //--- so a restart cannot re-trigger a partial close or mis-measure R.
   if(!InitSharedManagement()) return INIT_PARAMETERS_INCORRECT;

   g_trade.SetExpertMagicNumber(g_activeMagic);
   g_trade.SetDeviationInPoints(InpSlippagePoints);
   g_trade.SetMarginMode();

   PrintFormat("Scalp_AutoEntry ready | magic=%I64u armed=%s risk=%.2f%% watermark=%s",
               g_activeMagic, (InpAllowAutoTrading ? "YES" : "NO"), g_activeRisk,
               (g_csvWatermark > 0 ? TimeToString(g_csvWatermark, TIME_DATE | TIME_SECONDS) : "none"));

   PrintFormat("TM100 | virtual TP1=1R; BE=%.1f points; 100%% volume; ATR=%.2f; hard TP=%.2fR; management preview=%s",
               InpBreakevenBufferPts,InpTrailAtrMult,InpHardTpR,InpManagementDryRun?"YES":"NO");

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
void OnDeinit(const int reason)
  {
   EventKillTimer();
   SaveWatermark(g_csvWatermark);
   g_management.Shutdown(); g_managementReady=false;
   ArrayResize(g_pending, 0);
  }

//+------------------------------------------------------------------+
//| Tick                                                             |
//+------------------------------------------------------------------+
void OnTick()
  {
   if(InpUseProducerRegistry) { PollProducerRegistry(); ServiceOwnedManagement(); return; }
   g_activeMagic=InpMagicNumber; g_activeRisk=InpRiskPercent;
   ManageOpenPositions1R();
   PollScannerCsv();
  }
//+------------------------------------------------------------------+

void OnTimer() { OnTick(); }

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
      if(StringLen(v[5])>3 || StringToInteger(v[5])>100 || StringLen(v[8])>9 || offset>29999 ||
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
      g_managementSource="AUTO_"+(string)g_activeMagic;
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
      g_spreadLimit=spread; g_producerShadow=(v[11]!="0"); g_managementSource=v[1];
      RememberManagementScope(g_activeMagic,v[1]);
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
            else if(!BusSignalFresh(row,serverNow)) outcome=serverNow<row.barCloseTime?"NOT_CLOSED":"EXPIRED";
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
