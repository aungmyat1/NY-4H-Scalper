#ifndef UNIFIED_TRADEMGMT_CORE_MQH
#define UNIFIED_TRADEMGMT_CORE_MQH
#include <Trade/Trade.mqh>

// One active management implementation. Entry execution belongs to AutoEntry only.
// TP1 is virtual +1R; keep 100% volume; BE+buffer, then closed-bar ATR trailing.
struct STM_Config
  {
   bool manual_only;
   bool allow_live;          // manual_only scope: permit real accounts as well as demo/contest
   ulong base_magic;
   bool adopt_existing;
   double initial_cash_risk; // Account currency; 0 requires an existing supplied SL.
   double hard_tp_r;
   bool preserve_existing_tp;
   double be_buffer_points;
   ENUM_TIMEFRAMES atr_tf;
   bool trail_closed_bar_only;
   int atr_period;
   double atr_mult;
   int fallback_points;
   double min_delta_points;
   double min_delta_atr;
   int quote_age_seconds;
   int retry_seconds;
   int prune_seconds;
   // Cost-aware hard-TP overlay. The overlay can only EXTEND the R backstop,
   // never tighten it, so a default configuration stays at the plain R target.
   bool cost_target_enabled;
   double commission_per_lot_rt;
   bool include_spread_in_tp;
   double max_spread_cash_tp;
   string symbol_spread_cap_map;
  };
void TMDefaultConfig(STM_Config &c)
  {
   c.manual_only=false; c.allow_live=false; c.base_magic=1144985; c.adopt_existing=false;
   c.initial_cash_risk=0; c.hard_tp_r=2; c.preserve_existing_tp=true;
   c.be_buffer_points=5; c.atr_tf=PERIOD_M5; c.trail_closed_bar_only=true; c.atr_period=14; c.atr_mult=1.25;
   c.fallback_points=150; c.min_delta_points=5; c.min_delta_atr=0.25;
   c.quote_age_seconds=10; c.retry_seconds=3; c.prune_seconds=300;
   c.cost_target_enabled=true; c.commission_per_lot_rt=6.0; c.include_spread_in_tp=true;
   c.max_spread_cash_tp=1.50; c.symbol_spread_cap_map="";
  }

// TM_KERNEL_BEGIN -- production decision expressions; exercised by offline regression tests.
double TMCashRisk(double accountCash,double legacyCash)
  {
   if(!MathIsValidNumber(accountCash) || accountCash<=0 || !MathIsValidNumber(legacyCash) || legacyCash<0) return 0;
   return legacyCash>0 ? legacyCash : accountCash;
  }
bool TMManualAccountAllowed(long allowedLogin,long login,long tradeMode,long marginMode,bool allowLive)
  {
   if(allowedLogin<0 || login<=0 || (allowedLogin!=0 && allowedLogin!=login)) return false;
   bool mode=tradeMode==ACCOUNT_TRADE_MODE_DEMO || tradeMode==ACCOUNT_TRADE_MODE_CONTEST ||
             (allowLive && tradeMode==ACCOUNT_TRADE_MODE_REAL);
   bool margin=marginMode==ACCOUNT_MARGIN_MODE_RETAIL_HEDGING ||
               marginMode==ACCOUNT_MARGIN_MODE_RETAIL_NETTING || marginMode==ACCOUNT_MARGIN_MODE_EXCHANGE;
   return mode && margin;
  }
bool TMManualDealAllowed(long type,long magic)
  { return (type!=DEAL_TYPE_BUY && type!=DEAL_TYPE_SELL) || magic==0; }
double TMOneR(int side,double entry,double initialSL)
  { double r=side*(entry-initialSL); return (side==1 || side==-1) && entry>0 && initialSL>0 && r>0?r:0; }
double TMRound(int side,double price,double tick,bool awayFromMarket)
  {
   if((side!=1 && side!=-1) || price<=0 || tick<=0) return 0;
   bool up=awayFromMarket?side==-1:side==1;
   return (up?MathCeil(price/tick-1e-9):MathFloor(price/tick+1e-9))*tick;
  }
bool TMArmed(int side,double entry,double quote,double r)
  { return (side==1 || side==-1) && r>0 && side*(quote-entry)+1e-9>=r; }
bool TMTightens(int side,double oldSL,double next,double delta)
  { return (side==1 || side==-1) && next>0 && delta>=0 && (oldSL<=0 || side*(next-oldSL)>delta); }
bool TMStopSafe(int side,double sl,double bid,double ask,double clearance)
  { return sl>0 && bid>0 && ask>=bid && clearance>=0 && (side==1?sl<bid-clearance:side==-1 && sl>ask+clearance); }
double TMCandidate(int side,double entry,double quote,double buffer,double gap,double clearance,double tick)
  {
   if((side!=1 && side!=-1) || entry<=0 || quote<=0 || buffer<0 || gap<0 || clearance<0 || tick<=0) return 0;
   double floor=TMRound(side,entry+side*buffer,tick,false);
   double trail=TMRound(side,quote-side*MathMax(gap,clearance+tick),tick,true);
   double candidate=side==1?MathMax(floor,trail):MathMin(floor,trail);
   // Never clip the BE floor back into a losing stop to satisfy broker clearance.
   if(side*(quote-candidate)<=clearance) return 0;
   return candidate;
  }
// Cost-aware hard-TP overlay. The overlay is a MINIMUM extension of the R
// backstop: it can only push the target further out, never pull it in, so a
// zero-cost configuration reproduces the plain R target exactly.
double TMCostTarget(int side,double rTarget,double costTarget)
  {
   if((side!=1 && side!=-1) || rTarget<=0) return 0;
   if(costTarget<=0) return rTarget;
   return side==1?MathMax(rTarget,costTarget):MathMin(rTarget,costTarget);
  }
// Spread overlay capped in account currency, returned as a per-lot price offset.
// Denominating the cap in cash keeps a 5-digit FX pair and a 2-digit gold
// contract under equivalent friction limits, unlike a raw-point cap.
double TMSpreadOverlayPrice(double spreadPrice,double tickSize,double tickValue,double volume,double capCash)
  {
   if(spreadPrice<0 || tickSize<=0 || tickValue<=0 || volume<=0 || capCash<0) return 0;
   double spreadCash=(spreadPrice/tickSize)*tickValue*volume;
   double usedCash=spreadCash<capCash?spreadCash:capCash;
   return (usedCash/(tickValue*volume))*tickSize;
  }
// TM_KERNEL_END

struct STM_AtrSlot { string symbol; int handle; };
struct STM_Lock { ulong magic; int handle; };
struct STM_LogMark { ulong id; string outcome; };
class CTradeMgmtCore
  {
private:
   CTrade m_trade;
   STM_Config m_cfg;
   bool m_ready,m_storage_failed;
   long m_login;
   string m_server,m_currency,m_prefix;
   uint m_policy,m_previous_policy;
   ulong m_existing[];
   STM_AtrSlot m_atr[];
   STM_Lock m_locks[];
   STM_LogMark m_marks[];
   string m_absent[];
   ulong m_last_prune;
   uint Hash(string value)
     { uint n=17; for(int i=0;i<StringLen(value);i++) n=n*31+(uint)StringGetCharacter(value,i); return n; }
   // The legacy v2.03 manager hashed the server string with the same rolling
   // function, so the same expression reproduces its namespace exactly.
   uint LegacyServerHash() { return Hash(m_server); }
   string Prefix(ulong magic,ulong id)
     { return m_prefix+(string)magic+"_"+(string)id+"_"; }
   bool Put(string key,double value)
     {
      if(GlobalVariableSet(key,value)!=0) return true;
      m_storage_failed=true; Print("TM100 STORAGE_FAILED: management paused"); return false;
     }
   bool Context()
     {
      if(!m_ready || m_storage_failed || AccountInfoInteger(ACCOUNT_LOGIN)!=m_login || AccountInfoString(ACCOUNT_SERVER)!=m_server) return false;
      if(AccountInfoString(ACCOUNT_CURRENCY)!=m_currency || m_currency=="") return false;
      if(!m_cfg.manual_only) return true;
      return TMManualAccountAllowed(0,m_login,AccountInfoInteger(ACCOUNT_TRADE_MODE),
                                    AccountInfoInteger(ACCOUNT_MARGIN_MODE),m_cfg.allow_live);
     }
   bool Scope(ulong magic)
     { return m_cfg.manual_only?magic==0:magic>=m_cfg.base_magic && magic-m_cfg.base_magic<=29999; }
   bool ManualOwnership(ulong id)
     {
      if(!m_cfg.manual_only || AccountInfoInteger(ACCOUNT_MARGIN_MODE)==ACCOUNT_MARGIN_MODE_RETAIL_HEDGING) return true;
      // Netting/exchange positions may merge manual and EA fills. Current magic alone
      // cannot establish ownership, so recheck their complete deal history before writes.
      if(!HistorySelectByPosition(id)) return false;
      int trades=0;
      for(int i=0;i<HistoryDealsTotal();i++)
        {
         ulong deal=HistoryDealGetTicket(i); long type=0,magic=0;
         if(deal==0 || !HistoryDealGetInteger(deal,DEAL_TYPE,type)) return false;
         if(type!=DEAL_TYPE_BUY && type!=DEAL_TYPE_SELL) continue;
         if(!HistoryDealGetInteger(deal,DEAL_MAGIC,magic) || !TMManualDealAllowed(type,magic)) return false;
         trades++;
        }
      return trades>0;
     }
   bool Selected(ulong ticket,ulong id,ulong magic)
     {
      return Context() && Scope(magic) && PositionSelectByTicket(ticket) &&
             (ulong)PositionGetInteger(POSITION_IDENTIFIER)==id && (ulong)PositionGetInteger(POSITION_MAGIC)==magic && ManualOwnership(id);
     }
   bool Journal(ulong id,string source,string symbol,string outcome,double entry=0,double sl=0,double tp=0,bool force=false)
     {
      if(!force)
        {
         for(int i=0;i<ArraySize(m_marks);i++) if(m_marks[i].id==id)
           {
            if(m_marks[i].outcome==outcome) return true;
            m_marks[i].outcome=outcome; force=true; break;
           }
         if(!force) { int n=ArraySize(m_marks); ArrayResize(m_marks,n+1); m_marks[n].id=id; m_marks[n].outcome=outcome; }
        }
      PrintFormat("TM100 %s #%I64u %s",source,id,outcome);
      int h=FileOpen("Scalp_AutoEntry_Funnel.csv",FILE_READ|FILE_WRITE|FILE_CSV|FILE_ANSI|FILE_SHARE_READ,',',CP_UTF8);
      if(h==INVALID_HANDLE) { Print("TM100 FUNNEL_UNAVAILABLE; modification deferred"); return false; }
      if(FileSize(h)==0) FileWrite(h,"eval_server_time","signal_server_time","source_tag","symbol","strategy","direction","score","status","regime","spread_pct","signal_entry","signal_sl","signal_tp","outcome");
      FileSeek(h,0,SEEK_END);
      datetime now=TimeTradeServer(); if(now<=0) now=TimeCurrent();
      ResetLastError();
      uint bytes=FileWrite(h,TimeToString(now,TIME_DATE|TIME_SECONDS),TimeToString(now,TIME_DATE|TIME_SECONDS),source,symbol,
                           "MANAGEMENT","",0,"TM100","",0,DoubleToString(entry,8),DoubleToString(sl,8),DoubleToString(tp,8),
                           "TM100:"+outcome+" position_id="+(string)id);
      FileFlush(h); int err=GetLastError(); FileClose(h); return bytes>0 && err==0;
     }
   int Atr(string symbol)
     {
      for(int i=0;i<ArraySize(m_atr);i++) if(m_atr[i].symbol==symbol) return m_atr[i].handle;
      int h=iATR(symbol,m_cfg.atr_tf,m_cfg.atr_period);
      if(h==INVALID_HANDLE) return h;
      int n=ArraySize(m_atr); ArrayResize(m_atr,n+1); m_atr[n].symbol=symbol; m_atr[n].handle=h; return h;
     }
   bool MoneyStop(string symbol,int side,double entry,double volume,double cash,double &sl)
     {
      sl=0; double tick=SymbolInfoDouble(symbol,SYMBOL_TRADE_TICK_SIZE),low=0,high=tick,value=0;
      if(tick<=0 || volume<=0 || cash<=0) return false;
      ENUM_ORDER_TYPE type=side==1?ORDER_TYPE_BUY:ORDER_TYPE_SELL;
      bool bracket=false;
      for(int i=0;i<60;i++)
        {
         double price=entry-side*high;
         // Tiny tick moves may round to zero account-currency profit; continue bracketing them.
         if(price<=0 || !OrderCalcProfit(type,symbol,volume,entry,price,value) || !MathIsValidNumber(value) || value>0) return false;
         if(-value>=cash) { bracket=true; break; }
         high*=2;
        }
      if(!bracket) return false;
      for(int i=0;i<64;i++)
        {
         double mid=(low+high)*0.5;
         if(!OrderCalcProfit(type,symbol,volume,entry,entry-side*mid,value) || !MathIsValidNumber(value)) return false;
         if(-value<cash) low=mid; else high=mid;
        }
      sl=entry-side*(low+high)*0.5; return sl>0;
     }
   // Convert a target account-currency profit into a price, by bisection on
   // OrderCalcProfit. Mirrors MoneyStop but for the profit side.
   bool MoneyTarget(string symbol,int side,double entry,double volume,double cash,double &price)
     {
      price=0; double tick=SymbolInfoDouble(symbol,SYMBOL_TRADE_TICK_SIZE),low=0,high=tick,value=0;
      if(tick<=0 || volume<=0 || cash<=0) return false;
      ENUM_ORDER_TYPE type=side==1?ORDER_TYPE_BUY:ORDER_TYPE_SELL;
      bool bracket=false;
      for(int i=0;i<60;i++)
        {
         double candidate=entry+side*high;
         if(candidate<=0 || !OrderCalcProfit(type,symbol,volume,entry,candidate,value) || !MathIsValidNumber(value)) return false;
         if(value>=cash) { bracket=true; break; }
         high*=2;
        }
      if(!bracket) return false;
      for(int i=0;i<64;i++)
        {
         double mid=(low+high)*0.5;
         if(!OrderCalcProfit(type,symbol,volume,entry,entry+side*mid,value) || !MathIsValidNumber(value)) return false;
         if(value<cash) low=mid; else high=mid;
        }
      price=entry+side*(low+high)*0.5; return price>0;
     }
   double SpreadCashCap(string symbol)
     {
      string items[];
      int n=StringSplit(m_cfg.symbol_spread_cap_map,',',items);
      for(int i=0;i<n;i++)
        {
         string pair[];
         if(StringSplit(items[i],':',pair)==2)
           {
            string key=pair[0];
            StringTrimLeft(key); StringTrimRight(key);
            if(key==symbol)
              {
               double val=StringToDouble(pair[1]);
               if(val>=0.0 && MathIsValidNumber(val)) return val;
              }
           }
        }
      return MathMax(0.0,m_cfg.max_spread_cash_tp);
     }
   double SpreadOverlayPrice(string symbol,double volume)
     {
      double bid=SymbolInfoDouble(symbol,SYMBOL_BID),ask=SymbolInfoDouble(symbol,SYMBOL_ASK);
      double tickSize=SymbolInfoDouble(symbol,SYMBOL_TRADE_TICK_SIZE),tickValue=SymbolInfoDouble(symbol,SYMBOL_TRADE_TICK_VALUE);
      return TMSpreadOverlayPrice(MathMax(0.0,ask-bid),tickSize,tickValue,volume,SpreadCashCap(symbol));
     }
   // Cost-aware hard-TP candidate. Returns 0 when the overlay cannot be valued,
   // which leaves the caller on the plain R backstop.
   double CostTargetPrice(string symbol,int side,double entry,double volume,double riskCash,double &costOut)
     {
      costOut=0;
      if(!m_cfg.cost_target_enabled || riskCash<=0) return 0;
      double cash=riskCash+m_cfg.commission_per_lot_rt*volume;
      double price=0;
      if(!MoneyTarget(symbol,side,entry,volume,cash,price)) return 0;
      if(m_cfg.include_spread_in_tp) price+=side*SpreadOverlayPrice(symbol,volume);
      costOut=price;
      return price;
     }
   // One-shot, logged adoption of a legacy MST2_* frozen plan into this
   // namespace. Only the plan's own frozen prices are carried over; nothing is
   // recomputed, so an active trade is never silently rebased or dropped.
   // Returns 1 when a complete legacy plan was adopted, 0 when the position has
   // no legacy plan at all (normal first-run case), and -1 when a legacy plan
   // exists but fails integrity checks, which must pause rather than rebuild.
   int MigrateLegacy(ulong magic,ulong id,string source,string symbol,int side,double entry,double volume,bool preview)
     {
      string legacy="MST2_"+(string)m_login+"_"+IntegerToString((long)LegacyServerHash())+"_"+(string)id+"_";
      if(!GlobalVariableCheck(legacy+"READY")) return 0;
      string required[]={"POLICY","ENTRY","SIDE","V0","SL","TP1","CASHR","CNT","QUOTE","HIT","PART"};
      for(int i=0;i<ArraySize(required);i++)
         if(!GlobalVariableCheck(legacy+required[i]) || !MathIsValidNumber(GlobalVariableGet(legacy+required[i])))
           { Journal(id,source,symbol,"LEGACY_MST2_INCOMPLETE; adoption refused, management paused"); return -1; }
      if(GlobalVariableGet(legacy+"READY")!=201)
        { Journal(id,source,symbol,"LEGACY_MST2_NOT_READY; adoption refused, management paused"); return -1; }
      double lEntry=GlobalVariableGet(legacy+"ENTRY"),lSide=GlobalVariableGet(legacy+"SIDE");
      double lV0=GlobalVariableGet(legacy+"V0"),lSL=GlobalVariableGet(legacy+"SL"),lTP=GlobalVariableGet(legacy+"TP1");
      if(lEntry!=entry || (int)lSide!=side || lSL<=0 || lTP<=0 || lV0<=0)
        { Journal(id,source,symbol,"LEGACY_MST2_INTEGRITY_MISMATCH; adoption refused, management paused"); return -1; }
      if(volume>lV0+1e-8)
        { Journal(id,source,symbol,"LEGACY_MST2_VOLUME_INCREASED; adoption refused, management paused"); return -1; }
      double r=TMOneR(side,entry,lSL);
      if(r<=0)
        { Journal(id,source,symbol,"LEGACY_MST2_NO_RECOVERABLE_R; adoption refused, management paused"); return -1; }
      // Preview must never mutate state, so the adoption is reported and the
      // caller returns without freezing anything.
      if(preview)
        { Journal(id,source,symbol,"PREVIEW_LEGACY_MST2_ADOPT; frozen prices retained",entry,lSL,lTP); return 1; }
      string p=Prefix(magic,id);
      Put(p+"ENTRY",entry); Put(p+"SL0",lSL); Put(p+"R",r); Put(p+"TP",lTP);
      Put(p+"SIDE",side); Put(p+"V0",lV0); Put(p+"POLICY",m_policy);
      // The legacy plan already latched its virtual milestone; carry that state
      // so an armed position is not re-armed from scratch.
      Put(p+"ARM",GlobalVariableGet(legacy+"HIT")==1?1:0); Put(p+"BAR",0);
      if(m_storage_failed || !Put(p+"READY",100)) return -1;
      GlobalVariablesFlush();
      Journal(id,source,symbol,"LEGACY_MST2_ADOPTED; frozen prices retained",entry,lSL,lTP,true);
      return 1;
     }
   bool Modify(ulong ticket,ulong id,ulong magic,string source,double nextSL,double target,string action)
     {
      if(!Selected(ticket,id,magic)) return false;
      string symbol=PositionGetString(POSITION_SYMBOL),p=Prefix(magic,id);
      datetime now=TimeTradeServer(); if(now<=0) now=TimeCurrent();
      if(GlobalVariableCheck(p+"RETRY") && now-GlobalVariableGet(p+"RETRY")<m_cfg.retry_seconds) return false;
      int side=PositionGetInteger(POSITION_TYPE)==POSITION_TYPE_BUY?1:-1;
      double oldSL=PositionGetDouble(POSITION_SL);
      if(oldSL>0) nextSL=side==1?MathMax(nextSL,oldSL):MathMin(nextSL,oldSL);
      MqlTick q; double point=SymbolInfoDouble(symbol,SYMBOL_POINT),tick=SymbolInfoDouble(symbol,SYMBOL_TRADE_TICK_SIZE);
      double clear=(double)MathMax(SymbolInfoInteger(symbol,SYMBOL_TRADE_STOPS_LEVEL),SymbolInfoInteger(symbol,SYMBOL_TRADE_FREEZE_LEVEL))*point+tick;
      if(!SymbolInfoTick(symbol,q) || now-q.time>m_cfg.quote_age_seconds || q.time>now+5 ||
         !TMStopSafe(side,nextSL,q.bid,q.ask,clear)) return false;
      if(target>0 && (side==1?target<=q.ask+clear:target>=q.bid-clear)) return false;
      double freeze=SymbolInfoInteger(symbol,SYMBOL_TRADE_FREEZE_LEVEL)*point;
      if(freeze>0 && ((oldSL>0 && MathAbs((side==1?q.bid:q.ask)-oldSL)<=freeze) ||
                     (PositionGetDouble(POSITION_TP)>0 && MathAbs((side==1?q.bid:q.ask)-PositionGetDouble(POSITION_TP))<=freeze))) return false;
      if(!Journal(id,source,symbol,action+"_REQUEST",PositionGetDouble(POSITION_PRICE_OPEN),nextSL,target,true) || !Put(p+"RETRY",(double)now)) return false;
      if(!Selected(ticket,id,magic)) return false;
      // The only production broker modification call for both managers.
      m_trade.SetExpertMagicNumber(magic);
      bool sent=m_trade.PositionModify(ticket,nextSL,target); uint rc=m_trade.ResultRetcode();
      bool ok=sent && (rc==TRADE_RETCODE_DONE || rc==TRADE_RETCODE_NO_CHANGES);
      Journal(id,source,symbol,action+(ok?"_OK":"_FAILED")+" retcode="+(string)rc,
              PositionGetDouble(POSITION_PRICE_OPEN),nextSL,target,true);
      return ok;
     }
   void Manage(ulong ticket,ulong magic,string source,bool preview)
     {
      if(!PositionSelectByTicket(ticket)) return;
      ulong id=(ulong)PositionGetInteger(POSITION_IDENTIFIER);
      string symbol=PositionGetString(POSITION_SYMBOL);
      if(!ManualOwnership(id)) { Journal(id,source,symbol,"NETTING_MIXED_OR_UNVERIFIED_OWNERSHIP; management paused"); return; }
      if(!Selected(ticket,id,magic)) return;
      string p=Prefix(magic,id);
      double entry=PositionGetDouble(POSITION_PRICE_OPEN),volume=PositionGetDouble(POSITION_VOLUME);
      double sl=PositionGetDouble(POSITION_SL),tp=PositionGetDouble(POSITION_TP);
      int side=PositionGetInteger(POSITION_TYPE)==POSITION_TYPE_BUY?1:-1;
      MqlTick q; datetime now=TimeTradeServer(); if(now<=0) now=TimeCurrent();
      if(!SymbolInfoTick(symbol,q) || q.bid<=0 || q.ask<q.bid || now-q.time>m_cfg.quote_age_seconds || q.time>now+5)
        { Journal(id,source,symbol,"WAIT_FRESH_QUOTE"); return; }
      double point=SymbolInfoDouble(symbol,SYMBOL_POINT),tick=SymbolInfoDouble(symbol,SYMBOL_TRADE_TICK_SIZE);
      int digits=(int)SymbolInfoInteger(symbol,SYMBOL_DIGITS);
      if(point<=0 || tick<=0 || entry<=0 || volume<=0) return;
      double clear=(double)MathMax(SymbolInfoInteger(symbol,SYMBOL_TRADE_STOPS_LEVEL),SymbolInfoInteger(symbol,SYMBOL_TRADE_FREEZE_LEVEL))*point+tick;
      if(!GlobalVariableCheck(p+"READY"))
        {
         if(!m_cfg.adopt_existing)
            for(int i=0;i<ArraySize(m_existing);i++) if(m_existing[i]==id)
              { Journal(id,source,symbol,"UNSEEDED_EXISTING_POSITION; explicit adoption required"); return; }
         // Cutover path: adopt a live legacy MST2 plan before building a new one,
         // so an active trade is never silently orphaned or rebased. A legacy
         // plan that fails integrity checks pauses instead of being rebuilt.
         int legacy=MigrateLegacy(magic,id,source,symbol,side,entry,volume,preview);
         if(legacy!=0) return;
         double initial=sl;
         if(initial<=0 && !MoneyStop(symbol,side,entry,volume,m_cfg.initial_cash_risk,initial))
           { Journal(id,source,symbol,"UNPROTECTED_NO_VALID_INITIAL_SL"); return; }
         if(sl<=0) initial=NormalizeDouble(TMRound(side,initial,tick,false),digits);
         double r=TMOneR(side,entry,initial),risk=0;
         if(r<=0 || !OrderCalcProfit(side==1?ORDER_TYPE_BUY:ORDER_TYPE_SELL,symbol,volume,entry,initial,risk) || !MathIsValidNumber(risk) || risk>=0)
           { Journal(id,source,symbol,"INVALID_ORIGINAL_R"); return; }
         if(m_cfg.initial_cash_risk>0 && -risk>m_cfg.initial_cash_risk+0.01)
           { Journal(id,source,symbol,"INITIAL_RISK_BUDGET_EXCEEDED"); return; }
         double hard=(m_cfg.preserve_existing_tp && tp>0)?tp:NormalizeDouble(TMRound(side,entry+side*m_cfg.hard_tp_r*r,tick,false),digits);
         // Cost-aware overlay: only ever extends the R backstop, never tightens it.
         double costPrice=0;
         if(!(m_cfg.preserve_existing_tp && tp>0) && CostTargetPrice(symbol,side,entry,volume,-risk,costPrice)>0)
           {
            double merged=TMCostTarget(side,hard,costPrice);
            if(merged>0) hard=NormalizeDouble(TMRound(side,merged,tick,false),digits);
           }
         if(side*(hard-entry)<=r+tick*0.5)
           { Journal(id,source,symbol,"HARD_TP_MUST_EXCEED_VIRTUAL_1R"); return; }
         if(!TMStopSafe(side,initial,q.bid,q.ask,clear) || (side==1?hard<=q.ask+clear:hard>=q.bid-clear))
           { Journal(id,source,symbol,"INITIAL_LEVELS_NOT_EXECUTABLE"); return; }
         if(preview) { Journal(id,source,symbol,"PREVIEW_INITIAL_PLAN; volume=100%",entry,initial,hard); return; }
         // Durable prices precede broker calls. No legacy SL/R is silently migrated.
         Put(p+"ENTRY",entry); Put(p+"SL0",initial); Put(p+"R",r); Put(p+"TP",hard);
         Put(p+"SIDE",side); Put(p+"V0",volume); Put(p+"POLICY",m_policy);
         Put(p+"ARM",0); Put(p+"BAR",0);
         if(m_storage_failed || !Put(p+"READY",100)) return;
         GlobalVariablesFlush();
         Journal(id,source,symbol,"PLAN_FROZEN; volume=100%",entry,initial,hard,true);
        }
      string required[]={"ENTRY","SL0","R","TP","SIDE","V0","POLICY","ARM","BAR"};
      for(int i=0;i<ArraySize(required);i++)
         if(!GlobalVariableCheck(p+required[i]) || !MathIsValidNumber(GlobalVariableGet(p+required[i])))
           { Journal(id,source,symbol,"INCOMPLETE_FROZEN_PLAN"); return; }
       if(GlobalVariableGet(p+"READY")==100 && GlobalVariableGet(p+"POLICY")==m_previous_policy)
         {
          // The cadence option changes request timing, not the frozen price plan.
          // Migrate only when every other policy input still matches the prior hash.
          if(!Put(p+"POLICY",m_policy)) return;
          GlobalVariablesFlush();
          Journal(id,source,symbol,"CADENCE_POLICY_MIGRATED; frozen prices retained",entry,sl,tp,true);
         }
       if(GlobalVariableGet(p+"READY")!=100 || GlobalVariableGet(p+"POLICY")!=m_policy ||
         GlobalVariableGet(p+"ENTRY")!=entry || GlobalVariableGet(p+"SIDE")!=side || volume>GlobalVariableGet(p+"V0")+1e-8)
        { Journal(id,source,symbol,"FROZEN_PLAN_OR_POLICY_MISMATCH"); return; }
      double original=GlobalVariableGet(p+"SL0"),r=GlobalVariableGet(p+"R"),hard=GlobalVariableGet(p+"TP");
      if(r<=0 || TMOneR(side,entry,original)!=r || side*(hard-entry)<=r)
        { Journal(id,source,symbol,"INVALID_FROZEN_LEVELS"); return; }
      if(sl<=0 || TMTightens(side,sl,original,tick*0.5) || MathAbs(tp-hard)>tick*0.5)
        {
         double protection=sl<=0?original:(side==1?MathMax(sl,original):MathMin(sl,original));
         if(preview) { Journal(id,source,symbol,"PREVIEW_INITIAL_ATTACH",entry,protection,hard); return; }
         if(!Modify(ticket,id,magic,source,protection,hard,"INITIAL_ATTACH")) return;
         if(!Selected(ticket,id,magic)) return;
         sl=PositionGetDouble(POSITION_SL);
        }
      double quote=side==1?q.bid:q.ask;
      bool armed=GlobalVariableGet(p+"ARM")==1;
      if(!armed && TMArmed(side,entry,quote,r))
        {
         if(preview) { Journal(id,source,symbol,"PREVIEW_VIRTUAL_TP1_ARM; volume=100%"); return; }
         if(!Put(p+"ARM",1)) return;
         GlobalVariablesFlush(); armed=true;
         Journal(id,source,symbol,"VIRTUAL_TP1_ARMED; volume=100%",entry,sl,hard,true);
        }
      if(!armed) { Journal(id,source,symbol,"WAIT_VIRTUAL_1R"); return; }
      double floor=NormalizeDouble(TMRound(side,entry+side*m_cfg.be_buffer_points*point,tick,false),digits);
      if(TMTightens(side,sl,floor,tick*0.5))
        {
         if(!TMStopSafe(side,floor,q.bid,q.ask,clear)) { Journal(id,source,symbol,"WAIT_BE_CLEARANCE"); return; }
         if(preview) { Journal(id,source,symbol,"PREVIEW_BE_BUFFER",entry,floor,hard); return; }
         if(!Modify(ticket,id,magic,source,floor,hard,"BE_BUFFER")) return;
         if(!Selected(ticket,id,magic)) return;
         sl=PositionGetDouble(POSITION_SL);
        }
      datetime bar=iTime(symbol,m_cfg.atr_tf,1);
      if(bar<=0) { Journal(id,source,symbol,"WAIT_TRAIL_BAR_DATA"); return; }
      if(m_cfg.trail_closed_bar_only && (datetime)GlobalVariableGet(p+"BAR")==bar)
        { Journal(id,source,symbol,"WAIT_CLOSED_TRAIL_BAR"); return; }
      double values[],atr=0; int handle=Atr(symbol);
      if(handle!=INVALID_HANDLE && CopyBuffer(handle,0,1,1,values)==1 && MathIsValidNumber(values[0]) && values[0]>0) atr=values[0];
      double gap=atr>0?atr*m_cfg.atr_mult:m_cfg.fallback_points*point;
      if(gap<=0) { Journal(id,source,symbol,"WAIT_TRAIL_ATR"); return; }
      double next=NormalizeDouble(TMCandidate(side,entry,quote,m_cfg.be_buffer_points*point,gap,clear,tick),digits);
      double delta=MathMax(tick,MathMax(m_cfg.min_delta_points*point,m_cfg.min_delta_atr*atr));
      if(next<=0 || !TMStopSafe(side,next,q.bid,q.ask,clear) || !TMTightens(side,sl,next,delta))
        { if(!preview && m_cfg.trail_closed_bar_only) Put(p+"BAR",(double)bar); Journal(id,source,symbol,"WAIT_TRAIL_IMPROVEMENT"); return; }
      if(preview) { Journal(id,source,symbol,"PREVIEW_FULL_VOLUME_TRAIL",entry,next,hard); return; }
      if(Modify(ticket,id,magic,source,next,hard,"FULL_VOLUME_TRAIL") && m_cfg.trail_closed_bar_only) Put(p+"BAR",(double)bar);
     }
public:
   CTradeMgmtCore() { m_ready=false; m_storage_failed=false; m_last_prune=0; }
   bool Init(STM_Config &cfg)
     {
      m_cfg=cfg;
      if(cfg.base_magic==0 || cfg.hard_tp_r<=1 || !MathIsValidNumber(cfg.hard_tp_r) || cfg.initial_cash_risk<0 ||
         !MathIsValidNumber(cfg.initial_cash_risk) || cfg.be_buffer_points<0 || !MathIsValidNumber(cfg.be_buffer_points) ||
         PeriodSeconds(cfg.atr_tf)<=0 || cfg.atr_period<1 || cfg.atr_mult<=0 || !MathIsValidNumber(cfg.atr_mult) ||
         cfg.fallback_points<0 || cfg.min_delta_points<0 || cfg.min_delta_atr<0 ||
         !MathIsValidNumber(cfg.min_delta_points) || !MathIsValidNumber(cfg.min_delta_atr) ||
         cfg.commission_per_lot_rt<0 || !MathIsValidNumber(cfg.commission_per_lot_rt) ||
         cfg.max_spread_cash_tp<0 || !MathIsValidNumber(cfg.max_spread_cash_tp) ||
         cfg.quote_age_seconds<1 || cfg.retry_seconds<1 || cfg.prune_seconds<1) return false;
      m_login=AccountInfoInteger(ACCOUNT_LOGIN); m_server=AccountInfoString(ACCOUNT_SERVER); m_currency=AccountInfoString(ACCOUNT_CURRENCY);
      m_prefix="TM100_"+(string)m_login+"_"+(string)Hash(m_server)+"_";
       string policyBase=StringFormat("TM100|%.8f|%.8f|%d|%.8f|%d|%d|%.8f|%d|%.8f|%.8f|%d|%d|%d|%.8f|%d|%.8f|%s",
                    cfg.initial_cash_risk,cfg.hard_tp_r,(int)cfg.preserve_existing_tp,cfg.be_buffer_points,
                    (int)cfg.atr_tf,cfg.atr_period,cfg.atr_mult,cfg.fallback_points,cfg.min_delta_points,
                    cfg.min_delta_atr,cfg.quote_age_seconds,cfg.retry_seconds,
                    (int)cfg.cost_target_enabled,cfg.commission_per_lot_rt,(int)cfg.include_spread_in_tp,
                     cfg.max_spread_cash_tp,cfg.symbol_spread_cap_map);
       m_previous_policy=Hash(policyBase);
       m_policy=Hash(policyBase+"|TRAIL_CLOSED_BAR="+(string)(int)cfg.trail_closed_bar_only);
      ArrayResize(m_existing,0);
      for(int i=0;i<PositionsTotal();i++)
        { if(PositionGetTicket(i)==0) continue; int n=ArraySize(m_existing); ArrayResize(m_existing,n+1); m_existing[n]=(ulong)PositionGetInteger(POSITION_IDENTIFIER); }
      m_trade.SetAsyncMode(false); m_ready=true; return Context();
     }
   bool AcquireScope(ulong magic)
     {
      if(!Context() || !Scope(magic)) return false;
      for(int i=0;i<ArraySize(m_locks);i++) if(m_locks[i].magic==magic) return m_locks[i].handle!=INVALID_HANDLE;
      int h=FileOpen("TM100_Manager_"+(string)m_login+"_"+(string)Hash(m_server)+"_"+(string)magic+".lock",FILE_READ|FILE_WRITE|FILE_BIN);
      if(h==INVALID_HANDLE) { Print("TM100 duplicate manager scope: ",magic); return false; }
      int n=ArraySize(m_locks); ArrayResize(m_locks,n+1); m_locks[n].magic=magic; m_locks[n].handle=h; return true;
     }
   void ProcessScope(ulong magic,string source,bool preview,string onlySymbol="")
     {
      if(!AcquireScope(magic)) return;
      for(int i=PositionsTotal()-1;i>=0;i--)
        {
         ulong ticket=PositionGetTicket(i); if(ticket==0) continue;
         if((ulong)PositionGetInteger(POSITION_MAGIC)!=magic || (onlySymbol!="" && PositionGetString(POSITION_SYMBOL)!=onlySymbol)) continue;
         Manage(ticket,magic,source,preview);
        }
      Prune();
     }
   void Prune()
     {
      if(!Context()) return;
      ulong now=GetTickCount64(); if(m_last_prune!=0 && now-m_last_prune<(ulong)m_cfg.prune_seconds*1000) return; m_last_prune=now;
      string absent[];
      for(int i=GlobalVariablesTotal()-1;i>=0;i--)
        {
         string name=GlobalVariableName(i);
         if(StringFind(name,m_prefix)!=0 || StringSubstr(name,StringLen(name)-6)!="_READY") continue;
         string tail=StringSubstr(name,StringLen(m_prefix)),parts[];
         if(StringSplit(tail,'_',parts)!=3) continue;
         ulong magic=(ulong)StringToInteger(parts[0]),id=(ulong)StringToInteger(parts[1]); if(!Scope(magic)) continue;
         bool live=false;
         for(int j=0;j<PositionsTotal();j++) if(PositionGetTicket(j)>0 && (ulong)PositionGetInteger(POSITION_IDENTIFIER)==id) { live=true; break; }
         if(live) continue;
         string prefix=Prefix(magic,id); bool twice=false;
         for(int j=0;j<ArraySize(m_absent);j++) if(m_absent[j]==prefix) twice=true;
         if(twice) { GlobalVariablesDeleteAll(prefix); continue; }
         int n=ArraySize(absent); ArrayResize(absent,n+1); absent[n]=prefix;
        }
      ArrayResize(m_absent,ArraySize(absent)); ArrayCopy(m_absent,absent);
     }
   void Shutdown()
     {
      for(int i=0;i<ArraySize(m_locks);i++) if(m_locks[i].handle!=INVALID_HANDLE) FileClose(m_locks[i].handle);
      for(int i=0;i<ArraySize(m_atr);i++) if(m_atr[i].handle!=INVALID_HANDLE) IndicatorRelease(m_atr[i].handle);
      ArrayResize(m_locks,0); ArrayResize(m_atr,0); m_ready=false;
     }
  };
#endif
