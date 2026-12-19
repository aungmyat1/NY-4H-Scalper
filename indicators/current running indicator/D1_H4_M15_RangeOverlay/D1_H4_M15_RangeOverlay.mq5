#property strict
#property version   "2.00"
#property indicator_chart_window
#property indicator_buffers 0
#property indicator_plots   0
#property description "Automatic two higher timeframe opening ranges; closed candles, previous D1"

input string InpPrefixBase = "RNG_";
input bool InpShowFirst = true;          // First higher timeframe
input bool InpShowSecond = true;         // Second higher timeframe
input bool InpShowBox = true;
input bool InpShowMidline = true;
input bool InpShowLabels = true;
input int InpProjectionBars = 24;
input color InpFirstColor = clrAqua;
input color InpSecondColor = clrGold;
input color InpMidColor = clrSilver;

string g_prefix;
ENUM_TIMEFRAMES g_first, g_second;
bool g_has_first = false, g_has_second = false;

string ObjName(const string tag) { return g_prefix + tag; }
void CleanupPrefixObjects() { ObjectsDeleteAll(0, g_prefix, 0, -1); }

string TfName(const ENUM_TIMEFRAMES tf)
{
   string name = EnumToString(tf);
   StringReplace(name, "PERIOD_", "");
   return name;
}

// Deliberate trading-timeframe ladder: M15 -> H1 -> H4 -> D1.
void SelectHigherTimeframes()
{
   g_has_first = false; g_has_second = false;
   ENUM_TIMEFRAMES ladder[] = {PERIOD_M1, PERIOD_M5, PERIOD_M15,
                              PERIOD_H1, PERIOD_H4, PERIOD_D1,
                              PERIOD_W1, PERIOD_MN1};
   for(int i = 0; i < ArraySize(ladder); i++)
   {
      if(PeriodSeconds(ladder[i]) <= PeriodSeconds(_Period)) continue;
      if(!g_has_first) { g_first = ladder[i]; g_has_first = true; }
      else { g_second = ladder[i]; g_has_second = true; break; }
   }
}

void DeleteSlot(const string slot)
{
   ObjectsDeleteAll(0, ObjName(slot + "_"), 0, -1);
}

void SetLabel(const string tag, const datetime at, const double price,
              const string caption, const color clr)
{
   string name = ObjName(tag);
   if(ObjectFind(0, name) < 0) ObjectCreate(0, name, OBJ_TEXT, 0, at, price);
   ObjectMove(0, name, 0, at, price);
   ObjectSetString(0, name, OBJPROP_TEXT, caption);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, 9);
   ObjectSetInteger(0, name, OBJPROP_ANCHOR, ANCHOR_LEFT_LOWER);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
}

void SetStatus(const string caption)
{
   string name = ObjName("STATUS");
   if(ObjectFind(0, name) < 0) ObjectCreate(0, name, OBJ_LABEL, 0, 0, 0);
   ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, 12);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, 35);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clrSilver);
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, 9);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
   ObjectSetString(0, name, OBJPROP_TEXT, caption);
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

// Intraday requires a candle starting exactly at the broker D1 open.
// Never replace a missing opening candle with a later candle or yesterday.
bool OpeningRange(const ENUM_TIMEFRAMES tf, const datetime day,
                  MqlRates &bar, string &state)
{
   MqlRates rates[];
   if(PeriodSeconds(tf) >= PeriodSeconds(PERIOD_D1))
   {
      // D1 uses yesterday; W1/MN1 use the previous completed period.
      if(CopyRates(_Symbol, tf, 1, 1, rates) != 1)
      { state = "loading previous candle"; return false; }
      bar = rates[0];
      state = "previous closed";
      return true;
   }
   if(CopyRates(_Symbol, tf, day, day, rates) != 1 || rates[0].time != day)
   { state = "opening candle unavailable/loading"; return false; }
   datetime current_open = iTime(_Symbol, tf, 0);
   if(current_open <= day || TimeCurrent() < day + PeriodSeconds(tf))
   { state = "waiting for opening close"; return false; }
   bar = rates[0];
   state = "today opening closed";
   return true;
}

string DrawSlot(const string slot, const ENUM_TIMEFRAMES tf,
                const bool enabled, const color clr,
                const datetime day, const datetime right)
{
   string tfname = TfName(tf);
   if(!enabled) { DeleteSlot(slot); return tfname + " hidden"; }
   MqlRates bar;
   string state;
   if(!OpeningRange(tf, day, bar, state))
   { DeleteSlot(slot); return tfname + ": " + state; }

   // Extend levels across today, but box only the source candle.
   datetime left = day;
   if(InpShowBox)
   {
      datetime boxleft = bar.time;
      datetime boxright = day;
      if(PeriodSeconds(tf) < PeriodSeconds(PERIOD_D1))
         boxright = bar.time + PeriodSeconds(tf);
      if(boxright > boxleft)
         UpsertRect(slot + "_BOX", boxleft, bar.high, boxright, bar.low, clr);
   }
   UpsertTrend(slot + "_HI", left, bar.high, right, bar.high, clr, STYLE_SOLID, 1);
   UpsertTrend(slot + "_LO", left, bar.low, right, bar.low, clr, STYLE_SOLID, 1);
   if(InpShowMidline)
   {
      double mid = (bar.high + bar.low) * 0.5;
      UpsertTrend(slot + "_EQ", left, mid, right, mid, InpMidColor, STYLE_DOT, 1);
   }
   if(InpShowLabels)
   {
      string source = PeriodSeconds(tf) >= PeriodSeconds(PERIOD_D1) ? " prev" : " open";
      SetLabel(slot + "_HI_TEXT", right, bar.high,
               tfname + source + " HIGH " + DoubleToString(bar.high, _Digits), clr);
      SetLabel(slot + "_LO_TEXT", right, bar.low,
               tfname + source + " LOW " + DoubleToString(bar.low, _Digits), clr);
   }
   return tfname + ": " + state;
}

void RedrawOverlay()
{
   datetime day = iTime(_Symbol, PERIOD_D1, 0);
   datetime chart_open = iTime(_Symbol, _Period, 0);
   if(day == 0 || chart_open == 0)
   {
      DeleteSlot("FIRST"); DeleteSlot("SECOND");
      SetStatus("Opening ranges: loading daily/chart history");
      return;
   }
   datetime right = chart_open + (datetime)((long)InpProjectionBars * PeriodSeconds(_Period));
   string state = "Opening ranges | broker day " + TimeToString(day, TIME_DATE);
   if(g_has_first) state += " | " + DrawSlot("FIRST", g_first, InpShowFirst, InpFirstColor, day, right);
   if(g_has_second) state += " | " + DrawSlot("SECOND", g_second, InpShowSecond, InpSecondColor, day, right);
   if(!g_has_first) state += " | no higher timeframe available";
   SetStatus(state);
   ChartRedraw();
}

int OnInit()
{
   if(InpProjectionBars < 1 || StringLen(InpPrefixBase) > 20)
      return INIT_PARAMETERS_INCORRECT;
   // Per-instance namespace prevents one instance removing another's objects.
   g_prefix = InpPrefixBase + IntegerToString((long)ChartID()) + "_" +
              IntegerToString((long)(GetTickCount64() % 1000000)) + "_";
   while(ObjectFind(0, ObjName("STATUS")) >= 0)
      g_prefix = InpPrefixBase + IntegerToString((long)ChartID()) + "_" +
                 IntegerToString((long)(GetMicrosecondCount() % 1000000)) + "_";
   SelectHigherTimeframes();
   IndicatorSetString(INDICATOR_SHORTNAME, "Opening Ranges 2.00");
   if(!EventSetTimer(2)) return INIT_FAILED;
   RedrawOverlay();
   return INIT_SUCCEEDED;
}

void OnTimer() { RedrawOverlay(); }
void OnDeinit(const int reason) { EventKillTimer(); CleanupPrefixObjects(); ChartRedraw(); }

int OnCalculate(const int rates_total, const int prev_calculated,
                const datetime &time[], const double &open[],
                const double &high[], const double &low[], const double &close[],
                const long &tick_volume[], const long &volume[], const int &spread[])
{
   RedrawOverlay();
   return rates_total;
}
