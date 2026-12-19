// Read-only demonstration overlay. No entry recommendations or trade operations.
#property strict
#property version "1.10"
#property indicator_chart_window
#property indicator_plots 0
input int InpPanelX=15;
input int InpPanelY=200;
input int InpPanelWidth=315;
input int InpFontSize=8;
input int InpRefreshSeconds=2;
string prefix="BTC_SAMPLE_";
int fast[3],slow[3];
ENUM_TIMEFRAMES frames[3]={PERIOD_H4,PERIOD_H1,PERIOD_M15};
string names[3]={"H4","H1","M15"};
void Label(string suffix,string text,int row,color c)
{
 string n=prefix+suffix;
 if(ObjectFind(0,n)<0)ObjectCreate(0,n,OBJ_LABEL,0,0,0);
 ObjectSetInteger(0,n,OBJPROP_CORNER,CORNER_LEFT_UPPER);
 ObjectSetInteger(0,n,OBJPROP_XDISTANCE,InpPanelX+10);
 ObjectSetInteger(0,n,OBJPROP_YDISTANCE,InpPanelY+8+row*18);
 ObjectSetInteger(0,n,OBJPROP_FONTSIZE,InpFontSize);
 ObjectSetInteger(0,n,OBJPROP_COLOR,c);
 ObjectSetInteger(0,n,OBJPROP_SELECTABLE,false);
 ObjectSetInteger(0,n,OBJPROP_HIDDEN,true);
 ObjectSetString(0,n,OBJPROP_FONT,"Arial");ObjectSetString(0,n,OBJPROP_TEXT,text);
}
int State(int i)
{
 double f[1],s[1],c[1];
 if(CopyBuffer(fast[i],0,1,1,f)!=1 || CopyBuffer(slow[i],0,1,1,s)!=1 || CopyClose(_Symbol,frames[i],1,1,c)!=1)return 2;
 if(c[0]<f[0] && f[0]<s[0])return -1;
 if(c[0]>f[0] && f[0]>s[0])return 1;
 return 0;
}
void Update()
{
 string n=prefix+"BG";
 if(ObjectFind(0,n)<0)ObjectCreate(0,n,OBJ_RECTANGLE_LABEL,0,0,0);
 ObjectSetInteger(0,n,OBJPROP_CORNER,CORNER_LEFT_UPPER);
 ObjectSetInteger(0,n,OBJPROP_XDISTANCE,InpPanelX);ObjectSetInteger(0,n,OBJPROP_YDISTANCE,InpPanelY);
 ObjectSetInteger(0,n,OBJPROP_XSIZE,InpPanelWidth);ObjectSetInteger(0,n,OBJPROP_YSIZE,68);
 ObjectSetInteger(0,n,OBJPROP_BGCOLOR,C'15,20,26');ObjectSetInteger(0,n,OBJPROP_COLOR,clrDimGray);
 ObjectSetInteger(0,n,OBJPROP_BORDER_TYPE,BORDER_FLAT);ObjectSetInteger(0,n,OBJPROP_SELECTABLE,false);
 ObjectSetInteger(0,n,OBJPROP_HIDDEN,true);
 int h4=State(0),h1=State(1),m15=State(2);
 string direction="MIXED";color dc=clrSilver;
 if(h4==2 || h1==2 || m15==2)direction="LOADING";
 else if(h4==1 && h1==1 && m15==1){direction="BULL";dc=clrAqua;}
 else if(h4==-1 && h1==-1 && m15==-1){direction="BEAR";dc=clrTomato;}
 Label("DIR","Direction: "+direction+"  (H4/H1/M15)",0,dc);
 ObjectSetString(0,prefix+"DIR",OBJPROP_TOOLTIP,"Closed-bar EMA20/50 alignment; not an entry signal.");
 MqlRates b[];ArraySetAsSeries(b,true);
 if(CopyRates(_Symbol,PERIOD_M5,1,105,b)==105)
 {
  double high=0,low=0;
  // Strength 2; every confirming neighbor is closed before the evaluated candle b[0].
  for(int i=3;i<103;i++)
  {
   bool ph=true,pl=true;
   for(int j=1;j<=2;j++){
    if(b[i].high<=b[i-j].high || b[i].high<=b[i+j].high)ph=false;
    if(b[i].low>=b[i-j].low || b[i].low>=b[i+j].low)pl=false;
   }
   if(high==0 && ph)high=b[i].high;
   if(low==0 && pl)low=b[i].low;
   if(high>0 && low>0)break;
  }
  string confirm="WAIT";color cc=clrSilver;
  if(high>0 && b[1].close<=high && b[0].close>high){confirm="M5 BREAK UP";cc=clrAqua;}
  if(low>0 && b[1].close>=low && b[0].close<low){confirm="M5 BREAK DOWN";cc=clrTomato;}
  if(high==0 && low==0)confirm="NO SWING DATA";
  Label("CONF","Confirmation: "+confirm,1,cc);
  ObjectSetString(0,prefix+"CONF",OBJPROP_TOOLTIP,"Latest closed M5 candle crossing a previously confirmed 2-left/2-right swing. No zone, cost or trade-readiness approval.");
  double values[20];for(int k=0;k<20;k++)values[k]=(double)b[k+1].tick_volume;
  ArraySort(values);double median=(values[9]+values[10])/2;
  string activity=median>0?StringFormat("%.2fx",b[0].tick_volume/median):"N/A";
  Label("PACE",StringFormat("M5 speed: %+.2f $/min | ticks ", (b[0].close-b[1].close)/5.0)+activity,2,clrWhite);
  ObjectSetString(0,prefix+"PACE",OBJPROP_TOOLTIP,"Completed M5 close-to-close speed; tick count / previous 20 completed-bar median. Broker activity, not BTC traded. Bar server time "+TimeToString(b[0].time,TIME_DATE|TIME_MINUTES));
 }
 else{Label("CONF","Confirmation: LOADING",1,clrSilver);Label("PACE","M5 speed / ticks: LOADING",2,clrSilver);}
 ChartRedraw(0);
}
int OnInit()
{
 if(InpPanelX<0 || InpPanelY<0 || InpPanelWidth<300 || InpFontSize<6 || InpFontSize>10 || InpRefreshSeconds<1)return INIT_PARAMETERS_INCORRECT;
 for(int i=0;i<3;i++){fast[i]=INVALID_HANDLE;slow[i]=INVALID_HANDLE;}
 ObjectsDeleteAll(0,prefix);
 for(int i=0;i<3;i++){fast[i]=iMA(_Symbol,frames[i],20,0,MODE_EMA,PRICE_CLOSE);slow[i]=iMA(_Symbol,frames[i],50,0,MODE_EMA,PRICE_CLOSE);if(fast[i]==INVALID_HANDLE || slow[i]==INVALID_HANDLE)return INIT_FAILED;}
 IndicatorSetString(INDICATOR_SHORTNAME,"BTC Direction Confirmation Speed");
 EventSetTimer(InpRefreshSeconds);Update();Print("BTC compact panel v1.10 initialized: direction, M5 swing break, speed/tick activity; READ ONLY.");return INIT_SUCCEEDED;
}
void OnTimer(){Update();}
void OnDeinit(const int reason)
{
 EventKillTimer();
 for(int i=0;i<3;i++){if(fast[i]!=INVALID_HANDLE)IndicatorRelease(fast[i]);if(slow[i]!=INVALID_HANDLE)IndicatorRelease(slow[i]);}
 ObjectsDeleteAll(0,prefix);ChartRedraw(0);
}
int OnCalculate(const int rates_total,const int prev_calculated,const datetime &time[],const double &open[],const double &high[],const double &low[],const double &close[],const long &tick_volume[],const long &volume[],const int &spread[]){return rates_total;}
