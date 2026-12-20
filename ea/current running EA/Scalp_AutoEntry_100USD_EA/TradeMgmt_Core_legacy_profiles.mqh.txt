//+------------------------------------------------------------------+
//|                                               TradeMgmt_Core.mqh |
//|   Basket-safe MQL5 trade-management library (per-symbol ATR,     |
//|   first-sight ladder TP clear, explicit entry R_DIST seeding).   |
//+------------------------------------------------------------------+
#ifndef __TRADEMGMT_CORE_MQH__
#define __TRADEMGMT_CORE_MQH__

#include <Trade\Trade.mqh>

enum ENUM_TM_PROFILE
{
   TM_PROFILE_50_AT_1R_125ATR = 0, // Baseline: 50% @ 1:1, BE @ 1:1, 1.25x ATR trail
   TM_PROFILE_30_30_40_ATR    = 1  // Ladder:   30% @ 1.5R, 30% @ 3.0R, BE @ 1.2R, 40% runner + 2.5x ATR latch
};

struct STM_Config
{
   ulong           magic;                // Caller magic (1144985 for scalper; 0 only if allowed)
   ENUM_TM_PROFILE profile;              // Active management profile
   ENUM_TIMEFRAMES atr_tf;               // ATR timeframe (e.g., PERIOD_M5)
   int             atr_period;           // ATR period (e.g., 14)
   double          be_buffer_points;     // Spread/commission buffer added to BE SL
   double          min_delta_atr_frac;   // Minimum SL improvement as fraction of ATR
   bool            trail_on_new_bar;     // True: ratchet SL only on closed ATR bars; TP/BE tick-checked
   bool            clear_tp_on_ladder;   // True: clear broker TP (0.0) at first sight in ladder mode
   bool            enable_atr_trail;     // False: ladder partials + BE only, no ATR ratchet (A/B Variant A)
   bool            allow_manual_zero;    // Guard: keep false for auto EA; true only in magic-0 manager
};

struct STM_AtrSlot
{
   string   symbol;
   int      handle;
   datetime last_bar;
};

class CTradeMgmtCore
{
private:
   CTrade         *m_trade;
   STM_Config      m_cfg;
   string          m_acct_prefix;
   datetime        m_last_cleanup_time;
   STM_AtrSlot     m_atr_slots[];

   string SanitizeToken(const string raw) const
   {
      string out = raw;
      StringReplace(out, " ", "_");
      StringReplace(out, ":", "_");
      StringReplace(out, "/", "_");
      StringReplace(out, "\\", "_");
      StringReplace(out, ".", "_");
      return out;
   }

   string BuildAccountPrefix(const ulong magic) const
   {
      string server = SanitizeToken(AccountInfoString(ACCOUNT_SERVER));
      long   login  = AccountInfoInteger(ACCOUNT_LOGIN);
      return StringFormat("TM_%s_%I64d_%I64u", server, login, magic);
   }

   string GVKey(const ulong position_id, const string suffix) const
   {
      return StringFormat("%s_%I64u_%s", m_acct_prefix, position_id, suffix);
   }

   int GetOrCreateAtrSlot(const string symbol)
   {
      int n = ArraySize(m_atr_slots);
      for(int i = 0; i < n; i++)
      {
         if(m_atr_slots[i].symbol == symbol)
            return i;
      }

      int h = iATR(symbol, m_cfg.atr_tf, m_cfg.atr_period);
      if(h == INVALID_HANDLE) return -1;

      ArrayResize(m_atr_slots, n + 1);
      m_atr_slots[n].symbol   = symbol;
      m_atr_slots[n].handle   = h;
      m_atr_slots[n].last_bar = 0;
      return n;
   }

   double NormalizeVolDown(const string symbol, const double vol) const
   {
      double step = SymbolInfoDouble(symbol, SYMBOL_VOLUME_STEP);
      if(step <= 0.0) return 0.0;
      return NormalizeDouble(MathFloor(vol / step) * step, 8);
   }

   double NormalizePartialVol(const string symbol, const double cur_vol, const double target_close_vol) const
   {
      double min_vol = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MIN);
      double close_v = NormalizeVolDown(symbol, target_close_vol);
      if(close_v < min_vol || close_v >= cur_vol) return 0.0;

      double rem_v = NormalizeDouble(cur_vol - close_v, 8);
      if(rem_v > 0.0 && rem_v < min_vol) return 0.0;
      return close_v;
   }

   // Freeze level is a NO-MODIFY guard (defer when inside freeze zone), NOT a stop distance.
   bool IsFrozen(const string symbol, const ENUM_POSITION_TYPE type, const double sl, const double tp) const
   {
      int freeze_pts = (int)SymbolInfoInteger(symbol, SYMBOL_TRADE_FREEZE_LEVEL);
      if(freeze_pts <= 0) return false;

      double point = SymbolInfoDouble(symbol, SYMBOL_POINT);
      double guard = freeze_pts * point;
      double bid   = SymbolInfoDouble(symbol, SYMBOL_BID);
      double ask   = SymbolInfoDouble(symbol, SYMBOL_ASK);

      if(type == POSITION_TYPE_BUY)
      {
         if(sl > 0.0 && MathAbs(bid - sl) <= guard) return true;
         if(tp > 0.0 && MathAbs(tp  - bid) <= guard) return true;
      }
      else
      {
         if(sl > 0.0 && MathAbs(sl - ask) <= guard) return true;
         if(tp > 0.0 && MathAbs(ask - tp) <= guard) return true;
      }
      return false;
   }

   bool PassesStopsLevel(const string symbol, const ENUM_POSITION_TYPE type, const double new_sl) const
   {
      int stops_pts = (int)SymbolInfoInteger(symbol, SYMBOL_TRADE_STOPS_LEVEL);
      if(stops_pts <= 0) return true;

      double point = SymbolInfoDouble(symbol, SYMBOL_POINT);
      double min_d = stops_pts * point;
      double bid   = SymbolInfoDouble(symbol, SYMBOL_BID);
      double ask   = SymbolInfoDouble(symbol, SYMBOL_ASK);

      if(type == POSITION_TYPE_BUY)  return (bid - new_sl) >= min_d;
      if(type == POSITION_TYPE_SELL) return (new_sl - ask) >= min_d;
      return false;
   }

   bool TryGetEntryDealPrice(const ulong pos_id, double &entry_out) const
   {
      entry_out = 0.0;
      if(!HistorySelectByPosition(pos_id)) return false;

      int total = HistoryDealsTotal();
      for(int i = 0; i < total; i++)
      {
         ulong deal = HistoryDealGetTicket(i);
         if(deal == 0) continue;
         if(HistoryDealGetInteger(deal, DEAL_ENTRY) == DEAL_ENTRY_IN)
         {
            entry_out = HistoryDealGetDouble(deal, DEAL_PRICE);
            return (entry_out > 0.0);
         }
      }
      return false;
   }

   bool EnsureAnchoredState(const string symbol, const ulong pos_id, const double pos_entry, const double cur_sl, const double vol)
   {
      string k_r = GVKey(pos_id, "R_DIST");
      if(GlobalVariableCheck(k_r))
         return (GlobalVariableGet(k_r) > 0.0);

      if(cur_sl <= 0.0) return false;

      double anchor_entry = pos_entry;
      double deal_entry = 0.0;
      if(TryGetEntryDealPrice(pos_id, deal_entry))
         anchor_entry = deal_entry;

      double point  = SymbolInfoDouble(symbol, SYMBOL_POINT);
      double r_dist = MathAbs(anchor_entry - cur_sl);
      if(r_dist <= point)
      {
         // Avoid silently bricking a ticket if cur_sl is already near BE; flag for manual/EA seeding.
         GlobalVariableSet(GVKey(pos_id, "UNSEEDED_R"), 1.0);
         return false;
      }

      GlobalVariableSet(k_r, r_dist);
      GlobalVariableSet(GVKey(pos_id, "ANCHOR_ENTRY"), anchor_entry);
      GlobalVariableSet(GVKey(pos_id, "INIT_VOL"), vol);
      GlobalVariableSet(GVKey(pos_id, "BE_DONE"), 0.0);
      GlobalVariableSet(GVKey(pos_id, "TP1_DONE"), 0.0);
      GlobalVariableSet(GVKey(pos_id, "TP2_DONE"), 0.0);
      GlobalVariableSet(GVKey(pos_id, "LATCH_ON"), 0.0);
      GlobalVariableSet(GVKey(pos_id, "UNSEEDED_R"), 0.0);
      return true;
   }

   void DeletePositionGVs(const ulong pos_id) const
   {
      string suffixes[] = {"R_DIST", "ANCHOR_ENTRY", "INIT_VOL", "BE_DONE", "TP1_DONE", "TP2_DONE", "LATCH_ON", "UNSEEDED_R"};
      for(int i = 0; i < ArraySize(suffixes); i++)
      {
         string k = GVKey(pos_id, suffixes[i]);
         if(GlobalVariableCheck(k))
            GlobalVariableDel(k);
      }
   }

public:
   CTradeMgmtCore() : m_trade(NULL), m_acct_prefix(""), m_last_cleanup_time(0) {}

   bool Init(CTrade &trade_ref, const STM_Config &cfg, const string primary_symbol)
   {
      m_trade = GetPointer(trade_ref);
      m_cfg   = cfg;

      if(m_cfg.magic == 0 && !m_cfg.allow_manual_zero)
         return false;

      m_acct_prefix = BuildAccountPrefix(m_cfg.magic);
      if(StringLen(primary_symbol) > 0 && GetOrCreateAtrSlot(primary_symbol) < 0)
         return false;

      return true;
   }

   void Deinit()
   {
      for(int i = 0; i < ArraySize(m_atr_slots); i++)
      {
         if(m_atr_slots[i].handle != INVALID_HANDLE)
         {
            IndicatorRelease(m_atr_slots[i].handle);
            m_atr_slots[i].handle = INVALID_HANDLE;
         }
      }
      ArrayResize(m_atr_slots, 0);
   }

   // Call immediately after Buy/Sell fills so R_DIST reflects the true initial SL before any trailing.
   void SeedPositionRisk(const ulong pos_id, const double entry_price, const double initial_sl, const double init_vol)
   {
      if(pos_id == 0 || initial_sl <= 0.0 || init_vol <= 0.0) return;
      double r_dist = MathAbs(entry_price - initial_sl);
      if(r_dist <= 0.0) return;

      GlobalVariableSet(GVKey(pos_id, "R_DIST"), r_dist);
      GlobalVariableSet(GVKey(pos_id, "ANCHOR_ENTRY"), entry_price);
      GlobalVariableSet(GVKey(pos_id, "INIT_VOL"), init_vol);
      GlobalVariableSet(GVKey(pos_id, "BE_DONE"), 0.0);
      GlobalVariableSet(GVKey(pos_id, "TP1_DONE"), 0.0);
      GlobalVariableSet(GVKey(pos_id, "TP2_DONE"), 0.0);
      GlobalVariableSet(GVKey(pos_id, "LATCH_ON"), 0.0);
      GlobalVariableSet(GVKey(pos_id, "UNSEEDED_R"), 0.0);
   }

   void CleanupClosedPositions(const string symbol, const int min_interval_sec = 15)
   {
      datetime now = TimeCurrent();
      if(min_interval_sec > 0 && (now - m_last_cleanup_time) < min_interval_sec)
         return;
      m_last_cleanup_time = now;

      string prefix = m_acct_prefix + "_";
      int total_gv = GlobalVariablesTotal();
      for(int i = total_gv - 1; i >= 0; i--)
      {
         string name = GlobalVariableName(i);
         if(StringFind(name, prefix) != 0) continue;

         string rest = StringSubstr(name, StringLen(prefix));
         int sep = StringFind(rest, "_");
         if(sep <= 0) continue;

         ulong pos_id = (ulong)StringToInteger(StringSubstr(rest, 0, sep));
         if(pos_id == 0) continue;

         bool still_open = false;
         for(int p = PositionsTotal() - 1; p >= 0; p--)
         {
            ulong ticket = PositionGetTicket(p);
            if(ticket == 0) continue;
            if((ulong)PositionGetInteger(POSITION_IDENTIFIER) == pos_id &&
               PositionGetString(POSITION_SYMBOL) == symbol &&
               (ulong)PositionGetInteger(POSITION_MAGIC) == m_cfg.magic)
            {
               still_open = true;
               break;
            }
         }
         if(!still_open)
            DeletePositionGVs(pos_id);
      }
   }

   void ManagePositions(const string symbol)
   {
      if(m_trade == NULL) return;

      int slot = GetOrCreateAtrSlot(symbol);
      if(slot < 0) return;

      double atr_buf[];
      if(CopyBuffer(m_atr_slots[slot].handle, 0, 1, 1, atr_buf) != 1) return;
      double atr = atr_buf[0];
      if(atr <= 0.0) return;

      datetime cur_bar = iTime(symbol, m_cfg.atr_tf, 0);
      bool new_atr_bar = (cur_bar != 0 && cur_bar != m_atr_slots[slot].last_bar);
      if(new_atr_bar) m_atr_slots[slot].last_bar = cur_bar;

      double point  = SymbolInfoDouble(symbol, SYMBOL_POINT);
      int    digits = (int)SymbolInfoInteger(symbol, SYMBOL_DIGITS);
      double bid    = SymbolInfoDouble(symbol, SYMBOL_BID);
      double ask    = SymbolInfoDouble(symbol, SYMBOL_ASK);

      double be_trig, tp1_trig, tp2_trig, tp1_pct, tp2_pct, trail_mult;
      bool   use_tp2, should_clear_tp;

      if(m_cfg.profile == TM_PROFILE_50_AT_1R_125ATR)
      {
         be_trig         = 1.0;
         tp1_trig        = 1.0;
         tp2_trig        = 0.0;
         tp1_pct         = 0.50;
         tp2_pct         = 0.0;
         use_tp2         = false;
         trail_mult      = 1.25;
         should_clear_tp = false;
      }
      else
      {
         be_trig         = 1.2;
         tp1_trig        = 1.5;
         tp2_trig        = 3.0;
         tp1_pct         = 0.30;
         tp2_pct         = 0.30;
         use_tp2         = true;
         trail_mult      = 2.50;
         should_clear_tp = m_cfg.clear_tp_on_ladder;
      }

      for(int i = PositionsTotal() - 1; i >= 0; i--)
      {
         ulong ticket = PositionGetTicket(i);
         if(ticket == 0) continue;
         if(PositionGetString(POSITION_SYMBOL) != symbol) continue;
         if((ulong)PositionGetInteger(POSITION_MAGIC) != m_cfg.magic) continue;

         ulong              pos_id = (ulong)PositionGetInteger(POSITION_IDENTIFIER);
         ENUM_POSITION_TYPE type   = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
         double             entry  = PositionGetDouble(POSITION_PRICE_OPEN);
         double             cur_sl = PositionGetDouble(POSITION_SL);
         double             cur_tp = PositionGetDouble(POSITION_TP);
         double             cur_vol= PositionGetDouble(POSITION_VOLUME);

         if(!EnsureAnchoredState(symbol, pos_id, entry, cur_sl, cur_vol))
            continue;

         if(IsFrozen(symbol, type, cur_sl, cur_tp))
            continue;

         // First-sight hard-TP strip in ladder mode (independent of BE_DONE / cur_r)
         if(should_clear_tp && cur_tp != 0.0)
         {
            if(m_trade.PositionModify(ticket, cur_sl, 0.0))
               cur_tp = 0.0;
         }

         double r_dist       = GlobalVariableGet(GVKey(pos_id, "R_DIST"));
         double anchor_entry = GlobalVariableGet(GVKey(pos_id, "ANCHOR_ENTRY"));
         double init_vol     = GlobalVariableGet(GVKey(pos_id, "INIT_VOL"));
         double px           = (type == POSITION_TYPE_BUY) ? bid : ask;
         double cur_r        = (type == POSITION_TYPE_BUY)
                               ? (px - anchor_entry) / r_dist
                               : (anchor_entry - px) / r_dist;

         // 1. Breakeven lock + latch enable
         if(GlobalVariableGet(GVKey(pos_id, "BE_DONE")) == 0.0 && cur_r >= be_trig)
         {
            double be_sl = (type == POSITION_TYPE_BUY)
                           ? NormalizeDouble(anchor_entry + m_cfg.be_buffer_points * point, digits)
                           : NormalizeDouble(anchor_entry - m_cfg.be_buffer_points * point, digits);

            bool better = (type == POSITION_TYPE_BUY) ? (be_sl > cur_sl) : (be_sl < cur_sl);
            if(better && PassesStopsLevel(symbol, type, be_sl))
            {
               if(m_trade.PositionModify(ticket, be_sl, cur_tp))
               {
                  cur_sl = be_sl;
                  GlobalVariableSet(GVKey(pos_id, "BE_DONE"), 1.0);
                  GlobalVariableSet(GVKey(pos_id, "LATCH_ON"), 1.0);
               }
            }
         }

         // 2. TP1 partial close
         if(GlobalVariableGet(GVKey(pos_id, "TP1_DONE")) == 0.0 && cur_r >= tp1_trig)
         {
            double close_v = NormalizePartialVol(symbol, cur_vol, init_vol * tp1_pct);
            if(close_v > 0.0 && m_trade.PositionClosePartial(ticket, close_v))
            {
               cur_vol -= close_v;
               GlobalVariableSet(GVKey(pos_id, "TP1_DONE"), 1.0);
            }
         }

         // 3. TP2 partial close (30/30/40 profile only)
         if(use_tp2 && GlobalVariableGet(GVKey(pos_id, "TP2_DONE")) == 0.0 && cur_r >= tp2_trig)
         {
            double close_v = NormalizePartialVol(symbol, cur_vol, init_vol * tp2_pct);
            if(close_v > 0.0 && m_trade.PositionClosePartial(ticket, close_v))
            {
               GlobalVariableSet(GVKey(pos_id, "TP2_DONE"), 1.0);
            }
         }

         // 4. Latched ATR trailing stop
         bool can_ratchet = m_cfg.enable_atr_trail && ((!m_cfg.trail_on_new_bar) || new_atr_bar);
         if(can_ratchet && GlobalVariableGet(GVKey(pos_id, "LATCH_ON")) == 1.0)
         {
            double cand_sl = (type == POSITION_TYPE_BUY)
                             ? NormalizeDouble(bid - trail_mult * atr, digits)
                             : NormalizeDouble(ask + trail_mult * atr, digits);

            double min_delta = atr * m_cfg.min_delta_atr_frac;
            bool improves = (type == POSITION_TYPE_BUY)
                            ? (cand_sl > cur_sl + min_delta)
                            : (cand_sl < cur_sl - min_delta);

            if(improves && PassesStopsLevel(symbol, type, cand_sl))
               m_trade.PositionModify(ticket, cand_sl, cur_tp);
         }
      }
   }

   void ManageBasket(const string &symbols[])
   {
      int n = ArraySize(symbols);
      for(int i = 0; i < n; i++)
         ManagePositions(symbols[i]);
   }
};

#endif
