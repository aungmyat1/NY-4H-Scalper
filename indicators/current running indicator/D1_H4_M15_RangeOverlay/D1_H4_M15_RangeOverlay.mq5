#property strict
#property version   "1.00"
#property indicator_chart_window
#property indicator_buffers 0
#property indicator_plots   0
#property description "Visual-only D1 PDH/PDL, H4 range box, and M15 projection overlay (closed candles only)"

input string InpPrefixBase       = "RNG_";
input int    InpH4LookbackBars   = 6;            // Closed H4 bars used for range high/low
input int    InpM15LookbackBars  = 16;           // Closed M15 bars used for projection reference
input int    InpProjectionBars   = 24;           // Forward bars on current chart for M15 projection
input bool   InpShowD1           = true;
input bool   InpShowH4Box        = true;
input bool   InpShowMidline      = true;
input bool   InpShowM15Proj      = true;
input color  InpD1HighColor      = clrDodgerBlue;
input color  InpD1LowColor       = clrCrimson;
input color  InpH4BoxColor       = clrGold;
input color  InpMidColor         = clrSilver;
input color  InpM15ProjColor     = clrAqua;

string g_prefix = "";
datetime g_last_bar_time = 0;

string ObjName(const string tag)
{
   return g_prefix + tag;
}

void CleanupPrefixObjects()
{
   int total = ObjectsTotal(0, 0, -1);
   for(int i = total - 1; i >= 0; i--)
   {
      string name = ObjectName(0, i, 0, -1);
      if(StringFind(name, g_prefix) == 0)
         ObjectDelete(0, name);
   }
}

void UpsertHLine(const string tag, const double price, const color clr, const ENUM_LINE_STYLE style, const int width)
{
   string name = ObjName(tag);
   if(ObjectFind(0, name) < 0)
      ObjectCreate(0, name, OBJ_HLINE, 0, 0, price);
   ObjectSetDouble(0, name, OBJPROP_PRICE, price);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, name, OBJPROP_STYLE, style);
   ObjectSetInteger(0, name, OBJPROP_WIDTH, width);
   ObjectSetInteger(0, name, OBJPROP_BACK, true);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
}

void UpsertRect(const string tag, const datetime t1, const double p1, const datetime t2, const double p2, const color clr)
{
   string name = ObjName(tag);
   if(ObjectFind(0, name) < 0)
      ObjectCreate(0, name, OBJ_RECTANGLE, 0, t1, p1, t2, p2);
   ObjectSetInteger(0, name, OBJPROP_TIME, 0, t1);
   ObjectSetDouble(0, name, OBJPROP_PRICE, 0, p1);
   ObjectSetInteger(0, name, OBJPROP_TIME, 1, t2);
   ObjectSetDouble(0, name, OBJPROP_PRICE, 1, p2);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, name, OBJPROP_STYLE, STYLE_SOLID);
   ObjectSetInteger(0, name, OBJPROP_WIDTH, 1);
   ObjectSetInteger(0, name, OBJPROP_FILL, false);
   ObjectSetInteger(0, name, OBJPROP_BACK, true);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
}

void UpsertTrend(const string tag, const datetime t1, const double p1, const datetime t2, const double p2,
                 const color clr, const ENUM_LINE_STYLE style, const int width)
{
   string name = ObjName(tag);
   if(ObjectFind(0, name) < 0)
      ObjectCreate(0, name, OBJ_TREND, 0, t1, p1, t2, p2);
   ObjectSetInteger(0, name, OBJPROP_TIME, 0, t1);
   ObjectSetDouble(0, name, OBJPROP_PRICE, 0, p1);
   ObjectSetInteger(0, name, OBJPROP_TIME, 1, t2);
   ObjectSetDouble(0, name, OBJPROP_PRICE, 1, p2);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, name, OBJPROP_STYLE, style);
   ObjectSetInteger(0, name, OBJPROP_WIDTH, width);
   ObjectSetInteger(0, name, OBJPROP_RAY_RIGHT, false);
   ObjectSetInteger(0, name, OBJPROP_BACK, true);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
}

bool ComputeClosedRange(const string sym, const ENUM_TIMEFRAMES tf, const int start_shift, const int count,
                        double &out_hi, double &out_lo, datetime &out_t_start, datetime &out_t_end)
{
   if(count <= 0) return false;
   MqlRates rates[];
   ArraySetAsSeries(rates, true);
   int copied = CopyRates(sym, tf, start_shift, count, rates);
   if(copied <= 0) return false;

   out_hi = rates[0].high;
   out_lo = rates[0].low;
   out_t_end = rates[0].time;
   out_t_start = rates[copied - 1].time;

   for(int i = 1; i < copied; i++)
   {
      if(rates[i].high > out_hi) out_hi = rates[i].high;
      if(rates[i].low  < out_lo) out_lo = rates[i].low;
   }
   return (out_hi > out_lo);
}

void RedrawOverlay()
{
   string sym = _Symbol;
   datetime chart_times[];
   ArraySetAsSeries(chart_times, true);
   if(CopyTime(sym, _Period, 0, 2, chart_times) < 2) return;

   datetime closed_bar_time = chart_times[1];
   int period_sec = PeriodSeconds(_Period);
   datetime proj_end = closed_bar_time + (datetime)(MathMax(1, InpProjectionBars) * period_sec);

   // 1. D1 Previous Day High / Low (closed D1 bar at shift 1)
   if(InpShowD1)
   {
      MqlRates d1[];
      ArraySetAsSeries(d1, true);
      if(CopyRates(sym, PERIOD_D1, 1, 1, d1) == 1)
      {
         UpsertHLine("D1_PDH", d1[0].high, InpD1HighColor, STYLE_DASH, 1);
         UpsertHLine("D1_PDL", d1[0].low,  InpD1LowColor,  STYLE_DASH, 1);
      }
   }

   // 2. H4 Range Box & EQ Midline (closed H4 bars starting at shift 1)
   double h4_hi = 0.0, h4_lo = 0.0;
   datetime h4_t1 = 0, h4_t2 = 0;
   bool has_h4 = ComputeClosedRange(sym, PERIOD_H4, 1, MathMax(1, InpH4LookbackBars), h4_hi, h4_lo, h4_t1, h4_t2);
   if(has_h4 && InpShowH4Box)
   {
      datetime box_end = MathMax(h4_t2 + PeriodSeconds(PERIOD_H4), closed_bar_time);
      UpsertRect("H4_BOX", h4_t1, h4_hi, box_end, h4_lo, InpH4BoxColor);
      if(InpShowMidline)
      {
         double mid = 0.5 * (h4_hi + h4_lo);
         UpsertTrend("H4_EQ", h4_t1, mid, proj_end, mid, InpMidColor, STYLE_DOT, 1);
      }
   }

   // 3. M15 Range Projection Lines (closed M15 bars starting at shift 1)
   double m15_hi = 0.0, m15_lo = 0.0;
   datetime m15_t1 = 0, m15_t2 = 0;
   if(InpShowM15Proj && ComputeClosedRange(sym, PERIOD_M15, 1, MathMax(1, InpM15LookbackBars), m15_hi, m15_lo, m15_t1, m15_t2))
   {
      UpsertTrend("M15_PROJ_HI", closed_bar_time, m15_hi, proj_end, m15_hi, InpM15ProjColor, STYLE_SOLID, 1);
      UpsertTrend("M15_PROJ_LO", closed_bar_time, m15_lo, proj_end, m15_lo, InpM15ProjColor, STYLE_SOLID, 1);
   }
}

int OnInit()
{
   g_prefix = InpPrefixBase + _Symbol + "_";
   g_last_bar_time = 0;
   RedrawOverlay();
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   CleanupPrefixObjects();
}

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
   if(rates_total < 2) return rates_total;

   datetime latest_closed = (ArrayGetAsSeries(time)) ? time[1] : time[rates_total - 2];
   if(prev_calculated == 0 || latest_closed != g_last_bar_time)
   {
      g_last_bar_time = latest_closed;
      RedrawOverlay();
   }
   return rates_total;
}

