"""Freeze and run polished family candidates in isolated, tester-only MT5 runtimes."""
from pathlib import Path
from datetime import datetime,timezone
import argparse,csv,hashlib,json,shutil,subprocess,sys,time
ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'strategy_db'))
from prepare_backtests import compile_ea
sys.path.insert(0,str(ROOT/'tools'))
from run_resource_ny4h import Report

def dump(p,obj):p.write_text(json.dumps(obj,indent=2)+'\n',encoding='utf-8')
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def details(text):return dict(item.split('=',1) for item in text.split('|') if '=' in item)
def number(value):return float(value.replace(' ','').replace(',',''))

def main():
 parser=argparse.ArgumentParser();parser.add_argument('--experiment',default='EXP-POLISHED-FAMILIES-BASELINE-01');args=parser.parse_args()
 stamp=datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%S%fZ')
 out=ROOT/'backtests/polished-families'/stamp;out.mkdir(parents=True)
 (ROOT/'backtests/POLISHED_FAMILIES_LATEST.txt').write_text(str(out)+'\n')
 source=out/'source';shutil.copytree(ROOT/'ea/families_v1',source)
 # Add only fee and exit-reason observations to the frozen audit logger.
 shared=source/'Shared_NY_Risk_Execution.mqh';text=shared.read_text()
 text=text.replace('|swap=%.8f",trans.deal','|swap=%.8f|fee=%.8f|reason=%I64d",trans.deal')
 text=text.replace('HistoryDealGetDouble(trans.deal,DEAL_SWAP)));','HistoryDealGetDouble(trans.deal,DEAL_SWAP),HistoryDealGetDouble(trans.deal,DEAL_FEE),HistoryDealGetInteger(trans.deal,DEAL_REASON)));')
 assert text!=shared.read_text();shared.write_text(text)
 # This frozen source directory is a measured copy, not the earlier distribution package.
 for stale in ['SHA256SUMS.txt','VALIDATION.json']:
  (source/stale).unlink()
 install=Path('C:/Program Files/VT Markets (Pty) MT5 Terminal')
 variants=[('H4','H4RangeReclaim_v1_00'),('PIVOT','PivotReactionContinuation_v1_00')]
 for family,name in variants:
  ok,msg=compile_ea(install/'MetaEditor64.exe',source/(name+'.mq5'),out/(family+'-compile.log'))
  print('COMPILE',family,ok,msg,flush=True)
  if not ok:raise RuntimeError(msg)
 source_hashes={f.name:sha(f) for f in source.iterdir() if f.is_file()}
 protocol={'experiment_id':args.experiment,'classification':'DEVELOPMENT_DIAGNOSTIC_NOT_HOLDOUT','frozen_utc':datetime.now(timezone.utc).isoformat(),'symbol':'BTCUSD','period':'M5','from_broker':'2026.11.30','to_broker_exclusive':'2026.12.12','model':4,'deposit_usd':10000,'risk_pct_current_equity':0.25,'leverage':'1:500','source_hashes':source_hashes,'measurement_change':'Only EXECUTED_DEAL logger includes DEAL_FEE and DEAL_REASON. No predicates/prices/risk rules changed. Frozen source supersedes copied package hash/validation files.','range_selection':'Existing NY00:00-04:00 baseline retained; alternative range selection pending.','families':'Separate terminal/account simulations; pivot entries logged by tag, not independent equity paths.','cost_limit':'Native historical broker costs, no configured execution delay; live latency/cost realism unverified.','equity_anchor':'Initial partial NY day blocked without anchor; subsequent days use first observed day tick, with mark-to-market equity.','postfill_policy':'Already-filled risk/RR violations request closure, retaining them in results. Failed closure/modification paths not assumed impossible.','no_rule_optimization':True}
 dump(out/'PROTOCOL.json',protocol)
 cache=Path.home()/'AppData/Local/NY4H-Backtest/20261214T193020Z';results=[]
 for family,name in variants:
  folder=out/family;folder.mkdir()
  runtime=cache.parent/('FAMPOL_'+stamp+'_'+family);runtime.mkdir()
  for file in ['terminal64.exe','metatester64.exe']:shutil.copy2(install/file,runtime/file)
  (runtime/'config').mkdir()
  for file in ['accounts.dat','servers.dat','common.ini']:shutil.copy2(cache/'config'/file,runtime/'config'/file)
  for rel in ['symbols','history/BTCUSD','ticks/BTCUSD']:shutil.copytree(cache/'bases/VTMarkets-Demo'/rel,runtime/'bases/VTMarkets-Demo'/rel)
  experts=runtime/'MQL5/Experts/Family';experts.mkdir(parents=True);shutil.copy2(source/(name+'.ex5'),experts/(name+'.ex5'))
  profiles=runtime/'MQL5/Profiles/Tester';profiles.mkdir(parents=True);shutil.copy2(source/(name+'.set'),profiles/'Candidate.set');shutil.copy2(source/(name+'.set'),folder/'inputs.set')
  report=family+'_Polished'
  cfg=f'''[Common]
Server=VTMarkets-Demo
Login=1144985
[Experts]
AllowLiveTrading=0
AllowDllImport=0
[Tester]
Expert=Family\\{name}.ex5
ExpertParameters=Candidate.set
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
Report={report}
ReplaceReport=0
ShutdownTerminal=1
'''
  (runtime/'test.ini').write_text(cfg);(folder/'tester.ini').write_text(cfg)
  dump(folder/'PREPARED.json',{'family':family,'source_hashes':source_hashes,'binary_hash':sha(experts/(name+'.ex5')),'preset_hash':sha(folder/'inputs.set'),'config_hash':sha(folder/'tester.ini'),'prepared_utc':datetime.now(timezone.utc).isoformat()})
  print('STARTED',family,flush=True)
  process=subprocess.Popen([str(runtime/'terminal64.exe'),'/portable','/config:'+str(runtime/'test.ini')],creationflags=subprocess.CREATE_NO_WINDOW)
  deadline=time.monotonic()+600
  while process.poll() is None:
   if time.monotonic()>deadline:raise TimeoutError('Owned tester still running: '+str(runtime))
   time.sleep(1)
  for f in runtime.glob('Tester/**/logs/*.log'):
   kind='agent' if 'Agent-' in str(f) else 'tester';(folder/(kind+'-journal.log')).write_text(f.read_bytes().decode('utf-16-le',errors='replace').lstrip('\ufeff'),encoding='utf-8')
  for f in runtime.glob('logs/*.log'):(folder/'terminal-journal.log').write_text(f.read_bytes().decode('utf-16-le',errors='replace').lstrip('\ufeff'),encoding='utf-8')
  for f in runtime.glob(report+'*'):shutil.copy2(f,folder/f.name)
  for f in runtime.glob('Tester/Agent-*/MQL5/Files/FAMILY_*.csv'):shutil.copy2(f,folder/f.name)
  reports=list(folder.glob('*.htm'))
  if not reports:raise RuntimeError('No native report; inspect '+str(folder))
  parser=Report();parser.feed(reports[0].read_bytes().decode('utf-16'))
  events=[]
  for f in folder.glob('FAMILY_*.csv'):
   with f.open(encoding='utf-8-sig',newline='') as stream:events.extend(csv.DictReader(stream))
  positions={};reasons={};phases={};violations=[]
  for event in events:
   phases[event['phase']]=phases.get(event['phase'],0)+1
   context=json.loads(event['context_json']);d=details(event['detail'])
   if event['phase']=='POST_FILL_GUARD_CLOSE':violations.append(event)
   if event['phase']=='EXECUTED_DEAL':
    pos=d['position'];trade=positions.setdefault(pos,{'position_id':pos,'pnl':0,'entry_volume':0,'exit_volume':0,'entry_deals':[],'exit_deals':[]})
    trade['pnl']+=sum(float(d.get(key,0)) for key in ['profit','commission','swap','fee'])
    if d['entry']=='0':
     trade['entry_volume']+=float(d['volume']);trade['entry_deals'].append({'time':event['ny_time'],**d});trade['context']=context
    elif d['entry'] in ['1','3']:
     trade['exit_volume']+=float(d['volume']);trade['exit_deals'].append({'time':event['ny_time'],**d});reasons[d['reason']]=reasons.get(d['reason'],0)+1
    else:raise RuntimeError('Unsupported deal-entry mode '+d['entry'])
   elif event['phase']=='ACTUAL_FILL_ACCOUNTING' and d.get('position') in positions:positions[d['position']]['actual_accounting']=d
  accounting_by_position={details(e['detail'])['position']:details(e['detail']) for e in events if e['phase']=='ACTUAL_FILL_ACCOUNTING'}
  for position_id,trade in positions.items():
   if position_id in accounting_by_position:trade['actual_accounting']=accounting_by_position[position_id]
  row={'family':family,'trades':int(parser.value('Total Trades:')),'net_profit_usd':number(parser.value('Total Net Profit:')),'profit_factor':parser.value('Profit Factor:') if positions else None,'equity_drawdown':parser.value('Equity Drawdown Maximal:'),'quality':parser.value('History Quality:'),'ticks':int(parser.value('Ticks:')),'bars':int(parser.value('Bars:')),'leverage':parser.value('Leverage:'),'phase_counts':phases,'deal_exit_reason_codes':reasons,'guard_close_events':len(violations),'native_report':reports[0].name,'position_records':list(positions.values())}
  assert row['quality']=='100% real ticks',row['quality']
  assert row['trades']==len(positions),(row['trades'],len(positions))
  assert abs(row['net_profit_usd']-sum(t['pnl'] for t in positions.values()))<0.011
  assert all(abs(t['entry_volume']-t['exit_volume'])<1e-7 for t in positions.values())
  dump(folder/'result.json',row);dump(folder/'events.json',events);dump(folder/'trades.json',list(positions.values()));dump(folder/'post_fill_violations.json',violations)
  results.append(row);dump(out/'comparison.json',{'protocol':'PROTOCOL.json','results':results});print('COMPLETED',family,row['trades'],row['net_profit_usd'],flush=True)
 assert len({(r['ticks'],r['bars']) for r in results})==1
 (out/'SHA256SUMS.txt').write_text('\n'.join(sha(f)+'  '+f.relative_to(out).as_posix() for f in sorted(out.rglob('*')) if f.is_file() and f.name!='SHA256SUMS.txt')+'\n')
 print('RESULTS',out,flush=True)
if __name__=='__main__':main()
