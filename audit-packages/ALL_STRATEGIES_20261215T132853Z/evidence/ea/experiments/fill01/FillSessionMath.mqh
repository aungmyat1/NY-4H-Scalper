int FillNYMinute(datetime server,int shift)
{ MqlDateTime d; TimeToStruct(server+shift*3600,d); return d.hour*60+d.min; }
datetime FillNYDayStart(datetime server,int shift)
{
 MqlDateTime d; TimeToStruct(server+shift*3600,d);
 d.hour=0; d.min=0; d.sec=0;
 return StructToTime(d)-shift*3600;
}
bool FillEntryClock(datetime server,int shift,int startHour,int endHour)
{ int minute=FillNYMinute(server,shift); return minute>=startHour*60 && minute<endHour*60; }
