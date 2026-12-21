#property strict
#property version   "2.20"
#property indicator_chart_window
#property indicator_buffers 0
#property indicator_plots   0
#property description "NY first H4 range on M15/H4/D1 plus two higher-timeframe context ranges"

input string InpPrefixBase = "RNG_";
input bool InpShowFirst = true;          // First higher timeframe
input bool InpShowSecond = true;         // Second higher timeframe
input bool InpShowBox = true;
input bool InpShowMidline = true;
input bool InpShowLabels = true;
input bool InpShowNYFirstH4Range = true;     // NY 00:00-04:00 range on M15, H4 and D1; closed M5 signals are not generated here
input bool InpShowContextRanges = true;      // Keep the two chart-dependent higher-timeframe context ranges
input int InpProjectionBars = 24;
input color InpFirstColor = clrAqua;
input color InpSecondColor = clrGold;
input color InpMidColor = clrSilver;
input int InpNyServerShift = -7;         // Broker server -> New York hour offset
input bool InpAutoDstNY = false;         // Auto-measure EST/EDT; false keeps the fixed offset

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

// Same EST/EDT boundaries and rounded broker-offset measurement as the
// H4RangeReclaim signal adapter, so the overlay and the strategy agree.
datetime ServerNow() { datetime now = TimeTradeServer(); return now > 0 ? now : TimeCurrent(); }

int EasternOffset(const datetime utc)
{
   MqlDateTime t, m; TimeToStruct(utc, t); ZeroMemory(m);
   m.year = t.year; m.mon = 3; m.day = 1; TimeToStruct(StructToTime(m), m);
   m.day = ((7 - m.day_of_week) % 7 + 1) + 7; m.hour = 7;
   datetime start = StructToTime(m);
   ZeroMemory(m); m.year = t.year; m.mon = 11; m.day = 1; TimeToStruct(StructToTime(m), m);
   m.day = (7 - m.day_of_week) % 7 + 1; m.hour = 6;
   return utc >= start && utc < StructToTime(m) ? -4 * 3600 : -5 * 3600;
}

long NyShift(const datetime anchor)
{
   if(!InpAutoDstNY || MQLInfoInteger(MQL_TESTER)) return (long)InpNyServerShift * 3600;
   datetime now = ServerNow(), gmt = TimeGMT();
   if(now <= 0 || gmt <= 0) return (long)InpNyServerShift * 3600;
   long offset = (long)MathRound((double)((long)now - (long)gmt) / 900.0) * 900;
   return (long)EasternOffset((datetime)((long)anchor - offset)) - offset;
}

datetime Ny(const datetime server) { return (datetime)((long)server + NyShift(server)); }
datetime FromNy(const datetime ny)
{
   datetime p = (datetime)((long)ny - NyShift(ServerNow()));
   return (datetime)((long)ny - NyShift(p));
}
datetime StartOfDay(const datetime time)
{
   MqlDateTime t; TimeToStruct(time, t); t.hour = 0; t.min = 0; t.sec = 0;
   return StructToTime(t);
}
bool IsNyWeekend(const datetime ny)
{
   MqlDateTime t; TimeToStruct(ny, t);
   return t.day_of_week == 0 || t.day_of_week == 6;
}

// New York 00:00-04:00 opening range built from the four completed H1 candles.
// The range is only valid once the 04:00 NY candle has closed; a missing or
// still-forming H1 candle is reported instead of being substituted.
bool NyOpeningRange(const datetime nyNow, MqlRates &bar, string &state)
{
   datetime day = StartOfDay(nyNow);
   datetime start = FromNy(day), cutoff = FromNy(day + 4 * 3600);
   datetime now = ServerNow();
   if(now < cutoff) { state = "NY 00-04 forming"; return false; }
   double hi = -DBL_MAX, lo = DBL_MAX;
   for(int i = 0; i < 4; i++)
   {
      MqlRates hour[];
      datetime expectedOpen = start + i * 3600;
      if(CopyRates(_Symbol, PERIOD_H1, expectedOpen, 1, hour) != 1)
      { state = "NY 00-04 H1 unavailable/loading"; return false; }
      if(hour[0].time != expectedOpen || hour[0].time + 3600 > now)
      { state = "NY 00-04 H1 gap"; return false; }
      hi = MathMax(hi, hour[0].high);
      lo = MathMin(lo, hour[0].low);
   }
   if(hi <= lo) { state = "NY 00-04 invalid range"; return false; }
   bar.time = start; bar.open = 0.0; bar.high = hi; bar.low = lo;
   bar.close = 0.0; bar.tick_volume = 0; bar.spread = 0; bar.real_volume = 0;
   state = "NY 00-04 closed";
   return true;
}

// Previous completed H1 candle, never the forming one.
bool PreviousClosedH1(MqlRates &bar, string &state)
{
   MqlRates rates[];
   if(CopyRates(_Symbol, PERIOD_H1, 1, 1, rates) != 1)
   { state = "previous H1 unavailable/loading"; return false; }
   bar = rates[0];
   state = "previous closed";
   return true;
}

// Previous completed D1 candle, never the forming one.
bool PreviousClosedD1(MqlRates &bar, string &state)
{
   MqlRates rates[];
   if(CopyRates(_Symbol, PERIOD_D1, 1, 1, rates) != 1)
   { state = "previous D1 unavailable/loading"; return false; }
   bar = rates[0];
   state = "previous closed";
   return true;
}

// Weekend fallback: the most recent completed NY 00:00-04:00 range. Candidate
// NY days are walked back and each H1 candle is fetched by exact open time, so
// the result never depends on CopyRates array ordering. Weekend NY days are
// included: 24/7 symbols such as BTC have their own weekend opening range.
bool LatestNyOpeningRange(MqlRates &bar, string &state)
{
   datetime day = StartOfDay(Ny(ServerNow()));
   datetime now = ServerNow();
   for(int back = 0; back < 10; back++)
   {
      datetime candidate = StartOfDay(day - (datetime)((long)back * 86400));
      datetime start = FromNy(candidate);
      datetime cutoff = FromNy(candidate + 4 * 3600);
      if(now < cutoff) continue;
      double hi = -DBL_MAX, lo = DBL_MAX;
      bool ok = true;
      for(int i = 0; i < 4; i++)
      {
         MqlRates hour[];
         datetime expectedOpen = start + i * 3600;
         if(CopyRates(_Symbol, PERIOD_H1, expectedOpen, 1, hour) != 1 ||
            hour[0].time != expectedOpen) { ok = false; break; }
         hi = MathMax(hi, hour[0].high);
         lo = MathMin(lo, hour[0].low);
      }
      if(!ok || hi <= lo) continue;
      bar.time = start; bar.open = 0.0; bar.high = hi; bar.low = lo;
      bar.close = 0.0; bar.tick_volume = 0; bar.spread = 0; bar.real_volume = 0;
      state = "last NY 00-04 closed";
      return true;
   }
   state = "no completed NY 00-04 range in history";
   return false;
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

// H4 slot: NY 00:00-04:00 opening range once its 04:00 NY candle has closed.
// When today's range is not ready (weekend, or before 04:00 NY) the most
// recent completed NY opening range is retained instead.
bool H4Range(const datetime nyNow, MqlRates &bar, string &state)
{
   if(NyOpeningRange(nyNow, bar, state)) return true;
   string today_state = state;
   if(LatestNyOpeningRange(bar, state)) return true;
   if(StringLen(today_state) > 0) state = today_state + " | " + state;
   return false;
}

// H1 slot: previous completed H1 candle.
bool H1Range(MqlRates &bar, string &state) { return PreviousClosedH1(bar, state); }

// D1 slot: previous completed D1 candle.
bool D1Range(MqlRates &bar, string &state) { return PreviousClosedD1(bar, state); }

bool SlotRange(const ENUM_TIMEFRAMES tf, const datetime day, const datetime nyNow,
               MqlRates &bar, string &state)
{
   if(tf == PERIOD_H4) return H4Range(nyNow, bar, state);
   if(tf == PERIOD_H1) return H1Range(bar, state);
   if(tf == PERIOD_D1) return D1Range(bar, state);
   return OpeningRange(tf, day, bar, state);
}

// Dedicated strategy anchor, drawn on every chart timeframe. Levels become
// available only after today's first NY H4 candle (00:00-04:00) has closed
// and stop at the next NY midnight. Signal confirmation remains a separate M5 job.
string DrawNYFirstH4(const datetime nyNow)
{
   const string slot = "NY4H";
   if(!InpShowNYFirstH4Range) { DeleteSlot(slot); return "NY 00-04 hidden"; }
   MqlRates bar; string state;
   if(!NyOpeningRange(nyNow, bar, state))
   { DeleteSlot(slot); return "NY first H4: " + state; }

   datetime nyDay = StartOfDay(nyNow);
   datetime dayEnd = FromNy(nyDay + 86400);
   datetime rangeStart = bar.time;
   datetime rangeEnd = FromNy(nyDay + 4 * 3600);
   if(rangeEnd <= rangeStart) { DeleteSlot(slot); return "NY first H4: invalid time conversion"; }

   if(InpShowBox)
      UpsertRect(slot + "_BOX", rangeStart, bar.high, rangeEnd, bar.low, InpFirstColor);
   else ObjectDelete(0, ObjName(slot + "_BOX"));
   UpsertTrend(slot + "_HI", rangeStart, bar.high, dayEnd, bar.high, InpFirstColor, STYLE_SOLID, 2);
   UpsertTrend(slot + "_LO", rangeStart, bar.low, dayEnd, bar.low, InpFirstColor, STYLE_SOLID, 2);
   if(InpShowMidline)
      UpsertTrend(slot + "_EQ", rangeStart, (bar.high + bar.low) * 0.5, dayEnd,
                  (bar.high + bar.low) * 0.5, InpMidColor, STYLE_DOT, 1);
   else ObjectDelete(0, ObjName(slot + "_EQ"));
   if(InpShowLabels)
   {
      SetLabel(slot + "_HI_TEXT", dayEnd, bar.high,
               "NY 00-04 HIGH " + DoubleToString(bar.high, _Digits), InpFirstColor);
      SetLabel(slot + "_LO_TEXT", dayEnd, bar.low,
               "NY 00-04 LOW " + DoubleToString(bar.low, _Digits), InpFirstColor);
   }
   else { ObjectDelete(0, ObjName(slot + "_HI_TEXT")); ObjectDelete(0, ObjName(slot + "_LO_TEXT")); }
   return "NY first H4 " + state + " | range ends 04:00 NY; levels through NY day";
}

string DrawSlot(const string slot, const ENUM_TIMEFRAMES tf,
                const bool enabled, const color clr,
                const datetime day, const datetime nyNow, const datetime right)
{
   string tfname = TfName(tf);
   if(!enabled) { DeleteSlot(slot); return tfname + " hidden"; }
   MqlRates bar;
   string state;
   if(!SlotRange(tf, day, nyNow, bar, state))
   { DeleteSlot(slot); return tfname + ": " + state; }

   // Extend levels across today, but box only the source candle.
   // H4/H1 keep the source candle attached to the lines when it predates the
   // broker day (weekend fallback, or the first hour of a new broker day).
   datetime left = day;
   if((tf == PERIOD_H4 || tf == PERIOD_H1) && bar.time < left) left = bar.time;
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
      string source = " open";
      if(tf == PERIOD_H1 || PeriodSeconds(tf) >= PeriodSeconds(PERIOD_D1)) source = " prev";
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
   datetime nyNow = Ny(ServerNow());
   datetime right = chart_open + (datetime)((long)InpProjectionBars * PeriodSeconds(_Period));
   string state = "Opening ranges | broker day " + TimeToString(day, TIME_DATE) +
                  " | NY " + TimeToString(nyNow, TIME_DATE | TIME_MINUTES);
   state += " | " + DrawNYFirstH4(nyNow);
   if(InpShowContextRanges)
   {
      if(g_has_first) state += " | " + DrawSlot("FIRST", g_first, InpShowFirst, InpFirstColor, day, nyNow, right);
      else DeleteSlot("FIRST");
      if(g_has_second) state += " | " + DrawSlot("SECOND", g_second, InpShowSecond, InpSecondColor, day, nyNow, right);
      else DeleteSlot("SECOND");
   }
   else { DeleteSlot("FIRST"); DeleteSlot("SECOND"); }
   SetStatus(state);
   ChartRedraw();
}

int OnInit()
{
   if(InpProjectionBars < 1 || StringLen(InpPrefixBase) > 20 ||
      InpNyServerShift < -18 || InpNyServerShift > 18)
      return INIT_PARAMETERS_INCORRECT;
   // Per-instance namespace prevents one instance removing another's objects.
   g_prefix = InpPrefixBase + IntegerToString((long)ChartID()) + "_" +
              IntegerToString((long)(GetTickCount64() % 1000000)) + "_";
   while(ObjectFind(0, ObjName("STATUS")) >= 0)
      g_prefix = InpPrefixBase + IntegerToString((long)ChartID()) + "_" +
                 IntegerToString((long)(GetMicrosecondCount() % 1000000)) + "_";
   SelectHigherTimeframes();
   IndicatorSetString(INDICATOR_SHORTNAME, "NY First H4 Range + Context 2.20");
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
