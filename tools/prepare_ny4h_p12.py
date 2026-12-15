"""Stage four NY4H priorities1/2 ablation presets; optionally run rule checks only."""
import argparse
from datetime import datetime,timezone
from html.parser import HTMLParser
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import sys

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'strategy_db'))
from prepare_backtests import compile_ea,default_inputs


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--run-checks',action='store_true')
    args=parser.parse_args()
    terminal=Path.home()/'AppData/Roaming/MetaQuotes/Terminal/9BB124B7D418C7FB69DF2865535BA9BF'
    install=Path('C:/Program Files/VT Markets (Pty) MT5 Terminal')
    stamp=datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%S%fZ')
    out=ROOT/'backtests/ny4h-p12'/stamp;out.mkdir(parents=True)
    relative=Path('P12')/stamp
    stage=terminal/'MQL5/Experts'/relative;stage.mkdir(parents=True)
    source=ROOT/'ea/experiments/NY4H_P12_Research.mq5'
    for src in [source,ROOT/'ea/experiments/NY4H_P12_Rules.mqh',ROOT/'ea/experiments/NY4H_P12_Checks.mq5',ROOT/'ea/BacktestControls.mqh']:
        shutil.copy2(src,stage/src.name);shutil.copy2(src,out/src.name)
    compiles={}
    for name in ['NY4H_P12_Research','NY4H_P12_Checks']:
        ok,detail=compile_ea(install/'metaeditor64.exe',stage/(name+'.mq5'),out/(name+'-compile.log'))
        if not ok:raise RuntimeError(detail)
        shutil.copy2(stage/(name+'.ex5'),out/(name+'.ex5'));compiles[name]=detail
    defaults=default_inputs(source,ROOT/'ea/BacktestControls.mqh')
    defaults.update(InpDryRun='false',InpNYTimeMode='1',InpManualNYShiftHours='-7',
        InpStopTradingNYHour='16',InpRewardToRisk='2.0',InpUseWideBreakoutCap='false',
        InpP12RiskSizing='true',InpRiskPercent='0.25',InpBTEnable='true',
        InpBTWindowStart='2026.12.11 11:00:00',InpBTWindowEnd='2026.12.11 23:00:00',
        InpBTStopAfterFirstNetWin='true',InpBTEquityLossHaltPct='2',InpBTFixedLots='0.01')
    presets=[]
    for label,gate,buffer in [('control',False,False),('regime_only',True,False),('buffer_only',False,True),('combined',True,True)]:
        values=dict(defaults,InpP12RegimeGate=str(gate).lower(),InpP12BufferedStop=str(buffer).lower())
        folder=out/label;folder.mkdir()
        text='; P12 declared December11 two-factor diagnostic\n'+'\n'.join(k+'='+v for k,v in values.items())+'\n'
        preset='P12_'+label+'_'+stamp+'.set';(folder/'inputs.set').write_text(text)
        (terminal/'MQL5/Profiles/Tester'/preset).write_text(text)
        expert=str(relative/'NY4H_P12_Research.ex5').replace('/','\\')
        (folder/'tester.ini').write_text(f'''[Experts]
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
FromDate=2026.12.11
ToDate=2026.12.12
Deposit=100
Currency=USD
Leverage=1:500
UseLocal=1
UseRemote=0
UseCloud=0
Visual=1
Report=P12_{label}_{stamp}
ReplaceReport=0
ShutdownTerminal=0
''')
        presets.append(dict(label=label,gate=gate,buffer=buffer,expert=expert,installed_preset=str(terminal/'MQL5/Profiles/Tester'/preset),strategy_backtest_executed=False))
    record=dict(compiles=compiles,presets=presets,
        scope='Declared December11 two-factor diagnostic; no external performance benchmark',
        prepared_diagnostic='December11 BTCUSD M5 USD100 1:500 0.25% risk;04:00-16:00 NY')
    if args.run_checks:
        baseline=Path((ROOT/'backtests/SHORT_RUN_LATEST.txt').read_text().strip())
        cache=Path(json.loads((baseline/'execution.json').read_text())['runtime'])
        clean=cache.parent/('P12C_'+stamp);clean.mkdir()
        for name in ['terminal64.exe','metatester64.exe']:shutil.copy2(install/name,clean/name)
        (clean/'config').mkdir()
        for name in ['accounts.dat','servers.dat','common.ini']:shutil.copy2(cache/'config'/name,clean/'config'/name)
        for rel in ['symbols','history/BTCUSD','ticks/BTCUSD']:
            base=Path('bases/VTMarkets-Demo');shutil.copytree(cache/base/rel,clean/base/rel)
        dest=clean/'MQL5/Experts/P12Checks';dest.mkdir(parents=True)
        shutil.copy2(stage/'NY4H_P12_Checks.ex5',dest/'NY4H_P12_Checks.ex5')
        cfg=clean/'test.ini';cfg.write_text('''[Common]
Server=VTMarkets-Demo
Login=1144985
[Experts]
AllowLiveTrading=0
AllowDllImport=0
[Tester]
Expert=P12Checks\\NY4H_P12_Checks.ex5
Symbol=BTCUSD
Period=M5
Model=4
FromDate=2026.12.11
ToDate=2026.12.12
Deposit=100
Currency=USD
Leverage=1:500
Optimization=0
ForwardMode=0
UseLocal=1
UseRemote=0
UseCloud=0
Visual=0
Report=P12ChecksReport
ShutdownTerminal=1
''')
        process=subprocess.Popen([str(clean/'terminal64.exe'),'/portable',f'/config:{cfg}'],creationflags=subprocess.CREATE_NO_WINDOW)
        print('Started non-trading rule-check EA',process.pid,flush=True);process.wait(timeout=150)
        checkdir=out/'checks';checkdir.mkdir()
        for f in clean.glob('Tester/**/logs/*.log'):
            label='agent' if 'Agent-' in str(f) else 'tester'
            (checkdir/(label+'-journal.log')).write_text(f.read_bytes().decode('utf-16-le',errors='replace').lstrip('\ufeff'),encoding='utf-8')
        for f in clean.glob('P12ChecksReport*'):shutil.copy2(f,checkdir/f.name)
        journal=(checkdir/'agent-journal.log').read_text(encoding='utf-8')
        if 'P12_CHECKS checks=16 failures=0' not in journal:raise RuntimeError('P12 rule checks failed')
        record['rule_checks']='16 passed,0 failed; tester-only check EA contains no trading calls'
    (out/'manifest.json').write_text(json.dumps(record,indent=2)+'\n')
    (ROOT/'backtests/NY4H_P12_LATEST.txt').write_text(str(out))
    (out/'SHA256SUMS.txt').write_text(''.join(hashlib.sha256(f.read_bytes()).hexdigest()+'  '+f.relative_to(out).as_posix()+'\n' for f in sorted(out.rglob('*')) if f.is_file() and f.name!='SHA256SUMS.txt'))
    print('Prepared:',out,flush=True)


if __name__=='__main__':main()
