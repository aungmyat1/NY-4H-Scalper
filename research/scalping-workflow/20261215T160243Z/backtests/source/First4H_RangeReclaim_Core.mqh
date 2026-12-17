#property strict

#include <Trade\Trade.mqh>

enum ENUM_F4H_BREAKOUT_STATE
{
   F4H_STATE_NONE = 0,
   F4H_STATE_ARMED_UPPER_BREAK, // M5 high > range_high; waiting for a later strictly interior close
   F4H_STATE_ARMED_LOWER_BREAK  // M5 low < range_low;  waiting for a later strictly interior close
};

struct SFirst4HRange
{
   datetime           ny_day_start;
   datetime           range_start_server;
   datetime           range_end_server;
   double             high;
   double             low;
   bool               locked;
   int                daily_fills;
   double             daily_realized_usd;
   bool               winner_halt_active;
   bool               equity_halt_active;
   ENUM_F4H_BREAKOUT_STATE state;
   double             breakout_extreme_price; // High of upper breakout sequence / Low of lower breakout sequence
   datetime           last_evaluated_m5_bar;
};

// Converts server time to target New York offset (e.g., -5 EST, -4 EDT, -7 in winter diagnostic runs)
datetime F4H_ServerToNY(const datetime server_time, const int ny_utc_offset_hours)
{
   return server_time + ny_utc_offset_hours * 3600;
}

datetime F4H_NYDayAnchor(const datetime ny_time)
{
   MqlDateTime dt;
   TimeToStruct(ny_time, dt);
   dt.hour = 0;
   dt.min  = 0;
   dt.sec  = 0;
   return StructToTime(dt);
}

int F4H_NYHourOfDay(const datetime ny_time)
{
   MqlDateTime dt;
   TimeToStruct(ny_time, dt);
   return dt.hour;
}

bool F4H_IsWeekendNY(const datetime ny_time)
{
   MqlDateTime dt;
   TimeToStruct(ny_time, dt);
   return (dt.day_of_week == 0 || dt.day_of_week == 6);
}

void F4H_ResetDayState(SFirst4HRange &ctx, const datetime ny_day_anchor, const datetime server_time, const int ny_utc_offset_hours)
{
   ZeroMemory(ctx);
   ctx.ny_day_start = ny_day_anchor;

   // First 4-hour candle of the NY day: 00:00 NY -> 04:00 NY
   datetime ny_range_start = ny_day_anchor;
   datetime ny_range_end   = ny_day_anchor + 4 * 3600;
   ctx.range_start_server  = ny_range_start - ny_utc_offset_hours * 3600;
   ctx.range_end_server    = ny_range_end   - ny_utc_offset_hours * 3600;
   ctx.high                = 0.0;
   ctx.low                 = 0.0;
   ctx.locked              = false;
   ctx.state               = F4H_STATE_NONE;
   ctx.breakout_extreme_price = 0.0;
   ctx.last_evaluated_m5_bar  = 0;
   ctx.daily_fills         = 0;
   ctx.daily_realized_usd  = 0.0;
   ctx.winner_halt_active  = false;
   ctx.equity_halt_active  = false;
}

bool F4H_TryLockFirst4HRange(const string symbol, SFirst4HRange &ctx)
{
   if(ctx.locked)
      return true;

   // Use completed H1 bars (shift >= 1) to build [00:00 NY, 04:00 NY) once 04:00 NY bar has closed
   MqlRates h1_rates[];
   ArraySetAsSeries(h1_rates, true);
   int copied = CopyRates(symbol, PERIOD_H1, 1, 24, h1_rates);
   if(copied <= 0)
      return false;

   double hi = -DBL_MAX;
   double lo = DBL_MAX;
   int bars_found = 0;

   for(int i = 0; i < copied; i++)
   {
      // Completed H1 bar covers [h1_rates[i].time, h1_rates[i].time + 3600)
      datetime bar_open_srv = h1_rates[i].time;
      if(bar_open_srv >= ctx.range_start_server && bar_open_srv < ctx.range_end_server)
      {
         if(h1_rates[i].high > hi) hi = h1_rates[i].high;
         if(h1_rates[i].low  < lo) lo = h1_rates[i].low;
         bars_found++;
      }
   }

   if(bars_found == 4 && hi > lo && lo > 0.0)
   {
      ctx.high   = hi;
      ctx.low    = lo;
      ctx.locked = true;
      return true;
   }

   return false;
}

double F4H_NormalizeVolume(const string symbol, const double raw_volume)
{
   double vol_min  = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MIN);
   double vol_max  = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MAX);
   double vol_step = SymbolInfoDouble(symbol, SYMBOL_VOLUME_STEP);
   if(vol_step <= 0.0)
      vol_step = 0.01;

   double steps = MathFloor((raw_volume + 1e-12) / vol_step);
   double norm  = steps * vol_step;
   if(norm > vol_max)
      norm = vol_max;
   return NormalizeDouble(norm, 8);
}

// Calculates position volume for target risk_usd; returns <= 0 if even min-lot risk exceeds max_min_lot_risk_usd
bool F4H_CalcRiskVolume(
   const string symbol,
   const ENUM_ORDER_TYPE order_type,
   const double entry_price,
   const double stop_price,
   const double risk_budget_usd,
   const double max_min_lot_risk_usd,
   double &out_volume,
   double &out_min_lot_risk_usd
)
{
   out_volume = 0.0;
   out_min_lot_risk_usd = 0.0;

   double dist = MathAbs(entry_price - stop_price);
   double point = SymbolInfoDouble(symbol, SYMBOL_POINT);
   if(dist <= 0.0 || point <= 0.0 || risk_budget_usd <= 0.0)
      return false;

   double vol_min = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MIN);
   if(vol_min <= 0.0)
      vol_min = 0.01;

   double min_profit = 0.0;
   if(!OrderCalcProfit(order_type, symbol, vol_min, entry_price, stop_price, min_profit))
      return false;

   double min_loss_usd = MathAbs(min_profit);
   out_min_lot_risk_usd = min_loss_usd;

   if(min_loss_usd <= 0.0)
      return false;

   if(min_loss_usd > max_min_lot_risk_usd)
      return false;

   if(risk_budget_usd < min_loss_usd)
      return false;

   double raw_lots = vol_min * (risk_budget_usd / min_loss_usd);
   double norm_lots = F4H_NormalizeVolume(symbol, raw_lots);
   if(norm_lots < vol_min)
      return false;

   out_volume = norm_lots;
   return true;
}

bool F4H_HasOpenPositionForMagic(const string symbol, const ulong magic)
{
   int total = PositionsTotal();
   for(int i = total - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0)
         continue;
      if(PositionGetString(POSITION_SYMBOL) == symbol &&
         (ulong)PositionGetInteger(POSITION_MAGIC) == magic)
      {
         return true;
      }
   }
   return false;
}

bool F4H_ClosePositionsForMagic(CTrade &trade, const string symbol, const ulong magic)
{
   bool all_ok = true;
   int total = PositionsTotal();
   for(int i = total - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0)
         continue;
      if(PositionGetString(POSITION_SYMBOL) == symbol &&
         (ulong)PositionGetInteger(POSITION_MAGIC) == magic)
      {
         if(!trade.PositionClose(ticket))
            all_ok = false;
      }
   }
   return all_ok;
}

// Shared strict confirmation and final tick-aligned protective stop.
bool F4H_StrictInside(double close,double low,double high)
{
 return MathIsValidNumber(close) && MathIsValidNumber(low) && MathIsValidNumber(high) && low<high && close>low && close<high;
}
double F4H_ProtectiveStop(int direction,double extreme,double optional_buffer,double tick,int digits)
{
 if((direction!=1 && direction!=-1) || !MathIsValidNumber(extreme) || !MathIsValidNumber(optional_buffer) || !MathIsValidNumber(tick) || extreme<=0 || optional_buffer<0 || tick<=0) return 0;
 double distance=MathMax(tick,optional_buffer);
 double raw=extreme-direction*distance;
 return NormalizeDouble((direction>0 ? MathFloor(raw/tick+1e-9) : MathCeil(raw/tick-1e-9))*tick,digits);
}

int F4H_WickBreakDirection(double high,double low,double range_high,double range_low)
{
 if(!MathIsValidNumber(high)||!MathIsValidNumber(low)||!MathIsValidNumber(range_high)||!MathIsValidNumber(range_low)||low>high||range_low>=range_high) return 0;
 bool upper=high>range_high,lower=low<range_low;
 if(upper&&lower) return 2;
 return upper?1:lower?-1:0;
}
