#property indicator_chart_window
#property indicator_plots 0
#property version "1.00"
input int InpBrokerUtcOffsetHours=2;
string prefix="NY0004_";
int Eastern(datetime utc){
 MqlDateTime d,m; TimeToStruct(utc,d); ZeroMemory(m);
 m.year=d.year;m.mon=3;m.day=1;TimeToStruct(StructToTime(m),m);
 m.day=1+(7-m.day_of_week)%7+7;m.hour=7;datetime a=StructToTime(m);
 ZeroMemory(m);m.year=d.year;m.mon=11;m.day=1;TimeToStruct(StructToTime(m),m);
 m.day=1+(7-m.day_of_week)%7;m.hour=6;datetime b=StructToTime(m);
 return utc>=a && utc<b ? -4:-5;
}
void Update(){
 datetime srv=TimeCurrent(),utc=TimeGMT();
 if(srv<=0 || utc<=0)return;
 int broker=(int)MathRound((double)(srv-utc)/1800.0)*1800;
 // Broker offset is measured from live server time, including broker DST.
 datetime ny=utc+Eastern(utc)*3600;
 MqlDateTime d;TimeToStruct(ny,d);d.hour=0;d.min=0;d.sec=0;
 datetime midnight=StructToTime(d);
 datetime startUtc=midnight-Eastern(utc)*3600;
 datetime start=startUtc+broker,end=start+14400;
 datetime stop=(srv<end?srv:end-1);
 MqlRates bars[];int n=CopyRates(_Symbol,PERIOD_M5,start,stop,bars);
 if(n<=0)return;
 bool locked=srv>=end;
 if(locked && n!=48)return;
 double hi=-DBL_MAX,lo=DBL_MAX;
 for(int i=0;i<n;i++){if(bars[i].time<start || bars[i].time>=end)continue;hi=MathMax(hi,bars[i].high);lo=MathMin(lo,bars[i].low);}
 if(hi<=lo)return;
 string tag=TimeToString(midnight,TIME_DATE);
 string names[2]={prefix+"HIGH",prefix+"LOW"};double prices[2]={hi,lo};color colors[2]={clrDodgerBlue,clrTomato};
 for(int i=0;i<2;i++){
  if(ObjectFind(0,names[i])<0)ObjectCreate(0,names[i],OBJ_TREND,0,start,prices[i],end,prices[i]);
  ObjectMove(0,names[i],0,start,prices[i]);ObjectMove(0,names[i],1,end,prices[i]);
  ObjectSetInteger(0,names[i],OBJPROP_RAY_RIGHT,true);ObjectSetInteger(0,names[i],OBJPROP_COLOR,colors[i]);
  ObjectSetInteger(0,names[i],OBJPROP_WIDTH,2);ObjectSetInteger(0,names[i],OBJPROP_SELECTABLE,false);
  ObjectSetString(0,names[i],OBJPROP_TEXT,"NY 00-04 "+(i==0?"HIGH ":"LOW ")+tag+(locked?" LOCKED":" FORMING"));
 }
 string label=prefix+"STATUS";
 if(ObjectFind(0,label)<0)ObjectCreate(0,label,OBJ_LABEL,0,0,0);
 ObjectSetInteger(0,label,OBJPROP_CORNER,CORNER_RIGHT_UPPER);ObjectSetInteger(0,label,OBJPROP_ANCHOR,ANCHOR_RIGHT_UPPER);
 ObjectSetInteger(0,label,OBJPROP_XDISTANCE,15);ObjectSetInteger(0,label,OBJPROP_YDISTANCE,35);
 ObjectSetInteger(0,label,OBJPROP_COLOR,clrWhite);
 ObjectSetString(0,label,OBJPROP_TEXT,"NY 00-04 "+tag+" "+(locked?"LOCKED":"FORMING")+" H "+DoubleToString(hi,_Digits)+" L "+DoubleToString(lo,_Digits));
 ChartRedraw();
}
int OnInit(){IndicatorSetString(INDICATOR_SHORTNAME,"NY 00-04 High Low Auto");EventSetTimer(5);Update();return INIT_SUCCEEDED;}
void OnDeinit(const int reason){EventKillTimer();ObjectsDeleteAll(0,prefix);}
void OnTimer(){Update();}
int OnCalculate(const int n,const int p,const datetime &t[],const double &o[],const double &h[],const double &l[],const double &c[],const long &tv[],const long &v[],const int &sp[]){Update();return n;}
