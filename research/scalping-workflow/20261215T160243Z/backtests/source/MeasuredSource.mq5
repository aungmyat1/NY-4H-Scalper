#property copyright "Research / Diagnostic Build"
#property version   "1.02"
#property strict

#include <Trade\Trade.mqh>
#include "First4H_RangeReclaim_Core.mqh"

input group "=== Session & 4H Range ==="
input int      InpNyUtcOffsetHours     = -7;      // Server-to-NY offset in hours (match tester/broker)
input int      InpEntryStartHourNY     = 4;       // Earliest NY hour for entries (04:00)
input int      InpEntryEndHourNY       = 16;      // Cutoff NY hour (16:00 closes open positions & halts entries)
input bool     InpSkipWeekendsNY       = true;    // Block Sat/Sun NY sessions
input int      InpMaxReclaimBars       = 0;       // 0 = unlimited same-day bars after breakout close; >0 = max bars to reclaim

input group "=== Entry, Stop & Target ==="
input double   InpRewardToRisk         = 2.0;     // Take profit multiple of stop distance (2.0R per video)
input bool     InpUseStopBuffer        = false;   // Optional buffer beyond breakout extreme
input double   InpAtrBufferMult        = 0.30;    // ATR multiplier when InpUseStopBuffer = true
input int      InpAtrPeriod            = 14;      // M5 ATR period
input bool     InpAddSpreadToStop      = false;   // Optional current spread buffer when InpUseStopBuffer = true
input double   InpMaxSpreadToSlPct     = 15.0;    // Max allowed (spread / stop_distance) * 100; 0 disables

input group "=== Risk & Daily Limits ==="
input double   InpRiskPctEquity        = 0.25;    // Planned risk % of current account equity
input double   InpMaxMinLotRiskUsd     = 35.0;    // Reject trade if 0.01-lot SL risk exceeds this USD cap
input int      InpMaxFillsPerDay       = 3;       // Max fills per NY day (0 = unlimited)
input bool     InpHaltOnDailyWinner    = false;   // Optional daily winner halt
input double   InpDailyWinnerUsd       = 40.0;    // Daily net profit threshold for winner halt
input bool     InpHaltOnEquityLossPct  = true;    // Halt new entries if equity drops InpEquityLossPct
input double   InpEquityLossPct        = 2.0;     // Equity drawdown % halt from initial balance
input ulong    InpMagicNumber          = 20261215;
input ulong    InpDeviationPoints      = 20;

CTrade        g_trade;
SFirst4HRange g_ctx;
int           g_atr_handle = INVALID_HANDLE;
double        g_initial_balance = 0.0;
int           g_bars_since_break = 0;

int OnInit()
{
   g_trade.SetExpertMagicNumber(InpMagicNumber);
   g_trade.SetDeviationInPoints(InpDeviationPoints);

   g_initial_balance = AccountInfoDouble(ACCOUNT_BALANCE);
   if(g_initial_balance <= 0.0)
      g_initial_balance = AccountInfoDouble(ACCOUNT_EQUITY);

   g_atr_handle = iATR(_Symbol, PERIOD_M5, InpAtrPeriod);
   if(g_atr_handle == INVALID_HANDLE)
   {
      Print("Failed to create M5 ATR handle. Error=", GetLastError());
      return INIT_FAILED;
   }

   datetime now_srv = TimeCurrent();
   datetime now_ny  = F4H_ServerToNY(now_srv, InpNyUtcOffsetHours);
   F4H_ResetDayState(g_ctx, F4H_NYDayAnchor(now_ny), now_srv, InpNyUtcOffsetHours);
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   if(g_atr_handle != INVALID_HANDLE)
      IndicatorRelease(g_atr_handle);
}

double GetClosedM5Atr(const int shift)
{
   double buf[];
   ArraySetAsSeries(buf, true);
   if(CopyBuffer(g_atr_handle, 0, shift, 1, buf) != 1)
      return 0.0;
   return buf[0];
}

void OnTick()
{
   datetime now_srv = TimeCurrent();
   datetime now_ny  = F4H_ServerToNY(now_srv, InpNyUtcOffsetHours);
   datetime ny_day  = F4H_NYDayAnchor(now_ny);
   int ny_hour      = F4H_NYHourOfDay(now_ny);

   if(ny_day != g_ctx.ny_day_start)
   {
      F4H_ResetDayState(g_ctx, ny_day, now_srv, InpNyUtcOffsetHours);
      g_bars_since_break = 0;
   }

   // Session cutoff: close open positions for this EA at InpEntryEndHourNY (16:00 NY)
   if(ny_hour >= InpEntryEndHourNY)
   {
      if(F4H_HasOpenPositionForMagic(_Symbol, InpMagicNumber))
         F4H_ClosePositionsForMagic(g_trade, _Symbol, InpMagicNumber);
      return;
   }

   if(InpSkipWeekendsNY && F4H_IsWeekendNY(now_ny))
      return;

   if(InpHaltOnEquityLossPct && g_initial_balance > 0.0)
   {
      double eq = AccountInfoDouble(ACCOUNT_EQUITY);
      double dd_pct = ((g_initial_balance - eq) / g_initial_balance) * 100.0;
      if(dd_pct >= InpEquityLossPct)
         g_ctx.equity_halt_active = true;
   }

   if(g_ctx.equity_halt_active)
      return;

   if(!F4H_TryLockFirst4HRange(_Symbol, g_ctx))
      return;

   // Evaluate strictly on newly completed M5 bars (shift = 1 is latest closed bar)
   datetime last_closed_m5_time = iTime(_Symbol, PERIOD_M5, 1);
   if(last_closed_m5_time == 0 || last_closed_m5_time == g_ctx.last_evaluated_m5_bar)
      return;
   g_ctx.last_evaluated_m5_bar = last_closed_m5_time;

   MqlRates closed_bar[];
   ArraySetAsSeries(closed_bar, true);
   if(CopyRates(_Symbol, PERIOD_M5, 1, 1, closed_bar) != 1)
      return;

   double c_open  = closed_bar[0].open;
   double c_high  = closed_bar[0].high;
   double c_low   = closed_bar[0].low;
   double c_close = closed_bar[0].close;

   bool reclaim_sell_signal = false;
   bool reclaim_buy_signal  = false;
   double extreme_ref       = 0.0;

   // Wick-inclusive breakout/re-entry. A close outside is NOT required.
   // OHLC cannot establish which side was swept first when both boundaries cross.
   int wick_side=F4H_WickBreakDirection(c_high,c_low,g_ctx.high,g_ctx.low);
   bool upper_sweep = wick_side==1 || wick_side==2;
   bool lower_sweep = wick_side==-1 || wick_side==2;
   if(upper_sweep && lower_sweep)
   {
      g_ctx.state=F4H_STATE_NONE;
      g_bars_since_break=0;
      return;
   }
   if(g_ctx.state==F4H_STATE_NONE)
   {
      if(upper_sweep){g_ctx.state=F4H_STATE_ARMED_UPPER_BREAK;g_ctx.breakout_extreme_price=c_high;g_bars_since_break=0;}
      else if(lower_sweep){g_ctx.state=F4H_STATE_ARMED_LOWER_BREAK;g_ctx.breakout_extreme_price=c_low;g_bars_since_break=0;}
   }
   else g_bars_since_break++;
   if(g_ctx.state==F4H_STATE_ARMED_UPPER_BREAK) g_ctx.breakout_extreme_price=MathMax(g_ctx.breakout_extreme_price,c_high);
   if(g_ctx.state==F4H_STATE_ARMED_LOWER_BREAK) g_ctx.breakout_extreme_price=MathMin(g_ctx.breakout_extreme_price,c_low);
   if(InpMaxReclaimBars>0 && g_bars_since_break>InpMaxReclaimBars)
   {g_ctx.state=F4H_STATE_NONE;g_bars_since_break=0;}
   else if(F4H_StrictInside(c_close,g_ctx.low,g_ctx.high))
   {
      reclaim_sell_signal=g_ctx.state==F4H_STATE_ARMED_UPPER_BREAK;
      reclaim_buy_signal=g_ctx.state==F4H_STATE_ARMED_LOWER_BREAK;
      extreme_ref=g_ctx.breakout_extreme_price;
      if(reclaim_sell_signal||reclaim_buy_signal){g_ctx.state=F4H_STATE_NONE;g_bars_since_break=0;}
   }

   if(!reclaim_sell_signal && !reclaim_buy_signal)
      return;

   RStage("CONFIRM",reclaim_buy_signal?1:-1,0,0,0);
   // Entry window gate: [InpEntryStartHourNY, InpEntryEndHourNY)
   if(ny_hour < InpEntryStartHourNY || ny_hour >= InpEntryEndHourNY)
      return;

   if(InpMaxFillsPerDay > 0 && g_ctx.daily_fills >= InpMaxFillsPerDay)
      return;

   if(g_ctx.winner_halt_active)
      return;

   if(F4H_HasOpenPositionForMagic(_Symbol, InpMagicNumber))
      return;

   MqlTick tick;
   if(!SymbolInfoTick(_Symbol, tick))
      return;

   double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   int digits   = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   if(point <= 0.0)
      return;

   double trade_tick = SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE);
   if(trade_tick<=0) return;
   double spread_price = MathMax(0.0, tick.ask - tick.bid);
   double buffer_price = 0.0;
   if(InpUseStopBuffer)
   {
      double atr = GetClosedM5Atr(1);
      buffer_price += InpAtrBufferMult * atr;
      if(InpAddSpreadToStop)
         buffer_price += spread_price;
   }

   double entry_price = 0.0;
   double sl_price    = 0.0;
   double tp_price    = 0.0;
   ENUM_ORDER_TYPE ord_type = ORDER_TYPE_BUY;

   if(reclaim_buy_signal)
   {
      ord_type    = ORDER_TYPE_BUY;
      entry_price = tick.ask;
      sl_price    = F4H_ProtectiveStop(+1,extreme_ref,buffer_price,trade_tick,digits);
      if(sl_price<=0 || sl_price>=extreme_ref) return;
      double sl_dist = entry_price - sl_price;
      if(sl_dist <= 0.0)
         return;
      tp_price = entry_price + InpRewardToRisk * sl_dist;
   }
   else
   {
      ord_type    = ORDER_TYPE_SELL;
      entry_price = tick.bid;
      sl_price    = F4H_ProtectiveStop(-1,extreme_ref,buffer_price,trade_tick,digits);
      if(sl_price<=extreme_ref) return;
      double sl_dist = sl_price - entry_price;
      if(sl_dist <= 0.0)
         return;
      tp_price = entry_price - InpRewardToRisk * sl_dist;
   }

   double stop_dist = MathAbs(entry_price - sl_price);
   if(InpMaxSpreadToSlPct > 0.0 && stop_dist > 0.0)
   {
      double spread_pct = (spread_price / stop_dist) * 100.0;
      if(spread_pct > InpMaxSpreadToSlPct)
         return;
   }

   double equity = AccountInfoDouble(ACCOUNT_EQUITY);
   double risk_budget = equity * (InpRiskPctEquity / 100.0);
   double volume = 0.0;
   double min_lot_risk = 0.0;

   if(!F4H_CalcRiskVolume(_Symbol, ord_type, entry_price, sl_price, risk_budget, InpMaxMinLotRiskUsd, volume, min_lot_risk))
      return;

   entry_price = NormalizeDouble(entry_price, digits);
   sl_price    = NormalizeDouble(sl_price, digits);
   tp_price    = NormalizeDouble(tp_price, digits);

   // Verify final normalized prices/volume after mandatory tick protection.
   double modeled_loss=0;
   if(!OrderCalcProfit(ord_type,_Symbol,volume,entry_price,sl_price,modeled_loss) || modeled_loss>=0 || -modeled_loss>risk_budget+1e-8)
      return;
   RStage("REQUEST",ord_type==ORDER_TYPE_BUY?1:-1,sl_price,tp_price,volume);
   bool sent = false;
   if(ord_type == ORDER_TYPE_BUY)
      sent = g_trade.Buy(volume, _Symbol, entry_price, sl_price, tp_price, "F4H_Reclaim_BUY");
   else
      sent = g_trade.Sell(volume, _Symbol, entry_price, sl_price, tp_price, "F4H_Reclaim_SELL");

   RStage("RESULT",ord_type==ORDER_TYPE_BUY?1:-1,sl_price,tp_price,volume);
   if(sent && (g_trade.ResultRetcode() == TRADE_RETCODE_DONE || g_trade.ResultRetcode() == TRADE_RETCODE_PLACED))
   {
      g_ctx.daily_fills++;
   }
}

void OnTradeTransaction(const MqlTradeTransaction &trans, const MqlTradeRequest &request, const MqlTradeResult &result)
{
   if(trans.type != TRADE_TRANSACTION_DEAL_ADD)
      return;

   ulong deal_ticket = trans.deal;
   if(deal_ticket == 0)
      return;

   if(!HistoryDealSelect(deal_ticket))
      return;

   if(HistoryDealGetString(deal_ticket, DEAL_SYMBOL) != _Symbol)
      return;

   if((ulong)HistoryDealGetInteger(deal_ticket, DEAL_MAGIC) != InpMagicNumber)
      return;

   long entry_type = HistoryDealGetInteger(deal_ticket, DEAL_ENTRY);
   if(entry_type == DEAL_ENTRY_OUT || entry_type == DEAL_ENTRY_OUT_BY)
   {
      double deal_profit = HistoryDealGetDouble(deal_ticket, DEAL_PROFIT)
                         + HistoryDealGetDouble(deal_ticket, DEAL_SWAP)
                         + HistoryDealGetDouble(deal_ticket, DEAL_COMMISSION);
      g_ctx.daily_realized_usd += deal_profit;

      if(InpHaltOnDailyWinner && g_ctx.daily_realized_usd >= InpDailyWinnerUsd)
         g_ctx.winner_halt_active = true;
   }
}
