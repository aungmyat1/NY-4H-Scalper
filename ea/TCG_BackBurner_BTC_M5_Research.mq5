// TCG BackBurner-inspired BTC research adaptation. Not an official TCG EA.
// Source concept: https://www.chartguys.com/educational-videos/backburner-trade-strategy
// Numeric filters/confirmation/exits below are project research assumptions.
#property version "1.00"
#include <Trade/Trade.mqh>
#include "BacktestControls.mqh"
input bool   InpAllowLive=false;
input double InpRiskPercent=0.25;
input int    InpBreakoutLookback=20;
input double InpImpulseATR=1.5;
input int    InpContextHours=6;
input int    InpConfirmBars=3;
input double InpOversold=30.0;
input double InpStopBufferATR=0.1;
input double InpTargetR=1.5;
input double InpMaxSpreadStopPct=15.0;
input ulong  InpMagicNumber=2026121404;

CTrade trade;
int hRsi=INVALID_HANDLE,hAtr=INVALID_HANDLE,hH1Atr=INVALID_HANDLE;
int hEma20=INVALID_HANDLE,hEma50=INVALID_HANDLE;
datetime lastM5=0,lastBreakout=0,contextStart=0;
bool contextActive=false,armed=false;
int elapsed=0;
double setupLow=0;

bool ReadValue(int handle,int shift,double &v)
{
 double x[1];
 if(CopyBuffer(handle,0,shift,1,x)!=1 || !MathIsValidNumber(x[0])) return false;
 v=x[0]; return true;
}
bool HasPosition()
{
 for(int i=PositionsTotal()-1;i>=0;i--)
 {
  ulong ticket=PositionGetTicket(i);
  if(ticket>0 && PositionGetString(POSITION_SYMBOL)==_Symbol &&
     (ulong)PositionGetInteger(POSITION_MAGIC)==InpMagicNumber) return true;
 }
 return false;
}
double LotsForStop(double entry,double stop)
{
 if(BTEnabled()) return BTFixedVolume();
 double loss=0;
 if(!OrderCalcProfit(ORDER_TYPE_BUY,_Symbol,1.0,entry,stop,loss) || loss>=0) return 0;
 double step=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP);
 double minimum=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN);
 double maximum=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MAX);
 if(step<=0) return 0;
 double lots=MathFloor((AccountInfoDouble(ACCOUNT_EQUITY)*InpRiskPercent/100.0/(-loss))/step)*step;
 if(lots<minimum) return 0;
 return MathMin(lots,maximum);
}
int OnInit()
{
 if(!BTValidConfiguration() || _Period!=PERIOD_M5 || InpConfirmBars<1 ||
    InpContextHours<1 || InpBreakoutLookback<2 || InpTargetR<=0)
    return INIT_PARAMETERS_INCORRECT;
 trade.SetExpertMagicNumber(InpMagicNumber);
 trade.SetTypeFillingBySymbol(_Symbol);
 trade.SetDeviationInPoints(100);
 hRsi=iRSI(_Symbol,PERIOD_M5,14,PRICE_CLOSE);
 hAtr=iATR(_Symbol,PERIOD_M5,14);
 hH1Atr=iATR(_Symbol,PERIOD_H1,14);
 hEma20=iMA(_Symbol,PERIOD_H1,20,0,MODE_EMA,PRICE_CLOSE);
 hEma50=iMA(_Symbol,PERIOD_H1,50,0,MODE_EMA,PRICE_CLOSE);
 if(hRsi==INVALID_HANDLE || hAtr==INVALID_HANDLE || hH1Atr==INVALID_HANDLE ||
    hEma20==INVALID_HANDLE || hEma50==INVALID_HANDLE) return INIT_FAILED;
 return INIT_SUCCEEDED;
}
void OnDeinit(const int reason)
{
 if(hRsi!=INVALID_HANDLE) IndicatorRelease(hRsi);
 if(hAtr!=INVALID_HANDLE) IndicatorRelease(hAtr);
 if(hH1Atr!=INVALID_HANDLE) IndicatorRelease(hH1Atr);
 if(hEma20!=INVALID_HANDLE) IndicatorRelease(hEma20);
 if(hEma50!=INVALID_HANDLE) IndicatorRelease(hEma50);
}
void OnTick()
{
 BTCloseAtWindowEnd(trade,InpMagicNumber);
 if(!MQLInfoInteger(MQL_TESTER) && !InpAllowLive) return;
 datetime current=iTime(_Symbol,PERIOD_M5,0);
 if(current==0 || current==lastM5) return;
 lastM5=current;
 if(Bars(_Symbol,PERIOD_H1)<250 || Bars(_Symbol,PERIOD_M5)<250) return;

 MqlRates h1[],m5[];
 ArraySetAsSeries(h1,true); ArraySetAsSeries(m5,true);
 int need=InpBreakoutLookback+2;
 if(CopyRates(_Symbol,PERIOD_H1,0,need,h1)!=need ||
    CopyRates(_Symbol,PERIOD_M5,0,3,m5)!=3) return;
 double e20,e50,e20old,atrH,atr,rsi,rsiOld;
 if(!ReadValue(hEma20,1,e20) || !ReadValue(hEma50,1,e50) ||
    !ReadValue(hEma20,4,e20old) || !ReadValue(hH1Atr,1,atrH) ||
    !ReadValue(hAtr,1,atr) || !ReadValue(hRsi,1,rsi) ||
    !ReadValue(hRsi,2,rsiOld) || atr<=0 || atrH<=0) return;

 // Context updates use completed H1 only; may be prepared before entry session.
 if(contextActive && (TimeCurrent()>=contextStart+InpContextHours*3600 || h1[1].close<=e20))
 { contextActive=false; armed=false; }
 if(!contextActive && h1[1].time!=lastBreakout)
 {
  double priorHigh=-DBL_MAX;
  for(int i=2;i<need;i++) priorHigh=MathMax(priorHigh,h1[i].high);
  bool impulse=h1[1].close>priorHigh && h1[1].close>h1[1].open &&
       h1[1].high-h1[1].low>=InpImpulseATR*atrH &&
       e20>e50 && e20>e20old;
  if(impulse)
  {
   lastBreakout=h1[1].time;
   contextStart=h1[1].time+3600;
   contextActive=true; armed=false; elapsed=0;
  }
 }
 if(!contextActive || m5[1].time<contextStart) return;

 // Only the first fresh RSI entry below threshold belongs to this episode.
 if(!armed && rsi<InpOversold && rsiOld>=InpOversold)
 {
  armed=true; elapsed=0; setupLow=m5[1].low;
  return; // A later closed candle must confirm the research variant.
 }
 if(!armed) return;
 elapsed++;
 setupLow=MathMin(setupLow,m5[1].low);
 bool confirmation=rsi>=InpOversold && rsiOld<InpOversold && m5[1].close>m5[1].open;
 if(!confirmation && elapsed<InpConfirmBars) return;
 // Consume first oversold episode even if expiry, guards or request reject it.
 contextActive=false; armed=false;
 if(!confirmation || !BTCanEnter(InpMagicNumber) || HasPosition()) return;

 double ask=SymbolInfoDouble(_Symbol,SYMBOL_ASK),bid=SymbolInfoDouble(_Symbol,SYMBOL_BID);
 double tick=BTTickSize();
 if(ask<=0 || bid<=0 || tick<=0) return;
 double sl=NormalizeDouble(MathFloor((setupLow-InpStopBufferATR*atr)/tick)*tick,_Digits);
 double risk=ask-sl;
 double minimum=SymbolInfoInteger(_Symbol,SYMBOL_TRADE_STOPS_LEVEL)*_Point;
 if(risk<=0 || risk<minimum || ask-bid>risk*InpMaxSpreadStopPct/100.0) return;
 double tp=NormalizeDouble(MathCeil((ask+risk*InpTargetR)/tick)*tick,_Digits);
 double lots=LotsForStop(ask,sl);
 if(lots<=0 || !BTCheckMargin(true,lots,ask)) return;
 bool ok=trade.Buy(lots,_Symbol,ask,sl,tp,"TCG_BB_RESEARCH");
 PrintFormat("BackBurner research request: ok=%d retcode=%u deal=%I64u volume=%.3f",
             ok,trade.ResultRetcode(),trade.ResultDeal(),lots);
}
