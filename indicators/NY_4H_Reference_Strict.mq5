#property indicator_chart_window
#property indicator_plots 0
#property version "1.00"
input int InpBrokerUtcOffsetHours=2; // Current broker UTC offset; auto measured in live mode
input bool InpAutoBrokerOffset=true;
input int InpRangeLineHours=4; // Horizontal marker length from NY midnight
string P="NY4H_REF_"; string lastJson=""; string lastLoggedLockDay="";
int Eastern(datetime u){
 MqlDateTime d,m;TimeToStruct(u,d);ZeroMemory(m);m.year=d.year;m.mon=3;m.day=1;
 TimeToStruct(StructToTime(m),m);m.day=1+(7-m.day_of_week)%7+7;m.hour=7;
 datetime a=StructToTime(m);ZeroMemory(m);m.year=d.year;m.mon=11;m.day=1;
 TimeToStruct(StructToTime(m),m);m.day=1+(7-m.day_of_week)%7;m.hour=6;
 return u>=a && u<StructToTime(m)?-14400:-18000;
}
datetime ToUtc(datetime wall){datetime u=wall+18000;return wall-Eastern(u);}
string Iso(datetime wall){string s=TimeToString(wall,TIME_DATE|TIME_SECONDS);StringReplace(s,".","-");StringReplace(s," ","T");return s;}
void Status(string s){
 string n=P+"STATUS";if(ObjectFind(0,n)<0)ObjectCreate(0,n,OBJ_LABEL,0,0,0);
 ObjectSetInteger(0,n,OBJPROP_CORNER,CORNER_RIGHT_UPPER);ObjectSetInteger(0,n,OBJPROP_ANCHOR,ANCHOR_RIGHT_UPPER);
 ObjectSetInteger(0,n,OBJPROP_XDISTANCE,20);ObjectSetInteger(0,n,OBJPROP_YDISTANCE,40);ObjectSetInteger(0,n,OBJPROP_COLOR,clrWhite);
 ObjectSetString(0,n,OBJPROP_TEXT,s);
}
void Emit(string s){if(s==lastJson)return;lastJson=s;int f=FileOpen("NY4H_Reference_"+_Symbol+".json",FILE_WRITE|FILE_TXT|FILE_ANSI,0,CP_UTF8);if(f!=INVALID_HANDLE){FileWriteString(f,s);FileClose(f);}Print(s);}
void ClearLevels(){ObjectDelete(0,P+"4H_HIGH");ObjectDelete(0,P+"4H_LOW");}
void Update(){
 datetime utc=TimeGMT(),srv=TimeTradeServer();if(utc<=0||srv<=0)return;
 int offset=InpBrokerUtcOffsetHours*3600;
 if(InpAutoBrokerOffset)offset=(int)MathRound((double)(srv-utc)/1800.0)*1800;
 datetime ny=utc+Eastern(utc);MqlDateTime d;TimeToStruct(ny,d);d.hour=0;d.min=0;d.sec=0;
 datetime mid=StructToTime(d),startUtc=ToUtc(mid),closeUtc=ToUtc(mid+14400),endUtc=ToUtc(mid+86400)-1;
 string day=StringSubstr(Iso(mid),0,10);
 if(utc<closeUtc){ClearLevels();Status("NY 4H "+day+" PENDING_4H_CLOSE - NO_TRADE_IF_UNCLOSED");
 Emit("{\"status\":\"PENDING_4H_CLOSE\",\"range_high\":null,\"range_low\":null,\"range_mid\":null,\"range_width\":null,\"range_start_ny\":\""+Iso(mid)+"\",\"range_end_ny\":\""+Iso(mid+86399)+"\",\"lines\":[],\"warning\":\"NO_TRADE_IF_UNCLOSED\"}");return;}
 // Convert the NY wall-clock anchors back to the broker's server clock.
 // The 00:00 NY M5 bar is the first bar in the opening range; the 04:00 NY
 // anchor is exclusive when collecting the 48 M5 bars.
 datetime anchorOpenSrv=startUtc+offset;
 datetime anchorCloseSrv=closeUtc+offset;
 datetime anchorEndSrv=endUtc+offset;
 // Draw compact horizontal range markers over the opening 4H window, like
 // the reference image. Keep all coordinates in broker server time.
 datetime lineEndSrv=anchorOpenSrv+(long)MathMax(1,InpRangeLineHours)*3600;
 MqlRates r[];
 int n=CopyRates(_Symbol,PERIOD_M5,anchorOpenSrv,anchorCloseSrv-1,r),expected=(int)((closeUtc-startUtc)/300);
 bool complete=n==expected;
 for(int i=0;i<n && complete;i++)if(r[i].time!=anchorOpenSrv+i*300)complete=false;
 if(!complete){ClearLevels();Status("NY 4H "+day+" WAITING_HISTORY");return;}
 double hi=-DBL_MAX,lo=DBL_MAX;for(int i=0;i<n;i++){hi=MathMax(hi,r[i].high);lo=MathMin(lo,r[i].low);}
 string meta="\"symbol\":\""+_Symbol+"\",\"trading_date\":\""+day+"\",\"tz\":\"America/New_York\",\"source_tf\":\"4H\",\"locked_at_ny\":\""+Iso(mid+14400)+"\",\"construction\":\"NY-aligned M5 aggregate\"";
 string lines="";
 for(int i=0;i<2;i++){
 string name=P+(i==0?"4H_HIGH":"4H_LOW");double price=i==0?hi:lo;
 if(ObjectFind(0,name)<0)ObjectCreate(0,name,OBJ_TREND,0,anchorOpenSrv,price,lineEndSrv,price);
 ObjectMove(0,name,0,anchorOpenSrv,price);ObjectMove(0,name,1,lineEndSrv,price);
 ObjectSetInteger(0,name,OBJPROP_RAY_RIGHT,false);ObjectSetInteger(0,name,OBJPROP_RAY_LEFT,false);
 ObjectSetInteger(0,name,OBJPROP_WIDTH,2);ObjectSetInteger(0,name,OBJPROP_COLOR,i==0?clrDodgerBlue:clrTomato);
 ObjectSetInteger(0,name,OBJPROP_SELECTABLE,false);
 ObjectSetString(0,name,OBJPROP_TEXT,(i==0?"4H_HIGH ":"4H_LOW ")+day+" NY");
 ObjectSetString(0,name,OBJPROP_TOOLTIP,meta);
 if(i>0)lines+=",";
 lines+="{\"name\":\""+(i==0?"4H_HIGH":"4H_LOW")+"\",\"price\":"+DoubleToString(price,_Digits)+","+meta+"}";
 }
 // Audit the object anchors once per NY date. This catches both a bad
 // timezone conversion and an unexpected OBJPROP_TIME/object-coordinate lag.
 if(StringCompare(lastLoggedLockDay,day,false)!=0)
   {
    datetime highTime1=(datetime)ObjectGetInteger(0,P+"4H_HIGH",OBJPROP_TIME,0);
    datetime highTime2=(datetime)ObjectGetInteger(0,P+"4H_HIGH",OBJPROP_TIME,1);
    datetime lowTime1=(datetime)ObjectGetInteger(0,P+"4H_LOW",OBJPROP_TIME,0);
    datetime lowTime2=(datetime)ObjectGetInteger(0,P+"4H_LOW",OBJPROP_TIME,1);
    bool anchorsOk=(highTime1==anchorOpenSrv && highTime2==lineEndSrv &&
                    lowTime1==anchorOpenSrv && lowTime2==lineEndSrv);
    PrintFormat("NY4H_LOCK_AUDIT symbol=%s ny_date=%s anchor_open_srv=%s anchor_close_srv=%s line_end_srv=%s range_high=%.*f range_low=%.*f obj_time1_high=%s obj_time2_high=%s obj_time1_low=%s obj_time2_low=%s anchors_ok=%s",
                _Symbol,day,
                TimeToString(anchorOpenSrv,TIME_DATE|TIME_SECONDS),
                TimeToString(anchorCloseSrv,TIME_DATE|TIME_SECONDS),
                TimeToString(lineEndSrv,TIME_DATE|TIME_SECONDS),
                _Digits,hi,_Digits,lo,
                TimeToString(highTime1,TIME_DATE|TIME_SECONDS),
                TimeToString(highTime2,TIME_DATE|TIME_SECONDS),
                TimeToString(lowTime1,TIME_DATE|TIME_SECONDS),
                TimeToString(lowTime2,TIME_DATE|TIME_SECONDS),
                anchorsOk?"YES":"NO");
    lastLoggedLockDay=day;
   }
 Status("NY 00-04 "+day+" LOCKED | H "+DoubleToString(hi,_Digits)+" L "+DoubleToString(lo,_Digits));
 Emit("{\"status\":\"LOCKED\",\"range_high\":"+DoubleToString(hi,_Digits)+",\"range_low\":"+DoubleToString(lo,_Digits)+",\"range_mid\":"+DoubleToString((hi+lo)/2,_Digits)+",\"range_width\":"+DoubleToString(hi-lo,_Digits)+",\"range_start_ny\":\""+Iso(mid)+"\",\"range_end_ny\":\""+Iso(mid+86399)+"\",\"lines\":["+lines+"]}");
 ChartRedraw();
}
int OnInit(){IndicatorSetString(INDICATOR_SHORTNAME,"NY 4H Reference Strict");EventSetTimer(5);Update();return INIT_SUCCEEDED;}
void OnDeinit(const int reason){EventKillTimer();ObjectsDeleteAll(0,P);}
void OnTimer(){Update();}
int OnCalculate(const int n,const int prev,const datetime &t[],const double &o[],const double &h[],const double &l[],const double &c[],const long &tv[],const long &v[],const int &sp[]){return n;}
