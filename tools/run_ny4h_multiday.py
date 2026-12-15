"""Isolated P12 multi-day diagnostic and capital experiment; no original pointers changed."""
import argparse,csv,hashlib,json,shutil,subprocess,sys,time
from collections import Counter
from datetime import datetime,timedelta,timezone
from pathlib import Path
from run_ny4h_p12 import Report

ROOT=Path(__file__).resolve().parents[1]
SOURCE=ROOT/'ea/experiments/fill01'
INSTALL=Path('C:/Program Files/VT Markets (Pty) MT5 Terminal')
BASE=ROOT/'backtests/ny4h-p12/20261215T050623888171Z'
sys.path.insert(0,str(ROOT/'strategy_db'))
from prepare_backtests import default_inputs

def dump(p,obj):p.write_text(json.dumps(obj,indent=2)+'\n',encoding='utf-8')
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def checksums(folder):
    (folder/'SHA256SUMS.txt').write_text(''.join(sha(p)+'  '+p.relative_to(folder).as_posix()+'\n' for p in sorted(folder.rglob('*')) if p.is_file() and p!=folder/'SHA256SUMS.txt'))
def protected(root):
    records=json.loads((root/'BASELINE_PROTECTION.json').read_text())
    bad=[name for name,digest in records.items() if not (ROOT/name).exists() or sha(ROOT/name)!=digest]
    if bad:raise RuntimeError('Protected baseline changed: '+str(bad))
    return len(records)
def runtime(stamp,label):
    old=Path((ROOT/'backtests/SHORT_RUN_LATEST.txt').read_text().strip())
    cache=Path(json.loads((old/'execution.json').read_text())['runtime'])
    clean=cache.parent/('F01_'+stamp+'_'+label);clean.mkdir()
    for name in ['terminal64.exe','metatester64.exe']:shutil.copy2(INSTALL/name,clean/name)
    (clean/'config').mkdir()
    for name in ['accounts.dat','servers.dat','common.ini']:shutil.copy2(cache/'config'/name,clean/'config'/name)
    for rel in ['symbols','history/BTCUSD','ticks/BTCUSD']:
        base=Path('bases/VTMarkets-Demo');shutil.copytree(cache/base/rel,clean/base/rel)
    return clean
def collect(clean,folder,report):
    for f in clean.glob('Tester/**/logs/*.log'):
        label='agent' if 'Agent-' in str(f) else 'tester'
        (folder/(label+'-journal.log')).write_text(f.read_bytes().decode('utf-16-le',errors='replace').lstrip('\ufeff'),encoding='utf-8')
    for f in clean.glob(report+'*'):shutil.copy2(f,folder/f.name)
    for f in clean.glob('Tester/Agent-*/MQL5/Files/*.csv'):shutil.copy2(f,folder/f.name)
def launch(clean,folder,config,report):
    cfg=clean/'test.ini';cfg.write_text(config)
    (folder/'tester-effective.ini').write_text(config)
    process=subprocess.Popen([str(clean/'terminal64.exe'),'/portable',f'/config:{cfg}'],creationflags=subprocess.CREATE_NO_WINDOW)
    print('STARTED',folder.name,'pid',process.pid,flush=True)
    deadline=time.monotonic()+600
    while process.poll() is None:
        if time.monotonic()>deadline:raise TimeoutError('Isolated tester still running: '+str(clean))
        time.sleep(1)
    collect(clean,folder,report)
    if not list(folder.glob('*.htm')):
        logs=[]
        for f in clean.glob('logs/*.log'):
            for line in f.read_bytes().decode('utf-16-le',errors='replace').splitlines():
                if any(s in line.lower() for s in ['error','fail','test','update']):logs.append(line)
        # No account caches or unrelated terminal journal are exported.
        (folder/'failure.txt').write_text('\n'.join(logs),encoding='utf-8')
        raise RuntimeError('No native report: '+str(folder))
def config(expert,preset,report,balance,start='2026.11.30',end='2026.12.12'):
    return f'''[Common]
Server=VTMarkets-Demo
Login=1144985
[Experts]
AllowLiveTrading=0
AllowDllImport=0
[Tester]
Expert={expert}
ExpertParameters={preset}
Symbol=BTCUSD
Period=M5
Model=4
Optimization=0
ForwardMode=0
FromDate={start}
ToDate={end}
Deposit={balance}
Currency=USD
Leverage=1:500
UseLocal=1
UseRemote=0
UseCloud=0
Visual=0
Report={report}
ReplaceReport=0
ShutdownTerminal=1
'''
def csvrows(folder,suffix):
    p=next(folder.glob('*_'+suffix+'.csv'))
    with p.open(newline='',encoding='utf-8-sig') as f:return list(csv.DictReader(f))
def analyze(folder,exp,arm):
    html=next(folder.glob('*.htm'));raw=html.read_bytes();p=Report()
    p.feed(raw.decode('utf-16' if raw.startswith(b'\xff\xfe') else 'utf-8',errors='replace'))
    signals=csvrows(folder,'signals');trades=csvrows(folder,'trades');life=csvrows(folder,'lifecycle');specs=csvrows(folder,'specs')
    def num(key):return float(p.value(key).replace(' ',''))
    def pnl(rows):return round(sum(float(t['net_profit']) for t in rows),8)
    days=[]
    for i in range(12):
        d=(datetime(2026,11,30)+timedelta(days=i)).strftime('%Y.%m.%d')
        ss=[s for s in signals if s['ny_time'].startswith(d)];tt=[t for t in trades if t['entry_ny'].startswith(d)];ll=[l for l in life if l['ny_time'].startswith(d)]
        days.append(dict(experiment_id=exp,arm=arm,ny_date=d,weekend=datetime.strptime(d,'%Y.%m.%d').weekday()>=5,
          m5_observations=len(ll),setups=sum(s['phase']=='SETUP' for s in ss),fills=len(tt),net_profit=pnl(tt),
          ny_day_reset_observed_server=ll[0]['ny_day_reset_observed_server'] if ll else None,
          cutoff_observed_server=next((l['cutoff_observed_server'] for l in ll if l['cutoff_observed_server']),None),
          net_winner_halt_observed=any(l['daily_net_winner_halt']=='true' for l in ll),equity_halt_observed=any(l['daily_2pct_equity_halt']=='true' for l in ll),
          range_locked_observed=any(l['range_locked']=='true' for l in ll)))
    streak=maxstreak=0
    for t in sorted(trades,key=lambda t:t['exit_server']):
        streak=streak+1 if float(t['net_profit'])<0 else 0;maxstreak=max(maxstreak,streak)
    journal=(folder/'agent-journal.log').read_text(encoding='utf-8')
    result=dict(experiment_id=exp,arm=arm,trades=int(num('Total Trades:')),net_profit_usd=num('Total Net Profit:'),
       profit_factor=p.value('Profit Factor:') if trades else None,expectancy_usd=p.value('Expected Payoff:') if trades else None,
       equity_drawdown=p.value('Equity Drawdown Maximal:'),balance_drawdown=p.value('Balance Drawdown Maximal:'),
       ticks=int(num('Ticks:')),bars=int(num('Bars:')),history_quality=p.value('History Quality:'),leverage=p.value('Leverage:'),
       phases=dict(Counter(s['phase'] for s in signals)),exit_breakdown=dict(Counter(t['exit_reason'] for t in trades)),
       win_rate_pct=100*sum(float(t['net_profit'])>0 for t in trades)/len(trades) if trades else None,
       realized_r_sum=sum(float(t['net_r']) for t in trades) if trades else None,
       mean_mae_r=sum(float(t['mae_r']) for t in trades)/len(trades) if trades else None,
       mean_mfe_r=sum(float(t['mfe_r']) for t in trades)/len(trades) if trades else None,
       longest_net_losing_streak=maxstreak,broker_specs=specs,
       observed_filling_modes=sorted(set(t['filling_mode'] for t in trades)),
       telemetry_summary=[l.split('FT_SUMMARY ',1)[1] for l in journal.splitlines() if 'FT_SUMMARY ' in l],
       days=days,directions={direction:dict(trades=len(rows),net_profit=pnl(rows),win_rate_pct=100*sum(float(t['net_profit'])>0 for t in rows)/len(rows) if rows else None) for direction,rows in [('long',[t for t in trades if t['direction']=='1']),('short',[t for t in trades if t['direction']=='-1'])]},
       dec11_1025_long=[s for s in signals if s['ny_time'].startswith('2026.12.11 10:25:') and s['direction']=='1'],
       risk_basis='0.25% of mark-to-market ACCOUNT_EQUITY at evaluation; planned stop loss excludes uncertain future fees/slippage',
       budgets_observed=sorted(set(float(s['dynamic_risk_budget_usd']) for s in signals if s['phase']=='ENTRY_ATTEMPT')),
       report=html.name)
    errors=[]
    if len(trades)!=result['trades']:errors.append('Native trade count differs from lifecycle CSV')
    if abs(pnl(trades)-result['net_profit_usd'])>0.011:errors.append('Native PnL differs from linked-deal net')
    if result['leverage']!='1:500':errors.append('Leverage mismatch')
    if not result['history_quality'].startswith('100%'):errors.append('History not 100%')
    for s in signals:
        if abs(float(s['dynamic_risk_budget_usd'])-float(s['equity_at_evaluation'])*.0025)>1e-7:errors.append('Risk budget mismatch');break
    if any(d['fills']>3 for d in days):errors.append('Native daily fill cap exceeded')
    result['validation_errors']=errors
    dump(folder/'result.json',result);dump(folder/'signals.json',dict(experiment_id=exp,records=signals));dump(folder/'trades.json',dict(experiment_id=exp,records=trades))
    checksums(folder)
    return result

def main():
    parser=argparse.ArgumentParser();parser.add_argument('--checks-only',action='store_true');args=parser.parse_args()
    stamp=datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%S%fZ')
    if args.checks_only:
        folder=SOURCE/'checks';folder.mkdir(exist_ok=True);clean=runtime(stamp,'CHECK')
        dest=clean/'MQL5/Experts/F01';dest.mkdir(parents=True);shutil.copy2(SOURCE/'FillSessionChecks.ex5',dest/'FillSessionChecks.ex5')
        launch(clean,folder,config('F01\\FillSessionChecks.ex5','','FillSessionChecks',100,'2026.12.11','2026.12.12'),'FillSessionChecks')
        if 'FILL_SESSION_CHECKS checks=8 failures=0' not in (folder/'agent-journal.log').read_text():raise RuntimeError('Session checks failed')
        checksums(folder);print('8 SESSION CHECKS PASSED',flush=True);return
    for namespace in ['ny4h-p12-diag-02','ny4h-p12-fill-01']:
        root=ROOT/'backtests'/namespace;prot=json.loads((root/'PROTOCOL.json').read_text());exp=prot['experiment_id'];protected(root)
        out=root/stamp;out.mkdir(parents=True)
        print('EXPERIMENT',exp,'OUTPUT',out,flush=True)
        (ROOT/'backtests'/f'{exp}_LATEST.txt').write_text(str(out))
        for name in ['PROTOCOL.json','PROTOCOL.sha256','BASELINE_PROTECTION.json']:shutil.copy2(root/name,out/name)
        src=out/'source';src.mkdir(exist_ok=True)
        for f in SOURCE.iterdir():
            if f.is_file():shutil.copy2(f,src/f.name)
        results=[]
        for index,arm in enumerate(prot['arms']):
            label=arm['arm'];folder=out/label;folder.mkdir(exist_ok=True)
            if (folder/'result.json').exists():results.append(json.loads((folder/'result.json').read_text()));continue
            values=default_inputs(BASE/'NY4H_P12_Research.mq5',BASE/'BacktestControls.mqh')
            values.update(InpDryRun='false',InpNYTimeMode='1',InpManualNYShiftHours='-7',InpStopTradingNYHour='16',InpRewardToRisk='2',InpUseWideBreakoutCap='false',InpP12RiskSizing='true',InpRiskPercent='0.25',InpBTEnable='true',InpBTWindowStart='2026.11.30 11:00:00',InpBTWindowEnd='2026.12.11 23:00:00',InpBTStopAfterFirstNetWin='true',InpBTEquityLossHaltPct='2',InpBTFixedLots='0.01',InpBTDayNYShiftHours='-7',InpBTNYEntryStartHour='4',InpBTNYEntryEndHour='16',InpExperimentId=exp,InpArmLabel=label,InpP12RegimeGate=str(arm['p1']).lower(),InpP12BufferedStop=str(arm['p2']).lower())
            preset=exp+'_'+label+'.set';text='\n'.join(k+'='+v for k,v in values.items())+'\n';(folder/'inputs.set').write_text(text)
            clean=runtime(stamp,namespace[-2:]+str(index));dest=clean/'MQL5/Experts/F01';dest.mkdir(parents=True)
            shutil.copy2(SOURCE/'NY4H_P12_ExecutionTelemetry.ex5',dest/'NY4H_P12_ExecutionTelemetry.ex5')
            profiles=clean/'MQL5/Profiles/Tester';profiles.mkdir(parents=True);(profiles/preset).write_text(text)
            report=exp+'_'+label+'_'+stamp
            cfg=config('F01\\NY4H_P12_ExecutionTelemetry.ex5',preset,report,prot['initial_balance'])
            dump(folder/'prepared.json',dict(experiment_id=exp,arm=label,source_sha256=sha(SOURCE/'NY4H_P12_ExecutionTelemetry.mq5'),binary_sha256=sha(SOURCE/'NY4H_P12_ExecutionTelemetry.ex5'),preset_sha256=sha(folder/'inputs.set'),config_sha256=hashlib.sha256(cfg.encode()).hexdigest(),frozen_before_launch_utc=datetime.now(timezone.utc).isoformat()))
            launch(clean,folder,cfg,report);result=analyze(folder,exp,label);results.append(result)
            print('COMPLETED',exp,label,'trades',result['trades'],'net',result['net_profit_usd'],'errors',result['validation_errors'],flush=True)
            dump(out/'comparison.json',dict(experiment_id=exp,results=results))
            if result['validation_errors']:raise RuntimeError(str(result['validation_errors']))
        coverage={(r['ticks'],r['bars'],r['history_quality']) for r in results}
        dump(out/'baseline-integrity.json',dict(experiment_id=exp,protected_files=protected(root),unchanged=True,matched_arm_coverage=len(coverage)==1))
        checksums(out);print('FINISHED',exp,out,flush=True)

if __name__=='__main__':main()
