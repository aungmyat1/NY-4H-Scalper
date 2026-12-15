"""Run the four prepared P12 arms on their declared diagnostic date/settings."""
from datetime import datetime,timezone
from html.parser import HTMLParser
import hashlib
import json
from pathlib import Path
import shutil
import subprocess

ROOT=Path(__file__).resolve().parents[1]


class Report(HTMLParser):
    def __init__(self):
        super().__init__();self.values=[]
    def handle_data(self,data):
        if data.strip():self.values.append(data.strip())
    def value(self,key):return self.values[self.values.index(key)+1]


def main():
    package=Path((ROOT/'backtests/NY4H_P12_LATEST.txt').read_text().strip())
    manifest=json.loads((package/'manifest.json').read_text())
    old=Path((ROOT/'backtests/SHORT_RUN_LATEST.txt').read_text().strip())
    cache=Path(json.loads((old/'execution.json').read_text())['runtime'])
    install=Path('C:/Program Files/VT Markets (Pty) MT5 Terminal')
    stamp=datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%S%fZ')
    out=package/'runs'/stamp;out.mkdir(parents=True)
    (ROOT/'backtests/NY4H_P12_RUN_LATEST.txt').write_text(str(out))
    results=[]
    for arm in manifest['presets']:
        label=arm['label'];folder=out/label;folder.mkdir()
        clean=cache.parent/('P12R_'+stamp+'_'+label);clean.mkdir()
        for name in ['terminal64.exe','metatester64.exe']:shutil.copy2(install/name,clean/name)
        (clean/'config').mkdir()
        for name in ['accounts.dat','servers.dat','common.ini']:shutil.copy2(cache/'config'/name,clean/'config'/name)
        for rel in ['symbols','history/BTCUSD','ticks/BTCUSD']:
            base=Path('bases/VTMarkets-Demo');shutil.copytree(cache/base/rel,clean/base/rel)
        relative=Path(arm['expert']);expert=clean/'MQL5/Experts'/relative;expert.parent.mkdir(parents=True)
        shutil.copy2(package/'NY4H_P12_Research.ex5',expert)
        preset=Path(arm['installed_preset']).name
        (clean/'MQL5/Profiles/Tester').mkdir(parents=True)
        shutil.copy2(package/label/'inputs.set',clean/'MQL5/Profiles/Tester'/preset)
        shutil.copy2(package/label/'inputs.set',folder/'inputs.set')
        report='P12_'+label+'_'+stamp
        config='[Common]\nServer=VTMarkets-Demo\nLogin=1144985\n'+ '\n'.join(
            'Visual=0' if line.startswith('Visual=') else 'ShutdownTerminal=1' if line.startswith('ShutdownTerminal=') else
            'Report='+report if line.startswith('Report=') else line for line in (package/label/'tester.ini').read_text().splitlines())+'\n'
        path=clean/'test.ini';path.write_text(config);(folder/'tester-effective.ini').write_text(config)
        process=subprocess.Popen([str(clean/'terminal64.exe'),'/portable',f'/config:{path}'],creationflags=subprocess.CREATE_NO_WINDOW)
        print('STARTED',label,'pid',process.pid,flush=True);process.wait(timeout=150)
        for f in clean.glob('Tester/**/logs/*.log'):
            prefix='agent' if 'Agent-' in str(f) else 'tester'
            (folder/(prefix+'-journal.log')).write_text(f.read_bytes().decode('utf-16-le',errors='replace').lstrip('\ufeff'),encoding='utf-8')
        for f in clean.glob(report+'*'):shutil.copy2(f,folder/f.name)
        reports=list(folder.glob('*.htm'))
        if len(reports)!=1:raise RuntimeError('Missing/ambiguous report for '+label)
        raw=reports[0].read_bytes();p=Report();p.feed(raw.decode('utf-16' if raw.startswith(b'\xff\xfe') else 'utf-8',errors='replace'))
        j=(folder/'agent-journal.log').read_text(encoding='utf-8')
        row=dict(arm=label,gate=arm['gate'],buffer=arm['buffer'],trades=int(p.value('Total Trades:')),
            net_profit_usd=float(p.value('Total Net Profit:')),profit_factor=p.value('Profit Factor:'),
            drawdown=p.value('Equity Drawdown Maximal:'),ticks=int(p.value('Ticks:')),bars=int(p.value('Bars:')),
            leverage=p.value('Leverage:'),history_quality=p.value('History Quality:'),
            summaries=[l.split('P12_SUMMARY ',1)[1] for l in j.splitlines() if 'P12_SUMMARY ' in l],
            regime_blocks=sum('P12_BLOCK H1 regime' in l for l in j.splitlines()),
            risk_blocks=sum('P12_BLOCK minimum risk' in l or 'P12_BLOCK actual-side risk' in l for l in j.splitlines()),
            report=reports[0].relative_to(out).as_posix())
        if row['ticks']!=651328 or row['bars']!=288 or row['leverage']!='1:500':raise RuntimeError('Unexpected coverage/leverage for '+label)
        (folder/'result.json').write_text(json.dumps(row,indent=2))
        (folder/'SHA256SUMS.txt').write_text(''.join(hashlib.sha256(f.read_bytes()).hexdigest()+'  '+f.name+'\n' for f in sorted(folder.iterdir()) if f.is_file()))
        results.append(row);print('COMPLETED',label,row['trades'],row['net_profit_usd'],row['summaries'],flush=True)
    (out/'comparison.json').write_text(json.dumps(dict(scope='December11 two-factor diagnostic with no external benchmark',results=results),indent=2))
    print('RESULTS',out,flush=True)


if __name__=='__main__':main()
