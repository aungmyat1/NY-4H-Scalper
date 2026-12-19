"""Resume frozen cases using one disposable portable MT5 runtime per case."""
from pathlib import Path
from datetime import datetime, timezone
import argparse, json, re, shutil, subprocess, time
from validate_manual_manager import ROOT, INSTALL, CACHE, dump, decode, sha

def main():
    parser=argparse.ArgumentParser();parser.add_argument('folder',type=Path);args=parser.parse_args()
    out=args.folder.resolve()
    protocol=json.loads((out/'PROTOCOL.json').read_text())
    results=json.loads((out/'RESULTS.json').read_text())
    completed={r['case'] for r in results if 'error' not in r}
    stamp=datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%S%fZ')
    origin=Path(protocol['terminal_isolation'])
    resumed=[]
    for name,variant,overrides in protocol['cases']:
        if name in completed:continue
        runtime=CACHE.parent/('MST_CASE_'+stamp+'_'+name)
        if runtime.exists():raise RuntimeError('Unexpected existing runtime')
        runtime.mkdir()
        for file in ['terminal64.exe','metatester64.exe']:shutil.copy2(INSTALL/file,runtime/file)
        (runtime/'config').mkdir()
        for file in ['accounts.dat','servers.dat','common.ini']:shutil.copy2(CACHE/'config'/file,runtime/'config'/file)
        for rel in ['symbols']:
            # Reuse the recorded symbol metadata; restore historical data from the original cache.
            source=origin/'bases/VTMarkets-Demo'/rel
            shutil.copytree(source,runtime/'bases/VTMarkets-Demo'/rel)
        for kind in ['history','ticks']:
            src=CACHE/'bases/VTMarkets-Demo'/kind
            if src.is_dir():
                for sym in src.iterdir():
                    if sym.is_dir():
                        shutil.copytree(sym,runtime/'bases/VTMarkets-Demo'/kind/sym.name)
        folder=out/name;folder.mkdir(exist_ok=True)
        values=dict(InpAllowedLogin=1144985,InpDryRun=False,InpEnableManagement=True,
                    InpOnlyCurrentSymbol=True,InpMagicFilter=0,InpAdoptExisting=False,
                    InpRiskUSD=10,InpPartialPctAtTP1=0,TestMaxPositions=20,
                    TestExpectedExtraCash=2,InpEnableTrailAfterTP1=False)
        values.update(overrides)
        period=values.pop('__period','H4');delay=values.pop('__delay',0)
        symbol=values.pop('__symbol','BTCUSD')
        from_date=values.pop('__from','2026.12.11')
        to_date=values.pop('__to','2026.12.12')
        preset=''.join(f'{k}={str(v).lower() if isinstance(v,bool) else v}\n' for k,v in values.items())
        experts=runtime/'MQL5/Experts/MSTValidation';experts.mkdir(parents=True)
        shutil.copy2(out/'source'/variant/'Validation.ex5',experts/(variant+'.ex5'))
        profiles=runtime/'MQL5/Profiles/Tester';profiles.mkdir(parents=True)
        (profiles/'Candidate.set').write_text(preset,encoding='utf-16')
        shutil.copy2(profiles/'Candidate.set',folder/'inputs.set')
        config=f'''[Common]
Server=VTMarkets-Demo
Login=1144985
[Experts]
AllowLiveTrading=0
AllowDllImport=0
[Tester]
Expert=MSTValidation\\{variant}.ex5
ExpertParameters=Candidate.set
Symbol={symbol}
Period={period}
Model=4
ExecutionMode={delay}
FromDate={from_date}
ToDate={to_date}
Deposit=10000
Currency=USD
Leverage=1:100
Optimization=0
ForwardMode=0
UseLocal=1
UseRemote=0
UseCloud=0
Visual=0
Report={name}
ReplaceReport=1
ShutdownTerminal=1
'''
        (runtime/'test.ini').write_text(config,encoding='utf-8')
        (folder/'tester.ini').write_text(config,encoding='utf-8')
        # A cold portable runtime can report 0 ticks on its first run for a symbol.
        warm=runtime/'warm.ini'
        warm.write_text(config.replace(f'Report={name}','Report=warmup'),encoding='utf-8')
        startup=subprocess.STARTUPINFO();startup.dwFlags|=subprocess.STARTF_USESHOWWINDOW;startup.wShowWindow=0
        print('WARMUP',symbol,period,flush=True)
        proc=subprocess.Popen([str(runtime/'terminal64.exe'),'/portable','/config:'+str(warm)],
                              creationflags=subprocess.CREATE_NO_WINDOW,startupinfo=startup)
        deadline=time.monotonic()+300
        while proc.poll() is None:
            if time.monotonic()>deadline:
                proc.terminate();proc.wait(timeout=20);raise TimeoutError('warmup '+name)
            time.sleep(1)
        resumed.append({'case':name,'runtime':str(runtime),'source_binary_sha256':sha(experts/(variant+'.ex5')),
                        'preset_sha256':sha(folder/'inputs.set'),'config_sha256':sha(folder/'tester.ini'),
                        'runtime_reused':False})
        dump(out/'RESUME_PROTOCOL.json',resumed)
        print('START_FRESH',name,flush=True)
        startup=subprocess.STARTUPINFO();startup.dwFlags|=subprocess.STARTF_USESHOWWINDOW;startup.wShowWindow=0
        proc=subprocess.Popen([str(runtime/'terminal64.exe'),'/portable','/config:'+str(runtime/'test.ini')],
                              creationflags=subprocess.CREATE_NO_WINDOW,startupinfo=startup)
        deadline=time.monotonic()+300
        while proc.poll() is None:
            if time.monotonic()>deadline:
                proc.terminate();proc.wait(timeout=20);raise TimeoutError(name)
            time.sleep(1)
        for pattern in ['Tester/Agent-*/MQL5/Files/MST_*',name+'*']:
            for p in runtime.glob(pattern):
                if p.is_file():shutil.copy2(p,folder/p.name)
        for kind,pattern in [('agent','Tester/Agent-*/logs/*.log'),('tester','Tester/logs/*.log'),('terminal','logs/*.log')]:
            for p in runtime.glob(pattern):
                text=decode(p)
                text=re.sub(r'(?<![\d.])(?!127\.0\.0\.1\b)(?:\d{1,3}\.){3}\d{1,3}(?![\d.])','[redacted IP]',text)
                (folder/(kind+'-journal.log')).write_text(text.replace('\r\n','\n').replace('\r','\n'),encoding='utf-8')
        summary_file=folder/'MST_SUMMARY.json'
        summary=json.loads(summary_file.read_text(encoding='utf-8-sig')) if summary_file.exists() else {'error':'No tester summary in fresh runtime'}
        result={'case':name,'variant':variant,**summary}
        results=[r for r in results if r['case']!=name]+[result]
        dump(out/'RESULTS.json',results)
        print('RESULT',json.dumps(result),flush=True)
        if 'error' in summary:raise RuntimeError('Fresh runtime did not finish; evidence retained: '+str(runtime))
        # Delete only the explicitly created private case directory after its terminal exits.
        resolved=runtime.resolve();parent=CACHE.parent.resolve()
        if resolved.parent!=parent or not resolved.name.startswith('MST_CASE_'+stamp+'_'):
            raise RuntimeError('Unexpected cleanup path')
        try:
            shutil.rmtree(resolved)
            resumed[-1]['runtime_removed']=True
        except OSError as error:
            resumed[-1]['runtime_removed']=False
            resumed[-1]['cleanup_error']=str(error)
        dump(out/'RESUME_PROTOCOL.json',resumed)
    print('FINISHED',out,flush=True)

if __name__=='__main__':main()
