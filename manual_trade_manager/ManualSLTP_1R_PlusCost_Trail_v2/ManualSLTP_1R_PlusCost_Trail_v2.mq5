#property strict
#property version "3.00"
#property description "Unified TM100 manual wrapper: magic 0 only, USD demo hedging, preview by default."
#include "../../ea/TradeMgmt_Core.mqh"
#include "MM131_Policy.mqh"
input long InpAllowedLogin=1144985;
input bool InpDryRun=true;
input bool InpEnableManagement=false;
input bool InpOnlyCurrentSymbol=true;
input long InpMagicFilter=0;
input bool InpAdoptExisting=false;
input double InpRiskUSD=10.0;
input double InpHardTpR=2.0;
input bool InpPreserveExistingTP=true;
input double InpBreakevenBufferPts=5;
input ENUM_TIMEFRAMES InpTrailTf=PERIOD_M5;
input int InpAtrPeriod=14;
input double InpTrailAtrMult=1.25;
input int InpTrailFallbackPts=150;
input double InpTrailMinDeltaPts=5;
input double InpTrailMinDeltaAtr=0.25;
input int InpMaxQuoteAgeSec=10;
input int InpRetrySeconds=3;
input int InpPruneIntervalSec=300;
input double InpPartialPctAtTP1=0; // Compatibility: nonzero is rejected; shared engine never partial-closes.
input bool InpEnableTrailAfterTP1=true; // Compatibility: false is rejected by the unified runner.
CTradeMgmtCore g_management;
string g_lock="";
double g_owner=0;
bool ContextAllowed()
  {
   return AccountInfoInteger(ACCOUNT_LOGIN)==InpAllowedLogin &&
          AccountInfoInteger(ACCOUNT_TRADE_MODE)==ACCOUNT_TRADE_MODE_DEMO &&
          AccountInfoInteger(ACCOUNT_MARGIN_MODE)==ACCOUNT_MARGIN_MODE_RETAIL_HEDGING &&
          AccountInfoString(ACCOUNT_CURRENCY)=="USD";
  }
bool Authorized(ulong ticket,ulong id)
  {
   return ContextAllowed() && PositionSelectByTicket(ticket) &&
          (ulong)PositionGetInteger(POSITION_IDENTIFIER)==id && PositionGetInteger(POSITION_MAGIC)==0;
  }
int OnInit()
  {
   if(!ContextAllowed() || InpMagicFilter!=0 || InpPartialPctAtTP1!=0 || !InpEnableTrailAfterTP1 || InpRiskUSD<=0)
      return INIT_PARAMETERS_INCORRECT;
   g_lock="MM131_LOCK_"+(string)AccountInfoInteger(ACCOUNT_LOGIN); g_owner=(double)ChartID(); double holder=0;
   if(MM131AcquireAccountLock(g_lock,g_owner,holder)!=1) { g_lock=""; Print("TM100 manual account lock held"); return INIT_FAILED; }
   STM_Config cfg; TMDefaultConfig(cfg); cfg.manual_only=true; cfg.initial_cash_risk=InpRiskUSD;
   cfg.adopt_existing=InpAdoptExisting; cfg.hard_tp_r=InpHardTpR; cfg.preserve_existing_tp=InpPreserveExistingTP;
   cfg.be_buffer_points=InpBreakevenBufferPts; cfg.atr_tf=InpTrailTf; cfg.atr_period=InpAtrPeriod;
   cfg.atr_mult=InpTrailAtrMult; cfg.fallback_points=InpTrailFallbackPts; cfg.min_delta_points=InpTrailMinDeltaPts;
   cfg.min_delta_atr=InpTrailMinDeltaAtr; cfg.quote_age_seconds=InpMaxQuoteAgeSec;
   cfg.retry_seconds=InpRetrySeconds; cfg.prune_seconds=InpPruneIntervalSec;
   if(!g_management.Init(cfg) || !g_management.AcquireScope(0) || !EventSetTimer(1)) return INIT_FAILED;
   Print("TM100 manual manager: virtual +1R -> BE+buffer -> 100%-volume trailing; separate hard TP; preview=",InpDryRun || !InpEnableManagement);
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
