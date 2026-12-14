// TCG BackBurner-inspired BTC research adaptation. Not an official TCG EA.
// Source concept: https://www.chartguys.com/educational-videos/backburner-trade-strategy
// Numeric filters/confirmation/exits below are project research assumptions.
#property version "1.01"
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
datetime lastDiagnosticH1=0;
int checkedBars=0,dataWaits=0,h1Checks=0,contexts=0,arms=0,confirmations=0;
int expiredSetups=0,windowBlocks=0,positionBlocks=0,spreadBlocks=0,requests=0;

bool DiagnosticsEnabled() { return (bool)MQLInfoInteger(MQL_TESTER); }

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
 if(DiagnosticsEnabled())
    Print("BB_INIT v1.01: unchanged entry thresholds; tester diagnostics enabled; retry unavailable data within the same M5 bar.");
 return INIT_SUCCEEDED;
}
void OnDeinit(const int reason)
{
 if(DiagnosticsEnabled())
    PrintFormat("BB_SUMMARY bars=%d data_waits=%d h1_checks=%d contexts=%d arms=%d confirmations=%d expired_setups=%d window_blocks=%d position_blocks=%d spread_blocks=%d requests=%d",
       checkedBars,dataWaits,h1Checks,contexts,arms,confirmations,expiredSetups,windowBlocks,positionBlocks,spreadBlocks,requests);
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
 // Do not consume this M5 bar until all history/indicators are available.
 // A transient data wait must permit another attempt on its next tick.
 if(Bars(_Symbol,PERIOD_H1)<250 || Bars(_Symbol,PERIOD_M5)<250)
 { dataWaits++; return; }

 MqlRates h1[],m5[];
 ArraySetAsSeries(h1,true); ArraySetAsSeries(m5,true);
 int need=InpBreakoutLookback+2;
 if(CopyRates(_Symbol,PERIOD_H1,0,need,h1)!=need ||
    CopyRates(_Symbol,PERIOD_M5,0,3,m5)!=3) { dataWaits++; return; }
 double e20,e50,e20old,atrH,atr,rsi,rsiOld;
 if(!ReadValue(hEma20,1,e20) || !ReadValue(hEma50,1,e50) ||
    !ReadValue(hEma20,4,e20old) || !ReadValue(hH1Atr,1,atrH) ||
    !ReadValue(hAtr,1,atr) || !ReadValue(hRsi,1,rsi) ||
    !ReadValue(hRsi,2,rsiOld) || atr<=0 || atrH<=0)
 { dataWaits++; return; }
 lastM5=current;
 checkedBars++;

 double priorHigh=-DBL_MAX;
 for(int i=2;i<need;i++) priorHigh=MathMax(priorHigh,h1[i].high);
 bool breakout=h1[1].close>priorHigh;
 bool bullish=h1[1].close>h1[1].open;
 bool large=h1[1].high-h1[1].low>=InpImpulseATR*atrH;
 bool stacked=e20>e50, rising=e20>e20old;
 bool impulse=breakout && bullish && large && stacked && rising;
 if(h1[1].time!=lastDiagnosticH1)
 {
  lastDiagnosticH1=h1[1].time; h1Checks++;
  if(DiagnosticsEnabled())
     PrintFormat("BB_H1 closed=%s breakout=%d bullish=%d impulse_size=%d ema_stack=%d ema_rising=%d range_atr=%.3f close=%.2f prior_high=%.2f",
        TimeToString(h1[1].time,TIME_DATE|TIME_MINUTES),breakout,bullish,large,stacked,rising,
        (h1[1].high-h1[1].low)/atrH,h1[1].close,priorHigh);
 }

 // Context updates use completed H1 only; may be prepared before entry session.
 if(contextActive && (TimeCurrent()>=contextStart+InpContextHours*3600 || h1[1].close<=e20))
 {
  if(DiagnosticsEnabled()) PrintFormat("BB_CONTEXT_END expired=%d below_ema20=%d armed=%d",
     TimeCurrent()>=contextStart+InpContextHours*3600,h1[1].close<=e20,armed);
  contextActive=false; armed=false;
 }
 if(!contextActive && h1[1].time!=lastBreakout)
 {
  if(impulse)
  {
   lastBreakout=h1[1].time;
   contextStart=h1[1].time+3600;
   contextActive=true; armed=false; elapsed=0;
   contexts++;
   if(DiagnosticsEnabled()) PrintFormat("BB_CONTEXT_START start=%s",TimeToString(contextStart,TIME_DATE|TIME_MINUTES));
  }
 }
 if(!contextActive || m5[1].time<contextStart) return;

 // Only the first fresh RSI entry below threshold belongs to this episode.
 if(!armed && rsi<InpOversold && rsiOld>=InpOversold)
 {
  armed=true; elapsed=0; setupLow=m5[1].low;
  arms++;
  if(DiagnosticsEnabled()) PrintFormat("BB_ARM bar=%s rsi=%.2f previous_rsi=%.2f",TimeToString(m5[1].time,TIME_DATE|TIME_MINUTES),rsi,rsiOld);
  return; // A later closed candle must confirm the research variant.
 }
 if(!armed) return;
 elapsed++;
 setupLow=MathMin(setupLow,m5[1].low);
 bool confirmation=rsi>=InpOversold && rsiOld<InpOversold && m5[1].close>m5[1].open;
 if(!confirmation && elapsed<InpConfirmBars) return;
 // Consume first oversold episode even if expiry, guards or request reject it.
 contextActive=false; armed=false;
 if(!confirmation)
 {
  expiredSetups++;
  if(DiagnosticsEnabled()) PrintFormat("BB_SETUP_EXPIRED elapsed=%d rsi=%.2f",elapsed,rsi);
  return;
 }
 confirmations++;
 if(!BTCanEnter(InpMagicNumber))
 { windowBlocks++; if(DiagnosticsEnabled()) Print("BB_BLOCK entry window/entry-count restriction"); return; }
 if(HasPosition())
 { positionBlocks++; if(DiagnosticsEnabled()) Print("BB_BLOCK matching position already open"); return; }

 double ask=SymbolInfoDouble(_Symbol,SYMBOL_ASK),bid=SymbolInfoDouble(_Symbol,SYMBOL_BID);
 double tick=BTTickSize();
 if(ask<=0 || bid<=0 || tick<=0)
 { if(DiagnosticsEnabled()) Print("BB_BLOCK quote/tick unavailable"); return; }
 double sl=NormalizeDouble(MathFloor((setupLow-InpStopBufferATR*atr)/tick)*tick,_Digits);
 double risk=ask-sl;
 double minimum=SymbolInfoInteger(_Symbol,SYMBOL_TRADE_STOPS_LEVEL)*_Point;
 if(risk<=0 || risk<minimum)
 { if(DiagnosticsEnabled()) PrintFormat("BB_BLOCK stop risk=%.8f minimum=%.8f",risk,minimum); return; }
 if(ask-bid>risk*InpMaxSpreadStopPct/100.0)
 {
  spreadBlocks++;
  if(DiagnosticsEnabled()) PrintFormat("BB_BLOCK spread_stop_pct=%.2f maximum=%.2f",100.0*(ask-bid)/risk,InpMaxSpreadStopPct);
  return;
 }
 double tp=NormalizeDouble(MathCeil((ask+risk*InpTargetR)/tick)*tick,_Digits);
 double lots=LotsForStop(ask,sl);
 if(lots<=0 || !BTCheckMargin(true,lots,ask))
 { if(DiagnosticsEnabled()) PrintFormat("BB_BLOCK invalid volume or margin: lots=%.8f",lots); return; }
 requests++;
 bool ok=trade.Buy(lots,_Symbol,ask,sl,tp,"TCG_BB_RESEARCH");
 PrintFormat("BackBurner research request: ok=%d retcode=%u deal=%I64u volume=%.3f",
             ok,trade.ResultRetcode(),trade.ResultDeal(),lots);
}
