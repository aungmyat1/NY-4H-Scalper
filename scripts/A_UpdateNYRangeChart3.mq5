#property script_show_inputs
void OnStart(){
 long target=127628541085352;
 if(ChartSymbol(target)!="BTCUSD"){Print("Target chart mismatch");return;}
 int h=iCustom("BTCUSD",(ENUM_TIMEFRAMES)ChartPeriod(target),"NY_0004_HighLow_Auto");
 if(h==INVALID_HANDLE){Print("Indicator failed ",GetLastError());return;}
 if(!ChartIndicatorAdd(target,0,h)){Print("Attach failed ",GetLastError());return;}
 Print("NY_RANGE_ATTACHED chart=",target);
 ChartSetInteger(target,CHART_BRING_TO_TOP,true);ChartRedraw(target);
}
