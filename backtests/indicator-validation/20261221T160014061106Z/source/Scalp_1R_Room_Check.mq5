//+------------------------------------------------------------------+
//|                                        Scalp_1R_Room_Check.mq5   |
//|                     Read-only three-indicator scalp strategy gate |
//|                                                                  |
//|  v2.15: daily ATR waits/retries; stale quotes block setup signals. |
//|  v2.14: adds an optional Signal Bus v2 producer (CSV + popup/push) |
//|  so the same shared eligibility that drives the HUD arrow can be   |
//|  consumed by Scalp_AutoEntry. Publication is signal-only: no order |
//|  placement, no position management, no consumer-side filters.      |
//|  v2.13: adds an H1-bias-gated TRIGGER BIAS row. The trigger bias  |
//|  is published only after the H1 EMA trend bias is confirmed, and   |
//|  the signal candle is at or after the H1 bar the bias was read     |
//|  from (non-repainting). It is held back while the H1 stack is      |
//|  neutral, unavailable, or the trigger/pivot bias has not agreed.   |
//|  v2.12: adds a HUD collapse/expand button. The panel minimises to |
//|  a compact status bar while the entry arrow stays visible.        |
//|  v2.11: adds the v1.48 daily dead-zone range gate (prev D1 range |
//|  vs N x D1 ATR) so manual signals match the live EA entry filter.|
//|  Default trigger: closed-bar sweep rejection, then confluence.   |
//|  Optional divergence applies to confluence only, like v1.41.    |
//|  Live touch is available as an explicitly provisional mode.      |
//|  RSI defaults preserve owner's LONG <=70 / SHORT >=30 rule.      |
//|  Room and friction retain their explicit INFO/GATE role.         |
//|  Chart arrows record setups observed while running; no invented  |
//|  historical backfill. They do not represent fills or performance.|
//|  No order placement or position management. Read-only.           |
//+------------------------------------------------------------------+
#property copyright   "P1144985"
#property version     "2.15"
#define RRC_DISPLAY_VERSION "2.15"
#property description "Read-only scalp checker v2.15: closed H1 EMA stack, pivot sweep/confluence or live touch, directional RSI, v1.48 daily dead-zone gate, optional divergence, H1-bias-gated trigger bias row, chart arrows and 1R diagnostics, plus an optional Signal Bus v2 CSV/alerts producer. Minimisable HUD keeps the entry arrow visible. No execution."
#property indicator_chart_window
#property indicator_buffers 3
#property indicator_plots   3

#property indicator_label1   "H1 EMA fast"
#property indicator_type1    DRAW_LINE
#property indicator_color1   clrYellow
#property indicator_style1   STYLE_SOLID
#property indicator_width1   1

#property indicator_label2   "H1 EMA mid"
#property indicator_type2    DRAW_LINE
#property indicator_color2   clrLime
#property indicator_style2   STYLE_SOLID
#property indicator_width2   1

#property indicator_label3   "H1 EMA slow"
#property indicator_type3    DRAW_LINE
#property indicator_color3   clrRed
#property indicator_style3   STYLE_SOLID
#property indicator_width3   1

//+------------------------------------------------------------------+
//| Enumerations                                                     |
//+------------------------------------------------------------------+
enum ENUM_ANCHOR_MODE
  {
   ANCHOR_CURRENT_PRICE   = 0,  // Live Ask/Bid
   ANCHOR_LAST_CLOSED_BAR = 1,  // Close of last closed bar (signal candle)
   ANCHOR_MANUAL_PRICE    = 2   // Fixed Anchor_Price input
  };

enum ENUM_ROOM_ROLE
  {
   ROOM_ROLE_INFO = 0,          // Informational diagnostics only
   ROOM_ROLE_GATE = 1           // Mandatory strategy gate
  };

enum ENUM_SCALP_TRIGGER
  {
   TRIGGER_LIVE_TOUCH = 0, // Provisional live pivot touch (may disappear)
   TRIGGER_SWEEP = 1,      // Closed-bar sweep rejection
   TRIGGER_CONFLUENCE = 2, // Closed-bar pivot confluence
   TRIGGER_BOTH = 3        // Sweep first, then confluence (v1.41)
  };

enum ENUM_GATE_ROLE
  {
   GATE_ROLE_INFO = 0,          // Informational diagnostics only
   GATE_ROLE_GATE = 1           // Blocks the manual signal (v1.48 parity)
  };

//--- direction / eligibility state codes --------------------------
#define DIR_UNAVAILABLE  -3
#define DIR_NEUTRAL      -2
#define DIR_SHORT        -1
#define DIR_NONE          0
#define DIR_LONG          1

//+------------------------------------------------------------------+
//| Inputs                                                           |
//+------------------------------------------------------------------+
input group "=== 1. DIRECTION: three EMAs on H1 ==="
input ENUM_TIMEFRAMES     Direction_Timeframe   = PERIOD_H1;    // Direction timeframe (strategy: H1)
input int                 EMA_Fast_Period       = 21;           // H1 EMA fast period
input int                 EMA_Mid_Period        = 55;           // H1 EMA mid period
input int                 EMA_Slow_Period       = 100;          // H1 EMA slow period
input bool                Show_H1_EMAs          = true;         // Plot the three H1 EMAs on this chart

input group "=== 2. LOCATION: D1 pivot touch ==="
input ENUM_TIMEFRAMES     Pivot_Timeframe       = PERIOD_D1;    // Pivot base timeframe (strategy: D1)
input double              Pivot_Tol_ATR_Mult     = 0.5;         // Touch tolerance in ATR multiples
input double              Pivot_Tol_Points       = 150.0;       // Fallback touch tolerance in points
input bool                Show_D1_Pivots         = true;        // Draw prior-day D1 pivot lines

input group "=== 2b. Closed-bar confirmation (v1.41 reference) ==="
input ENUM_SCALP_TRIGGER Signal_Mode = TRIGGER_BOTH;
input bool Require_Pivot_Bias = true;       // Above PP or support reclaim; inverse for SHORT
input double Sweep_Wick_Body_Ratio = 2.0;
input bool Require_RSI_Divergence = false;  // Confluence only; sweep branch is independent
input int Divergence_Lookback = 14;
input int Divergence_Min_Separation = 3;
input double Divergence_Min_ATR = 0.5;

input group "=== 2c. Daily dead-zone gate (v1.48 parity) ==="
input bool                Daily_Gate_Enabled       = true;         // Apply the v1.48 daily dead-zone range gate
input double              Min_Daily_Range_ATR_Mult = 0.60;         // Prev D1 range must be >= this x D1 ATR (0 = off)
input int                 D1_ATR_Period            = 14;           // D1 ATR period used by the gate
input ENUM_GATE_ROLE      Daily_Gate_Role          = GATE_ROLE_GATE;// Gate role: block signal or info only
input bool                Log_Daily_Gate           = true;         // Print once per D1 day when the gate closes

input group "=== 3. RSI FILTER: directional thresholds ==="
input int                 RSI_Period             = 14;          // RSI period (chart timeframe)
input double              RSI_Max_Long           = 70.0;        // LONG allowed when RSI <= this
input double              RSI_Min_Short          = 30.0;        // SHORT allowed when RSI >= this
input double              RSI_Min_Long           = 0.0;         // Optional lower bound (reference EA uses 35)
input double              RSI_Max_Short          = 100.0;       // Optional upper bound (reference EA uses 65)

input group "=== 4. Room / friction (diagnostics) ==="
input ENUM_ROOM_ROLE      Room_Role              = ROOM_ROLE_INFO; // Room & friction role in the verdict
input int                 Quote_Max_Age_Sec      = 10;          // Block setups on stale or future symbol quotes
input int                 ATR_Period             = 14;          // ATR period (current TF)
input double              Stop_ATR_Mult          = 1.0;         // Base stop distance in ATR units
input int                 Fixed_Stop_Points      = 0;           // >0: fixed base stop in points
input double              Min_Target_R           = 1.0;         // Minimum R multiple of the target
input double              Max_Spread_To_Stop_Pct = 15.0;        // Max spread as % of stop
input int                 Swing_Lookback_Bars    = 40;          // Bars scanned for opposing swings
input int                 Swing_Strength         = 1;           // Bars on each side of a swing point

input group "=== 5. Display ==="
input bool                Show_1R_Levels         = true;        // Draw 1R / target / stop / swing lines
input bool                Show_HUD_Panel         = true;        // Draw the corner HUD text panel
input bool                Show_Entry_Arrow       = true;        // HUD arrow from shared eligibility
input bool                Show_Chart_Arrows       = true;        // Record observed setups on price chart
input double              Arrow_Offset_ATR        = 0.25;        // Arrow spacing outside candle
input int                 Max_Chart_Arrows        = 200;         // Maximum retained observed setups
input bool                Show_Speed             = true;        // Show lower-TF price change speed row
input ENUM_TIMEFRAMES     Speed_Timeframe        = PERIOD_M1;   // Lower TF used for the price change speed
input int                 Speed_Lookback_Bars    = 5;           // Bars used for the average speed
input ENUM_ANCHOR_MODE    Anchor_Mode            = ANCHOR_CURRENT_PRICE; // 1R anchor source
input double              Anchor_Price           = 0.0;         // Anchor price when Anchor_Mode=MANUAL
input ENUM_BASE_CORNER    HUD_Corner             = CORNER_LEFT_LOWER;    // HUD screen corner
input int                 HUD_XOffset            = 10;          // HUD horizontal offset (px)
input int                 HUD_YOffset            = 32;          // HUD vertical offset (px)
input int                 HUD_FontSize           = 9;           // HUD font size

input group "=== 6. Alerts (one per setup) ==="
input bool                Enable_Alerts          = false;       // Alert once per new setup
input bool                Alert_Popup            = true;        // Popup alert
input bool                Alert_Sound            = false;       // Sound alert
input string              Alert_SoundFile        = "alert.wav"; // Sound file

input group "=== 7. HUD appearance ==="
input color               HUD_BG_Color           = C'18,22,28'; // Flat HUD fill when gradient is off
input bool                Show_HUD_Gradient      = true;        // Paint the HUD background as a vertical gradient
input color               HUD_Grad_Top_Color     = C'34,44,60'; // Gradient colour at the panel top
input color               HUD_Grad_Bottom_Color  = C'10,13,18'; // Gradient colour at the panel bottom
input int                 HUD_Grad_Bands         = 24;          // Gradient bands (2..120)
input bool                HUD_Show_Minimize_Button = true;      // Show the HUD collapse/expand button
input bool                HUD_Start_Minimized      = false;     // Start with the HUD collapsed to the compact bar

input group "=== 8. TRIGGER BIAS: published after the H1 bias confirms ==="
input bool                Trigger_Bias_Enabled     = true;      // Show the H1-bias-gated TRIGGER BIAS row
input bool                Trigger_Bias_AfterH1Bias = true;      // Publish the trigger bias only after the H1 trend bias is confirmed
input bool                Trigger_Bias_ShowStage   = true;      // Show the WAITING stage line before the H1 bias confirms

input group "=== 9. SIGNAL BUS v2 producer (signal-only) ==="
input bool                Bus_Enabled            = true;       // Publish eligible setups to the Signal Bus v2 CSV
input string              Bus_SourceTag          = "ROOM_PROBE";     // Stable producer ID; letters/digits/underscore/hyphen only
input string              Bus_StrategyId         = "R1R_ROOM";  // Strategy tag written to the bus row
input int                 Bus_ValiditySec        = 90;          // Validity after the signal bar CLOSE (1..90)
input int                 Bus_HeartbeatSec       = 10;          // Heartbeat timer interval (1..60)
input bool                Bus_PopupAlert         = false;        // Popup Alert() on a published setup
input bool                Bus_PushAlert          = false;       // Mobile SendNotification() on a published setup
input bool                Bus_CommonFolder       = false;       // Write to the terminal Common folder instead
input int                 Bus_NYServerShift      = -7;          // Fallback NY offset from server (hours)
input bool                Bus_AutoDstNY          = true;        // Compute the US EST/EDT offset dynamically

//--- unique object prefix (program-owned objects only) ------------
#define S1RRC_PREFIX "S1RRC_"

//--- indicator buffers: the three H1 EMAs mapped onto this chart ---
double g_bufFast[];
double g_bufMid[];
double g_bufSlow[];

//--- indicator handles -------------------------------------------
int g_hDirFast = INVALID_HANDLE;
int g_hDirMid  = INVALID_HANDLE;
int g_hDirSlow = INVALID_HANDLE;
int g_hAtr     = INVALID_HANDLE;
int g_hAtrD1   = INVALID_HANDLE;
int g_hRsi     = INVALID_HANDLE;
int g_hConfirmEma = INVALID_HANDLE;

//--- direction-timeframe EMA cache (series order: 0 = newest) -----
datetime g_htfTime[];
double   g_htfFast[];
double   g_htfMid[];
double   g_htfSlow[];
int      g_htfCount  = 0;
datetime g_htfNewest = 0;

//--- closed-bar statistics (refreshed once per bar) ---------------
datetime g_lastBarTime   = 0;
double   g_atrClosed     = 0.0;

//--- v1.48 daily dead-zone gate state ----------------------------
bool     g_dailyRangeOk   = true;   // true = range OK (gate open), false = dead-zone
bool     g_gateReady      = false;  // D1 ATR / prior range readable
datetime g_gateCachedD1   = 0;      // D1 bar the state was evaluated for
datetime g_deadZoneLogged = 0;      // de-dup one log line per D1 day
double   g_prevD1Range    = 0.0;    // prior completed D1 high-low
double   g_d1Atr          = 0.0;    // D1 ATR used by the gate

//--- direction state ---------------------------------------------
int      g_dir           = DIR_NONE;    // DIR_LONG / DIR_SHORT / DIR_NEUTRAL / DIR_UNAVAILABLE
datetime g_dirH1Time     = 0;           // open time of the H1 bar the bias was read from
double   g_dirFast = 0.0, g_dirMid = 0.0, g_dirSlow = 0.0;

//--- pivot state -------------------------------------------------
double   g_pivP = 0.0, g_pivR1 = 0.0, g_pivR2 = 0.0, g_pivR3 = 0.0, g_pivS1 = 0.0, g_pivS2 = 0.0, g_pivS3 = 0.0;
bool     g_pivReady = false;
int      g_pivTouchIdx   = -1;      // index into the 5-level set, -1 = none
string   g_pivTouchName  = "";
double   g_pivTouchPrice = 0.0;
double   g_pivTouchDist  = 0.0;
double   g_pivTol        = 0.0;
bool     g_pivTouch      = false;
bool     g_pivTouchByBar = false;   // touch came from the forming bar's range
bool     g_pivClosedHit  = false;   // previous closed exec bar interacted as well

bool g_signalReady = false;
bool g_confirmLong = false, g_confirmShort = false;
bool g_pivotBiasLong = false, g_pivotBiasShort = false;
string g_triggerLong = "WAIT", g_triggerShort = "WAIT";
datetime g_signalTime = 0;
datetime g_lastObservedSignal = 0;
int g_lastObservedDir = 0;
string g_arrowNames[];

//--- RSI state ---------------------------------------------------
double   g_rsiClosed = 0.0;
bool     g_rsiReady  = false;

//--- evaluated market / risk state ------------------------------
double   g_ask = 0.0, g_bid = 0.0;
bool     g_haveQuote = false;
double   g_spreadPrice = 0.0, g_spreadPts = 0.0;
double   g_baseStop = 0.0, g_effStop = 0.0, g_spreadPct = 0.0, g_rToAtr = 0.0;
bool     g_haveStop = false;
bool     g_fricOk = false;
bool     g_haveLevels = false;
double   g_longEntry = 0.0, g_shortEntry = 0.0;
double   g_long1R = 0.0, g_short1R = 0.0;
double   g_longTgt = 0.0, g_shortTgt = 0.0;
double   g_longStop = 0.0, g_shortStop = 0.0;
double   g_longSwingRoomR = -1.0, g_shortSwingRoomR = -1.0;
double   g_longPivRoomR = -1.0,   g_shortPivRoomR = -1.0;
double   g_longRoomR = -1.0,      g_shortRoomR = -1.0;
string   g_longRoomSrc = "",      g_shortRoomSrc = "";
string   g_longRoomStatus = "N/A", g_shortRoomStatus = "N/A";
string   g_pivUpName = "", g_pivDnName = "";
double   g_pivUpPrice = 0.0, g_pivDnPrice = 0.0;
bool     g_pivUpFound = false, g_pivDnFound = false;
double   g_swHighPrice = 0.0, g_swLowPrice = 0.0;

//--- ONE shared eligibility result ------------------------------
bool     g_longRsiOk  = false;
bool     g_shortRsiOk = false;
bool     g_eligLong   = false;
bool     g_eligShort  = false;
string   g_blockLong  = "";
string   g_blockShort = "";

//--- H1-bias-gated trigger bias (published only after the H1 bias confirms)
int      g_tbDir      = DIR_NONE;   // DIR_LONG / DIR_SHORT once published, else DIR_NONE
bool     g_tbArmed    = false;      // true = trigger bias published (H1 bias + trigger agree)
datetime g_tbTime     = 0;          // trigger candle time recorded at publication
string   g_tbTrigger  = "";         // SWEEP / CONFLUENCE / LIVE TOUCH at publication
string   g_tbStage    = "";         // human-readable stage while not yet published
color    g_tbColor    = clrSilver;  // colour of the stage / publication line

//--- alert de-duplication ---------------------------------------
datetime g_alertH1Time = 0;
int      g_alertDir    = DIR_NONE;
int      g_alertPivIdx = -1;

//--- swing points found inside the lookback (closed bars) --------
double g_swHighPriceArr[];
int    g_swHighBarsAgo[];
double g_swLowPriceArr[];
int    g_swLowBarsAgo[];
int    g_swHighCount = 0;
int    g_swLowCount  = 0;

//--- lower-TF price change speed (closed bars only) --------------
double   g_speedLastPerMin = 0.0;
double   g_speedAvgPerMin  = 0.0;
bool     g_speedReady      = false;
datetime g_speedBarTime    = 0;

//--- HUD gradient state -----------------------------------------
int      g_gradBandsDrawn  = 0;
bool     g_hudMinimized    = false;  // collapse/expand state of the HUD panel

//--- Signal Bus v2 producer state -------------------------------
int      g_busWriter      = INVALID_HANDLE;  // Writer_<tag>.lock, held while publishing
datetime g_busLastBar     = 0;               // last signal bar already published
int      g_busLastDir     = DIR_NONE;        // direction published for that bar
bool     g_busPending     = false;           // a row is waiting for a successful write
datetime g_busPendingBar  = 0;
int      g_busPendingDir  = DIR_NONE;
double   g_busPendingEntry = 0.0, g_busPendingSl = 0.0, g_busPendingTp = 0.0;
string   g_busPendingTrigger = "";
int      g_busPendingScore = 0;
string   g_busReason      = "INIT";

//+------------------------------------------------------------------+
//| Small helpers                                                    |
//+------------------------------------------------------------------+
string TfShort(const ENUM_TIMEFRAMES tf)
  {
   // PERIOD_CURRENT is a sentinel, not a concrete Signal Bus timeframe.
   ENUM_TIMEFRAMES resolved = tf==PERIOD_CURRENT ? (ENUM_TIMEFRAMES)_Period : tf;
   string s = EnumToString(resolved);
   StringReplace(s, "PERIOD_", "");
   return(s);
  }

string ObjName(const string suffix) { return(S1RRC_PREFIX + suffix); }

string FmtPrice(const double v) { return(DoubleToString(v, _Digits)); }

bool IsUpperCorner() { return(HUD_Corner == CORNER_LEFT_UPPER || HUD_Corner == CORNER_RIGHT_UPPER); }
bool IsLeftCorner()  { return(HUD_Corner == CORNER_LEFT_UPPER || HUD_Corner == CORNER_LEFT_LOWER); }

string DirLabel()
  {
   if(g_dir == DIR_LONG)                 return("LONG");
   if(g_dir == DIR_SHORT)                return("SHORT");
   if(g_dir == DIR_NEUTRAL)              return("NEUTRAL");
   return("DATA UNAVAILABLE");
  }

color DirColor()
  {
   if(g_dir == DIR_LONG)        return(clrAqua);
   if(g_dir == DIR_SHORT)       return(clrTomato);
   if(g_dir == DIR_NEUTRAL)     return(clrGoldenrod);
   return(clrSilver);
  }

string AnchorLabel()
  {
   if(Anchor_Mode == ANCHOR_CURRENT_PRICE)     return("LIVE");
   if(Anchor_Mode == ANCHOR_LAST_CLOSED_BAR)   return("close(1)");
   return("manual " + DoubleToString(Anchor_Price, _Digits));
  }

string PivStateLabel()
  {
   if(!g_pivReady) return("DATA UNAVAILABLE");
   if(g_pivTouch)  return("TOUCH");
   return("WAIT");
  }

color PivStateColor()
  {
   if(!g_pivReady) return(clrSilver);
   if(g_pivTouch)  return(clrLimeGreen);
   return(clrSilver);
  }

string RsiStateLabel(const bool isLong)
  {
   if(!g_rsiReady) return("DATA UNAVAILABLE");
   return(isLong ? (g_longRsiOk ? "PASS" : "BLOCKED") : (g_shortRsiOk ? "PASS" : "BLOCKED"));
  }

color RsiStateColor(const bool isLong)
  {
   if(!g_rsiReady) return(clrSilver);
   return((isLong ? g_longRsiOk : g_shortRsiOk) ? clrLimeGreen : clrRed);
  }

string QuoteCcy()
  {
   string c = SymbolInfoString(_Symbol, SYMBOL_CURRENCY_PROFIT);
   if(StringLen(c) == 0) c = "pts";
   return(c);
  }

string FmtSpeed(const double v)
  {
   if(v > 0.0) return(StringFormat("+%.2f", v));
   if(v < 0.0) return(StringFormat("%.2f", v));
   return("0.00");
  }

color SpeedColor()
  {
   if(!g_speedReady) return(clrSilver);
   if(g_speedAvgPerMin > 0.0) return(clrAqua);
   if(g_speedAvgPerMin < 0.0) return(clrTomato);
   return(clrSilver);
  }

string SpeedText()
  {
   if(!g_speedReady) return("lower-TF speed n/a");
   return(StringFormat("%s %s %s/min", TfShort(Speed_Timeframe), FmtSpeed(g_speedLastPerMin), QuoteCcy()));
  }

//--- entry arrow glyphs (built from code points to stay encoding-safe)
string ArrowUpGlyph()   { return(ShortToString(0x25B2)); }  // black up triangle
string ArrowDownGlyph() { return(ShortToString(0x25BC)); }  // black down triangle

//+------------------------------------------------------------------+
//| Object management (create once, update in place)                 |
//+------------------------------------------------------------------+
void EnsureBg(const int x, const int y, const int w, const int h)
  {
   string n = ObjName("BG");
   if(ObjectFind(0, n) < 0)
      if(!ObjectCreate(0, n, OBJ_RECTANGLE_LABEL, 0, 0, 0))
         return;
   // A rectangle label is anchored on its top edge (its anchor property is
   // ignored), so in a lower corner the Y offset counts from the panel's
   // bottom edge up to that top edge.
   int yTop = IsUpperCorner() ? y : (y + h);
   ObjectSetInteger(0, n, OBJPROP_CORNER,      HUD_Corner);
   ObjectSetInteger(0, n, OBJPROP_XDISTANCE,   x);
   ObjectSetInteger(0, n, OBJPROP_YDISTANCE,   yTop);
   ObjectSetInteger(0, n, OBJPROP_XSIZE,       w);
   ObjectSetInteger(0, n, OBJPROP_YSIZE,       h);
   ObjectSetInteger(0, n, OBJPROP_BGCOLOR,     HUD_BG_Color);
   ObjectSetInteger(0, n, OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(0, n, OBJPROP_COLOR,       C'70,80,95');
   ObjectSetInteger(0, n, OBJPROP_BACK,        false);
   ObjectSetInteger(0, n, OBJPROP_SELECTABLE,  false);
   ObjectSetInteger(0, n, OBJPROP_HIDDEN,      true);
   ObjectSetInteger(0, n, OBJPROP_ZORDER,      0);
  }

//--- HUD background gradient --------------------------------------
int Clamp255(const int v) { return(v < 0 ? 0 : (v > 255 ? 255 : v)); }

// Linear RGB interpolation between two colors; t=0 -> a, t=1 -> b.
color LerpColor(const color a, const color b, const double t)
  {
   double tt = (t < 0.0) ? 0.0 : (t > 1.0 ? 1.0 : t);
   int ar = (int)( a        & 0xFF), ag = (int)((a >> 8)  & 0xFF), ab = (int)((a >> 16) & 0xFF);
   int br = (int)( b        & 0xFF), bg = (int)((b >> 8)  & 0xFF), bb = (int)((b >> 16) & 0xFF);
   int r  = Clamp255((int)MathRound(ar + (br - ar) * tt));
   int g  = Clamp255((int)MathRound(ag + (bg - ag) * tt));
   int bl = Clamp255((int)MathRound(ab + (bb - ab) * tt));
   return((color)((bl << 16) | (g << 8) | r));
  }

void RemoveBgGradient()
  {
   for(int i = 0; i < g_gradBandsDrawn; i++)
     {
      string n = ObjName("BG_B" + (string)i);
      if(ObjectFind(0, n) >= 0) ObjectDelete(0, n);
     }
   g_gradBandsDrawn = 0;
  }

// Paint the panel interior as a vertical gradient using thin rectangle
// bands, inset by 1 px so the BG frame border stays visible. Bands sit at
// z-order 1 (above BG, below the text labels) so the rows stay readable.
void EnsureBgGradient(const int x, const int y, const int w, const int h)
  {
   if(!Show_HUD_Gradient)
     {
      RemoveBgGradient();
      return;
     }
   int  bands = (int)MathMax(2, (int)MathMin(120, HUD_Grad_Bands));
   int  ix    = x + 1;
   int  ih    = (int)MathMax(1, h - 2);
   int  iw    = (int)MathMax(1, w - 2);
   bool upper = IsUpperCorner();

   for(int i = 0; i < bands; i++)
     {
      int    t0 = (int)((long)i * ih / bands);           // band top, from panel top
      int    t1 = (int)((long)(i + 1) * ih / bands);      // band bottom
      int    bh = t1 - t0;
      if(bh <= 0) bh = 1;
      // A rectangle label is anchored on its top edge; in a lower corner Y
      // counts from the bottom, so flip the band offset.
      int    by = upper ? (y + 1 + t0) : (y + 1 + ih - t0);
      double t  = (bands > 1) ? ((double)i / (double)(bands - 1)) : 0.0;
      color  c  = LerpColor(HUD_Grad_Top_Color, HUD_Grad_Bottom_Color, t);

      string n = ObjName("BG_B" + (string)i);
      if(ObjectFind(0, n) < 0)
         if(!ObjectCreate(0, n, OBJ_RECTANGLE_LABEL, 0, 0, 0))
            continue;
      ObjectSetInteger(0, n, OBJPROP_CORNER,      HUD_Corner);
      ObjectSetInteger(0, n, OBJPROP_XDISTANCE,   ix);
      ObjectSetInteger(0, n, OBJPROP_YDISTANCE,   by);
      ObjectSetInteger(0, n, OBJPROP_XSIZE,       iw);
      ObjectSetInteger(0, n, OBJPROP_YSIZE,       bh);
      ObjectSetInteger(0, n, OBJPROP_BGCOLOR,     c);
      ObjectSetInteger(0, n, OBJPROP_BORDER_TYPE, BORDER_FLAT);
      ObjectSetInteger(0, n, OBJPROP_COLOR,       c);   // border = fill -> no outline
      ObjectSetInteger(0, n, OBJPROP_BACK,        false);
      ObjectSetInteger(0, n, OBJPROP_SELECTABLE,  false);
      ObjectSetInteger(0, n, OBJPROP_HIDDEN,      true);
      ObjectSetInteger(0, n, OBJPROP_ZORDER,      1);
     }
   // drop any bands left over from a previously larger band count
   for(int i = bands; i < g_gradBandsDrawn; i++)
     {
      string n = ObjName("BG_B" + (string)i);
      if(ObjectFind(0, n) >= 0) ObjectDelete(0, n);
     }
   g_gradBandsDrawn = bands;
  }

void EnsureLabel(const string suffix, const int x, const int y, const int font,
                 const color clr, const string text, const int anchor)
  {
   string n = ObjName(suffix);
   if(ObjectFind(0, n) < 0)
      if(!ObjectCreate(0, n, OBJ_LABEL, 0, 0, 0))
         return;
   ObjectSetInteger(0, n, OBJPROP_CORNER,     HUD_Corner);
   ObjectSetInteger(0, n, OBJPROP_XDISTANCE,  x);
   ObjectSetInteger(0, n, OBJPROP_YDISTANCE,  y);
   ObjectSetInteger(0, n, OBJPROP_ANCHOR,     anchor);
   ObjectSetInteger(0, n, OBJPROP_FONTSIZE,   font);
   ObjectSetString (0, n, OBJPROP_FONT,       "Consolas");
   ObjectSetInteger(0, n, OBJPROP_COLOR,      clr);
   ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, n, OBJPROP_HIDDEN,     true);
   ObjectSetInteger(0, n, OBJPROP_ZORDER,     2);
   ObjectSetString (0, n, OBJPROP_TEXT,       text);
   ObjectSetString (0, n, OBJPROP_TOOLTIP,    text);
  }

//--- entry arrow label (uses a symbol font so the triangle always renders)
void EnsureArrow(const int x, const int y, const int font, const color clr,
                 const string text, const string tooltip, const int anchor)
  {
   string n = ObjName("ARROW");
   if(ObjectFind(0, n) < 0)
      if(!ObjectCreate(0, n, OBJ_LABEL, 0, 0, 0))
         return;
   ObjectSetInteger(0, n, OBJPROP_CORNER,     HUD_Corner);
   ObjectSetInteger(0, n, OBJPROP_XDISTANCE,  x);
   ObjectSetInteger(0, n, OBJPROP_YDISTANCE,  y);
   ObjectSetInteger(0, n, OBJPROP_ANCHOR,     anchor);
   ObjectSetInteger(0, n, OBJPROP_FONTSIZE,   font);
   ObjectSetString (0, n, OBJPROP_FONT,       "Arial");
   ObjectSetInteger(0, n, OBJPROP_COLOR,      clr);
   ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, n, OBJPROP_HIDDEN,     true);
   ObjectSetInteger(0, n, OBJPROP_ZORDER,     3);
   ObjectSetString (0, n, OBJPROP_TEXT,       text);
   ObjectSetString (0, n, OBJPROP_TOOLTIP,    tooltip);
  }

//--- box drawn behind the entry arrow (arrow is framed by a box) ----
void EnsureArrowBox(const int x, const int y, const int w, const int h,
                    const color border, const color bg, const int anchor, const string tooltip)
  {
   string n = ObjName("ARROW_BOX");
   if(ObjectFind(0, n) < 0)
      if(!ObjectCreate(0, n, OBJ_RECTANGLE_LABEL, 0, 0, 0))
         return;
   ObjectSetInteger(0, n, OBJPROP_CORNER,      HUD_Corner);
   ObjectSetInteger(0, n, OBJPROP_XDISTANCE,   x);
   ObjectSetInteger(0, n, OBJPROP_YDISTANCE,   y);
   ObjectSetInteger(0, n, OBJPROP_XSIZE,       w);
   ObjectSetInteger(0, n, OBJPROP_YSIZE,       h);
   ObjectSetInteger(0, n, OBJPROP_ANCHOR,      anchor);
   ObjectSetInteger(0, n, OBJPROP_BGCOLOR,     bg);
   ObjectSetInteger(0, n, OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(0, n, OBJPROP_COLOR,       border);
   ObjectSetInteger(0, n, OBJPROP_WIDTH,       2);
   ObjectSetInteger(0, n, OBJPROP_BACK,        false);
   ObjectSetInteger(0, n, OBJPROP_SELECTABLE,  false);
   ObjectSetInteger(0, n, OBJPROP_HIDDEN,      true);
   ObjectSetInteger(0, n, OBJPROP_ZORDER,      2);
   ObjectSetString (0, n, OBJPROP_TOOLTIP,     tooltip);
  }

void RemoveArrow()
  {
   string b = ObjName("ARROW_BOX");
   if(ObjectFind(0, b) >= 0) ObjectDelete(0, b);
   string n = ObjName("ARROW");
   if(ObjectFind(0, n) >= 0) ObjectDelete(0, n);
  }

//--- HUD collapse / expand button (own strip on the panel far edge) -
void EnsureMinButton(const int x, const int y, const int w, const int h, const bool minimized)
  {
   string n = ObjName("MINBTN");
   if(ObjectFind(0, n) < 0)
      if(!ObjectCreate(0, n, OBJ_BUTTON, 0, 0, 0))
         return;
   ObjectSetInteger(0, n, OBJPROP_CORNER,     HUD_Corner);
   ObjectSetInteger(0, n, OBJPROP_XDISTANCE,  x);
   ObjectSetInteger(0, n, OBJPROP_YDISTANCE,  y);
   ObjectSetInteger(0, n, OBJPROP_XSIZE,      w);
   ObjectSetInteger(0, n, OBJPROP_YSIZE,      h);
   ObjectSetString (0, n, OBJPROP_TEXT,       minimized ? "+" : "-");
   ObjectSetString (0, n, OBJPROP_FONT,       "Arial");
   ObjectSetInteger(0, n, OBJPROP_FONTSIZE,   10);
   ObjectSetInteger(0, n, OBJPROP_COLOR,      clrWhite);
   ObjectSetInteger(0, n, OBJPROP_BGCOLOR,    minimized ? C'38,86,58' : C'74,46,46');
   ObjectSetInteger(0, n, OBJPROP_STATE,      false);
   // SELECTABLE stays true so the terminal routes the click to OnChartEvent;
   // the latched state is cleared in the handler right after the toggle.
   ObjectSetInteger(0, n, OBJPROP_SELECTABLE, true);
   ObjectSetInteger(0, n, OBJPROP_HIDDEN,     true);
   ObjectSetInteger(0, n, OBJPROP_ZORDER,     4);
   ObjectSetString (0, n, OBJPROP_TOOLTIP,
                    minimized ? "Expand the scalp checker panel"
                              : "Collapse the scalp checker panel");
  }

void RemoveMinButton()
  {
   string n = ObjName("MINBTN");
   if(ObjectFind(0, n) >= 0) ObjectDelete(0, n);
  }

// Compact one-line status used by the minimised panel. Surfaces only the
// data a manual scalper needs at a glance: H1 direction, RSI, the room
// available on each side, and the v1.48 daily dead-zone gate state.
string MiniTicker()
  {
   string dirTxt;
   if(g_dir == DIR_LONG)         dirTxt = "LONG";
   else if(g_dir == DIR_SHORT)   dirTxt = "SHORT";
   else if(g_dir == DIR_NEUTRAL) dirTxt = "NEUTRAL";
   else                          dirTxt = "n/a";

   string rsiTxt = g_rsiReady ? StringFormat("%.1f", g_rsiClosed) : "n/a";

   string roomTxt;
   if(!g_haveLevels)
      roomTxt = "n/a";
   else
      roomTxt = StringFormat("L %s / S %s",
                             (g_longRoomR  < 0.0 ? "open" : StringFormat("%.1fR", g_longRoomR)),
                             (g_shortRoomR < 0.0 ? "open" : StringFormat("%.1fR", g_shortRoomR)));

   string gateTxt;
   if(!Daily_Gate_Enabled || Min_Daily_Range_ATR_Mult <= 0.0) gateTxt = "off";
   else if(!g_gateReady)                                      gateTxt = "n/a";
   else                                                       gateTxt = g_dailyRangeOk ? "open" : "DEAD-ZONE";

   string trigTxt;
   if(!Trigger_Bias_Enabled)      trigTxt = "off";
   else if(g_tbArmed)             trigTxt = StringFormat("%s %s", (g_tbDir == DIR_LONG ? "L" : "S"), g_tbTrigger);
   else                           trigTxt = "wait";

   return(StringFormat("H1 %s | RSI %s | room %s | gate %s | trig %s",
                       dirTxt, rsiTxt, roomTxt, gateTxt, trigTxt));
  }

//--- horizontal level line; price<=0 removes the object -------------
void EnsureHLine(const string suffix, const double price, const color clr,
                 const int style, const int width, const string text, const string tooltip)
  {
   string n = ObjName(suffix);
   if(price <= 0.0)
     {
      if(ObjectFind(0, n) >= 0) ObjectDelete(0, n);
      return;
     }
   if(ObjectFind(0, n) < 0)
      if(!ObjectCreate(0, n, OBJ_HLINE, 0, 0, price))
         return;
   ObjectSetDouble (0, n, OBJPROP_PRICE,      0, price);
   ObjectSetInteger(0, n, OBJPROP_COLOR,      clr);
   ObjectSetInteger(0, n, OBJPROP_STYLE,      style);
   ObjectSetInteger(0, n, OBJPROP_WIDTH,      width);
   ObjectSetString (0, n, OBJPROP_TEXT,       text);
   ObjectSetString (0, n, OBJPROP_TOOLTIP,    tooltip);
   ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, n, OBJPROP_HIDDEN,     true);
   ObjectSetInteger(0, n, OBJPROP_BACK,       true);
  }

void DeleteLevels()
  {
   string names[8] = {"L1R","LTGT","LSTP","S1R","STGT","SSTP","SWH","SWL"};
   for(int i = 0; i < 8; i++)
     {
      string n = ObjName(names[i]);
      if(ObjectFind(0, n) >= 0) ObjectDelete(0, n);
     }
  }

void DeletePivotLevels()
  {
   string names[7] = {"PIV_P","PIV_R1","PIV_S1","PIV_R2","PIV_S2","PIV_R3","PIV_S3"};
   for(int i = 0; i < 7; i++)
     {
      string n = ObjName(names[i]);
      if(ObjectFind(0, n) >= 0) ObjectDelete(0, n);
     }
  }

void RemoveHud()
  {
   RemoveBgGradient();
   RemoveMinButton();
   string n = ObjName("BG");
   if(ObjectFind(0, n) >= 0) ObjectDelete(0, n);
   for(int i = 0; i < 24; i++)
     {
      n = ObjName("T" + (string)i);
      if(ObjectFind(0, n) >= 0) ObjectDelete(0, n);
     }
   RemoveArrow();
  }

void DeleteAllObjects()
  {
   for(int i = ObjectsTotal(0, 0, -1) - 1; i >= 0; i--)
     {
      string n = ObjectName(0, i, 0, -1);
      if(StringFind(n, S1RRC_PREFIX) == 0) ObjectDelete(0, n);
     }
  }

//+------------------------------------------------------------------+
//| Direction-timeframe EMA cache and mapping                        |
//+------------------------------------------------------------------+
// Copy the H1 time and EMA series only when the H1 bar count changes.
bool RefreshDirCache()
  {
   int htfBars = Bars(_Symbol, Direction_Timeframe);
   if(htfBars < 2) return(false);

   datetime newest = iTime(_Symbol, Direction_Timeframe, 0);
   if(htfBars == g_htfCount && newest == g_htfNewest &&
      ArraySize(g_htfTime) > 1 && ArraySize(g_htfFast) > 1)
      return(true);

   ArraySetAsSeries(g_htfTime, true);
   ArraySetAsSeries(g_htfFast, true);
   ArraySetAsSeries(g_htfMid,  true);
   ArraySetAsSeries(g_htfSlow, true);

   int nT = CopyTime(_Symbol, Direction_Timeframe, 0, htfBars, g_htfTime);
   int nF = CopyBuffer(g_hDirFast, 0, 0, htfBars, g_htfFast);
   int nM = CopyBuffer(g_hDirMid,  0, 0, htfBars, g_htfMid);
   int nS = CopyBuffer(g_hDirSlow, 0, 0, htfBars, g_htfSlow);
   int use = nT;
      if(nF < use) use = nF;
      if(nM < use) use = nM;
      if(nS < use) use = nS;
   if(use < 2) return(false);

   if(ArraySize(g_htfTime) != use) ArrayResize(g_htfTime, use);
   if(ArraySize(g_htfFast) != use) ArrayResize(g_htfFast, use);
   if(ArraySize(g_htfMid)  != use) ArrayResize(g_htfMid,  use);
   if(ArraySize(g_htfSlow) != use) ArrayResize(g_htfSlow, use);

   g_htfCount  = htfBars;
   g_htfNewest = newest;
   return(true);
  }

// Return the index of the newest direction-TF bar whose open time <= t.
int FindHtfIndex(const datetime t)
  {
   int hi = ArraySize(g_htfTime) - 1;
   if(hi < 0) return(-1);
   if(t >= g_htfTime[0])  return(0);
   if(t <  g_htfTime[hi]) return(-1);

   int lo = 0, res = -1;
   while(lo <= hi)
     {
      int mid = (lo + hi) >> 1;
      if(g_htfTime[mid] <= t) { res = mid; hi = mid - 1; }
      else                    { lo = mid + 1; }
     }
   return(res);
  }

double HtfValueForBar(const datetime t, double &arr[])
  {
   int idx = FindHtfIndex(t);
   if(idx < 0 || idx+1>=ArraySize(arr)) return(EMPTY_VALUE);
   idx++; // Only the preceding completed H1 value was known at this bar open.
   double v = arr[idx];
   if(!MathIsValidNumber(v) || v <= 0.0 || v == EMPTY_VALUE) return(EMPTY_VALUE);
   return(v);
  }

//+------------------------------------------------------------------+
//| DIRECTION: three EMAs on the direction timeframe, closed bar     |
//+------------------------------------------------------------------+
void RefreshDirection()
  {
   g_dir      = DIR_UNAVAILABLE;
   g_dirFast  = 0.0;
   g_dirMid   = 0.0;
   g_dirSlow  = 0.0;
   g_dirH1Time = 0;

   if(g_hDirFast == INVALID_HANDLE || g_hDirMid == INVALID_HANDLE ||
      g_hDirSlow == INVALID_HANDLE)
      return;

   double f[1], m[1], s[1];
   // shift 1 = last CLOSED direction-TF bar; the forming bar is never read.
   if(CopyBuffer(g_hDirFast, 0, 1, 1, f) != 1) return;
   if(CopyBuffer(g_hDirMid,  0, 1, 1, m) != 1) return;
   if(CopyBuffer(g_hDirSlow, 0, 1, 1, s) != 1) return;
   if(!MathIsValidNumber(f[0]) || !MathIsValidNumber(m[0]) || !MathIsValidNumber(s[0]) ||
      f[0]==EMPTY_VALUE || m[0]==EMPTY_VALUE || s[0]==EMPTY_VALUE ||
      f[0] <= 0.0 || m[0] <= 0.0 || s[0] <= 0.0 || iTime(_Symbol,Direction_Timeframe,1)<=0) return;

   g_dirFast   = f[0];
   g_dirMid    = m[0];
   g_dirSlow   = s[0];
   g_dirH1Time = iTime(_Symbol, Direction_Timeframe, 1);

   if(f[0] > m[0] && m[0] > s[0])      g_dir = DIR_LONG;
   else if(f[0] < m[0] && m[0] < s[0]) g_dir = DIR_SHORT;
   else                                g_dir = DIR_NEUTRAL;
  }

//+------------------------------------------------------------------+
//| Closed-bar ATR and RSI                                           |
//+------------------------------------------------------------------+
// RRC_KERNEL_BEGIN -- production gate decisions exercised by regression tests.
bool RRCPositive(double value)
  { return MathIsValidNumber(value) && value!=EMPTY_VALUE && value>0; }
bool RRCDailyPass(double high,double low,double atr,double minimum)
  { return RRCPositive(high) && RRCPositive(low) && high>=low && RRCPositive(atr) &&
           MathIsValidNumber(minimum) && minimum>=0 && high-low>=minimum*atr; }
bool RRCFreshQuote(double bid,double ask,long stamp,long now,int maxAge)
  { return RRCPositive(bid) && RRCPositive(ask) && ask>=bid && stamp>0 && now>0 &&
           maxAge>0 && now-stamp<=maxAge && stamp<=now+5; }
// RRC_KERNEL_END

void RefreshClosedStats()
  {
   double a[1], r[1];
   g_atrClosed = (CopyBuffer(g_hAtr, 0, 1, 1, a) == 1) ? a[0] : 0.0;
   if(!RRCPositive(g_atrClosed)) g_atrClosed = 0.0;

   bool rsiCopied = (CopyBuffer(g_hRsi, 0, 1, 1, r) == 1);
   g_rsiClosed = rsiCopied ? r[0] : 0.0;
   g_rsiReady = rsiCopied && MathIsValidNumber(g_rsiClosed) &&
                g_rsiClosed != EMPTY_VALUE && g_rsiClosed >= 0.0 && g_rsiClosed <= 100.0;

   // Directional RSI thresholds (not a shared band).
   g_longRsiOk  = (g_rsiReady && g_rsiClosed >= RSI_Min_Long && g_rsiClosed <= RSI_Max_Long);
   g_shortRsiOk = (g_rsiReady && g_rsiClosed >= RSI_Min_Short && g_rsiClosed <= RSI_Max_Short);
  }

//+------------------------------------------------------------------+
//| LOCATION: prior-day classic pivot levels (last closed base bar)   |
//+------------------------------------------------------------------+
void RefreshPivots()
  {
   g_pivReady = false;
   g_pivP = g_pivR1 = g_pivS1 = g_pivR2 = g_pivS2 = g_pivR3 = g_pivS3 = 0.0;

   MqlRates b[];
   ArraySetAsSeries(b, true);
   if(CopyRates(_Symbol, Pivot_Timeframe, 1, 1, b) != 1) return;

   double H = b[0].high;
   double L = b[0].low;
   double C = b[0].close;
   if(H <= 0.0 || L <= 0.0 || C <= 0.0 || H < L) return;

   // Classic floor pivots, identical to Pivot_Points_Scalp_Pro / the EA.
   g_pivP  = (H + L + C) / 3.0;
   g_pivR1 = 2.0 * g_pivP - L;
   g_pivS1 = 2.0 * g_pivP - H;
   g_pivR2 = g_pivP + (H - L);
   g_pivS2 = g_pivP - (H - L);
   g_pivR3 = H + 2.0 * (g_pivP - L);
   g_pivS3 = L - 2.0 * (H - g_pivP);
   g_pivReady = true;
  }

//+------------------------------------------------------------------+
//| LOCATION: live touch test against the qualifying pivot levels     |
//|   Live touch is the entry trigger. The previous CLOSED bar is     |
//|   reported separately as a confirmation diagnostic only.          |
//+------------------------------------------------------------------+
void EvaluatePivotTouch()
  {
   g_pivTouchIdx=-1; g_pivTouchName=""; g_pivTouchPrice=0;
   g_pivTouchDist=0; g_pivTouch=false; g_pivTouchByBar=false; g_pivClosedHit=false;
   g_pivTol = g_atrClosed > 0 && Pivot_Tol_ATR_Mult > 0
              ? Pivot_Tol_ATR_Mult*g_atrClosed : Pivot_Tol_Points*_Point;
   if(!g_pivReady || !g_haveQuote) return;
   double lv[7]={g_pivP,g_pivR1,g_pivR2,g_pivS1,g_pivS2,g_pivR3,g_pivS3};
   string nm[7]={"P","R1","R2","S1","S2","R3","S3"};
   int nearest=-1, hit=-1; double nearDist=DBL_MAX, hitDist=DBL_MAX;
   for(int i=0;i<7;i++)
     {
      if(lv[i]<=0) continue;
      double d=MathAbs(g_bid-lv[i]);
      if(d<nearDist) {nearDist=d; nearest=i;}
      // Live mode means current price proximity, not an earlier touch in this bar.
      if(d<=g_pivTol && d<hitDist) {hitDist=d; hit=i;}
     }
   int chosen=hit>=0 ? hit : nearest;
   if(chosen>=0)
     {
      g_pivTouchIdx=chosen; g_pivTouchName=nm[chosen]; g_pivTouchPrice=lv[chosen];
      g_pivTouchDist=MathAbs(g_bid-lv[chosen]); g_pivTouch=hit>=0;
     }
  }

// Confirmation rules adapted from the supplied v1.41 EA; no trade code.
void RefreshConfirmation()
  {
   g_signalReady=false; g_confirmLong=false; g_confirmShort=false;
   g_triggerLong="WAIT"; g_triggerShort="WAIT"; g_signalTime=0;
   g_pivotBiasLong=false; g_pivotBiasShort=false;
   if(!g_pivReady || g_atrClosed<=0) return;
   MqlRates r[]; double rs[];
   ArraySetAsSeries(r,true); ArraySetAsSeries(rs,true);
   int need=Require_RSI_Divergence ? Divergence_Lookback+2 : 2;
   if(CopyRates(_Symbol,PERIOD_CURRENT,1,need,r)!=need) return;
   if(Require_RSI_Divergence && CopyBuffer(g_hRsi,0,1,need,rs)!=need) return;
   if(Require_RSI_Divergence)
      for(int i=0;i<need;i++)
         if(!MathIsValidNumber(rs[i]) || rs[i]==EMPTY_VALUE || rs[i]<0 || rs[i]>100) return;
   g_signalTime=r[0].time;
   g_pivotBiasLong=!Require_Pivot_Bias || r[0].close>g_pivP ||
       (r[0].low<=g_pivS1 && r[0].close>g_pivS1) ||
       (r[0].low<=g_pivS2 && r[0].close>g_pivS2);
   g_pivotBiasShort=!Require_Pivot_Bias || r[0].close<g_pivP ||
       (r[0].high>=g_pivR1 && r[0].close<g_pivR1) ||
       (r[0].high>=g_pivR2 && r[0].close<g_pivR2);
   double lv[7]={g_pivS3,g_pivS2,g_pivS1,g_pivP,g_pivR1,g_pivR2,g_pivR3};
   double key=0;
   bool sweepL=false,sweepS=false;
   double body=MathMax(MathAbs(r[0].close-r[0].open),_Point);
   for(int j=0;j<7;j++)
     {
      if(lv[j]<=0) continue;
      if(key==0 && (MathAbs(r[0].low-lv[j])<=g_pivTol ||
         MathAbs(r[0].high-lv[j])<=g_pivTol || MathAbs(r[0].close-lv[j])<=g_pivTol ||
         (r[0].low<=lv[j] && r[0].high>=lv[j]))) key=lv[j];
      if(r[0].low<lv[j] && r[0].close>lv[j] &&
         MathMin(r[0].open,r[0].close)-r[0].low>=body*Sweep_Wick_Body_Ratio &&
         r[0].open-r[0].close<=0.25*g_atrClosed) sweepL=true;
      if(r[0].high>lv[j] && r[0].close<lv[j] &&
         r[0].high-MathMax(r[0].open,r[0].close)>=body*Sweep_Wick_Body_Ratio &&
         r[0].close-r[0].open<=0.25*g_atrClosed) sweepS=true;
     }
   g_pivClosedHit=key>0;
   bool confL=false,confS=false;
   if(key>0)
     {
      double fast[1];
      bool haveFast=g_hConfirmEma!=INVALID_HANDLE && CopyBuffer(g_hConfirmEma,0,1,1,fast)==1;
      if(!haveFast) return;
      double range=r[0].high-r[0].low;
      confL=r[0].close>r[0].open &&
        ((range>_Point && (MathMin(r[0].open,r[0].close)-r[0].low)/range>=0.25) ||
         r[0].close>=key || r[0].close>=fast[0]);
      confS=r[0].close<r[0].open &&
        ((range>_Point && (r[0].high-MathMax(r[0].open,r[0].close))/range>=0.25) ||
         r[0].close<=key || r[0].close<=fast[0]);
      if(Require_RSI_Divergence)
        {
         confL=false; confS=false;
         // r[0] is signal candle (original shift 1), r[k-1] is original shift k.
         for(int k=Divergence_Min_Separation;k<=Divergence_Lookback;k++)
           {
            int q=k-1;
            bool low=r[q].low<r[q-1].low && r[q].low<=r[q+1].low;
            bool high=r[q].high>r[q-1].high && r[q].high>=r[q+1].high;
            if(low && MathMax(r[q-1].high,r[q+1].high)-r[q].low>=Divergence_Min_ATR*g_atrClosed &&
               r[0].low<r[q].low && rs[0]>rs[q] && r[0].close>r[0].open &&
               (r[0].close>=fast[0] || r[0].close>key)) confL=true;
            if(high && r[q].high-MathMin(r[q-1].low,r[q+1].low)>=Divergence_Min_ATR*g_atrClosed &&
               r[0].high>r[q].high && rs[0]<rs[q] && r[0].close<r[0].open &&
               (r[0].close<=fast[0] || r[0].close<key)) confS=true;
           }
        }
     }
   if(Signal_Mode==TRIGGER_LIVE_TOUCH)
     { g_confirmLong=g_pivTouch; g_confirmShort=g_pivTouch;
       g_triggerLong=g_triggerShort="LIVE TOUCH (provisional)"; }
   else
     {
      bool useSweep=Signal_Mode==TRIGGER_SWEEP || Signal_Mode==TRIGGER_BOTH;
      bool useConf=Signal_Mode==TRIGGER_CONFLUENCE || Signal_Mode==TRIGGER_BOTH;
      g_confirmLong=(useSweep && sweepL) || (useConf && confL);
      g_confirmShort=(useSweep && sweepS) || (useConf && confS);
      g_triggerLong=useSweep && sweepL ? "SWEEP" : useConf && confL ? "CONFLUENCE" : "WAIT";
      g_triggerShort=useSweep && sweepS ? "SWEEP" : useConf && confS ? "CONFLUENCE" : "WAIT";
     }
   g_signalReady=true;
  }

// Record only newly observed setups; no look-ahead historical reconstruction.
void RecordChartArrow()
  {
   if(!Show_Chart_Arrows) return;
   int dir=g_eligLong ? 1 : g_eligShort ? -1 : 0;
   if(dir==0 || g_signalTime<=0) return;
   datetime t=Signal_Mode==TRIGGER_LIVE_TOUCH ? iTime(_Symbol,PERIOD_CURRENT,0) : g_signalTime;
   if(t==g_lastObservedSignal && dir==g_lastObservedDir) return;
   int shift=Signal_Mode==TRIGGER_LIVE_TOUCH ? 0 : 1;
   double y=dir>0 ? iLow(_Symbol,PERIOD_CURRENT,shift) : iHigh(_Symbol,PERIOD_CURRENT,shift);
   double offset=MathMax(g_atrClosed*Arrow_Offset_ATR,10*_Point);
   y+=dir>0 ? -offset : offset;
   string name=ObjName("SIG_"+(string)t+"_"+(string)dir);
   if(ObjectFind(0,name)<0)
     {
      if(!ObjectCreate(0,name,OBJ_ARROW,0,t,y)) return;
      ObjectSetInteger(0,name,OBJPROP_ARROWCODE,dir>0 ? 233 : 234);
      ObjectSetInteger(0,name,OBJPROP_COLOR,dir>0 ? clrLimeGreen : clrRed);
      ObjectSetInteger(0,name,OBJPROP_WIDTH,2);
      ObjectSetInteger(0,name,OBJPROP_SELECTABLE,false);
      ObjectSetString(0,name,OBJPROP_TOOLTIP,StringFormat("Observed %s setup | %s | RSI %.1f | H1 closed EMA stack | not a fill",
                         dir>0 ? "LONG" : "SHORT",dir>0 ? g_triggerLong : g_triggerShort,g_rsiClosed));
      int n=ArraySize(g_arrowNames); ArrayResize(g_arrowNames,n+1); g_arrowNames[n]=name;
      if(n+1>Max_Chart_Arrows)
        { ObjectDelete(0,g_arrowNames[0]); ArrayRemove(g_arrowNames,0,1); }
     }
   g_lastObservedSignal=t; g_lastObservedDir=dir;
  }

//+------------------------------------------------------------------+
//| Swing scan: fixed fractal with Swing_Strength bars each side      |
//+------------------------------------------------------------------+
void ScanSwings()
  {
   g_swHighCount = 0;
   g_swLowCount  = 0;
   ArrayResize(g_swHighPriceArr, 0);
   ArrayResize(g_swHighBarsAgo,  0);
   ArrayResize(g_swLowPriceArr,  0);
   ArrayResize(g_swLowBarsAgo,   0);

   int bars = Bars(_Symbol, PERIOD_CURRENT);
   if(bars < 2 * Swing_Strength + 3) return;

   // Evaluate closed bars only: shift 1 .. lookback.
   int last = (int)MathMin(Swing_Lookback_Bars, bars - 1);
   for(int s = 1 + Swing_Strength; s <= last - Swing_Strength; s++)
     {
      double h = iHigh(_Symbol, PERIOD_CURRENT, s);
      double l = iLow (_Symbol, PERIOD_CURRENT, s);
      if(h <= 0.0 || l <= 0.0) continue;

      bool isHigh = true, isLow = true;
      for(int k = 1; k <= Swing_Strength; k++)
        {
         if(iHigh(_Symbol, PERIOD_CURRENT, s - k) >= h) isHigh = false;
         if(iHigh(_Symbol, PERIOD_CURRENT, s + k) >= h) isHigh = false;
         if(iLow (_Symbol, PERIOD_CURRENT, s - k) <= l) isLow  = false;
         if(iLow (_Symbol, PERIOD_CURRENT, s + k) <= l) isLow  = false;
         if(!isHigh && !isLow) break;
        }

      if(isHigh)
        {
         int idx = g_swHighCount++;
         ArrayResize(g_swHighPriceArr, g_swHighCount);
         ArrayResize(g_swHighBarsAgo,  g_swHighCount);
         g_swHighPriceArr[idx] = h;
         g_swHighBarsAgo[idx]  = s;
        }
      if(isLow)
        {
         int idx = g_swLowCount++;
         ArrayResize(g_swLowPriceArr, g_swLowCount);
         ArrayResize(g_swLowBarsAgo,  g_swLowCount);
         g_swLowPriceArr[idx] = l;
         g_swLowBarsAgo[idx]  = s;
        }
     }
  }

// Lowest swing high strictly above refPrice (nearest obstacle overhead).
double NearestSwingAbove(const double refPrice, int &barsAgoOut)
  {
   double best = 0.0;
   barsAgoOut = -1;
   for(int i = 0; i < g_swHighCount; i++)
      if(g_swHighPriceArr[i] > refPrice)
         if(best == 0.0 || g_swHighPriceArr[i] < best)
           {
            best = g_swHighPriceArr[i];
            barsAgoOut = g_swHighBarsAgo[i];
           }
   return(best);
  }

// Highest swing low strictly below refPrice (nearest obstacle underneath).
double NearestSwingBelow(const double refPrice, int &barsAgoOut)
  {
   double best = 0.0;
   barsAgoOut = -1;
   for(int i = 0; i < g_swLowCount; i++)
      if(g_swLowPriceArr[i] < refPrice)
         if(best == 0.0 || g_swLowPriceArr[i] > best)
           {
            best = g_swLowPriceArr[i];
            barsAgoOut = g_swLowBarsAgo[i];
           }
   return(best);
  }

// Nearest pivot strictly above refPrice (nearest overhead barrier).
bool NearestPivotAbove(const double refPrice, string &labelOut, double &priceOut)
  {
   labelOut = "";
   priceOut = 0.0;
   if(!g_pivReady) return(false);

   double cand[7]  = {g_pivP, g_pivR1, g_pivR2, g_pivS1, g_pivS2, g_pivR3, g_pivS3};
   string names[7] = {"P", "R1", "R2", "S1", "S2", "R3", "S3"};

   double best = 0.0;
   string bestName = "";
   for(int i = 0; i < 7; i++)
      if(cand[i] > 0.0 && cand[i] > refPrice)
         if(best == 0.0 || cand[i] < best) { best = cand[i]; bestName = names[i]; }

   if(best == 0.0) return(false);
   priceOut = best;
   labelOut = bestName;
   return(true);
  }

// Nearest pivot strictly below refPrice (nearest support barrier).
bool NearestPivotBelow(const double refPrice, string &labelOut, double &priceOut)
  {
   labelOut = "";
   priceOut = 0.0;
   if(!g_pivReady) return(false);

   double cand[7]  = {g_pivP, g_pivR1, g_pivR2, g_pivS1, g_pivS2, g_pivR3, g_pivS3};
   string names[7] = {"P", "R1", "R2", "S1", "S2", "R3", "S3"};

   double best = 0.0;
   string bestName = "";
   for(int i = 0; i < 7; i++)
      if(cand[i] > 0.0 && cand[i] < refPrice)
         if(best == 0.0 || cand[i] > best) { best = cand[i]; bestName = names[i]; }

   if(best == 0.0) return(false);
   priceOut = best;
   labelOut = bestName;
   return(true);
  }

//+------------------------------------------------------------------+
//| R maths                                                          |
//+------------------------------------------------------------------+
// roomR = distance from entry to the obstacle, expressed in R.
// PASS   : no obstacle, or the obstacle is at/beyond the required target
// TIGHT  : obstacle sits between 1R and the required target
// BLOCKED: obstacle sits before 1R
string RoomStatusFromR(const double roomR, const double minR)
  {
   if(roomR < 0.0) return("PASS");
   double thresh = MathMax(minR, 1.0);
   if(roomR >= thresh) return("PASS");
   if(roomR >= 1.0)    return("TIGHT");
   return("BLOCKED");
  }

string RoomTextFromR(const double roomR, const double minR)
  {
   if(roomR < 0.0) return("OPEN");
   return(StringFormat("%s %.1fR", RoomStatusFromR(roomR, minR), roomR));
  }

color StatusColor(const string status)
  {
   if(status == "PASS")    return(clrLimeGreen);
   if(status == "BLOCKED") return(clrRed);
   if(status == "TIGHT")   return(clrOrange);
   return(clrSilver);
  }

// Choose the NEARER of the swing and pivot obstacles for a side.
// Returns the nearer positive room in R, or -1.0 when neither exists.
double EffectiveRoom(const double swingRoomR, const double pivRoomR, string &srcOut)
  {
   srcOut = "";
   bool hasS = (swingRoomR >= 0.0);
   bool hasP = (pivRoomR   >= 0.0);

   if(!hasS && !hasP) return(-1.0);
   if(hasS && !hasP)  { srcOut = "swing"; return(swingRoomR); }
   if(!hasS && hasP)  { srcOut = "pivot"; return(pivRoomR); }

   // Prefer the swing on a tie; a closer-than-1R pivot is flagged in the caller.
   if(swingRoomR <= pivRoomR) { srcOut = "swing"; return(swingRoomR); }
   srcOut = "pivot";
   return(pivRoomR);
  }

double EntryPrice(const bool isLong)
  {
   if(Anchor_Mode == ANCHOR_MANUAL_PRICE) return(Anchor_Price);

   if(Anchor_Mode == ANCHOR_LAST_CLOSED_BAR)
     {
      double c = iClose(_Symbol, PERIOD_CURRENT, 1);
      if(c > 0.0) return(c);
     }
   return(isLong ? g_ask : g_bid);
  }

//+------------------------------------------------------------------+
//| Lower-TF price change speed (closed bars of Speed_Timeframe)      |
//| speedPerMin = (close(1) - close(1+k)) / (k * barMinutes)          |
//| Uses only CLOSED lower-TF bars, so the reading cannot repaint.    |
//+------------------------------------------------------------------+
void RefreshSpeed()
  {
   g_speedReady      = false;
   g_speedLastPerMin = 0.0;
   g_speedAvgPerMin  = 0.0;
   if(!Show_Speed) return;

   int tfMin = (int)(PeriodSeconds(Speed_Timeframe) / 60);
   if(tfMin < 1) tfMin = 1;

   int want = (int)MathMax(2, (int)MathMin(Speed_Lookback_Bars, 500));

   MqlRates r[];
   ArraySetAsSeries(r, true);
   int copied = CopyRates(_Symbol, Speed_Timeframe, 1, want, r);
   if(copied < 2) return;                 // history not ready yet

   // r[0] is the newest CLOSED bar, r[copied-1] the oldest of the range.
   double lastStep = r[0].close - r[1].close;
   double spanStep = r[0].close - r[copied - 1].close;

   g_speedLastPerMin = lastStep / (double)tfMin;
   g_speedAvgPerMin  = spanStep / (double)((copied - 1) * tfMin);
   g_speedReady      = true;
  }

//+------------------------------------------------------------------+
//| Single evaluation pass: quotes, stop, room, friction, eligibility  |
//| Everything the HUD, the row colours and the arrow use comes from   |
//| here, so the three can never disagree.                            |
//+------------------------------------------------------------------+
//+------------------------------------------------------------------+
//| v1.48 daily dead-zone gate (read-only parity with the live EA).  |
//| Pauses NEW manual setups when the prior completed D1 range is    |
//| below N x D1 ATR (low-range chop). Evaluated once per D1 day and |
//| cached only after valid D1 history/ATR; unavailable data waits. |
//| only reports state and never places, modifies or closes orders.  |
//+------------------------------------------------------------------+
void UpdateDailyGate()
  {
   g_gateReady = false;
   g_dailyRangeOk = false;
   if(!Daily_Gate_Enabled || Min_Daily_Range_ATR_Mult <= 0.0)
     {
      g_dailyRangeOk = true; g_gateReady = true;
      return;
     }
   if(g_hAtrD1 == INVALID_HANDLE) return;

   MqlRates d1[];
   ArraySetAsSeries(d1, true);
   if(CopyRates(_Symbol, PERIOD_D1, 1, 1, d1) < 1) return;
   datetime d1Time = d1[0].time;

   if(!RRCPositive(d1[0].high) || !RRCPositive(d1[0].low) || d1[0].high<d1[0].low || d1Time<=0) return;
   if(d1Time == g_gateCachedD1)
     {
      g_dailyRangeOk=RRCDailyPass(d1[0].high,d1[0].low,g_d1Atr,Min_Daily_Range_ATR_Mult);
      g_gateReady = true; return;
     }

   double prevRange = d1[0].high - d1[0].low;
   double atrD1 = 0.0;
   double buf[];
   if(CopyBuffer(g_hAtrD1, 0, 1, 1, buf) == 1) atrD1 = buf[0];
   if(!RRCPositive(atrD1)) return; // Retry on next tick; never cache an unavailable ATR.

   g_prevD1Range  = prevRange;
   g_d1Atr        = atrD1;
   g_dailyRangeOk = RRCDailyPass(d1[0].high,d1[0].low,atrD1,Min_Daily_Range_ATR_Mult);
   g_gateCachedD1 = d1Time;
   g_gateReady    = true;

   if(!g_dailyRangeOk && Log_Daily_Gate && g_deadZoneLogged != d1Time)
     {
      g_deadZoneLogged = d1Time;
      PrintFormat("Scalp_1R_Room_Check: Dead-zone active: prev D1 range (%.2f) < %.2fx D1 ATR (%.2f). Manual setups paused for this D1 day.",
                  prevRange, Min_Daily_Range_ATR_Mult, Min_Daily_Range_ATR_Mult * atrD1);
     }
  }

//+------------------------------------------------------------------+
//| H1-bias-gated trigger bias                                       |
//| The trigger bias is published only once the H1 EMA trend bias is  |
//| confirmed (directional stack), the closed-bar trigger and the     |
//| pivot-bias filter agree, and the signal candle is at or after the  |
//| H1 bar the bias was read from. Before that it stays hidden or is  |
//| shown as a WAITING stage line. Nothing is published early.        |
//+------------------------------------------------------------------+
void RefreshTriggerBias()
  {
   g_tbArmed   = false;
   g_tbDir     = DIR_NONE;
   g_tbTrigger = "";
   g_tbTime    = 0;
   g_tbColor   = clrSilver;
   g_tbStage   = "H1 trend bias not confirmed";

   if(!Trigger_Bias_Enabled) return;

   // The H1 trend bias must be confirmed: a directional EMA stack.
   if(g_dir == DIR_UNAVAILABLE || g_dir == DIR_NONE)
     { g_tbStage = "H1 EMA data unavailable"; return; }
   if(g_dir == DIR_NEUTRAL)
     { g_tbStage = "H1 EMA stack neutral - no trend bias"; g_tbColor = clrGoldenrod; return; }

   if(!Trigger_Bias_AfterH1Bias)
     { g_tbStage = "waiting for trigger (H1 bias gate disabled)"; g_tbColor = clrSilver; }

   bool isLong = (g_dir == DIR_LONG);
   g_tbDir   = isLong ? DIR_LONG : DIR_SHORT;
   g_tbColor = clrGoldenrod;
   if(Trigger_Bias_AfterH1Bias)
      g_tbStage = StringFormat("%s H1 bias confirmed - waiting for trigger", isLong ? "LONG" : "SHORT");

   bool confirm = isLong ? g_confirmLong : g_confirmShort;
   bool pivBias = isLong ? g_pivotBiasLong : g_pivotBiasShort;

   if(!confirm) return;                       // bias set, trigger not in yet

   if(!pivBias)
     {
      g_tbStage = StringFormat("%s trigger held by pivot bias filter", isLong ? "LONG" : "SHORT");
      g_tbColor = clrOrange;
      return;
     }

   // Non-repainting guard: the trigger candle must not precede the H1 bar
   // the bias was read from, so the bias was already known when it closed.
   if(Trigger_Bias_AfterH1Bias &&
      (g_signalTime <= 0 || g_dirH1Time <= 0 || g_signalTime < g_dirH1Time))
     {
      g_tbStage = StringFormat("%s trigger precedes H1 bias bar - waiting", isLong ? "LONG" : "SHORT");
      g_tbColor = clrGoldenrod;
      return;
     }

   // Publish the trigger bias only now.
   g_tbArmed  = true;
   g_tbTime   = g_signalTime;
   g_tbTrigger = isLong ? g_triggerLong : g_triggerShort;
   g_tbStage  = StringFormat("%s (%s)", isLong ? "LONG" : "SHORT",
                             (StringLen(g_tbTrigger) > 0 && g_tbTrigger != "WAIT") ? g_tbTrigger : "TRIGGER");
   g_tbColor  = clrLimeGreen;
  }

// Fill the HUD trigger-bias row. An empty text means the row is held back
// until the H1 bias confirms (used when Trigger_Bias_ShowStage is false).
void TriggerBiasRow(string &text, color &col)
  {
   text = "";
   col  = clrSilver;
   if(!Trigger_Bias_Enabled) return;

   if(g_tbArmed)
     {
      text = StringFormat("Trigger bias: %s confirmed @ %s",
                          g_tbStage, TimeToString(g_tbTime, TIME_DATE|TIME_MINUTES));
      col  = clrLimeGreen;
      return;
     }

   if(!Trigger_Bias_ShowStage) return;   // hold the row until the bias confirms
   text = "Trigger bias: WAITING - " + g_tbStage;
   col  = g_tbColor;
  }

void EvaluateStrategy()
  {
   //--- quotes -----------------------------------------------------
   MqlTick quote; bool copied=SymbolInfoTick(_Symbol,quote);
   datetime now=TimeTradeServer(); if(now<=0) now=TimeCurrent();
   g_ask = copied ? quote.ask : 0;
   g_bid = copied ? quote.bid : 0;
   double pt = _Point;
   if(pt <= 0.0) pt = 0.00001;
   g_haveQuote    = copied && RRCFreshQuote(g_bid,g_ask,(long)quote.time,(long)now,Quote_Max_Age_Sec);
   g_spreadPrice  = g_haveQuote ? (g_ask - g_bid) : 0.0;
   g_spreadPts    = g_spreadPrice / pt;

   //--- stop and friction ------------------------------------------
   g_baseStop = (Fixed_Stop_Points > 0) ? (Fixed_Stop_Points * pt)
                                        : (Stop_ATR_Mult * g_atrClosed);
   g_haveStop = (g_baseStop > 0.0);

   // Effective 1R includes the current spread, so friction is inside the R.
   g_effStop   = g_haveStop ? (g_baseStop + g_spreadPrice) : 0.0;
   g_spreadPct = (g_haveStop && g_effStop > 0.0) ? (g_spreadPrice / g_effStop * 100.0) : 0.0;
   g_rToAtr    = (g_haveStop && g_atrClosed > 0.0) ? (g_effStop / g_atrClosed) : 0.0;
   g_fricOk    = (g_haveStop && g_spreadPct <= Max_Spread_To_Stop_Pct);

   //--- 1R projection ----------------------------------------------
   g_haveLevels  = (g_haveStop && g_haveQuote);
   g_longEntry   = EntryPrice(true);
   g_shortEntry  = EntryPrice(false);
   g_long1R      = g_haveLevels ? g_longEntry  + g_effStop : 0.0;
   g_longTgt     = g_haveLevels ? g_longEntry  + g_effStop * Min_Target_R : 0.0;
   g_longStop    = g_haveLevels ? g_longEntry  - g_effStop : 0.0;
   g_short1R     = g_haveLevels ? g_shortEntry - g_effStop : 0.0;
   g_shortTgt    = g_haveLevels ? g_shortEntry - g_effStop * Min_Target_R : 0.0;
   g_shortStop   = g_haveLevels ? g_shortEntry + g_effStop : 0.0;

   //--- room: nearest opposing swing and nearest D1 pivot ----------
   int shAgo = -1, slAgo = -1;
   g_swHighPrice = g_haveQuote ? NearestSwingAbove(g_ask, shAgo) : 0.0;
   g_swLowPrice  = g_haveQuote ? NearestSwingBelow(g_bid, slAgo) : 0.0;

   g_longSwingRoomR  = (g_haveLevels && g_swHighPrice > 0.0)
                       ? ((g_swHighPrice - g_longEntry) / g_effStop) : -1.0;
   g_shortSwingRoomR = (g_haveLevels && g_swLowPrice > 0.0)
                       ? ((g_shortEntry - g_swLowPrice) / g_effStop) : -1.0;

   string upName = "", dnName = "";
   double upPrice = 0.0, dnPrice = 0.0;
   g_pivUpFound = (g_haveLevels && g_pivReady) ? NearestPivotAbove(g_longEntry,  upName, upPrice) : false;
   g_pivDnFound = (g_haveLevels && g_pivReady) ? NearestPivotBelow(g_shortEntry, dnName, dnPrice) : false;
   g_pivUpName  = upName;
   g_pivDnName  = dnName;
   g_pivUpPrice = upPrice;
   g_pivDnPrice = dnPrice;

   g_longPivRoomR  = g_pivUpFound ? ((g_pivUpPrice - g_longEntry)  / g_effStop) : -1.0;
   g_shortPivRoomR = g_pivDnFound ? ((g_shortEntry - g_pivDnPrice) / g_effStop) : -1.0;

   g_longRoomR  = EffectiveRoom(g_longSwingRoomR,  g_longPivRoomR,  g_longRoomSrc);
   g_shortRoomR = EffectiveRoom(g_shortSwingRoomR, g_shortPivRoomR, g_shortRoomSrc);

   g_longRoomStatus  = !g_haveLevels ? "N/A" : RoomStatusFromR(g_longRoomR,  Min_Target_R);
   g_shortRoomStatus = !g_haveLevels ? "N/A" : RoomStatusFromR(g_shortRoomR, Min_Target_R);

   //--- pivot touch (must be re-tested with fresh quotes) -----------
   EvaluatePivotTouch();
   if(Signal_Mode==TRIGGER_LIVE_TOUCH || !g_signalReady ||
      g_signalTime!=iTime(_Symbol,PERIOD_CURRENT,1)) RefreshConfirmation();

   //--- eligibility: DIRECTION -> PIVOT TOUCH -> RSI ---------------
   // Room and friction only join the gate when the owner sets Room_Role=GATE.
   g_eligLong   = false;
   g_eligShort  = false;
   g_blockLong  = "";
   g_blockShort = "";

   bool roomGate = (Room_Role == ROOM_ROLE_GATE);

   if(g_dir == DIR_UNAVAILABLE || g_dir == DIR_NONE)
        {
         g_blockLong = g_blockShort = "H1 EMA data unavailable";
        }
   else if(g_dir == DIR_NEUTRAL) { g_blockLong = g_blockShort = "H1 EMA stack neutral"; }

   // LONG chain
   if(g_dir == DIR_LONG)
     {
      if(Daily_Gate_Enabled && Daily_Gate_Role == GATE_ROLE_GATE && !g_gateReady)
                                   g_blockLong = "daily ATR/history unavailable";
      else if(Daily_Gate_Enabled && Daily_Gate_Role == GATE_ROLE_GATE && !g_dailyRangeOk)
                                   g_blockLong = StringFormat("daily dead-zone: prev D1 range %.0f < %.2fx D1 ATR", g_prevD1Range, Min_Daily_Range_ATR_Mult);
      else if(!g_pivReady)         g_blockLong = "pivot data unavailable";
      else if(!g_haveQuote)        g_blockLong = "quote unavailable";
      else if(!g_signalReady)      g_blockLong = "confirmation data unavailable";
      else if(!g_confirmLong)      g_blockLong = "waiting for pivot confirmation";
      else if(!g_pivotBiasLong)    g_blockLong = "pivot bias filter";
      else if(!g_rsiReady)         g_blockLong = "RSI data unavailable";
      else if(!g_longRsiOk)        g_blockLong = StringFormat("RSI %.1f outside %.0f..%.0f", g_rsiClosed, RSI_Min_Long, RSI_Max_Long);
      else if(!g_haveLevels)       g_blockLong = "stop data unavailable";
      else if(roomGate && g_longRoomStatus != "PASS")
                                   g_blockLong = StringFormat("room %s", g_longRoomStatus);
      else if(roomGate && !g_fricOk) g_blockLong = StringFormat("friction %.1f%%", g_spreadPct);
      else                         g_eligLong = true;
     }

   // SHORT chain
   if(g_dir == DIR_SHORT)
     {
      if(Daily_Gate_Enabled && Daily_Gate_Role == GATE_ROLE_GATE && !g_gateReady)
                                   g_blockShort = "daily ATR/history unavailable";
      else if(Daily_Gate_Enabled && Daily_Gate_Role == GATE_ROLE_GATE && !g_dailyRangeOk)
                                   g_blockShort = StringFormat("daily dead-zone: prev D1 range %.0f < %.2fx D1 ATR", g_prevD1Range, Min_Daily_Range_ATR_Mult);
      else if(!g_pivReady)         g_blockShort = "pivot data unavailable";
      else if(!g_haveQuote)        g_blockShort = "quote unavailable";
      else if(!g_signalReady)      g_blockShort = "confirmation data unavailable";
      else if(!g_confirmShort)     g_blockShort = "waiting for pivot confirmation";
      else if(!g_pivotBiasShort)   g_blockShort = "pivot bias filter";
      else if(!g_rsiReady)         g_blockShort = "RSI data unavailable";
      else if(!g_shortRsiOk)       g_blockShort = StringFormat("RSI %.1f outside %.0f..%.0f", g_rsiClosed, RSI_Min_Short, RSI_Max_Short);
      else if(!g_haveLevels)       g_blockShort = "stop data unavailable";
      else if(roomGate && g_shortRoomStatus != "PASS")
                                   g_blockShort = StringFormat("room %s", g_shortRoomStatus);
      else if(roomGate && !g_fricOk) g_blockShort = StringFormat("friction %.1f%%", g_spreadPct);
      else                         g_eligShort = true;
     }
  }

//+------------------------------------------------------------------+
//| Signal Bus v2 producer (signal-only)                             |
//|                                                                  |
//| Contract: schema_ver,signal_id,event_time,bar_time,symbol,tf,    |
//| strategy,source_tag,direction,status,score,entry,sl,tp,          |
//| valid_until. Identity is symbol|strategy|bar_time|BUY_or_SELL.   |
//| This block publishes the SAME shared eligibility that drives the |
//| HUD arrow. It places no orders and manages no positions.         |
//+------------------------------------------------------------------+
int UsEasternOffsetSec(const datetime refTime)
  {
   MqlDateTime dt;
   TimeToStruct(refTime, dt);
   int year = dt.year;

   // DST starts 02:00 local EST on the second Sunday of March = 07:00 UTC
   MqlDateTime m;
   ZeroMemory(m);
   m.year = year; m.mon = 3; m.day = 1;
   TimeToStruct(StructToTime(m), m);
   m.day  = ((7 - m.day_of_week) % 7 + 1) + 7;
   m.hour = 7; m.min = 0; m.sec = 0;
   datetime dstStartUtc = StructToTime(m);

   // DST ends 02:00 local EDT on the first Sunday of November = 06:00 UTC
   ZeroMemory(m);
   m.year = year; m.mon = 11; m.day = 1;
   TimeToStruct(StructToTime(m), m);
   m.day  = (7 - m.day_of_week) % 7 + 1;
   m.hour = 6; m.min = 0; m.sec = 0;
   datetime dstEndUtc = StructToTime(m);

   return (refTime >= dstStartUtc && refTime < dstEndUtc) ? (-4 * 3600) : (-5 * 3600);
  }

long BusNyShiftSeconds(const datetime anchorServerTime)
  {
   if(!Bus_AutoDstNY)
      return (long)Bus_NYServerShift * 3600;

   if(MQLInfoInteger(MQL_TESTER)) return (long)Bus_NYServerShift * 3600;
   datetime nowSrv = TimeTradeServer();
   datetime nowGmt = TimeGMT();
   if(nowSrv <= 0 || nowGmt <= 0)
      return (long)Bus_NYServerShift * 3600;

   long srvMinusGmt = (long)MathRound((double)((long)nowSrv - (long)nowGmt) / 900.0) * 900;
   datetime anchor  = (anchorServerTime > 0) ? anchorServerTime : nowSrv;
   long nyMinusGmt  = (long)UsEasternOffsetSec((datetime)((long)anchor - srvMinusGmt));
   return nyMinusGmt - srvMinusGmt;
  }

string BusNyDate(const datetime serverTime)
  {
   datetime ny = (datetime)((long)serverTime + BusNyShiftSeconds(serverTime));
   MqlDateTime t;
   TimeToStruct(ny, t);
   return StringFormat("%04d-%02d-%02d", t.year, t.mon, t.day);
  }

string BusStamp(const datetime t) { return TimeToString(t, TIME_DATE | TIME_SECONDS); }

int BusCommonFlag() { return Bus_CommonFolder ? FILE_COMMON : 0; }

void BusHeartbeat()
  {
   if(!Bus_Enabled) return;
   int h = FileOpen("Heartbeat_" + Bus_SourceTag + ".csv",
                    FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_SHARE_READ | BusCommonFlag());
   if(h == INVALID_HANDLE) { PrintFormat("R1RRC_HEARTBEAT_WRITE_FAILED err=%d", GetLastError()); return; }
   FileWriteString(h, IntegerToString((long)TimeLocal()));
   FileFlush(h);
   FileClose(h);
  }

// Mechanical composite of the same gates that produced eligibility.
// It is a ranking aid, not a probability or a performance estimate.
int BusScore()
  {
   int score = 60;                                   // eligible-setup floor
   string trig = g_eligLong ? g_triggerLong : g_triggerShort;
   if(trig == "SWEEP")                score += 10;   // closed-bar sweep rejection
   else if(trig == "CONFLUENCE")      score += 5;
   string room = g_eligLong ? g_longRoomStatus : g_shortRoomStatus;
   if(room == "PASS")                 score += 10;
   if(g_fricOk)                       score += 10;
   if(g_tbArmed)                      score += 10;   // H1 bias and trigger agree
   return MathMin(score, 100);
  }

string BusStatus(const int score)
  {
   if(score >= 78) return "PRIME";
   if(score >= 60) return "GOOD";
   return "WATCH";
  }

void BusAlertPublished(const bool preview)
  {
   string dirTag = (g_busPendingDir == DIR_LONG) ? "BUY" : "SELL";
   string msg = StringFormat("[%s] %s %s | score=%d status=%s | entry=%s SL=%s TP=%s | expires=%s",
                             _Symbol, Bus_StrategyId, dirTag, g_busPendingScore, BusStatus(g_busPendingScore),
                             FmtPrice(g_busPendingEntry), FmtPrice(g_busPendingSl), FmtPrice(g_busPendingTp),
                             BusStamp(g_busPendingBar + PeriodSeconds(PERIOD_CURRENT) + Bus_ValiditySec));
   Print(preview ? "R1RRC_SIGNAL_PREVIEW " : "R1RRC_SIGNAL_ALERT ", msg);
   if(Bus_PopupAlert) Alert(msg);
   if(Bus_PushAlert && !SendNotification(msg))
      PrintFormat("R1RRC_NOTIFICATION_FAILED err=%d; CSV delivery unaffected", GetLastError());
  }

bool BusEmitRow()
  {
   datetime barClose = g_busPendingBar + PeriodSeconds(PERIOD_CURRENT);
   datetime nowSrv   = TimeTradeServer();
   if(nowSrv <= 0) nowSrv = TimeCurrent();
   if(nowSrv >= barClose + Bus_ValiditySec) return false;   // expired before it could be written

   string dirTag = (g_busPendingDir == DIR_LONG) ? "BUY" : "SELL";
   string name   = "Signals_" + Bus_SourceTag + "_" + BusNyDate(g_busPendingBar) + ".csv";

   ResetLastError();
   int h = FileOpen(name, FILE_READ | FILE_WRITE | FILE_CSV | FILE_ANSI | FILE_SHARE_READ | BusCommonFlag(), ',', CP_UTF8);
   if(h == INVALID_HANDLE) { PrintFormat("R1RRC_CSV_OPEN_FAILED %s err=%d", name, GetLastError()); return false; }

   if(FileSize(h) == 0)
     {
      if(FileWrite(h, "schema_ver", "signal_id", "event_time", "bar_time", "symbol", "tf", "strategy",
                   "source_tag", "direction", "status", "score", "entry", "sl", "tp", "valid_until") == 0)
        { FileClose(h); return false; }
     }
   FileSeek(h, 0, SEEK_END);

   string id = _Symbol + "|" + Bus_StrategyId + "|" + IntegerToString((long)g_busPendingBar) + "|" + dirTag;
   uint written = FileWrite(h, "2", id, BusStamp(nowSrv), BusStamp(g_busPendingBar), _Symbol,
                            TfShort(PERIOD_CURRENT), Bus_StrategyId, Bus_SourceTag, dirTag,
                            BusStatus(g_busPendingScore), g_busPendingScore,
                            FmtPrice(g_busPendingEntry), FmtPrice(g_busPendingSl), FmtPrice(g_busPendingTp),
                            BusStamp(barClose + Bus_ValiditySec));
   FileFlush(h);
   int err = GetLastError();
   FileClose(h);
   if(written == 0 || err != 0) { PrintFormat("R1RRC_CSV_WRITE_FAILED id=%s err=%d", id, err); return false; }

   BusAlertPublished(false);
   PrintFormat("R1RRC_SIGNAL_PUBLISHED id=%s score=%d trigger=%s entry=%.8f sl=%.8f tp=%.8f",
               id, g_busPendingScore, g_busPendingTrigger, g_busPendingEntry, g_busPendingSl, g_busPendingTp);
   return true;
  }

// Called once per evaluation pass, after EvaluateStrategy().
void BusPublish()
  {
   if(!Bus_Enabled) return;

   // A failed write is retried on the next pass while the row is still valid.
   if(g_busPending)
     {
      if(BusEmitRow()) { g_busPending = false; g_busReason = "PUBLISHED"; }
      else
        {
         datetime barClose = g_busPendingBar + PeriodSeconds(PERIOD_CURRENT);
         datetime nowSrv   = TimeTradeServer();
         if(nowSrv <= 0) nowSrv = TimeCurrent();
         if(nowSrv >= barClose + Bus_ValiditySec)
           {
            // The row expired unwritten; release the slot so later setups can publish.
            g_busPending = false;
            g_busReason  = "CSV_WRITE_EXPIRED";
            PrintFormat("R1RRC_CSV_WRITE_EXPIRED bar=%s; row dropped, later setups unaffected",
                        BusStamp(g_busPendingBar));
           }
         else
            g_busReason = "CSV_WRITE_RETRY";
        }
      return;
     }

   if(!g_eligLong && !g_eligShort) { g_busReason = "NO_ELIGIBLE_SETUP"; return; }
   if(g_signalTime <= 0)           { g_busReason = "NO_SIGNAL_BAR"; return; }

   // Live touch is provisional and can disappear; the bus contract is closed-bar only.
   if(Signal_Mode == TRIGGER_LIVE_TOUCH) { g_busReason = "LIVE_TOUCH_NOT_PUBLISHED"; return; }

   int dir = g_eligLong ? DIR_LONG : DIR_SHORT;
   if(g_busLastBar == g_signalTime && g_busLastDir == dir) { g_busReason = "ALREADY_PUBLISHED"; return; }

   g_busPendingBar     = g_signalTime;
   g_busPendingDir     = dir;
   g_busPendingEntry   = (dir == DIR_LONG) ? g_longEntry : g_shortEntry;
   g_busPendingSl      = (dir == DIR_LONG) ? g_longStop  : g_shortStop;
   g_busPendingTp      = (dir == DIR_LONG) ? g_longTgt   : g_shortTgt;
   g_busPendingTrigger = (dir == DIR_LONG) ? g_triggerLong : g_triggerShort;
   g_busPendingScore   = BusScore();
   g_busPending        = true;
   // Claim the bar now: the pending slot is the dedup guard, so a retry that
   // succeeds later cannot publish the same bar a second time.
   g_busLastBar        = g_busPendingBar;
   g_busLastDir        = dir;

   if(BusEmitRow())
     {
      g_busPending = false;
      g_busReason  = "PUBLISHED";
     }
   else
      g_busReason = "CSV_WRITE_RETRY";
  }

//+------------------------------------------------------------------+
//| One alert per setup: direction + pivot level + direction-TF bar   |
//+------------------------------------------------------------------+
void MaybeAlert()
  {
   if(!Enable_Alerts) return;
   if(!g_eligLong && !g_eligShort) return;
   if(g_signalTime <= 0) return;

   int dir   = g_eligLong ? DIR_LONG : DIR_SHORT;
   int pivIdx = Signal_Mode==TRIGGER_LIVE_TOUCH ? g_pivTouchIdx : -1;
   datetime setupTime=Signal_Mode==TRIGGER_LIVE_TOUCH ? iTime(_Symbol,PERIOD_CURRENT,0) : g_signalTime;

   bool sameSetup = (g_alertH1Time == setupTime &&
                     g_alertDir    == dir &&
                     g_alertPivIdx == pivIdx);
   if(sameSetup) return;

   g_alertH1Time = setupTime;
   g_alertDir    = dir;
   g_alertPivIdx = pivIdx;

   string txt = StringFormat("%s %s %s setup: closed H1 EMA stack, %s, RSI %.1f (observed, not a fill)",
                     _Symbol,TfShort(PERIOD_CURRENT),dir==DIR_LONG ? "LONG" : "SHORT",
                     dir==DIR_LONG ? g_triggerLong : g_triggerShort,g_rsiClosed);
   if(Alert_Popup) Alert(txt);
   if(Alert_Sound && StringLen(Alert_SoundFile) > 0) PlaySound(Alert_SoundFile);

   Print("Scalp_1R_Room_Check: ", txt);
  }

//+------------------------------------------------------------------+
//| Append one HUD row (text plus its colour) to the panel arrays    |
//+------------------------------------------------------------------+
void PushRow(string &txt[], color &clr[], int &n, const string text, const color col)
  {
   if(n < 0 || n >= ArraySize(txt) || n >= ArraySize(clr)) return;
   txt[n] = text;
   clr[n] = col;
   n++;
  }

//+------------------------------------------------------------------+
//| HUD + level rendering (called every tick; objects updated only)  |
//+------------------------------------------------------------------+
void RenderAll()
  {
   double ask = g_ask;
   double bid = g_bid;
   double pt  = _Point;
   if(pt <= 0.0) pt = 0.00001;

   string longRoomText  = RoomTextFromR(g_longRoomR,  Min_Target_R);
   string shortRoomText = RoomTextFromR(g_shortRoomR, Min_Target_R);

   string pivUpTxt = g_pivUpFound ? StringFormat("%s %.1fR", g_pivUpName, g_longPivRoomR)  : "none";
   string pivDnTxt = g_pivDnFound ? StringFormat("%s %.1fR", g_pivDnName, g_shortPivRoomR) : "none";

   string verdict;
   color  verdictClr;
   if(!g_haveLevels)                        { verdict = "WAIT - insufficient data";       verdictClr = clrSilver; }
      else if(g_dir == DIR_UNAVAILABLE || g_dir == DIR_NONE)
                                               { verdict = "DATA UNAVAILABLE - H1 EMAs";    verdictClr = clrSilver; }
      else if(g_dir == DIR_NEUTRAL)            { verdict = "WAIT - H1 EMA stack neutral";   verdictClr = clrGoldenrod; }
      else if(g_eligLong)                      { verdict = "LONG SETUP READY";              verdictClr = clrLimeGreen; }
      else if(g_eligShort)                     { verdict = "SHORT SETUP READY";             verdictClr = clrLimeGreen; }
      else if(g_dir == DIR_LONG)               { verdict = "LONG blocked: " + g_blockLong;  verdictClr = clrOrange; }
      else                                     { verdict = "SHORT blocked: " + g_blockShort; verdictClr = clrOrange; }

   //--- build the HUD text -----------------------------------------
   string L[];
   color  rowClr[];
   ArrayResize(L, 24);
   ArrayResize(rowClr, 24);
   int n = 0;

   PushRow(L, rowClr, n, "SCALP 3-INDICATOR CHECKER  v"+RRC_DISPLAY_VERSION, clrWhite);

   // 1) DIRECTION
   PushRow(L, rowClr, n,
              (g_dir == DIR_UNAVAILABLE || g_dir == DIR_NONE)
              ? StringFormat("H1 EMA %d/%d/%d direction: %s",
                             EMA_Fast_Period, EMA_Mid_Period, EMA_Slow_Period, DirLabel())
           : StringFormat("H1 EMA %d/%d/%d direction: %s  (%s/%s/%s)",
                          EMA_Fast_Period, EMA_Mid_Period, EMA_Slow_Period, DirLabel(),
                          FmtPrice(g_dirFast), FmtPrice(g_dirMid), FmtPrice(g_dirSlow)),
           DirColor());

   // 1b) TRIGGER BIAS - published only after the H1 trend bias confirms
   if(Trigger_Bias_Enabled)
     {
      string tbText; color tbColor;
      TriggerBiasRow(tbText, tbColor);
      if(StringLen(tbText) > 0) PushRow(L, rowClr, n, tbText, tbColor);
     }

   // 2) LOCATION
   PushRow(L, rowClr, n,
           !g_pivReady
           ? "Pivot location: DATA UNAVAILABLE"
           : StringFormat("Live pivot proximity: %s @ %s  px %s  dist %.0f pts  -> %s%s",
                          (g_pivTouchName == "" ? "none" : g_pivTouchName),
                          FmtPrice(g_pivTouchPrice), FmtPrice(bid),
                          (g_pivTouchName == "" ? 0.0 : g_pivTouchDist / pt),
                          PivStateLabel(),
                          g_pivTouch ? (g_pivTouchByBar ? " (bar)" : " (px)") : ""),
           PivStateColor());

   // 3) RSI - directional thresholds
   PushRow(L, rowClr, n,
           !g_rsiReady
           ? StringFormat("RSI(%d): DATA UNAVAILABLE", RSI_Period)
           : StringFormat("RSI(%d) %.1f | L %s (%.0f..%.0f) | S %s (%.0f..%.0f)",
                          RSI_Period, g_rsiClosed,
                          RsiStateLabel(true), RSI_Min_Long, RSI_Max_Long,
                          RsiStateLabel(false), RSI_Min_Short, RSI_Max_Short),
           (g_rsiReady ? ((g_dir==DIR_LONG ? g_longRsiOk : g_dir==DIR_SHORT ? g_shortRsiOk : false) ? clrLimeGreen : clrSilver) : clrSilver));

   PushRow(L,rowClr,n,StringFormat("Confirm %s | L %s | S %s | divergence %s (confluence)",
           EnumToString(Signal_Mode),g_triggerLong,g_triggerShort,Require_RSI_Divergence ? "ON" : "OFF"),clrSilver);
   PushRow(L,rowClr,n,StringFormat("Pivot bias L %s / S %s | signal candle %s",
           g_pivotBiasLong ? "PASS" : "BLOCK",g_pivotBiasShort ? "PASS" : "BLOCK",
           TimeToString(g_signalTime,TIME_DATE|TIME_MINUTES)),clrSilver);

   // 4) pivot obstacle, kept as a separate measurement
   PushRow(L, rowClr, n,
           !g_pivReady
           ? "Pivot obstacle: DATA UNAVAILABLE"
           : StringFormat("Pivot obstacle  Up: %s  |  Dn: %s  (P %s)",
                          pivUpTxt, pivDnTxt, FmtPrice(g_pivP)),
           clrGoldenrod);

   // 5) ROOM
   PushRow(L, rowClr, n,
           !g_haveLevels
           ? "Room: n/a (stop not readable yet)"
           : StringFormat("Room  LONG %-11s %-5s | SHORT %-11s %-5s | need %.1fR",
                          longRoomText, (g_longRoomSrc  == "" ? "none" : g_longRoomSrc),
                          shortRoomText, (g_shortRoomSrc == "" ? "none" : g_shortRoomSrc),
                          Min_Target_R),
           clrSilver);

   // 6) FRICTION
   PushRow(L, rowClr, n,
           !g_haveStop
           ? "Friction: spread/stop n/a (ATR not ready)"
           : StringFormat("Friction: spread/stop %.1f%% -> %s (limit %.1f%%)",
                          g_spreadPct, (g_fricOk ? "PASS" : "FAIL"), Max_Spread_To_Stop_Pct),
           StatusColor(g_fricOk ? "PASS" : "BLOCKED"));

   PushRow(L, rowClr, n,
           StringFormat("  role: %s | spread %.0f pts | bid %s ask %s",
                        (Room_Role == ROOM_ROLE_GATE ? "GATE" : "INFO only"),
                        g_spreadPts, FmtPrice(bid), FmtPrice(ask)),
           clrDimGray);

   // 5b) v1.48 daily dead-zone gate (parity with the live EA entry filter)
   PushRow(L, rowClr, n,
           (!Daily_Gate_Enabled || Min_Daily_Range_ATR_Mult <= 0.0)
           ? "Daily gate: OFF (v1.48 parity disabled)"
           : StringFormat("Daily gate: %-9s prev D1 range %s vs %.2fx ATR%d %s  %s",
                          (g_dailyRangeOk ? "OPEN" : "DEAD-ZONE"),
                          FmtPrice(g_prevD1Range), Min_Daily_Range_ATR_Mult, D1_ATR_Period,
                          FmtPrice(g_d1Atr),
                          (Daily_Gate_Role == GATE_ROLE_GATE ? "[GATE]" : "[info]")),
           (!Daily_Gate_Enabled || Min_Daily_Range_ATR_Mult <= 0.0) ? clrDimGray
              : (g_dailyRangeOk ? clrLimeGreen : clrOrange));

   // 7) stop / 1R geometry
   PushRow(L, rowClr, n,
           g_haveStop
           ? StringFormat("Base stop %.0f pts | ATR%d %.0f | Eff 1R %.0f pts | 1R/ATR %.2f",
                          g_baseStop / pt, ATR_Period, g_atrClosed / pt, g_effStop / pt, g_rToAtr)
           : "Base stop n/a",
           clrSilver);

   // 8) directional rows - colour comes from the shared eligibility
   PushRow(L, rowClr, n,
           g_haveLevels
           ? StringFormat("LONG  dir %-6s piv %-5s rsi %-9s | 1R %s  stop %s | room %s",
                          (g_dir == DIR_LONG ? "PASS" : "-"),
                          (g_confirmLong ? "PASS" : "-"),
                          RsiStateLabel(true),
                          FmtPrice(g_long1R), FmtPrice(g_longStop), longRoomText)
           : "LONG  n/a",
           g_eligLong ? clrLimeGreen : (g_dir == DIR_SHORT ? clrSilver : clrOrange));

   PushRow(L, rowClr, n,
           g_haveLevels
           ? StringFormat("SHORT dir %-6s piv %-5s rsi %-9s | 1R %s  stop %s | room %s",
                          (g_dir == DIR_SHORT ? "PASS" : "-"),
                          (g_confirmShort ? "PASS" : "-"),
                          RsiStateLabel(false),
                          FmtPrice(g_short1R), FmtPrice(g_shortStop), shortRoomText)
           : "SHORT n/a",
           g_eligShort ? clrLimeGreen : (g_dir == DIR_LONG ? clrSilver : clrOrange));

   // 9) closed-bar confirmation diagnostic (not the trigger)
   PushRow(L, rowClr, n,
           g_pivClosedHit
           ? "Closed-bar pivot interaction: YES (used by confirmation modes)"
           : "Closed-bar pivot interaction: NO",
           (g_pivClosedHit ? clrSteelBlue : clrDimGray));

   // 10) an intraday speed diagnostic
   if(Show_Speed)
      PushRow(L, rowClr, n, StringFormat("Speed %s %s/min  last %s  avg%d %s",
                        TfShort(Speed_Timeframe), QuoteCcy(),
                        FmtSpeed(g_speedLastPerMin),
                        (int)MathMax(2, (int)MathMin(Speed_Lookback_Bars, 500)),
                        FmtSpeed(g_speedAvgPerMin)),
              SpeedColor());

   // 11) combined status - the same shared result as rows and arrow
   PushRow(L, rowClr, n, verdict, verdictClr);

   //--- HUD panel --------------------------------------------------
   // Minimised view: header + verdict + one status ticker row. The entry
   // arrow (and its box) is drawn separately and stays visible at every
   // panel size, so a collapse never hides the LONG/SHORT signal.
   if(g_hudMinimized)
     {
      ArrayResize(L, 24);
      ArrayResize(rowClr, 24);
      n = 0;
      PushRow(L, rowClr, n, "SCALP v"+RRC_DISPLAY_VERSION+"  minimised", clrWhite);
      PushRow(L, rowClr, n, verdict, verdictClr);
      PushRow(L, rowClr, n, MiniTicker(), clrSilver);
     }

   int font = (int)MathMax(6, (int)MathMin(20, HUD_FontSize));
   int maxLen = 0;
   for(int i = 0; i < n; i++) if(StringLen(L[i]) > maxLen) maxLen = StringLen(L[i]);

   int charW = (int)MathCeil(font * 0.62);
   int rowH  = font + 8;
   int padX = 8, padY = 6;
   int btnW  = (int)MathMax(16, font + 12);
   int strip = HUD_Show_Minimize_Button ? (int)MathMax(34, btnW + 8) : 0;
   int w = maxLen * charW + padX * 2 + strip;
   int h = n * rowH + padY * 2;

   bool upper = IsUpperCorner();
   bool left  = IsLeftCorner();
   int anchor = left ? (upper ? ANCHOR_LEFT_UPPER : ANCHOR_LEFT_LOWER)
                     : (upper ? ANCHOR_RIGHT_UPPER : ANCHOR_RIGHT_LOWER);

   if(!Show_HUD_Panel)
      RemoveHud();
   else
     {
      EnsureBg(HUD_XOffset, HUD_YOffset, w, h);
      EnsureBgGradient(HUD_XOffset, HUD_YOffset, w, h);

      for(int i = 0; i < n; i++)
        {
         int y = upper ? (HUD_YOffset + padY + i * rowH)
                       : (HUD_YOffset + padY + (n - 1 - i) * rowH);
         EnsureLabel("T" + (string)i, HUD_XOffset + padX, y, font, rowClr[i], L[i], anchor);
        }
      for(int i = n; i < 24; i++)
        {
         string nm = ObjName("T" + (string)i);
         if(ObjectFind(0, nm) >= 0) ObjectDelete(0, nm);
        }

      //--- collapse / expand button ---------------------------------
      // Sits in its own reserved strip on the panel far edge, on the
      // bottom row (the entry arrow occupies the top row), so it never
      // covers a text row at either size.
      if(HUD_Show_Minimize_Button)
        {
         int btnH = rowH - 2;
         int bx   = HUD_XOffset + w - btnW - 4;
         int by   = upper ? (HUD_YOffset + padY + (n - 1) * rowH - 1)
                          : (HUD_YOffset + padY - 1);
         EnsureMinButton(bx, by, btnW, btnH, g_hudMinimized);
        }
      else
         RemoveMinButton();
     }

   //--- entry arrow: only from the shared eligibility result -------
   int entryDir = 0;
   if(g_eligLong && !g_eligShort)      entryDir = 1;
   else if(g_eligShort && !g_eligLong) entryDir = -1;

   if(Show_HUD_Panel && Show_Entry_Arrow && entryDir != 0)
     {
      int    aFont   = (int)MathMax(8, (int)MathMin(24, font + 4));
      color  aClr    = (entryDir > 0) ? clrLimeGreen : clrRed;
      string aGlyph  = (entryDir > 0) ? ArrowUpGlyph() : ArrowDownGlyph();
      string aTip=StringFormat("%s setup | closed H1 EMA stack | %s | RSI %.1f",
                     entryDir>0 ? "LONG" : "SHORT",entryDir>0 ? g_triggerLong : g_triggerShort,g_rsiClosed);
      if(Show_Speed) aTip = aTip + " | " + SpeedText();
      int    aX      = left ? (HUD_XOffset + w - padX) : (HUD_XOffset + padX);
      int    aY      = upper ? (HUD_YOffset + padY) : (HUD_YOffset + h - padY);
      int    aAnchor = left ? ANCHOR_RIGHT_UPPER : ANCHOR_LEFT_UPPER;
      // Box framing the glyph. A rectangle label anchors on its LEFT/TOP
      // edge and the glyph ink sits inside a taller em box, so the frame is
      // built from measured ink metrics (font points -> device pixels) and
      // shifted down onto the ink instead of onto the em box.
      int    aPad    = 3;
      int    aInkW   = (int)MathCeil (aFont * 1.55);   // rendered glyph width
      int    aInkH   = (int)MathCeil (aFont * 1.20);   // rendered glyph height
      int    aInkTop = (int)MathRound(aFont * 0.38);   // ink top below em top
      int    aBoxW   = aInkW + aPad * 2;
      int    aBoxH   = aInkH + aPad * 2;
      int    aBoxX   = left ? (aX - aInkW - aPad) : (aX - aPad);
      int    aBoxY   = upper ? (aY + aInkTop - aPad) : (aY - aInkTop + aPad);
      EnsureArrowBox(aBoxX, aBoxY, aBoxW, aBoxH, aClr, C'12,16,20', ANCHOR_LEFT_UPPER, aTip);
      EnsureArrow(aX, aY, aFont, aClr, aGlyph, aTip, aAnchor);
     }
   else
      RemoveArrow();

   //--- 1R / target / stop / swing level lines ---------------------
   if(!Show_1R_Levels || !g_haveLevels)
     {
      DeleteLevels();
     }
   else
     {
      bool showTgt = (MathAbs(Min_Target_R - 1.0) > 0.001);

      EnsureHLine("L1R",  g_long1R, clrDodgerBlue, STYLE_SOLID, 1, "1R Long",
                  StringFormat("Long 1R target %.1fR: %s", Min_Target_R, FmtPrice(g_long1R)));
      EnsureHLine("LTGT", showTgt ? g_longTgt : 0.0, clrAqua, STYLE_DOT, 1, "Tgt Long",
                  StringFormat("Long target %.1fR: %s", Min_Target_R, FmtPrice(g_longTgt)));
      EnsureHLine("LSTP", g_longStop, clrIndianRed, STYLE_DASH, 1, "Stop Long",
                  StringFormat("Long stop (1R risk): %s", FmtPrice(g_longStop)));
      EnsureHLine("S1R",  g_short1R, clrTomato, STYLE_SOLID, 1, "1R Short",
                  StringFormat("Short 1R target %.1fR: %s", Min_Target_R, FmtPrice(g_short1R)));
      EnsureHLine("STGT", showTgt ? g_shortTgt : 0.0, clrMagenta, STYLE_DOT, 1, "Tgt Short",
                  StringFormat("Short target %.1fR: %s", Min_Target_R, FmtPrice(g_shortTgt)));
      EnsureHLine("SSTP", g_shortStop, clrIndianRed, STYLE_DASH, 1, "Stop Short",
                  StringFormat("Short stop (1R risk): %s", FmtPrice(g_shortStop)));
      EnsureHLine("SWH", g_swHighPrice, clrGoldenrod, STYLE_DASHDOT, 1, "Opp SwingH",
                  StringFormat("Opposing swing high %s (swing room %s)",
                               FmtPrice(g_swHighPrice),
                               RoomTextFromR(g_longSwingRoomR, Min_Target_R)));
      EnsureHLine("SWL", g_swLowPrice, clrGoldenrod, STYLE_DASHDOT, 1, "Opp SwingL",
                  StringFormat("Opposing swing low %s (swing room %s)",
                               FmtPrice(g_swLowPrice),
                               RoomTextFromR(g_shortSwingRoomR, Min_Target_R)));
     }

   //--- prior-day pivot reference lines ----------------------------
   if(Show_D1_Pivots && g_pivReady)
     {
      EnsureHLine("PIV_R3",g_pivR3,clrCrimson,STYLE_DOT,1,"Pivot R3","Prior-period R3");
      EnsureHLine("PIV_S3",g_pivS3,clrSeaGreen,STYLE_DOT,1,"Pivot S3","Prior-period S3");
      EnsureHLine("PIV_P",  g_pivP,  clrGoldenrod, STYLE_SOLID, 1, "Pivot P",
                  StringFormat("Pivot P: %s", FmtPrice(g_pivP)));
      EnsureHLine("PIV_R1", g_pivR1, clrCrimson,   STYLE_DOT,   1, "Pivot R1",
                  StringFormat("Pivot R1: %s", FmtPrice(g_pivR1)));
      EnsureHLine("PIV_R2", g_pivR2, clrCrimson,   STYLE_DOT,   1, "Pivot R2",
                  StringFormat("Pivot R2: %s", FmtPrice(g_pivR2)));
      EnsureHLine("PIV_S1", g_pivS1, clrSeaGreen,  STYLE_DOT,   1, "Pivot S1",
                  StringFormat("Pivot S1: %s", FmtPrice(g_pivS1)));
      EnsureHLine("PIV_S2", g_pivS2, clrSeaGreen,  STYLE_DOT,   1, "Pivot S2",
                  StringFormat("Pivot S2: %s", FmtPrice(g_pivS2)));
     }
   else
      DeletePivotLevels();

   ChartRedraw(0);
  }

//+------------------------------------------------------------------+
//| Init / Deinit                                                    |
//+------------------------------------------------------------------+
int OnInit()
  {
   if(Quote_Max_Age_Sec<1 || EMA_Fast_Period < 1 || EMA_Mid_Period < 1 || EMA_Slow_Period < 1 ||
      ATR_Period < 1 || Swing_Lookback_Bars < 5 || Swing_Strength < 1 ||
      Stop_ATR_Mult <= 0.0 || Min_Target_R <= 0.0 || Max_Spread_To_Stop_Pct <= 0.0 ||
      HUD_FontSize < 6 || HUD_FontSize > 20 ||
      HUD_XOffset < 0 || HUD_YOffset < 0)
     {
      Print("Scalp_1R_Room_Check: invalid input range.");
      return(INIT_PARAMETERS_INCORRECT);
     }
   if(RSI_Period < 2 ||
      RSI_Max_Long < 0.0 || RSI_Max_Long > 100.0 ||
      RSI_Min_Short < 0.0 || RSI_Min_Short > 100.0 ||
      RSI_Min_Long<0 || RSI_Min_Long>RSI_Max_Long || RSI_Max_Short>100 || RSI_Max_Short<RSI_Min_Short)
     {
      Print("Scalp_1R_Room_Check: invalid RSI filter inputs.");
      return(INIT_PARAMETERS_INCORRECT);
     }
   if(D1_ATR_Period < 1 || Min_Daily_Range_ATR_Mult < 0.0)
     {
      Print("Scalp_1R_Room_Check: invalid daily-gate inputs (D1_ATR_Period >= 1, Min_Daily_Range_ATR_Mult >= 0).");
      return(INIT_PARAMETERS_INCORRECT);
     }
   if(PeriodSeconds(Direction_Timeframe) <= 0 || PeriodSeconds(Pivot_Timeframe) <= 0)
     {
      Print("Scalp_1R_Room_Check: invalid direction/pivot timeframe.");
      return(INIT_PARAMETERS_INCORRECT);
     }
   if(Pivot_Tol_ATR_Mult <= 0.0 && Pivot_Tol_Points <= 0.0)
     {
      Print("Scalp_1R_Room_Check: need a positive pivot touch tolerance.");
      return(INIT_PARAMETERS_INCORRECT);
     }
   if(Speed_Lookback_Bars < 2 || PeriodSeconds(Speed_Timeframe) <= 0)
     {
      Print("Scalp_1R_Room_Check: invalid speed inputs (need Speed_Lookback_Bars >= 2).");
      return(INIT_PARAMETERS_INCORRECT);
     }
   if(HUD_Grad_Bands < 2 || HUD_Grad_Bands > 120)
     {
      Print("Scalp_1R_Room_Check: invalid HUD_Grad_Bands (need 2..120).");
      return(INIT_PARAMETERS_INCORRECT);
     }
   if(Anchor_Mode == ANCHOR_MANUAL_PRICE && Anchor_Price <= 0.0)
     {
      Print("Scalp_1R_Room_Check: Anchor_Mode=MANUAL requires Anchor_Price > 0.");
      return(INIT_PARAMETERS_INCORRECT);
     }

   if(Bus_ValiditySec < 1 || Bus_ValiditySec > 90 || Bus_HeartbeatSec < 1 || Bus_HeartbeatSec > 60 ||
      Bus_NYServerShift < -18 || Bus_NYServerShift > 18)
     {
      Print("Scalp_1R_Room_Check: invalid Signal Bus inputs (validity 1..90, heartbeat 1..60, NY shift -18..18).");
      return(INIT_PARAMETERS_INCORRECT);
     }
   if(Bus_Enabled)
     {
      if(StringLen(Bus_SourceTag) == 0 || StringLen(Bus_StrategyId) == 0)
        {
         Print("Scalp_1R_Room_Check: Signal Bus requires a non-empty source tag and strategy id.");
         return(INIT_PARAMETERS_INCORRECT);
        }
      for(int c = 0; c < StringLen(Bus_SourceTag); c++)
        {
         ushort ch = StringGetCharacter(Bus_SourceTag, c);
         if(!((ch >= 'A' && ch <= 'Z') || (ch >= 'a' && ch <= 'z') ||
              (ch >= '0' && ch <= '9') || ch == '_' || ch == '-'))
           {
            Print("Scalp_1R_Room_Check: Signal Bus source tag allows letters, digits, underscore and hyphen only.");
            return(INIT_PARAMETERS_INCORRECT);
           }
        }
      // The strategy id is written into a comma-separated row; a comma would
      // split the field and break the consumer's 15-column parse.
      if(StringFind(Bus_StrategyId, ",") >= 0 || StringFind(Bus_StrategyId, "|") >= 0)
        {
         Print("Scalp_1R_Room_Check: Signal Bus strategy id must not contain ',' or '|'.");
         return(INIT_PARAMETERS_INCORRECT);
        }
      // One writer per source tag: a second instance must not share the tag.
      g_busWriter = FileOpen("Writer_" + Bus_SourceTag + ".lock",
                             FILE_READ | FILE_WRITE | FILE_BIN | BusCommonFlag());
      if(g_busWriter == INVALID_HANDLE)
        {
         Print("Scalp_1R_Room_Check: duplicate Signal Bus producer writer for tag ", Bus_SourceTag);
         return(INIT_FAILED);
        }
     }

   if(Direction_Timeframe!=PERIOD_H1 || EMA_Fast_Period>=EMA_Mid_Period || EMA_Mid_Period>=EMA_Slow_Period ||
      RSI_Min_Long<0 || RSI_Min_Long>RSI_Max_Long || RSI_Max_Short>100 || RSI_Min_Short>RSI_Max_Short ||
      Divergence_Min_Separation<2 || Divergence_Lookback<Divergence_Min_Separation || Divergence_Lookback>500 ||
      Divergence_Min_ATR<0 || Sweep_Wick_Body_Ratio<=0 || Arrow_Offset_ATR<0 || Max_Chart_Arrows<1 || Max_Chart_Arrows>2000)
     { Print("Scalp checker: invalid strategy inputs; direction timeframe must be H1."); return INIT_PARAMETERS_INCORRECT; }

   SetIndexBuffer(0, g_bufFast, INDICATOR_DATA);
   SetIndexBuffer(1, g_bufMid,  INDICATOR_DATA);
   SetIndexBuffer(2, g_bufSlow, INDICATOR_DATA);
   for(int p = 0; p < 3; p++)
     {
      PlotIndexSetDouble(p, PLOT_EMPTY_VALUE, EMPTY_VALUE);
      PlotIndexSetInteger(p, PLOT_DRAW_TYPE, Show_H1_EMAs ? DRAW_LINE : DRAW_NONE);
     }
   PlotIndexSetString(0, PLOT_LABEL,
                      StringFormat("EMA%d(%s)", EMA_Fast_Period, TfShort(Direction_Timeframe)));
   PlotIndexSetString(1, PLOT_LABEL,
                      StringFormat("EMA%d(%s)", EMA_Mid_Period, TfShort(Direction_Timeframe)));
   PlotIndexSetString(2, PLOT_LABEL,
                      StringFormat("EMA%d(%s)", EMA_Slow_Period, TfShort(Direction_Timeframe)));

   g_hDirFast = iMA(_Symbol, Direction_Timeframe, EMA_Fast_Period, 0, MODE_EMA, PRICE_CLOSE);
   g_hDirMid  = iMA(_Symbol, Direction_Timeframe, EMA_Mid_Period,  0, MODE_EMA, PRICE_CLOSE);
   g_hDirSlow = iMA(_Symbol, Direction_Timeframe, EMA_Slow_Period, 0, MODE_EMA, PRICE_CLOSE);
   if(g_hDirFast == INVALID_HANDLE || g_hDirMid == INVALID_HANDLE ||
      g_hDirSlow == INVALID_HANDLE)
     {
      Print("Scalp_1R_Room_Check: iMA handle creation failed (H1 direction).");
      return(INIT_FAILED);
     }

   g_hAtr = iATR(_Symbol, PERIOD_CURRENT, ATR_Period);
   if(g_hAtr == INVALID_HANDLE)
     {
      Print("Scalp_1R_Room_Check: iATR handle creation failed.");
      return(INIT_FAILED);
     }

   // v1.48 parity: D1 ATR handle for the daily dead-zone range gate.
   g_hAtrD1 = iATR(_Symbol, PERIOD_D1, D1_ATR_Period);
   if(g_hAtrD1 == INVALID_HANDLE)
     {
      Print("Scalp_1R_Room_Check: iATR(D1) handle creation failed (daily gate).");
      return(INIT_FAILED);
     }

   g_hConfirmEma=iMA(_Symbol,PERIOD_CURRENT,EMA_Fast_Period,0,MODE_EMA,PRICE_CLOSE);
   if(g_hConfirmEma==INVALID_HANDLE) return INIT_FAILED;
   g_hRsi = iRSI(_Symbol, PERIOD_CURRENT, RSI_Period, PRICE_CLOSE);
   if(g_hRsi == INVALID_HANDLE)
     {
      Print("Scalp_1R_Room_Check: iRSI handle creation failed.");
      return(INIT_FAILED);
     }

   IndicatorSetString(INDICATOR_SHORTNAME, "Scalp 3-Indicator Checker v"+RRC_DISPLAY_VERSION);
   IndicatorSetInteger(INDICATOR_DIGITS, _Digits);

   g_lastBarTime  = 0;
   g_htfCount     = 0;
   g_htfNewest    = 0;
   g_hudMinimized = HUD_Start_Minimized;
   g_busLastBar   = 0;
   g_busLastDir   = DIR_NONE;
   g_busPending   = false;
   g_busReason    = Bus_Enabled ? "INIT" : "DISABLED";
   if(Bus_Enabled)
     {
      if(!EventSetTimer(Bus_HeartbeatSec))
        {
         Print("Scalp_1R_Room_Check: Signal Bus heartbeat timer could not be created.");
         return(INIT_FAILED);
        }
      BusHeartbeat();
      PrintFormat("Scalp_1R_Room_Check: Signal Bus v2 producer active tag=%s strategy=%s validity=%ds",
                  Bus_SourceTag, Bus_StrategyId, Bus_ValiditySec);
     }
   return(INIT_SUCCEEDED);
  }

//+------------------------------------------------------------------+
//| Chart events: toggle the HUD collapse/expand button              |
//+------------------------------------------------------------------+
void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
  {
   if(id != CHARTEVENT_OBJECT_CLICK) return;
   if(!HUD_Show_Minimize_Button)     return;
   if(sparam != ObjName("MINBTN"))   return;

   g_hudMinimized = !g_hudMinimized;
   // OBJ_BUTTON latches its pressed state on click; clear it so the
   // control reads as a toggle instead of staying stuck down.
   ObjectSetInteger(0, sparam, OBJPROP_STATE, false);
   RenderAll();
   ChartRedraw(0);
  }

void OnDeinit(const int reason)
  {
   if(Bus_Enabled) EventKillTimer();
   if(g_busWriter != INVALID_HANDLE) { FileClose(g_busWriter); g_busWriter = INVALID_HANDLE; }
   if(g_hDirFast != INVALID_HANDLE) { IndicatorRelease(g_hDirFast); g_hDirFast = INVALID_HANDLE; }
   if(g_hDirMid  != INVALID_HANDLE) { IndicatorRelease(g_hDirMid);  g_hDirMid  = INVALID_HANDLE; }
   if(g_hDirSlow != INVALID_HANDLE) { IndicatorRelease(g_hDirSlow); g_hDirSlow = INVALID_HANDLE; }
   if(g_hAtr     != INVALID_HANDLE) { IndicatorRelease(g_hAtr);     g_hAtr     = INVALID_HANDLE; }
   if(g_hRsi     != INVALID_HANDLE) { IndicatorRelease(g_hRsi);     g_hRsi     = INVALID_HANDLE; }
   if(g_hConfirmEma!=INVALID_HANDLE) { IndicatorRelease(g_hConfirmEma); g_hConfirmEma=INVALID_HANDLE; }
   if(g_hAtrD1   !=INVALID_HANDLE) { IndicatorRelease(g_hAtrD1);    g_hAtrD1   =INVALID_HANDLE; }
   DeleteAllObjects();
   g_gradBandsDrawn = 0;
   ChartRedraw(0);
  }

//+------------------------------------------------------------------+
//| Main calculation                                                 |
//+------------------------------------------------------------------+
int OnCalculate(const int rates_total, const int prev_calculated,
                const datetime &time[], const double &open[], const double &high[],
                const double &low[], const double &close[], const long &tick_volume[],
                const long &volume[], const int &spread[])
  {
   if(rates_total < 3) return(0);
   ArraySetAsSeries(time,false);
   ArraySetAsSeries(g_bufFast,false); ArraySetAsSeries(g_bufMid,false); ArraySetAsSeries(g_bufSlow,false);

   // Non-series indexing: index 0 is the oldest bar, rates_total-1 the newest.
   int start = (prev_calculated > 1) ? (prev_calculated - 1) : 0;
   if(start < 0) start = 0;

   bool newBar = (g_lastBarTime != time[rates_total - 1]);

   // Lower-TF price change speed: refreshed when the Speed_Timeframe bar
   // changes, which can be much more often than this chart's own bars.
   if(Show_Speed)
     {
      datetime speedOpen = iTime(_Symbol, Speed_Timeframe, 0);
      if(speedOpen != g_speedBarTime || !g_speedReady)
        {
         RefreshSpeed();
         if(speedOpen > 0) g_speedBarTime = speedOpen;
        }
     }

   if(newBar || prev_calculated <= 1)
     {
      RefreshDirCache(); RefreshDirection();
      RefreshClosedStats();
      UpdateDailyGate();
      RefreshPivots();
      ScanSwings();
      g_lastBarTime = time[rates_total - 1];
     }
   else
     {
      // Handles may not have been ready on the first pass; retry quietly.
      if(g_dir == DIR_UNAVAILABLE && RefreshDirCache()) RefreshDirection();
      if(!g_rsiReady || g_atrClosed <= 0.0) RefreshClosedStats();
      if(!g_gateReady)                      UpdateDailyGate();
      if(!g_pivReady)                       RefreshPivots();
      if(g_swHighCount == 0 && g_swLowCount == 0) ScanSwings();
     }

   // Map the three H1 EMAs onto every bar that is not finalised yet.
   int htfSize = ArraySize(g_htfTime);
   for(int i = start; i < rates_total; i++)
     {
      if(!Show_H1_EMAs || htfSize < 2)
        {
         g_bufFast[i] = EMPTY_VALUE;
         g_bufMid[i]  = EMPTY_VALUE;
         g_bufSlow[i] = EMPTY_VALUE;
         continue;
        }
      g_bufFast[i] = HtfValueForBar(time[i], g_htfFast);
      g_bufMid[i]  = HtfValueForBar(time[i], g_htfMid);
      g_bufSlow[i] = HtfValueForBar(time[i], g_htfSlow);
     }

   EvaluateStrategy();
   RefreshTriggerBias();
   BusPublish();
   RecordChartArrow();
   RenderAll();
   MaybeAlert();
   return(rates_total);
  }

//+------------------------------------------------------------------+
//| Heartbeat timer: proves producer liveness, not quote freshness    |
//+------------------------------------------------------------------+
void OnTimer()
  {
   BusHeartbeat();
   static datetime lastHealth = 0;
   if(TimeLocal() - lastHealth >= 60)
     {
      PrintFormat("R1RRC_PRODUCER_HEALTH reason=%s server=%s local=%s last_bar=%s",
                  g_busReason, BusStamp(TimeTradeServer()), BusStamp(TimeLocal()), BusStamp(g_busLastBar));
      lastHealth = TimeLocal();
     }
  }
//+------------------------------------------------------------------+