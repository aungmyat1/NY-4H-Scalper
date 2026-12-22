#property strict
#property version "3.03"
#property description "Portable MT5 manual manager: any login, demo/real, hedging/netting, multi-symbol, preview by default."
#include "../../ea/TradeMgmt_Core.mqh"
#include "MM131_Policy.mqh"
input long InpAllowedLogin=0; // 0 = any account; positive value optionally restricts the login
input bool InpAllowLiveAccount=true; // true = demo/contest/real; false = demo/contest only
input bool InpDryRun=true;
input bool InpEnableManagement=false;
input bool InpOnlyCurrentSymbol=false;
input long InpMagicFilter=0;
input bool InpAdoptExisting=false;
input double InpRiskCash=10.0; // Initial price-loss budget in ACCOUNT currency
input double InpRiskUSD=0.0; // Deprecated SET alias: >0 overrides InpRiskCash in ACCOUNT currency
input double InpHardTpR=2.0;
input bool InpPreserveExistingTP=true;
input double InpBreakevenBufferPts=5;
input ENUM_TIMEFRAMES InpTrailTf=PERIOD_M5;
input bool InpTrailClosedBarOnly=false; // false: refresh from fresh quotes; ATR still uses the last closed bar.
input int InpAtrPeriod=14;
input double InpTrailAtrMult=1.25;
input int InpTrailFallbackPts=150;
input double InpTrailMinDeltaPts=5;
input double InpTrailMinDeltaAtr=0.25;
input int InpMaxQuoteAgeSec=10;
input int InpRetrySeconds=3;
input int InpPruneIntervalSec=300;
input bool InpCostTargetEnabled=true;      // Extend the R backstop by commission + capped spread
input double InpCommissionPerLotRT=6.0;    // ACCOUNT currency/lot round turn; user estimate, not detected fees
input bool InpIncludeSpreadInTP=true;      // Add the capped spread overlay to the hard TP
input double InpMaxSpreadCashForTP=1.50;   // Max spread overlay in account currency
input string InpSymbolSpreadCapMap="";     // Optional per-symbol cash overrides, e.g. "XAUUSD-VIP:2.50,BTCUSD:3.00"
input double InpPartialPctAtTP1=0; // Compatibility: nonzero is rejected; shared engine never partial-closes.
input bool InpEnableTrailAfterTP1=true; // Compatibility: false is rejected by the unified runner.
CTradeMgmtCore g_management;
string g_lock="";
double g_owner=0;
bool ContextAllowed()
  {
   return TMManualAccountAllowed(InpAllowedLogin,AccountInfoInteger(ACCOUNT_LOGIN),
                                 AccountInfoInteger(ACCOUNT_TRADE_MODE),AccountInfoInteger(ACCOUNT_MARGIN_MODE),
                                 InpAllowLiveAccount) && AccountInfoString(ACCOUNT_CURRENCY)!="";
  }
bool Authorized(ulong ticket,ulong id)
  {
   return ContextAllowed() && PositionSelectByTicket(ticket) &&
          (ulong)PositionGetInteger(POSITION_IDENTIFIER)==id && PositionGetInteger(POSITION_MAGIC)==0;
  }
int OnInit()
  {
   if(!ContextAllowed() || InpMagicFilter!=0 || InpPartialPctAtTP1!=0 || !InpEnableTrailAfterTP1 || TMCashRisk(InpRiskCash,InpRiskUSD)<=0)
      return INIT_PARAMETERS_INCORRECT;
   g_lock="MM131_LOCK_"+(string)AccountInfoInteger(ACCOUNT_LOGIN); g_owner=(double)ChartID(); double holder=0;
   if(MM131AcquireAccountLock(g_lock,g_owner,holder)!=1) { g_lock=""; Print("TM100 manual account lock held"); return INIT_FAILED; }
   STM_Config cfg; TMDefaultConfig(cfg); cfg.manual_only=true; cfg.allow_live=InpAllowLiveAccount; cfg.initial_cash_risk=TMCashRisk(InpRiskCash,InpRiskUSD);
   cfg.adopt_existing=InpAdoptExisting; cfg.hard_tp_r=InpHardTpR; cfg.preserve_existing_tp=InpPreserveExistingTP;
   cfg.be_buffer_points=InpBreakevenBufferPts; cfg.atr_tf=InpTrailTf; cfg.trail_closed_bar_only=InpTrailClosedBarOnly; cfg.atr_period=InpAtrPeriod;
   cfg.atr_mult=InpTrailAtrMult; cfg.fallback_points=InpTrailFallbackPts; cfg.min_delta_points=InpTrailMinDeltaPts;
   cfg.min_delta_atr=InpTrailMinDeltaAtr; cfg.quote_age_seconds=InpMaxQuoteAgeSec;
   cfg.retry_seconds=InpRetrySeconds; cfg.prune_seconds=InpPruneIntervalSec;
   cfg.cost_target_enabled=InpCostTargetEnabled; cfg.commission_per_lot_rt=InpCommissionPerLotRT;
   cfg.include_spread_in_tp=InpIncludeSpreadInTP; cfg.max_spread_cash_tp=InpMaxSpreadCashForTP;
   cfg.symbol_spread_cap_map=InpSymbolSpreadCapMap;
   if(!g_management.Init(cfg) || !g_management.AcquireScope(0) || !EventSetTimer(1)) return INIT_FAILED;
   Print("TM100 manual manager: virtual +1R -> BE+buffer -> 100%-volume trailing; separate hard TP; account=",EnumToString((ENUM_ACCOUNT_TRADE_MODE)AccountInfoInteger(ACCOUNT_TRADE_MODE)),"; currency=",AccountInfoString(ACCOUNT_CURRENCY),"; risk_cash=",TMCashRisk(InpRiskCash,InpRiskUSD),"; preview=",InpDryRun || !InpEnableManagement);
   return INIT_SUCCEEDED;
  }
void OnTick()
  {
   if(ContextAllowed()) g_management.ProcessScope(0,"MANUAL",InpDryRun || !InpEnableManagement,InpOnlyCurrentSymbol?_Symbol:"");
  }
void OnTimer() { OnTick(); }
void OnDeinit(const int reason)
  {
   EventKillTimer(); g_management.Shutdown();
   if(g_lock!="" && GlobalVariableCheck(g_lock) && GlobalVariableGet(g_lock)==g_owner) GlobalVariableDel(g_lock);
  }
