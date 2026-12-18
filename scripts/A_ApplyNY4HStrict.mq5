#property script_show_inputs
void OnStart(){
 // Run this script while chart 3 (BTCUSD,H4) is selected. Use the selected
 // chart ID instead of a stale hard-coded ID so a changed terminal layout
 // cannot silently target a different chart.
 long c=ChartID();
 if(ChartSymbol(c)!="BTCUSD" || ChartPeriod(c)!=PERIOD_H4){PrintFormat("CHART3_MISMATCH id=%I64d symbol=%s period=%d",c,ChartSymbol(c),(int)ChartPeriod(c));return;}
 int h=iCustom("BTCUSD",PERIOD_H1,"NY_4H_Reference_Strict");
 if(h==INVALID_HANDLE){Print("LOAD_FAILED ",GetLastError());return;}
 // Verify replacement attaches before removing prior 4H overlays.
 if(!ChartIndicatorAdd(c,0,h)){Print("ATTACH_FAILED ",GetLastError());return;}
 for(int w=(int)ChartGetInteger(c,CHART_WINDOWS_TOTAL)-1;w>=0;w--)
 for(int i=ChartIndicatorsTotal(c,w)-1;i>=0;i--){
 string n=ChartIndicatorName(c,w,i);
 if(StringFind(n,"NY4H M5")>=0 || StringFind(n,"NY4H_M5_RangeVisual")>=0 || StringFind(n,"NY 00-04 High Low Auto")>=0)ChartIndicatorDelete(c,w,n);
 }
 for(int i=ObjectsTotal(c)-1;i>=0;i--){
 string n=ObjectName(c,i);
 if(StringFind(n,"Today_H4_Range_")==0 || StringFind(n,"NY4H_VIS_")==0 || StringFind(n,"NY0004_")==0)ObjectDelete(c,n);
 }
 ChartRedraw(c);PrintFormat("NY4H_STRICT_APPLIED chart3=%I64d symbol=%s period=H4",c,ChartSymbol(c));
}
