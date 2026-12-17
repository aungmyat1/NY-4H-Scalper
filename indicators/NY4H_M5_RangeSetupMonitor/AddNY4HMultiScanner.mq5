//+------------------------------------------------------------------+
//|                                        AddNY4HMultiScanner.mq5   |
//|  Attaches NY4H_M5_MultiScanner to the current chart via iCustom. |
//+------------------------------------------------------------------+
#property script_show_inputs
#property strict

input string InpIndicatorName = "NY4H_M5_MultiScanner";
input string InpSymbols       = "EURUSD-VIP,GBPUSD-VIP,USDJPY-VIP,XAUUSD-VIP,BTCUSD";

void OnStart()
  {
   long   chartId = ChartID();
   string sym     = _Symbol;
   ENUM_TIMEFRAMES tf = (ENUM_TIMEFRAMES)Period();

   int handle = iCustom(sym, tf, InpIndicatorName, InpSymbols);
   if(handle == INVALID_HANDLE)
     {
      Print("iCustom failed for ", InpIndicatorName, " err=", GetLastError());
      return;
     }

   if(!ChartIndicatorAdd(chartId, 0, handle))
     {
      Print("ChartIndicatorAdd failed err=", GetLastError());
      IndicatorRelease(handle);
      return;
     }

   Print("Attached ", InpIndicatorName, " to chart ", chartId, " ", sym, " ", EnumToString(tf));
  }
//+------------------------------------------------------------------+
