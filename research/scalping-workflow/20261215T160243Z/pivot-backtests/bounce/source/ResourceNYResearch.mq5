#property strict
#property version "1.00"
void RStage(string stage,int direction,double sl,double tp,double volume);
#define OnInit SourceOnInit
#define OnTick SourceOnTick
#define OnDeinit SourceOnDeinit
#define OnTradeTransaction SourceTransaction
#include "MeasuredSource.mq5"
#undef OnInit
#undef OnTick
#undef OnDeinit
#undef OnTradeTransaction
input string InpResearchTrack="USD10000";
int rf=INVALID_HANDLE,rs=INVALID_HANDLE;bool active=false;ulong pid=0;int dir=0;
double ep=0,sl0=0,tp0=0,vol=0,risk=0,cash=0,mae=0,mfe=0,entrySpread=0;datetime et=0;
bool confirmed=false,requested=false;
string T(datetime t){return TimeToString(t,TIME_DATE|TIME_SECONDS);}
string NY(datetime t){return T(t+InpNyUtcOffsetHours*3600);}
void RStage(string stage,int direction,double sl,double tp,double volume)
{
 if(stage=="CONFIRM")confirmed=true;if(stage=="REQUEST")requested=true;
 MqlTick q;SymbolInfoTick(_Symbol,q);
 FileWrite(rs,"EXP-RESOURCE-PIVOT-BOUNCE-01",InpResearchTrack,stage,T(TimeCurrent()),NY(TimeCurrent()),direction,q.bid,q.ask,sl,tp,volume,AccountInfoDouble(ACCOUNT_EQUITY),AccountInfoDouble(ACCOUNT_EQUITY)*InpRiskPctEquity/100,g_ctx.high,g_ctx.low,g_ctx.daily_fills,g_ctx.equity_halt_active,g_ctx.winner_halt_active,g_trade.ResultRetcode());
}
bool SelectMine(){for(int i=PositionsTotal()-1;i>=0;i--)if(PositionGetTicket(i)>0&&PositionGetString(POSITION_SYMBOL)==_Symbol&&(ulong)PositionGetInteger(POSITION_MAGIC)==InpMagicNumber)return true;return false;}
void Extreme(double p){if(risk<=0)return;double r=dir*(p-ep)/risk;mae=MathMin(mae,r);mfe=MathMax(mfe,r);}
void Capture(){if(!SelectMine())return;pid=(ulong)PositionGetInteger(POSITION_IDENTIFIER);ep=PositionGetDouble(POSITION_PRICE_OPEN);sl0=PositionGetDouble(POSITION_SL);tp0=PositionGetDouble(POSITION_TP);vol=PositionGetDouble(POSITION_VOLUME);et=(datetime)PositionGetInteger(POSITION_TIME);dir=PositionGetInteger(POSITION_TYPE)==POSITION_TYPE_BUY?1:-1;risk=MathAbs(ep-sl0);double v=0;cash=OrderCalcProfit(dir>0?ORDER_TYPE_BUY:ORDER_TYPE_SELL,_Symbol,vol,ep,sl0,v)&&v<0?-v:0;mae=0;mfe=0;active=true;MqlTick q;SymbolInfoTick(_Symbol,q);entrySpread=q.ask-q.bid;Extreme(dir>0?q.bid:q.ask);}
void Finish(){if(!active||!HistorySelect(et,TimeCurrent()))return;double net=0,xp=0;datetime xt=0;long reason=-1;for(int i=0;i<HistoryDealsTotal();i++){ulong d=HistoryDealGetTicket(i);if((ulong)HistoryDealGetInteger(d,DEAL_POSITION_ID)!=pid)continue;net+=HistoryDealGetDouble(d,DEAL_PROFIT)+HistoryDealGetDouble(d,DEAL_COMMISSION)+HistoryDealGetDouble(d,DEAL_SWAP)+HistoryDealGetDouble(d,DEAL_FEE);long e=HistoryDealGetInteger(d,DEAL_ENTRY);if(e==DEAL_ENTRY_OUT||e==DEAL_ENTRY_OUT_BY){xt=(datetime)HistoryDealGetInteger(d,DEAL_TIME);xp=HistoryDealGetDouble(d,DEAL_PRICE);reason=HistoryDealGetInteger(d,DEAL_REASON);}}if(xt==0)return;Extreme(xp);FileWrite(rf,"EXP-RESOURCE-PIVOT-BOUNCE-01",InpResearchTrack,pid,dir,T(et),NY(et),ep,sl0,tp0,vol,cash,entrySpread,T(xt),NY(xt),xp,EnumToString((ENUM_DEAL_REASON)reason),net,cash>0?DoubleToString(net/cash,8):"",mae,mfe);FileFlush(rf);active=false;}
int OnInit(){if(!MQLInfoInteger(MQL_TESTER))return INIT_FAILED;int result=SourceOnInit();if(result!=INIT_SUCCEEDED)return result;if(!g_trade.SetTypeFillingBySymbol(_Symbol))return INIT_FAILED;rf=FileOpen("Resource_"+InpResearchTrack+"_trades.csv",FILE_WRITE|FILE_CSV|FILE_ANSI,',');rs=FileOpen("Resource_"+InpResearchTrack+"_signals.csv",FILE_WRITE|FILE_CSV|FILE_ANSI,',');if(rf==INVALID_HANDLE||rs==INVALID_HANDLE)return INIT_FAILED;FileWrite(rf,"experiment_id","track","position_id","direction","entry_server","entry_ny","entry","sl","tp","volume","initial_risk_cash","entry_spread","exit_server","exit_ny","exit","exit_reason","net_usd","net_r","mae_r","mfe_r");FileWrite(rs,"experiment_id","track","stage","server","ny","direction","bid","ask","sl","tp","volume","equity","budget","range_high","range_low","daily_fills","equity_halt","winner_halt","retcode");Print("RESOURCE_ADAPTER tester only; symbol-supported filling; measurement hooks only");return INIT_SUCCEEDED;}
void OnTick(){bool open=SelectMine();if(active&&!open)Finish();if(open&&!active)Capture();if(active&&open){MqlTick q;SymbolInfoTick(_Symbol,q);Extreme(dir>0?q.bid:q.ask);}confirmed=false;requested=false;SourceOnTick();if(confirmed&&!requested)RStage("BLOCKED_AFTER_CONFIRM_UNCLASSIFIED",0,0,0,0);if(!active&&SelectMine())Capture();}
void OnTradeTransaction(const MqlTradeTransaction &t,const MqlTradeRequest &q,const MqlTradeResult &r){SourceTransaction(t,q,r);}
void OnDeinit(const int reason){if(active&&!SelectMine())Finish();PrintFormat("RESOURCE_TELEMETRY unclosed=%d",active);if(rf!=INVALID_HANDLE)FileClose(rf);if(rs!=INVALID_HANDLE)FileClose(rs);SourceOnDeinit(reason);}
