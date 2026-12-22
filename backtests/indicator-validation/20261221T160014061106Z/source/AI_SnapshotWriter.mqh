#ifndef AI_SNAPSHOT_WRITER_MQH
#define AI_SNAPSHOT_WRITER_MQH

// Non-trading telemetry only. No quote requests, symbol selection or alerts here.
struct AISnapshotData
  {
   string broker_symbol,scanner_name,h1_bias,verdict_tag,notes;
   datetime bar_time_broker,h1_bar_time_broker,tick_time,server_time,gmt_time;
   int digits,max_tick_age_sec;
   long spread_points;
   double h1_close,h1_ema50,m5_open,m5_high,m5_low,m5_close,m5_atr14;
  };

// ASCII JSON text: escape every non-ASCII UTF-16 code unit as well as controls.
string AI_EscapeJson(const string value)
  {
   string result="";
   for(int i=0;i<StringLen(value);i++)
     {
      ushort c=StringGetCharacter(value,i);
      if(c==34) result+="\\\"";
      else if(c==92) result+="\\\\";
      else if(c<32 || c>126) result+=StringFormat("\\u%04X",(int)c);
      else result+=ShortToString(c);
     }
   return result;
  }

bool AI_ValidSignalDir(const string directory)
  {
   if(StringLen(directory)<1 || StringLen(directory)>48) return false;
   bool component=false;
   for(int i=0;i<StringLen(directory);i++)
     {
      ushort c=StringGetCharacter(directory,i);
      if(c==92)
        {
         if(!component) return false;
         component=false;
        }
      else
        {
         if(!((c>='a' && c<='z') || (c>='A' && c<='Z') ||
              (c>='0' && c<='9') || c=='_' || c=='-')) return false;
         component=true;
        }
     }
   return component;
  }

// Injective UTF-16 encoding, including case, without hash/truncation collisions.
// Prefix prevents Windows reserved-device names. Reject overlong inputs.
string AI_BuildSnapshotPath(const string directory,const string symbol)
  {
   if(!AI_ValidSignalDir(directory) || StringLen(symbol)<1 || StringLen(symbol)>40)
      return "";
   string name="S_";
   for(int i=0;i<StringLen(symbol);i++)
      name+=StringFormat("%04X",(int)StringGetCharacter(symbol,i));
   return directory+"\\"+name+".json";
  }

bool AI_IsFinitePositive(const double value)
  {
   return MathIsValidNumber(value) && value!=EMPTY_VALUE && value>0.0;
  }

bool AI_ValidSnapshot(const AISnapshotData &d)
  {
   if(d.broker_symbol=="" || d.digits<0 || d.digits>10 || d.spread_points<0 ||
      d.max_tick_age_sec<1 || d.tick_time<=0 || d.server_time<=0 ||
      d.tick_time>d.server_time || d.server_time-d.tick_time>d.max_tick_age_sec)
      return false;
   if(d.bar_time_broker<=0 || d.h1_bar_time_broker<=0 ||
      d.bar_time_broker+300>d.server_time ||
      d.h1_bar_time_broker+3600>d.bar_time_broker+300) return false;
   if(!AI_IsFinitePositive(d.m5_open) || !AI_IsFinitePositive(d.m5_high) ||
      !AI_IsFinitePositive(d.m5_low) || !AI_IsFinitePositive(d.m5_close) ||
      !AI_IsFinitePositive(d.h1_close) || !AI_IsFinitePositive(d.h1_ema50) ||
      !AI_IsFinitePositive(d.m5_atr14)) return false;
   return d.m5_high>=MathMax(d.m5_open,d.m5_close) &&
          d.m5_low<=MathMin(d.m5_open,d.m5_close) && d.m5_high>=d.m5_low;
  }

string AI_SnapshotJson(const AISnapshotData &d)
  {
   bool known=d.gmt_time>0 && d.server_time>0;
   long offset=known ? (long)d.server_time-(long)d.gmt_time : 0;
   string utc=known ? "\""+TimeToString((datetime)((long)d.bar_time_broker-offset),TIME_DATE|TIME_SECONDS)+"\"" : "null";
   string mmt=known ? "\""+TimeToString((datetime)((long)d.bar_time_broker-offset+23400),TIME_DATE|TIME_SECONDS)+"\"" : "null";
   string result="{\"schema_version\":1,\"broker_symbol\":\""+AI_EscapeJson(d.broker_symbol)+"\"";
   result+=",\"scanner_name\":\""+AI_EscapeJson(d.scanner_name)+"\",\"source\":\"MT5_scanner_closed_bar\"";
   result+=",\"trade_mutations\":\"none\",\"writer_side_effects\":\"file_write_and_publish_only\"";
   result+=",\"execution_timeframe\":\"M5\",\"bias_timeframe\":\"H1\",\"ema_period\":50,\"atr_period\":14";
   result+=",\"server_time\":\""+TimeToString(d.server_time,TIME_DATE|TIME_SECONDS)+"\"";
   result+=",\"evaluated_utc\":"+(known ? "\""+TimeToString(d.gmt_time,TIME_DATE|TIME_SECONDS)+"\"" : "null");
   result+=",\"tick_time_broker\":\""+TimeToString(d.tick_time,TIME_DATE|TIME_SECONDS)+"\"";
   result+=",\"bar_time_broker\":\""+TimeToString(d.bar_time_broker,TIME_DATE|TIME_SECONDS)+"\"";
   result+=",\"bar_time_utc\":"+utc+",\"bar_time_mmt\":"+mmt;
   result+=",\"offset_status\":\""+(known ? "estimated_current_diff" : "unknown_unavailable")+"\"";
   result+=",\"offset_sec_est\":"+(known ? IntegerToString(offset) : "null");
   result+=",\"historical_offset_verified\":false";
   result+=",\"h1_bar_time_broker\":\""+TimeToString(d.h1_bar_time_broker,TIME_DATE|TIME_SECONDS)+"\"";
   result+=",\"h1_close\":"+DoubleToString(d.h1_close,d.digits)+",\"h1_ema50\":"+DoubleToString(d.h1_ema50,d.digits);
   result+=",\"h1_bias\":\""+AI_EscapeJson(d.h1_bias)+"\"";
   result+=",\"m5_open\":"+DoubleToString(d.m5_open,d.digits)+",\"m5_high\":"+DoubleToString(d.m5_high,d.digits);
   result+=",\"m5_low\":"+DoubleToString(d.m5_low,d.digits)+",\"m5_close\":"+DoubleToString(d.m5_close,d.digits);
   result+=",\"m5_atr14\":"+DoubleToString(d.m5_atr14,d.digits)+",\"spread_points\":"+IntegerToString(d.spread_points);
   result+=",\"commission\":null,\"swaps_funding\":null,\"cost_status\":\"spread_only_other_costs_unavailable\"";
   result+=",\"verdict_tag\":\""+AI_EscapeJson(d.verdict_tag)+"\",\"notes\":\""+AI_EscapeJson(d.notes)+"\"}";
   return result;
  }

bool AI_WriteSymbolSnapshot(const string directory,const AISnapshotData &d)
  {
   if(!AI_ValidSnapshot(d)) return false;
   string path=AI_BuildSnapshotPath(directory,d.broker_symbol);
   if(path=="") return false;
   string payload=AI_SnapshotJson(d),temporary=path+".tmp";
   // Exclusive writer lock also separates concurrent scanner instances.
   int writerLock=FileOpen(path+".lock",FILE_READ|FILE_WRITE|FILE_BIN);
   if(writerLock==INVALID_HANDLE) return false;
   ResetLastError();
   int file=FileOpen(temporary,FILE_WRITE|FILE_TXT|FILE_ANSI,0,CP_UTF8);
   if(file==INVALID_HANDLE) { FileClose(writerLock); return false; }
   ResetLastError();
   uint written=FileWriteString(file,payload);
   bool ok=written==(uint)StringLen(payload) && GetLastError()==0;
   ResetLastError(); FileFlush(file);
   if(GetLastError()!=0 || FileSize(file)!=(ulong)StringLen(payload)) ok=false;
   ResetLastError(); FileClose(file);
   if(GetLastError()!=0) ok=false;
   // Read back the closed file before replacing the last complete snapshot.
   if(ok)
     {
      file=FileOpen(temporary,FILE_READ|FILE_TXT|FILE_ANSI,0,CP_UTF8);
      if(file==INVALID_HANDLE) ok=false;
      else
        {
         ResetLastError();
         string actual=FileReadString(file);
         ok=GetLastError()==0 && actual==payload && FileSize(file)==(ulong)StringLen(payload);
         ResetLastError(); FileClose(file);
         if(GetLastError()!=0) ok=false;
        }
     }
   if(ok)
     {
      ResetLastError();
      ok=FileMove(temporary,0,path,FILE_REWRITE);
      if(GetLastError()!=0) ok=false;
     }
   // Failed .tmp files may remain; readers must consume .json only.
   FileClose(writerLock);
   return ok;
  }
#endif
