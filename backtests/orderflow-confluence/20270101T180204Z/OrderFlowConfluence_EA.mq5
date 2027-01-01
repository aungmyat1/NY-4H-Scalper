//+------------------------------------------------------------------+
//|                                       OrderFlowConfluence_EA.mq5 |
//|     Deterministic auto-entry EA with fail-closed risk gates,     |
//|     per-session trade cap, MQL_TESTER order guard, USD spread    |
//|     logging & JSONL trace.                                       |
//+------------------------------------------------------------------+
#property copyright "EdgeLab"
#property version   "1.20"
#property strict

#include <Trade\Trade.mqh>

//--- Confluence & Profile Inputs (matched to Python gate contract)
input string   InpZoneId              = "Z_20270101_01";
input double   InpZoneLow             = 0.0;        // 0 = auto-anchor from lookback
input double   InpZoneHigh            = 0.0;        // 0 = auto-anchor from lookback
input int      InpLookbackBars        = 48;         // M5/H1 profile window
input double   InpMinVpPercentile     = 0.80;       // >= 0.80 heavy volume anchor
input double   InpMinDeltaZ           = 1.50;       // >= 1.50 buying delta z-score
input bool     InpRequireSinglePrints = true;       // TPO single-print mask
input int      InpSinglePrintMinBins  = 2;          // Filter isolated 1-tick noise
input double   InpZoneBufferPts       = 200.0;      // Entry/retest buffer (points)
input int      InpMaxZoneTouches      = 0;          // 0 = fresh untested zone

//--- Risk & Fail-Closed Gates
input double   InpRiskPercent         = 0.25;       // 0.25% - 0.50% per-trade risk
input double   InpMaxSpreadToSlRatio  = 0.15;       // <= 15% spread/SL cap (fail-closed)
input int      InpStopLossPoints      = 2000;       // SL distance in points (scale for BTC!)
input double   InpTakeProfitRR        = 2.0;        // TP multiple of SL
input int      InpMaxConsecLosses     = 3;          // Non-resetting loss halt
input int      InpMaxTradesPerSession = 1;          // Hard cap per broker/UTC day
input int      InpMaxStaleSeconds     = 30;         // Fail-closed tick staleness
input bool     InpRequireTesterMode   = true;       // Fail-closed: block orders outside Strategy Tester
input ulong    InpMagicNumber         = 20270101;
input bool     InpExportTraceJsonl    = true;       // Write JSONL to MQL5\Files
input string   InpTraceFileName       = "mql5_trace.jsonl";

CTrade trade;

int      g_consec_losses  = 0;
bool     g_halt_active    = false;
int      g_session_trades = 0;
datetime g_session_day    = 0;
datetime g_last_bar_time  = 0;
int      g_trace_handle   = INVALID_HANDLE;

//+------------------------------------------------------------------+
//| Helper: verify runtime is inside Strategy Tester (fail-closed)   |
//+------------------------------------------------------------------+
bool IsTesterExecutionAllowed()
{
   if(!InpRequireTesterMode)
      return true;
   return (MQLInfoInteger(MQL_TESTER) != 0);
}

//+------------------------------------------------------------------+
//| Helper: normalize timestamp to start of day (00:00:00)           |
//+------------------------------------------------------------------+
datetime DayAnchor(datetime t)
{
   return (datetime)(t - (t % 86400));
}

//+------------------------------------------------------------------+
//| Helper: reset session trade counter on day rollover              |
//+------------------------------------------------------------------+
void SyncSessionDay(datetime now_dt)
{
   datetime day = DayAnchor(now_dt);
   if(day != g_session_day)
   {
      g_session_day    = day;
      g_session_trades = 0;
   }
}

//+------------------------------------------------------------------+
//| Helper: compute causal Volume Profile percentile & Delta Z proxy |
//+------------------------------------------------------------------+
bool ComputeConfluence(double &vp_pct, double &delta_z, bool &has_single_prints,
                       double &zone_low, double &zone_high)
{
   int bars = Bars(_Symbol, _Period);
   if(bars < InpLookbackBars + 5)
      return false;

   MqlRates rates[];
   ArraySetAsSeries(rates, true);
   int copied = CopyRates(_Symbol, _Period, 1, InpLookbackBars, rates);
   if(copied < InpLookbackBars)
      return false;

   double vols[];
   double deltas[];
   ArrayResize(vols, copied);
   ArrayResize(deltas, copied);

   double sum_d = 0.0;
   double max_v = 0.0, min_v = DBL_MAX;
   double hi = rates[0].high, lo = rates[0].low;

   for(int i = 0; i < copied; i++)
   {
      double v = (double)rates[i].tick_volume;
      double range = MathMax(rates[i].high - rates[i].low, _Point);
      double body_ratio = (rates[i].close - rates[i].open) / range;
      double d = v * body_ratio;

      vols[i]   = v;
      deltas[i] = d;
      sum_d    += d;

      if(v > max_v) max_v = v;
      if(v < min_v) min_v = v;
      if(rates[i].high > hi) hi = rates[i].high;
      if(rates[i].low  < lo) lo = rates[i].low;
   }

   double last_v = vols[0];
   vp_pct = (max_v > min_v) ? (last_v - min_v) / (max_v - min_v) : 0.0;

   double mean_d = sum_d / copied;
   double var_d = 0.0;
   for(int i = 0; i < copied; i++)
   {
      double diff = deltas[i] - mean_d;
      var_d += diff * diff;
   }
   double std_d = MathSqrt(var_d / MathMax(copied - 1, 1));
   delta_z = (std_d > 1e-9) ? (deltas[0] - mean_d) / std_d : 0.0;

   // TPO single-print approximation: count consecutive fast-pass bars
   int streak = 0, max_streak = 0;
   for(int i = 1; i < copied; i++)
   {
      double range = MathMax(rates[i].high - rates[i].low, _Point);
      double body = MathAbs(rates[i].close - rates[i].open);
      if(body / range >= 0.70)
      {
         streak++;
         if(streak > max_streak) max_streak = streak;
      }
      else
      {
         streak = 0;
      }
   }
   has_single_prints = (max_streak >= InpSinglePrintMinBins);

   zone_low  = (InpZoneLow > 0.0)  ? InpZoneLow  : lo + (hi - lo) * 0.20;
   zone_high = (InpZoneHigh > 0.0) ? InpZoneHigh : lo + (hi - lo) * 0.35;
   return true;
}

//+------------------------------------------------------------------+
//| Helper: write one JSONL trace record compatible with Python diff |
//+------------------------------------------------------------------+
void ExportTrace(ulong ts_us, bool allowed, const string reason,
                 double vp_pct, double delta_z,
                 double spread_usd, double spread_pts, double spread_ratio)
{
   if(!InpExportTraceJsonl || g_trace_handle == INVALID_HANDLE)
      return;

   string line = StringFormat(
      "{\"ts_us\":%I64u,\"symbol\":\"%s\",\"zone_id\":\"%s\",\"allowed\":%s,"
      "\"reason\":\"%s\",\"halt_active\":%s,\"tester_mode\":%s,\"session_trades\":%d,"
      "\"delta_mode\":\"BAR_PROXY\",\"vp_pct\":%.4f,\"delta_z\":%.4f,"
      "\"spread_usd\":%.4f,\"spread_pts\":%.1f,\"spread_ratio\":%.4f}",
      ts_us,
      _Symbol,
      InpZoneId,
      allowed ? "true" : "false",
      reason,
      g_halt_active ? "true" : "false",
      (MQLInfoInteger(MQL_TESTER) != 0) ? "true" : "false",
      g_session_trades,
      vp_pct,
      delta_z,
      spread_usd,
      spread_pts,
      spread_ratio
   );
   FileWriteString(g_trace_handle, line + "\n");
   FileFlush(g_trace_handle);
}

//+------------------------------------------------------------------+
//| Count open positions for this EA & symbol                        |
//+------------------------------------------------------------------+
int CountOpenPositions()
{
   int total = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) == _Symbol &&
         (ulong)PositionGetInteger(POSITION_MAGIC) == InpMagicNumber)
         total++;
   }
   return total;
}

//+------------------------------------------------------------------+
//| Calculate risk-sized lot volume                                  |
//+------------------------------------------------------------------+
double CalcLotSize(double sl_points)
{
   double equity = AccountInfoDouble(ACCOUNT_EQUITY);
   double risk_money = equity * (InpRiskPercent / 100.0);
   double tick_val = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   double tick_sz  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   double sl_price = sl_points * _Point;

   if(tick_val <= 0.0 || tick_sz <= 0.0 || sl_price <= 0.0)
      return 0.0;

   double money_per_lot = (sl_price / tick_sz) * tick_val;
   double raw_lots = risk_money / money_per_lot;

   double min_lot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double max_lot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double step    = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);

   double lots = MathFloor(raw_lots / step) * step;
   lots = MathMax(min_lot, MathMin(max_lot, lots));
   return NormalizeDouble(lots, 2);
}

//+------------------------------------------------------------------+
//| Expert initialization                                            |
//+------------------------------------------------------------------+
int OnInit()
{
   trade.SetExpertMagicNumber(InpMagicNumber);
   g_session_day = DayAnchor(TimeCurrent());

   if(InpExportTraceJsonl)
   {
      int flags = FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_COMMON;
      g_trace_handle = FileOpen(InpTraceFileName, flags);
      if(g_trace_handle == INVALID_HANDLE)
         g_trace_handle = FileOpen(InpTraceFileName, FILE_WRITE | FILE_TXT | FILE_ANSI);
   }

   if(!IsTesterExecutionAllowed())
      Print("WARN: OrderFlowConfluence_EA initialized outside Strategy Tester; orders are blocked (NON_TESTER_BLOCKED).");

   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
//| Expert deinitialization                                          |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   if(g_trace_handle != INVALID_HANDLE)
   {
      FileClose(g_trace_handle);
      g_trace_handle = INVALID_HANDLE;
   }
}

//+------------------------------------------------------------------+
//| Track realized consecutive losses & session entry count          |
//+------------------------------------------------------------------+
void OnTradeTransaction(const MqlTradeTransaction &trans,
                          const MqlTradeRequest &request,
                          const MqlTradeResult &result)
{
   if(trans.type != TRADE_TRANSACTION_DEAL_ADD)
      return;

   ulong deal_ticket = trans.deal;
   if(deal_ticket == 0 || !HistoryDealSelect(deal_ticket))
      return;

   if(HistoryDealGetString(deal_ticket, DEAL_SYMBOL) != _Symbol)
      return;
   if((ulong)HistoryDealGetInteger(deal_ticket, DEAL_MAGIC) != InpMagicNumber)
      return;

   long entry = HistoryDealGetInteger(deal_ticket, DEAL_ENTRY);
   datetime deal_time = (datetime)HistoryDealGetInteger(deal_ticket, DEAL_TIME);

   if(entry == DEAL_ENTRY_IN || entry == DEAL_ENTRY_INOUT)
   {
      SyncSessionDay(deal_time);
      g_session_trades++;
   }

   if(entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_INOUT)
   {
      double profit = HistoryDealGetDouble(deal_ticket, DEAL_PROFIT)
                    + HistoryDealGetDouble(deal_ticket, DEAL_SWAP)
                    + HistoryDealGetDouble(deal_ticket, DEAL_COMMISSION);
      if(profit < 0.0)
      {
         g_consec_losses++;
         if(g_consec_losses >= InpMaxConsecLosses)
            g_halt_active = true;
      }
      else if(profit > 0.0)
      {
         g_consec_losses = 0;
      }
   }
}

//+------------------------------------------------------------------+
//| Expert tick function                                             |
//+------------------------------------------------------------------+
void OnTick()
{
   MqlTick tick;
   if(!SymbolInfoTick(_Symbol, tick))
   {
      ExportTrace((ulong)TimeCurrent() * 1000000ULL, false, "STALE_FEED", 0.0, 0.0, -1.0, -1.0, 1.0);
      return;
   }

   ulong ts_us = (ulong)tick.time_msc * 1000ULL;
   datetime now_dt = (datetime)(tick.time_msc / 1000);
   SyncSessionDay(now_dt);

   double spread_usd = tick.ask - tick.bid;
   double spread_pts = (_Point > 0.0) ? (spread_usd / _Point) : -1.0;
   double spread_ratio = (InpStopLossPoints > 0 && spread_pts >= 0.0)
                         ? (spread_pts / (double)InpStopLossPoints)
                         : 1.0;

   if((TimeCurrent() - now_dt) > InpMaxStaleSeconds)
   {
      ExportTrace(ts_us, false, "STALE_FEED", 0.0, 0.0, spread_usd, spread_pts, spread_ratio);
      return;
   }

   if(g_halt_active || g_consec_losses >= InpMaxConsecLosses)
   {
      g_halt_active = true;
      ExportTrace(ts_us, false, "LOSS_HALT", 0.0, 0.0, spread_usd, spread_pts, spread_ratio);
      return;
   }

   // Fail-closed 15% spread-to-SL cap (also blocks invalid/negative quotes)
   if(spread_usd < 0.0 || spread_pts < 0.0 || spread_ratio > InpMaxSpreadToSlRatio)
   {
      ExportTrace(ts_us, false, "SPREAD_CAP", 0.0, 0.0, spread_usd, spread_pts, spread_ratio);
      return;
   }

   if(InpMaxTradesPerSession > 0 && g_session_trades >= InpMaxTradesPerSession)
   {
      ExportTrace(ts_us, false, "SESSION_TRADE_CAP", 0.0, 0.0, spread_usd, spread_pts, spread_ratio);
      return;
   }

   datetime bar_time = iTime(_Symbol, _Period, 0);
   if(bar_time == g_last_bar_time)
      return;
   g_last_bar_time = bar_time;

   double vp_pct = 0.0, delta_z = 0.0, zone_low = 0.0, zone_high = 0.0;
   bool has_single_prints = false;
   if(!ComputeConfluence(vp_pct, delta_z, has_single_prints, zone_low, zone_high))
   {
      ExportTrace(ts_us, false, "INSUFFICIENT_BARS", 0.0, 0.0, spread_usd, spread_pts, spread_ratio);
      return;
   }

   bool confluence_ok = (vp_pct >= InpMinVpPercentile)
                     && (delta_z >= InpMinDeltaZ)
                     && (!InpRequireSinglePrints || has_single_prints);

   bool in_zone = (tick.ask <= zone_high + InpZoneBufferPts * _Point)
                 && (tick.bid >= zone_low  - InpZoneBufferPts * _Point);

   if(!confluence_ok || !in_zone)
   {
      ExportTrace(ts_us, false, "NO_CONFLUENCE", vp_pct, delta_z, spread_usd, spread_pts, spread_ratio);
      return;
   }

   if(CountOpenPositions() > 0)
   {
      ExportTrace(ts_us, false, "POSITION_OPEN", vp_pct, delta_z, spread_usd, spread_pts, spread_ratio);
      return;
   }

   // Fail-closed runtime guard: never transmit orders outside Strategy Tester
   if(!IsTesterExecutionAllowed())
   {
      ExportTrace(ts_us, false, "NON_TESTER_BLOCKED", vp_pct, delta_z, spread_usd, spread_pts, spread_ratio);
      return;
   }

   double lots = CalcLotSize((double)InpStopLossPoints);
   if(lots <= 0.0)
   {
      ExportTrace(ts_us, false, "INVALID_LOTS", vp_pct, delta_z, spread_usd, spread_pts, spread_ratio);
      return;
   }

   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double sl  = ask - InpStopLossPoints * _Point;
   double tp  = ask + (InpStopLossPoints * InpTakeProfitRR) * _Point;

   if(!IsTesterExecutionAllowed())
   {
      ExportTrace(ts_us, false, "NON_TESTER_BLOCKED", vp_pct, delta_z, spread_usd, spread_pts, spread_ratio);
      return;
   }

   if(trade.Buy(lots, _Symbol, ask, sl, tp, "OrderFlowConfluence_EA"))
      ExportTrace(ts_us, true, "PASS", vp_pct, delta_z, spread_usd, spread_pts, spread_ratio);
   else
      ExportTrace(ts_us, false, "ORDER_FAIL", vp_pct, delta_z, spread_usd, spread_pts, spread_ratio);
}
//+------------------------------------------------------------------+
