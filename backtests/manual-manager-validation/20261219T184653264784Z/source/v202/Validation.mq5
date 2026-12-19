#property strict
input int TestCalcFailure=0;
input bool TestQuoteStale=false;
bool ManagerSymbolInfoTick(const string symbol,MqlTick &tick)
{
 bool ok=SymbolInfoTick(symbol,tick);
 if(ok && TestQuoteStale)tick.time-=60;
 return ok;
}
bool ManagerOrderCalcProfit(ENUM_ORDER_TYPE type,const string symbol,double volume,double open,double close,double &profit)
{
 if(!MQLInfoInteger(MQL_TESTER))return false;
 if(TestCalcFailure==1)return false;
 return OrderCalcProfit(type,symbol,volume,open,close,profit);
}
#define OrderCalcProfit ManagerOrderCalcProfit
#define SymbolInfoTick ManagerSymbolInfoTick
#define OnInit ManagerInit
#define OnTick ManagerTick
#define OnDeinit ManagerDeinit
#include "Manager.mq5"
#undef OnInit
#undef OnTick
#undef OnDeinit
#undef OrderCalcProfit
#undef SymbolInfoTick
#include "HarnessBody.mqh"
