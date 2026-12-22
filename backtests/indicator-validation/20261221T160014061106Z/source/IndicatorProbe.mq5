#property strict
#property tester_indicator "SignalProbe\\SuperScalp_Pro_Mode1_Signals.ex5"
#property tester_indicator "SignalProbe\\Scalp_1R_Room_Check.ex5"
#include "ScannerSource.mqh"
int hpSS=INVALID_HANDLE,hpST7=INVALID_HANDLE,hpRoom=INVALID_HANDLE,hpAtr=INVALID_HANDLE;
int probeSamples=0,probeBuys=0,probeSells=0,probePrices=0,probeBadPrices=0,probeRoom=0;
bool probeSTDiff=false,probeFormingEmpty=true,probeHistory=false;
double probeMaxBandDiff=0,probeBand14=0,probeBand7=0;
datetime probeBar=0;
int OnInit()
  {
   if(!MQLInfoInteger(MQL_TESTER)) return INIT_FAILED;
   int init=ScannerInit(); if(init!=INIT_SUCCEEDED) return init;
   hpSS=iCustom(_Symbol,PERIOD_M5,"SignalProbe\\SuperScalp_Pro_Mode1_Signals");
   // MT5 counts input-group headings as slots when passing custom inputs.
   hpST7=iCustom(_Symbol,PERIOD_M5,"SignalProbe\\SuperScalp_Pro_Mode1_Signals","",7);
   hpRoom=iCustom(_Symbol,PERIOD_M5,"SignalProbe\\Scalp_1R_Room_Check");
   hpAtr=iATR(_Symbol,PERIOD_M5,14);
   return hpSS!=INVALID_HANDLE && hpST7!=INVALID_HANDLE && hpRoom!=INVALID_HANDLE && hpAtr!=INVALID_HANDLE ? INIT_SUCCEEDED : INIT_FAILED;
  }
void OnTimer() { ScannerTimer(); }
void OnTick()
  {
   datetime bar=iTime(_Symbol,PERIOD_M5,0); if(bar<=0 || bar==probeBar) return;
   double buy[],sell[],buy7[],sl[],tp[],atr[],close[],up14[],up7[],room[];
   int n=500;
   if(CopyBuffer(hpSS,0,1,n,buy)!=n || CopyBuffer(hpSS,1,1,n,sell)!=n ||
      CopyBuffer(hpSS,2,1,n,sl)!=n || CopyBuffer(hpSS,3,1,n,tp)!=n ||
      CopyBuffer(hpAtr,0,1,n,atr)!=n || CopyClose(_Symbol,PERIOD_M5,1,n,close)!=n ||
      CopyBuffer(hpST7,0,1,n,buy7)!=n ||
      CopyBuffer(hpSS,4,1,n,up14)!=n || CopyBuffer(hpST7,4,1,n,up7)!=n ||
      CopyBuffer(hpRoom,0,1,1,room)!=1) return;
   probeBar=bar; probeSamples++; probeHistory=true;
   if(room[0]>0 && room[0]!=EMPTY_VALUE && MathIsValidNumber(room[0])) probeRoom++;
   for(int i=0;i<n;i++)
     {
      probeMaxBandDiff=MathMax(probeMaxBandDiff,MathAbs(up14[i]-up7[i]));
      probeBand14=up14[i]; probeBand7=up7[i];
      if(up14[i]>0 && up7[i]>0 && MathAbs(up14[i]-up7[i])>_Point) probeSTDiff=true;
      if(buy[i]==EMPTY_VALUE && sell[i]==EMPTY_VALUE) continue;
      if(buy[i]!=EMPTY_VALUE) probeBuys++; else probeSells++;
      int side=buy[i]!=EMPTY_VALUE?1:-1; probePrices++;
      if(MathAbs(sl[i]-(close[i]-side*1.5*atr[i]))>_Point ||
         MathAbs(tp[i]-(close[i]+side*6.0*atr[i]))>_Point) probeBadPrices++;
     }
   double liveBuy[],liveSell[];
   if(CopyBuffer(hpSS,0,0,1,liveBuy)==1 && CopyBuffer(hpSS,1,0,1,liveSell)==1)
      if(liveBuy[0]!=EMPTY_VALUE || liveSell[0]!=EMPTY_VALUE) probeFormingEmpty=false;
  }
void ProbeCheck(int file,bool ok,string name,string detail="")
  { FileWrite(file,name,ok?1:0,detail); }
void OnDeinit(const int reason)
  {
   int file=FileOpen("Indicator_Probe_Results.csv",FILE_WRITE|FILE_CSV|FILE_ANSI,',',CP_UTF8);
   if(file!=INVALID_HANDLE)
     {
      FileWrite(file,"case","passed","detail");
      ProbeCheck(file,probeSamples>10,"native_history_calculation",(string)probeSamples);
      ProbeCheck(file,probeBuys+probeSells>0,"superscalp_discrete_arrows_observed",StringFormat("buy=%d sell=%d (overlapping history samples)",probeBuys,probeSells));
      ProbeCheck(file,probePrices>0 && probeBadPrices==0,"superscalp_atr_sl_tp_prices",(string)probeBadPrices);
      ProbeCheck(file,probeSTDiff,"supertrend_period_changes_native_bands",StringFormat("maxDiff=%.8f up14=%.8f up7=%.8f",probeMaxBandDiff,probeBand14,probeBand7));
      ProbeCheck(file,probeHistory && probeFormingEmpty,"closed_mode_has_no_forming_arrow");
      ProbeCheck(file,probeRoom>0,"room_closed_h1_ema_output",(string)probeRoom);
      ProbeCheck(file,OrdersTotal()==0 && PositionsTotal()==0,"no_orders_or_positions");
      ProbeCheck(file,ArraySize(g_items)==7,"scanner_seven_symbol_scope");
      FileClose(file);
     }
   ScannerDeinit(reason);
   if(hpSS!=INVALID_HANDLE) IndicatorRelease(hpSS);
   if(hpST7!=INVALID_HANDLE) IndicatorRelease(hpST7);
   if(hpRoom!=INVALID_HANDLE) IndicatorRelease(hpRoom);
   if(hpAtr!=INVALID_HANDLE) IndicatorRelease(hpAtr);
  }
