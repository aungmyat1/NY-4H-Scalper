"""Nontrading native H1 bias audit at frozen signal timestamps."""
from pathlib import Path
from datetime import datetime,timezone
import csv,hashlib,json,shutil,subprocess,sys,time
ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'strategy_db'))
from prepare_backtests import compile_ea

def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def dump(p,v):p.write_text(json.dumps(v,indent=2)+'\n',encoding='utf-8')
MQL=r'''#property strict
#property version "1.00"
#include "Shared_NY_Risk_Execution.mqh"
datetime evaluations[];int next_eval=0,ema_handle=INVALID_HANDLE,output=INVALID_HANDLE;
int OnInit(){
 if(!MQLInfoInteger(MQL_TESTER))return INIT_FAILED;
 int f=FileOpen("H1_times.txt",FILE_READ|FILE_TXT|FILE_ANSI);if(f==INVALID_HANDLE)return INIT_FAILED;
 while(!FileIsEnding(f)){string line=FileReadString(f);if(StringLen(line)<10)continue;datetime t=StringToTime(line);int n=ArraySize(evaluations);ArrayResize(evaluations,n+1);evaluations[n]=t;}FileClose(f);
 ema_handle=iMA(_Symbol,PERIOD_H1,50,0,MODE_EMA,PRICE_CLOSE);
 output=FileOpen("H1_native_audit.csv",FILE_WRITE|FILE_CSV|FILE_ANSI,',',CP_UTF8);
 if(ema_handle==INVALID_HANDLE || output==INVALID_HANDLE)return INIT_FAILED;
 FileWrite(output,"requested_time","observed_time","h1_current_open","h1_closed_open","close1","ema1_series","ema2_series","raw_older","raw_newer","native_bias","closed_candle");return INIT_SUCCEEDED;
}
void OnTick(){
 while(next_eval<ArraySize(evaluations) && TimeCurrent()>=evaluations[next_eval]){
  double e[],raw[];ArraySetAsSeries(e,true);ArraySetAsSeries(raw,false);
  if(CopyBuffer(ema_handle,0,1,2,e)!=2 || CopyBuffer(ema_handle,0,1,2,raw)!=2)return;
  datetime closed=iTime(_Symbol,PERIOD_H1,1),current=iTime(_Symbol,PERIOD_H1,0);
  FileWrite(output,TimeToString(evaluations[next_eval],TIME_DATE|TIME_SECONDS),TimeToString(TimeCurrent(),TIME_DATE|TIME_SECONDS),TimeToString(current,TIME_DATE|TIME_SECONDS),TimeToString(closed,TIME_DATE|TIME_SECONDS),DoubleToString(iClose(_Symbol,PERIOD_H1,1),12),DoubleToString(e[0],12),DoubleToString(e[1],12),DoubleToString(raw[0],12),DoubleToString(raw[1],12),Bias(ema_handle),(int)(closed+3600<=TimeCurrent()));FileFlush(output);next_eval++;
 }
}
void OnDeinit(const int reason){if(output!=INVALID_HANDLE)FileClose(output);if(ema_handle!=INVALID_HANDLE)IndicatorRelease(ema_handle);PrintFormat("H1_AUDIT evaluations=%d expected=%d",next_eval,ArraySize(evaluations));}
'''
def main():
 baseline=Path((ROOT/'backtests/POLISHED_FAMILIES_LATEST.txt').read_text().strip())
 out=baseline/'h1-direction-audit';out.mkdir();source=out/'source';source.mkdir()
 frozen=baseline/'source/Shared_NY_Risk_Execution.mqh';shutil.copy2(frozen,source/frozen.name);(source/'H1DirectionAudit.mq5').write_text(MQL,encoding='utf-8')
 eventsets={family:json.loads((baseline/family/'events.json').read_text()) for family in ['H4','PIVOT']}
 signals=[e for events in eventsets.values() for e in events if e['phase']=='SIGNAL'];times=sorted({e['server_time'] for e in signals})
 (out/'H1_times.txt').write_text('\n'.join(times)+'\n')
 install=Path('C:/Program Files/VT Markets (Pty) MT5 Terminal');ok,msg=compile_ea(install/'MetaEditor64.exe',source/'H1DirectionAudit.mq5',out/'compile.log');print('COMPILE',ok,msg,flush=True);assert ok
 cache=Path.home()/'AppData/Local/NY4H-Backtest/20261214T193020Z';runtime=cache.parent/('H1AUD_'+datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%S%fZ'));runtime.mkdir()
 for name in ['terminal64.exe','metatester64.exe']:shutil.copy2(install/name,runtime/name)
 (runtime/'config').mkdir()
 for name in ['accounts.dat','servers.dat','common.ini']:shutil.copy2(cache/'config'/name,runtime/'config'/name)
 for rel in ['symbols','history/BTCUSD','ticks/BTCUSD']:shutil.copytree(cache/'bases/VTMarkets-Demo'/rel,runtime/'bases/VTMarkets-Demo'/rel)
 dest=runtime/'MQL5/Experts/Audit';dest.mkdir(parents=True);shutil.copy2(source/'H1DirectionAudit.ex5',dest/'H1DirectionAudit.ex5')
 # Files are delivered to the local tester via explicit #property tester_file.
 src=source/'H1DirectionAudit.mq5';src.write_text(src.read_text(encoding='utf-8').replace('#property strict','#property strict\n#property tester_file "H1_times.txt"'),encoding='utf-8')
 files=runtime/'MQL5/Files';files.mkdir(parents=True);shutil.copy2(out/'H1_times.txt',files/'H1_times.txt');shutil.copy2(out/'H1_times.txt',source/'H1_times.txt')
 ok,msg=compile_ea(install/'MetaEditor64.exe',src,out/'compile.log');assert ok,msg;shutil.copy2(source/'H1DirectionAudit.ex5',dest/'H1DirectionAudit.ex5')
 cfg='''[Common]
Server=VTMarkets-Demo
Login=1144985
[Experts]
AllowLiveTrading=0
AllowDllImport=0
[Tester]
Expert=Audit\\H1DirectionAudit.ex5
Symbol=BTCUSD
Period=M5
Model=4
FromDate=2026.11.30
ToDate=2026.12.12
Deposit=10000
Currency=USD
Leverage=1:500
Optimization=0
ForwardMode=0
UseLocal=1
UseRemote=0
UseCloud=0
Visual=0
Report=H1Audit
ReplaceReport=0
ShutdownTerminal=1
'''
 (runtime/'test.ini').write_text(cfg);(out/'tester.ini').write_text(cfg)
 dump(out/'PROTOCOL.json',{'purpose':'Read-only H1 correctness audit; no trade API calls in diagnostic OnTick/OnInit','baseline':str(baseline),'signal_records':len(signals),'unique_timestamps':len(times),'shared_frozen_hash':sha(frozen),'shared_audit_copy_hash':sha(source/frozen.name),'diagnostic_source_hash':sha(src),'diagnostic_binary_hash':sha(source/'H1DirectionAudit.ex5'),'input_times_hash':sha(out/'H1_times.txt'),'config_hash':sha(out/'tester.ini'),'frozen_utc':datetime.now(timezone.utc).isoformat()})
 print('STARTED nontrading H1 audit',len(times),'timestamps',flush=True)
 proc=subprocess.Popen([str(runtime/'terminal64.exe'),'/portable','/config:'+str(runtime/'test.ini')],creationflags=subprocess.CREATE_NO_WINDOW);deadline=time.monotonic()+600
 while proc.poll() is None:
  if time.monotonic()>deadline:raise TimeoutError(str(runtime))
  time.sleep(1)
 for f in runtime.glob('Tester/**/logs/*.log'):
  kind='agent' if 'Agent-' in str(f) else 'tester';(out/(kind+'-journal.log')).write_text(f.read_bytes().decode('utf-16-le',errors='replace').lstrip('\ufeff'),encoding='utf-8')
 for f in runtime.glob('H1Audit*'):shutil.copy2(f,out/f.name)
 files=list(runtime.glob('Tester/Agent-*/MQL5/Files/H1_native_audit.csv'));assert files,'No audit export';shutil.copy2(files[0],out/'H1_native_audit.csv')
 with (out/'H1_native_audit.csv').open(newline='',encoding='utf-8-sig') as f:records={r['requested_time']:r for r in csv.DictReader(f)}
 assert len(records)==len(times),(len(records),len(times))
 for t,r in records.items():
  assert t==r['observed_time'],(t,r['observed_time'])
  assert r['closed_candle']=='1'
  assert abs(float(r['ema1_series'])-float(r['raw_newer']))<1e-9
  assert abs(float(r['ema2_series'])-float(r['raw_older']))<1e-9
  c,e1,e2=map(float,[r['close1'],r['ema1_series'],r['ema2_series']]);expected=1 if c>e1 and e1>e2 else -1 if c<e1 and e1<e2 else 0
  assert expected==int(r['native_bias'])
  assert abs(e1-(2/51*c+49/51*e2))<1e-7
 comparisons=[];counts={}
 for family,events in eventsets.items():
  count={'signals':0,'bias_allows':0,'bias_blocks':0,'decision_mismatches':0}
  for e in events:
   if e['phase']!='SIGNAL':continue
   context=json.loads(e['context_json']);r=records[e['server_time']];allows=int(r['native_bias'])==context['direction'];count['signals']+=1;count['bias_allows' if allows else 'bias_blocks']+=1
   same=[x for x in events if x['server_time']==e['server_time'] and x['context_json']==e['context_json']]
   observed_block=any(x['phase']=='BLOCK' and x['detail']=='H1_direction' for x in same)
   observed_confirm=any(x['phase']=='CONFIRM' for x in same)
   matches=(observed_confirm==allows and observed_block!=allows) if family=='H4' else allows and observed_confirm
   if not matches:count['decision_mismatches']+=1
   comparisons.append({'family':family,'ny_signal_time':e['ny_time'],'direction':context['direction'],'close1':r['close1'],'ema1':r['ema1_series'],'ema2':r['ema2_series'],'native_bias':r['native_bias'],'expected_allows':allows,'recorded_H1_block':observed_block,'recorded_confirm':observed_confirm,'matches':matches})
  counts[family]=count
 dump(out/'signal-comparisons.json',comparisons)
 result={'counts':counts,'all_signal_decisions_match':all(c['decision_mismatches']==0 for c in counts.values()),'native_timestamps_checked':len(records),'signal_records_checked':len(comparisons),'forming_H1_used':False,'series_copy_order_verified':True,'EMA50_recurrence_verified':True,'strategy_orders_sent_by_diagnostic':0,'scope_limit':'Pivot audit covers recorded signal confirmations, not every discarded pivot arm or every tick bias transition.'}
 dump(out/'RESULT.json',result);assert result['all_signal_decisions_match'],result
 (out/'SHA256SUMS.txt').write_text('\n'.join(sha(f)+'  '+f.relative_to(out).as_posix() for f in sorted(out.rglob('*')) if f.is_file() and f.name!='SHA256SUMS.txt')+'\n')
 print(json.dumps(result,indent=2),flush=True);print('AUDIT',out,flush=True)
if __name__=='__main__':main()
