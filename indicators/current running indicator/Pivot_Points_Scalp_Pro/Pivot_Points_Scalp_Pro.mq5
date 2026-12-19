//+------------------------------------------------------------------+
//|                                       Pivot_Points_Scalp_Pro.mq5 |
//|                             Copyright 2026, Systematic Strategy  |
//|                       Professional Scalping Pivot Points Engine  |
//|      v2.01: Added InpLevelsToDraw - explicit numeric control of  |
//|              how many pivot lines are drawn (0=All/legacy, 1=P,  |
//|              2=+R1/S1, 3=+R2/S2, 4=+R3/S3, 5=+Mid M1-M6).        |
//|              Default 0 preserves v2.00 behaviour exactly.        |
//+------------------------------------------------------------------+
#property copyright   "Systematic Strategy"
#property link        "https://www.mql5.com"
#property version     "2.02"
#property description "Professional Multi-Timeframe Scalping Pivot Points."
#property description "Features H4/H1/Daily/Weekly/Monthly Pivots, Mid-Pivot Levels (M1-M6), Liquidity Sweep Alerts, and Compact Scalp HUD."

#property indicator_chart_window
#property indicator_buffers 0
#property indicator_plots   0

//--- Scalping Pivot Timeframe
enum ENUM_SCALP_PIVOT_TF
  {
   SCALP_PIV_H1    = 0, // H1 Pivots (Ultra-Fast M1/M5 Scalp)
   SCALP_PIV_H4    = 1, // H4 Pivots (Session Flow M5/M15 Scalp)
   SCALP_PIV_DAY   = 2, // Daily Pivots (Standard Day-Trade Reference)
   SCALP_PIV_WEEK  = 3, // Weekly Pivots (HTF Institutional Levels)
   SCALP_PIV_MONTH = 4  // Monthly Pivots (Macro Structure)
  };

//--- Calculation Formula
enum ENUM_SCALP_PIVOT_FORMULA
  {
   PIVOT_CLASSIC    = 0, // Classic Floor Pivots
   PIVOT_FIBONACCI  = 1, // Fibonacci Pivots (38.2%, 61.8%, 100%)
   PIVOT_CAMARILLA  = 2  // Camarilla Pivots (Key Breakout & Reversal Levels)
  };

//+------------------------------------------------------------------+
//| INPUTS                                                           |
//+------------------------------------------------------------------+
input group "=== 1. Scalp Pivot Engine Configuration ==="
input ENUM_SCALP_PIVOT_TF      InpPivotTF        = SCALP_PIV_DAY;     // Pivot Base Timeframe
input ENUM_SCALP_PIVOT_FORMULA InpPivotFormula   = PIVOT_CLASSIC;     // Calculation Method
input int                      InpPeriodsToDraw  = 3;                 // Historical Periods to Draw
input bool                     InpOnlyCurrentDay = false;             // Show Only Current Active Session Lines
input bool                     InpShowLevel3     = true;              // Draw R3 & S3 Levels
input bool                     InpShowMidPivots  = true;              // Draw Mid-Pivot Levels (M1 - M6)
input int                      InpLevelsToDraw   = 0;                 // Pivot Lines To Draw (0=All, 1=P, 2=+R1/S1, 3=+R2/S2, 4=+R3/S3, 5=+Mid)

input group "=== 2. Visual Styling & Colors ==="
input color                    InpPivotColor     = clrGold;           // Central Pivot (P) Color
input color                    InpResColor       = clrTomato;         // Resistance Color (R1-R3)
input color                    InpSupColor       = clrDeepSkyBlue;    // Support Color (S1-S3)
input color                    InpMidColor       = C'130,140,160';    // Mid-Pivot (M1-M6) Color
input ENUM_LINE_STYLE          InpStyleMain      = STYLE_SOLID;       // Main Level Line Style
input ENUM_LINE_STYLE          InpStyleMid       = STYLE_DOT;         // Mid-Pivot Line Style
input int                      InpLineWidthP     = 2;                 // Central Pivot Line Width
input int                      InpLineWidthExt   = 1;                 // Resistance/Support Line Width
input bool                     InpShowPriceTags  = true;              // Show Price Tags at Left of Lines
input color                    InpTextColor      = clrSilver;         // Label Text Color
input int                      InpTextSize       = 8;                 // Label Font Size

input group "=== 3. Scalping Telemetry HUD ==="
input bool                     InpShowHUD        = true;              // Display Pivot Telemetry HUD
input ENUM_BASE_CORNER         InpHudCorner      = CORNER_RIGHT_UPPER;// HUD Screen Corner
input int                      InpHudX           = 20;                // HUD X Offset
input int                      InpHudY           = 30;                // HUD Y Offset

input group "=== 4. Scalp Alerts & Sweep Detection ==="
input bool                     InpAlertCross     = true;              // Alert on Bar Close Cross
input bool                     InpAlertSweep     = true;              // Alert on Wick Sweep & Reclaim (Scalp Reversal)
input bool                     InpAlertPopup     = true;              // Popup Alert
input bool                     InpAlertPush      = false;             // Mobile Push Notification
input bool                     InpAlertSound     = true;              // Audio Sound Alert
input string                   InpAlertSoundFile = "alert.wav";       // Audio File

input group "=== 5. Indicator System Settings ==="
input string                   InpPrefix         = "XP_SCALP_PIV_";   // Chart Object Prefix

// HUD uses one top-left coordinate system for every selectable corner.
int g_hud_left = 0;
int g_hud_top = 0;

//--- Internal Constants & Level Mapping
#define PIV_COUNT 13

// Index mapping:
// 0: P
// 1: R1, 2: R2, 3: R3
// 4: S1, 5: S2, 6: S3
// 7: M1 (S2-S3), 8: M2 (S1-S2), 9: M3 (P-S1), 10: M4 (P-R1), 11: M5 (R1-R2), 12: M6 (R2-R3)
string   g_level_names[PIV_COUNT] = {"P","R1","R2","R3","S1","S2","S3","M1","M2","M3","M4","M5","M6"};
double   g_curr_levels[PIV_COUNT];
bool     g_curr_levels_ready = false;
datetime g_last_bar_time     = 0;
ENUM_TIMEFRAMES g_pivot_timeframe = PERIOD_D1;

//+------------------------------------------------------------------+
//| Level visibility - explicit "number of pivot lines" control.      |
//| InpLevelsToDraw = 0 -> legacy boolean gating (backward compatible)|
//| 1 = P only; 2 = +R1/S1; 3 = +R2/S2; 4 = +R3/S3; 5 = +Mid (M1-M6)  |
//+------------------------------------------------------------------+
bool IsLevelVisible(const int lvl_idx)
  {
   if(InpLevelsToDraw <= 0)
     {
      if(!InpShowLevel3 && (lvl_idx == 3 || lvl_idx == 6 || lvl_idx == 7 || lvl_idx == 12))
         return false;
      if(!InpShowMidPivots && lvl_idx >= 7)
         return false;
      return true;
     }

   int tiers = InpLevelsToDraw;
   if(tiers > 5)
      tiers = 5;

   if(lvl_idx == 0)                 // Central pivot is always drawn
      return true;
   if(lvl_idx >= 7)                 // Mid-pivots are the deepest tier
      return (tiers >= 5);

   switch(lvl_idx)                  // 1..6 => R1,R2,R3,S1,S2,S3
     {
      case 1: case 4: return (tiers >= 2);
      case 2: case 5: return (tiers >= 3);
      case 3: case 6: return (tiers >= 4);
     }
   return false;
  }

//+------------------------------------------------------------------+
//| Custom indicator initialization function                         |
//+------------------------------------------------------------------+
int OnInit()
  {
   if(InpPeriodsToDraw < 1)
     {
      Print(__FUNCTION__, ": Periods to draw must be at least 1.");
      return INIT_PARAMETERS_INCORRECT;
     }

   if(InpLevelsToDraw < 0 || InpLevelsToDraw > 5)
      PrintFormat("[Pivot_Points_Scalp_Pro] InpLevelsToDraw=%d is outside 0..5; nearest valid tier is used.", InpLevelsToDraw);

   // Map Pivot Base Timeframe
   switch(InpPivotTF)
     {
      case SCALP_PIV_H1:    g_pivot_timeframe = PERIOD_H1;  break;
      case SCALP_PIV_H4:    g_pivot_timeframe = PERIOD_H4;  break;
      case SCALP_PIV_DAY:   g_pivot_timeframe = PERIOD_D1;  break;
      case SCALP_PIV_WEEK:  g_pivot_timeframe = PERIOD_W1;  break;
      case SCALP_PIV_MONTH: g_pivot_timeframe = PERIOD_MN1; break;
      default:              g_pivot_timeframe = PERIOD_D1;  break;
     }

   if(PeriodSeconds(_Period) >= PeriodSeconds(g_pivot_timeframe))
     {
      PrintFormat("[Pivot_Points_Scalp_Pro] Notice: Current chart TF (%s) is >= Pivot Base TF (%s). Use a lower TF for scalping.",
                  EnumToString(_Period), EnumToString(g_pivot_timeframe));
     }

   ZeroMemory(g_curr_levels);
   g_curr_levels_ready = false;
   g_last_bar_time = 0;

   IndicatorSetString(INDICATOR_SHORTNAME, StringFormat("Scalp Pivots (%s)", EnumToString(g_pivot_timeframe)));
   return INIT_SUCCEEDED;
  }

//+------------------------------------------------------------------+
//| Custom indicator deinitialization function                       |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
   ObjectsDeleteAll(0, InpPrefix);
   ChartRedraw(0);
  }

//+------------------------------------------------------------------+
//| Calculate Pivot Levels from Anchor Period                        |
//+------------------------------------------------------------------+
bool CalculatePivotLevels(const int shift, double &lv[])
  {
   double h = iHigh(_Symbol, g_pivot_timeframe, shift);
   double l = iLow(_Symbol, g_pivot_timeframe, shift);
   double c = iClose(_Symbol, g_pivot_timeframe, shift);

   if(h <= 0.0 || l <= 0.0 || c <= 0.0)
      return false;

   ArrayResize(lv, PIV_COUNT);
   ArrayInitialize(lv, 0.0);

   double range = h - l;
   double p = (h + l + c) / 3.0;

   // 1. Central Pivot
   lv[0] = p;

   // 2. Main Resistances and Supports
   if(InpPivotFormula == PIVOT_FIBONACCI)
     {
      lv[1] = p + 0.382 * range; // R1
      lv[2] = p + 0.618 * range; // R2
      lv[3] = p + 1.000 * range; // R3

      lv[4] = p - 0.382 * range; // S1
      lv[5] = p - 0.618 * range; // S2
      lv[6] = p - 1.000 * range; // S3
     }
   else if(InpPivotFormula == PIVOT_CAMARILLA)
     {
      lv[1] = c + range * (1.1 / 12.0); // R1
      lv[2] = c + range * (1.1 / 6.0);  // R2
      lv[3] = c + range * (1.1 / 4.0);  // R3 (Key Breakout / Reversal)

      lv[4] = c - range * (1.1 / 12.0); // S1
      lv[5] = c - range * (1.1 / 6.0);  // S2
      lv[6] = c - range * (1.1 / 4.0);  // S3 (Key Breakout / Reversal)
     }
   else // PIVOT_CLASSIC
     {
      lv[1] = (2.0 * p) - l;          // R1
      lv[2] = p + range;              // R2
      lv[3] = h + 2.0 * (p - l);      // R3

      lv[4] = (2.0 * p) - h;          // S1
      lv[5] = p - range;              // S2
      lv[6] = l - 2.0 * (h - p);      // S3
     }

   // 3. Mid-Pivot Calculation (Critical for Scalping Retracements)
   // M1 = (S3 + S2) / 2
   lv[7]  = (lv[6] + lv[5]) * 0.5;
   // M2 = (S2 + S1) / 2
   lv[8]  = (lv[5] + lv[4]) * 0.5;
   // M3 = (S1 + P) / 2
   lv[9]  = (lv[4] + lv[0]) * 0.5;
   // M4 = (P + R1) / 2
   lv[10] = (lv[0] + lv[1]) * 0.5;
   // M5 = (R1 + R2) / 2
   lv[11] = (lv[1] + lv[2]) * 0.5;
   // M6 = (R2 + R3) / 2
   lv[12] = (lv[2] + lv[3]) * 0.5;

   return true;
  }

//+------------------------------------------------------------------+
//| Draw Horizontal Trendline Pivot Level with Optional Label        |
//+------------------------------------------------------------------+
void DrawPivotLine(const int period_idx, const int lvl_idx, const double price, const datetime t1, const datetime t2)
  {
   if(!IsLevelVisible(lvl_idx))
      return;

   bool is_mid = (lvl_idx >= 7);
   color clr;
   if(lvl_idx == 0)
      clr = InpPivotColor;
   else if(lvl_idx >= 1 && lvl_idx <= 3)
      clr = InpResColor;
   else if(lvl_idx >= 4 && lvl_idx <= 6)
      clr = InpSupColor;
   else
      clr = InpMidColor;

   ENUM_LINE_STYLE style = is_mid ? InpStyleMid : InpStyleMain;
   int width = (lvl_idx == 0) ? InpLineWidthP : (is_mid ? 1 : InpLineWidthExt);

   string id = InpPrefix + IntegerToString(period_idx) + "_" + g_level_names[lvl_idx];
   double norm_price = NormalizeDouble(price, _Digits);

   // Create or Update Level Line
   if(ObjectFind(0, id) < 0)
     {
      ObjectCreate(0, id, OBJ_TREND, 0, t1, norm_price, t2, norm_price);
      ObjectSetInteger(0, id, OBJPROP_RAY_RIGHT, false);
      ObjectSetInteger(0, id, OBJPROP_BACK, true);
      ObjectSetInteger(0, id, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, id, OBJPROP_HIDDEN, true);
     }
   ObjectSetInteger(0, id, OBJPROP_TIME, 0, t1);
   ObjectSetDouble(0, id, OBJPROP_PRICE, 0, norm_price);
   ObjectSetInteger(0, id, OBJPROP_TIME, 1, t2);
   ObjectSetDouble(0, id, OBJPROP_PRICE, 1, norm_price);
   ObjectSetInteger(0, id, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, id, OBJPROP_STYLE, style);
   ObjectSetInteger(0, id, OBJPROP_WIDTH, width);
   ObjectSetString(0, id, OBJPROP_TOOLTIP, StringFormat("%s: %.2f", g_level_names[lvl_idx], norm_price));

   // Create or Update Left Price Tag
   if(InpShowPriceTags)
     {
      string tag_id = id + "_TAG";
      if(ObjectFind(0, tag_id) < 0)
        {
         ObjectCreate(0, tag_id, OBJ_TEXT, 0, t1, norm_price);
         ObjectSetInteger(0, tag_id, OBJPROP_ANCHOR, ANCHOR_LEFT_LOWER);
         ObjectSetInteger(0, tag_id, OBJPROP_SELECTABLE, false);
         ObjectSetInteger(0, tag_id, OBJPROP_HIDDEN, true);
         ObjectSetString(0, tag_id, OBJPROP_FONT, "Arial");
        }
      ObjectSetInteger(0, tag_id, OBJPROP_TIME, t1);
      ObjectSetDouble(0, tag_id, OBJPROP_PRICE, norm_price);
      ObjectSetInteger(0, tag_id, OBJPROP_FONTSIZE, InpTextSize);
      ObjectSetInteger(0, tag_id, OBJPROP_COLOR, is_mid ? InpMidColor : clr);
      ObjectSetString(0, tag_id, OBJPROP_TEXT, StringFormat(" %s: %.2f", g_level_names[lvl_idx], norm_price));
     }
  }

//+------------------------------------------------------------------+
//| Manage Real-Time Scalping HUD Panel                              |
//+------------------------------------------------------------------+
void UpdateScalpHUD(const double current_price)
  {
   if(!InpShowHUD || !g_curr_levels_ready)
      return;

   // 1. Find nearest support and resistance levels from the active set
   double nearest_res = DBL_MAX;
   string nearest_res_name = "None";
   double nearest_sup = -DBL_MAX;
   string nearest_sup_name = "None";

   for(int j = 0; j < PIV_COUNT; j++)
     {
      if(!IsLevelVisible(j)) continue;

      double lv = g_curr_levels[j];
      if(lv > current_price && lv < nearest_res)
        {
         nearest_res = lv;
         nearest_res_name = g_level_names[j];
        }
      if(lv < current_price && lv > nearest_sup)
        {
         nearest_sup = lv;
         nearest_sup_name = g_level_names[j];
        }
     }

   double dist_res_usd = (nearest_res < DBL_MAX) ? (nearest_res - current_price) : 0.0;
   double dist_sup_usd = (nearest_sup > -DBL_MAX) ? (current_price - nearest_sup) : 0.0;

   // 2. Determine Pivot Location Bias
   string loc_bias = "AT CENTRAL PIVOT";
   color loc_color = clrGold;
   if(current_price > g_curr_levels[0] + (50 * _Point))
     {
      loc_bias = "ABOVE PIVOT (BULLISH FLOW)";
      loc_color = clrLime;
     }
   else if(current_price < g_curr_levels[0] - (50 * _Point))
     {
      loc_bias = "BELOW PIVOT (BEARISH FLOW)";
      loc_color = clrTomato;
     }

   // 3. Draw Background Panel
   int width = 380, height = 125;
   int chart_width = (int)ChartGetInteger(0, CHART_WIDTH_IN_PIXELS, 0);
   int chart_height = (int)ChartGetInteger(0, CHART_HEIGHT_IN_PIXELS, 0);
   bool right = (InpHudCorner == CORNER_RIGHT_UPPER || InpHudCorner == CORNER_RIGHT_LOWER);
   bool lower = (InpHudCorner == CORNER_LEFT_LOWER || InpHudCorner == CORNER_RIGHT_LOWER);
   int offset_x = (int)MathMax(8, InpHudX);
   int offset_y = (int)MathMax(8, InpHudY);
   g_hud_left = right ? chart_width - offset_x - width : offset_x;
   g_hud_top = lower ? chart_height - offset_y - height : offset_y;
   g_hud_left = (int)MathMax(8, MathMin(g_hud_left, chart_width - width - 8));
   g_hud_top = (int)MathMax(8, MathMin(g_hud_top, chart_height - height - 8));
   string bg_id = InpPrefix + "HUD_BG";
   if(ObjectFind(0, bg_id) < 0)
     {
      ObjectCreate(0, bg_id, OBJ_RECTANGLE_LABEL, 0, 0, 0);
      ObjectSetInteger(0, bg_id, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, bg_id, OBJPROP_BGCOLOR, C'16,20,28');
      ObjectSetInteger(0, bg_id, OBJPROP_BORDER_TYPE, BORDER_FLAT);
      ObjectSetInteger(0, bg_id, OBJPROP_COLOR, C'45,55,75');
      ObjectSetInteger(0, bg_id, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, bg_id, OBJPROP_HIDDEN, true);
     }
   ObjectSetInteger(0, bg_id, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, bg_id, OBJPROP_XDISTANCE, g_hud_left);
   ObjectSetInteger(0, bg_id, OBJPROP_YDISTANCE, g_hud_top);
   ObjectSetInteger(0, bg_id, OBJPROP_XSIZE, width);
   ObjectSetInteger(0, bg_id, OBJPROP_YSIZE, height);

   // 4. Update HUD Labels
   SetHudText("HUD_TITLE", StringFormat("SCALP PIVOT RADAR (%s)", EnumToString(g_pivot_timeframe)), 12, 10, clrGold, 9, true);
   SetHudText("HUD_LOC", "Regime: " + loc_bias, 12, 30, loc_color, 9, true);
   SetHudText("HUD_PIV", StringFormat("Central (P): $%.2f", g_curr_levels[0]), 12, 50, clrSilver, 8, false);

   string res_str = (nearest_res < DBL_MAX) ? StringFormat("$%.2f (+%.2f / %d pts)", nearest_res, dist_res_usd, (int)(dist_res_usd / _Point)) : "None";
   string sup_str = (nearest_sup > -DBL_MAX) ? StringFormat("$%.2f (-%.2f / %d pts)", nearest_sup, dist_sup_usd, (int)(dist_sup_usd / _Point)) : "None";

   SetHudText("HUD_RES", StringFormat("Next Res (%s): %s", nearest_res_name, res_str), 12, 70, InpResColor, 8, true);
   SetHudText("HUD_SUP", StringFormat("Next Sup (%s): %s", nearest_sup_name, sup_str), 12, 90, InpSupColor, 8, true);
  }

void SetHudText(const string id_suffix, const string text, const int x, const int y, const color clr, const int size, const bool bold)
  {
   string obj_name = InpPrefix + id_suffix;
   if(ObjectFind(0, obj_name) < 0)
     {
      ObjectCreate(0, obj_name, OBJ_LABEL, 0, 0, 0);
      ObjectSetInteger(0, obj_name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, obj_name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, obj_name, OBJPROP_HIDDEN, true);
     }
   ObjectSetInteger(0, obj_name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, obj_name, OBJPROP_ANCHOR, ANCHOR_LEFT_UPPER);
   ObjectSetInteger(0, obj_name, OBJPROP_XDISTANCE, g_hud_left + x);
   ObjectSetInteger(0, obj_name, OBJPROP_YDISTANCE, g_hud_top + y);
   ObjectSetString(0, obj_name, OBJPROP_FONT, bold ? "Arial Bold" : "Arial");
   ObjectSetInteger(0, obj_name, OBJPROP_FONTSIZE, size);
   ObjectSetInteger(0, obj_name, OBJPROP_COLOR, clr);
   ObjectSetString(0, obj_name, OBJPROP_TEXT, text);
  }

// Reposition immediately after a resize, even when no new tick arrives.
void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
  {
   if(id == CHARTEVENT_CHART_CHANGE && g_curr_levels_ready)
     {
      UpdateScalpHUD(iClose(_Symbol, _Period, 0));
      ChartRedraw(0);
     }
  }

//+------------------------------------------------------------------+
//| Check Break & Liquidity Sweep-and-Reclaim Across Pivot Levels    |
//+------------------------------------------------------------------+
void CheckAlerts(const double prev_c, const double last_c, const double prev_h, const double prev_l)
  {
   for(int j = 0; j < PIV_COUNT; j++)
     {
      if(!IsLevelVisible(j)) continue;

      double lv = g_curr_levels[j];

      // 1. Break / Cross Alert (Closed bar across level)
      if(InpAlertCross)
        {
         if(prev_c < lv && last_c > lv)
            SendScalpAlert(StringFormat("Closed ABOVE %s ($%.2f)", g_level_names[j], lv));
         else if(prev_c > lv && last_c < lv)
            SendScalpAlert(StringFormat("Closed BELOW %s ($%.2f)", g_level_names[j], lv));
        }

      // 2. Liquidity Sweep & Reclaim Alert (Crucial Scalp Reversal Signal)
      if(InpAlertSweep)
        {
         // Bullish Sweep: Wick pierced below Support, closed back above it
         if(prev_l < lv && last_c > lv && prev_c > prev_l)
            SendScalpAlert(StringFormat("LIQUIDITY SWEEP REVERSAL: Wick swept below %s ($%.2f) and closed back above!", g_level_names[j], lv));

         // Bearish Sweep: Wick pierced above Resistance, closed back below it
         if(prev_h > lv && last_c < lv && prev_c < prev_h)
            SendScalpAlert(StringFormat("LIQUIDITY SWEEP REVERSAL: Wick swept above %s ($%.2f) and closed back below!", g_level_names[j], lv));
        }
     }
  }

void SendScalpAlert(const string message)
  {
   string full_msg = StringFormat("[Scalp Pivots %s] %s (%s): %s",
                                  EnumToString(g_pivot_timeframe), _Symbol,
                                  EnumToString(_Period), message);
   if(InpAlertPopup) Alert(full_msg);
   if(InpAlertPush)  SendNotification(full_msg);
   if(InpAlertSound) PlaySound(InpAlertSoundFile);
  }

//+------------------------------------------------------------------+
//| Custom indicator iteration function                              |
//+------------------------------------------------------------------+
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
   if(rates_total < 3)
      return 0;

   // Series index orientation: index 0 = current live bar, index 1 = last closed bar
   ArraySetAsSeries(time, true);
   ArraySetAsSeries(open, true);
   ArraySetAsSeries(high, true);
   ArraySetAsSeries(low, true);
   ArraySetAsSeries(close, true);

   bool is_new_bar = (time[0] != g_last_bar_time);
   bool is_first_run = (g_last_bar_time == 0);

   if(is_new_bar || prev_calculated == 0)
     {
      g_last_bar_time = time[0];
      ObjectsDeleteAll(0, InpPrefix);
      g_curr_levels_ready = false;

      datetime right_extension = time[0] + PeriodSeconds(_Period) * 8;
      int periods = InpOnlyCurrentDay ? 1 : InpPeriodsToDraw;

      for(int k = 0; k < periods; k++)
        {
         double lv[];
         if(!CalculatePivotLevels(k + 1, lv))
            continue;

         datetime t1 = iTime(_Symbol, g_pivot_timeframe, k);
         if(t1 == 0) continue;

         datetime t2 = (k == 0) ? right_extension : iTime(_Symbol, g_pivot_timeframe, k - 1);

         for(int j = 0; j < PIV_COUNT; j++)
            DrawPivotLine(k, j, lv[j], t1, t2);

         if(k == 0)
           {
            ArrayCopy(g_curr_levels, lv);
            g_curr_levels_ready = true;
           }
        }

      // Check alerts on newly finalized closed bar
      if(!is_first_run && g_curr_levels_ready)
         CheckAlerts(close[2], close[1], high[1], low[1]);
     }

   // Update real-time HUD metrics on every tick
   UpdateScalpHUD(close[0]);

   return rates_total;
  }
//+------------------------------------------------------------------+
