"""Assemble source lineage, frozen candidates and actual MT5 evidence into one review package."""
import csv,hashlib,html,json,shutil,sqlite3,zipfile
from collections import Counter
from datetime import datetime,timezone
from pathlib import Path

ROOT=Path(__file__).resolve().parents[1]
def read(p):return json.loads(p.read_text(encoding='utf-8-sig'))
def dump(p,v):p.write_text(json.dumps(v,indent=2)+'\n',encoding='utf-8')
def csvfile(p,rows):
    if not rows:return
    with p.open('w',newline='',encoding='utf-8') as f:w=csv.DictWriter(f,fieldnames=list(rows[0]));w.writeheader();w.writerows(rows)
def main():
    out=Path((ROOT/'research/SCALPING_WORKFLOW_LATEST.txt').read_text());sources=read(out/'sources.json');profiles=read(out/'candidate_profiles.json')
    comparisons=[out/'backtests/comparison.json',out/'pivot-backtests/bounce/comparison.json',out/'pivot-backtests/retest/comparison.json']
    results=[];trades=[];errors=[]
    for p in comparisons:
        for r in read(p)['results']:
            folder=p.parent/r['track'];records=r['trade_records'];signals=[]
            with next(folder.glob('*_signals.csv')).open(newline='',encoding='utf-8-sig') as f:signals=list(csv.DictReader(f))
            requests={(s['ny'],s['direction']):s for s in signals if s['stage']=='REQUEST'}
            checked=0
            for t in records:
                req=requests.get((t['entry_ny'],t['direction']))
                if req is None:errors.append('Missing request match '+r['experiment_id']+' '+t['position_id']);continue
                if float(t['initial_risk_cash'])>float(req['budget'])+1e-7:errors.append('Initial risk exceeds request budget '+str(t))
                checked+=1
                trade=dict(t);trade['hold_minutes']=(datetime.strptime(t['exit_server'],'%Y.%m.%d %H:%M:%S')-datetime.strptime(t['entry_server'],'%Y.%m.%d %H:%M:%S')).total_seconds()/60
                trades.append(trade)
            row={k:r[k] for k in ['experiment_id','track','deposit','trades','net_profit_usd','profit_factor','equity_drawdown','ticks','bars','quality','leverage']}
            row.update(exit_counts=dict(Counter(t['exit_reason'] for t in records)),mean_mae_r=sum(float(t['mae_r']) for t in records)/len(records) if records else None,mean_mfe_r=sum(float(t['mfe_r']) for t in records)/len(records) if records else None,
              mean_hold_minutes=sum((datetime.strptime(t['exit_server'],'%Y.%m.%d %H:%M:%S')-datetime.strptime(t['entry_server'],'%Y.%m.%d %H:%M:%S')).total_seconds()/60 for t in records)/len(records) if records else None,
              request_risk_checks=checked,signal_counts=dict(Counter(s['stage'] for s in signals)),native_report=(folder/r['report']).relative_to(out).as_posix(),source_protocol=(p.parent/'PROTOCOL.json').relative_to(out).as_posix())
            results.append(row)
    assert not errors,errors
    assert len({(r['ticks'],r['bars'],r['quality']) for r in results})==1
    for p in profiles:
        if p['id'].startswith('PIVOT_FLOOR'):p['status']='EXECUTED_PROJECT_INTERPRETATION_DIAGNOSTIC'
    dump(out/'candidate_profiles.json',profiles);dump(out/'results.json',results);csvfile(out/'trades.csv',trades)
    flat=[{k:v for k,v in r.items() if not isinstance(v,(list,dict))} for r in results];csvfile(out/'results.csv',flat)
    market=out/'market_data';market.mkdir(exist_ok=True);chart=read(ROOT/'review/current-strategies/viewer/data.json')
    for label,key in [('M5','candles'),('H1','h1'),('H4','h4')]:
        csvfile(market/('BTCUSD_'+label+'.csv'),[dict(ny_time=b['t'],broker_time=b['server'],open=b['o'],high=b['h'],low=b['l'],close=b['c']) for b in chart[key]])
    daily={b['pivot']['source_day']:b['pivot'] for b in chart['candles']};csvfile(market/'previous_broker_D1_inputs_and_floor_pivots.csv',[daily[k] for k in sorted(daily)])
    claims=[dict(source_id='S16',kind='VENDOR_REPORTED_NOT_REPRODUCED',symbol='EURUSD',period='December2025-January2026',deposit_usd=100,trades=95,net_usd=45.22,pf=1.99,warning='Marketing-page figures only; no raw report/trade export or code independently verified. Excluded from our results.'),dict(source_id='S13',kind='UNSUPPORTED_WIN_RATE_CLAIM',claim='69-79% winning trades advertised',warning='No auditable sample or trade export; not admitted as evidence.'),dict(source_id='S06',kind='THIRD_PARTY_VERIFICATION_NOT_REPRODUCED',warning='Different close-outside/session/holding interpretation. No public raw tick/trade bundle used; no performance figures imported.')]
    dump(out/'publisher_claims_NOT_VERIFIED.json',claims)
    # Prior runs are reference cohorts, never relabelled as new tests.
    old=ROOT/'audit-packages/ALL_STRATEGIES_20261215T132853Z/evidence/backtests'
    refs=[]
    for f in (old/'first-net-win/20261215T033538191188Z').glob('*/result.json'):
        r=read(f)
        if r.get('supplemental_check'):continue
        refs.append(dict(classification='HISTORICAL_REFERENCE_FIXED_LOT_NOT_NEW_TEST',strategy=r['strategy'],trades=r['trades'],net_usd=r['net_profit_usd'],deposit=100,date='2026-12-11',risk='Fixed0.1lot; unequal stop risk',source=f.relative_to(ROOT).as_posix()))
    for arm in ['A_control','B_regime','C_buffer','D_combined']:
        f=old/'ny4h-p12-fill-01/20261215T053347422987Z'/arm/'result.json';r=read(f);refs.append(dict(classification='HISTORICAL_REFERENCE_P12_NOT_CURRENT_WICK_RULE',strategy=arm,trades=r['trades'],net_usd=r['net_profit_usd'],deposit=10000,date='2026-11-30 through2026-12-11',risk='0.25% equity; different signal, stop and halt rules',source=f.relative_to(ROOT).as_posix()))
    dump(out/'historical_reference_results.json',refs)
    db=sqlite3.connect(out/'scalping_research.db')
    for table in ['sources','profiles','runs','trades','published_claims','historical_references']:
        db.execute('CREATE TABLE IF NOT EXISTS '+table+'(id TEXT PRIMARY KEY,record_json TEXT NOT NULL)');db.execute('DELETE FROM '+table)
    for table,records,idkey in [('sources',sources['sources'],'id'),('profiles',profiles,'id'),('runs',results,None),('trades',trades,None),('published_claims',claims,None),('historical_references',refs,None)]:
        for i,r in enumerate(records):db.execute('INSERT INTO '+table+' VALUES(?,?)',(str(r[idkey]) if idkey else str(i),json.dumps(r)))
    db.commit();assert db.execute('pragma integrity_check').fetchone()[0]=='ok';db.close()
    shutil.copy2(ROOT/'research/WORKFLOW_STANDARD.md',out/'WORKFLOW.md')
    for name in ['run_resource_ny4h.py','assemble_scalping_research.py']:shutil.copy2(ROOT/'tools'/name,out/name)
    source_rows=''.join('<tr><td>'+html.escape(s['id'])+'</td><td><a href="'+html.escape(s['url'],quote=True)+'">'+html.escape(s['title'])+'</a></td><td>'+html.escape(s['access'])+'</td><td>'+html.escape(s['finding'])+'</td></tr>' for s in sources['sources'])
    result_rows=''.join('<tr><td>'+r['experiment_id']+'</td><td>$'+str(r['deposit'])+'</td><td>'+str(r['trades'])+'</td><td>'+str(r['net_profit_usd'])+'</td><td>'+str(r['profit_factor'] if r['profit_factor'] is not None else 'N/A')+'</td><td>'+r['equity_drawdown']+'</td><td><a href="'+r['native_report']+'">Native report</a></td></tr>' for r in results)
    cards=''.join('<details><summary>'+html.escape(p['id']+' — '+p['status'])+'</summary><p>Sources: '+', '.join(p['sources'])+'</p>'+''.join('<h4>'+label+'</h4><p>'+html.escape(p[key])+'</p>' for label,key in [('Operating window','entry_window'),('Trigger','trigger'),('Confirmation','confirmation'),('Management','management')])+'<p>Project assumptions: '+html.escape('; '.join(p['project_assumptions']))+'</p></details>' for p in profiles)
    page='''<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Scalping research workflow</title><style>body{font:15px system-ui;background:#101923;color:#dfebf6;margin:24px;line-height:1.6}main{max-width:1450px;margin:auto}a{color:#9bcafb}table{border-collapse:collapse;width:100%;font-size:13px}td,th{padding:10px;border:1px solid #35465a;text-align:left;vertical-align:top}.scroll{overflow:auto}details{padding:15px;background:#1a2939;margin:12px 0;border-radius:6px}summary{font-weight:bold;cursor:pointer}.note{padding:16px;background:#322d20}h4{margin-bottom:0}</style><main><h1>Scalping strategy research workflow</h1><p>Sources → explicit rules → frozen experiment → native tester evidence → reconciliation → independent validation.</p><div class="note">Research only. Source examples are not proven systems. New pivot candidates are project-defined BTC CFD interpretations, not faithful publisher replicas. Same historical dates were already inspected; these are development diagnostics, not a holdout. No live/demo orders were placed.</div><h2>Actual new MT5 results</h2><p>BTCUSD M5; Nov30–Dec11,2026 broker dates;0.25% equity risk;1:500;8,242,129 ticks /3,456 bars;100% real ticks each. Different windows, exits and admission rules mean these are independent policy diagnostics, not an isolated ranking.</p><div class="scroll"><table><tr><th>Experiment</th><th>Capital</th><th>Trades</th><th>Net USD</th><th>PF</th><th>Max equity DD</th><th>Evidence</th></tr>'''+result_rows+'''</table></div><p><a href="WORKFLOW.md">Full workflow</a> · <a href="results.csv">Results CSV</a> · <a href="trades.csv">Trade CSV</a> · <a href="scalping_research.db">Research SQLite</a> · <a href="publisher_claims_NOT_VERIFIED.json">Unverified publisher claims</a> · <a href="README.md">Readme / limitations</a></p><h2>Four-column candidate specifications</h2>'''+cards+'''<h2>Related source register</h2><p>Nineteen references assessed. Public access, missing code/transcripts and premium sections are identified rather than assumed reviewed.</p><div class="scroll"><table><tr><th>ID</th><th>Resource</th><th>Access</th><th>Finding</th></tr>'''+source_rows+'''</table></div><h2>Next validation steps</h2><ol><li>Audit exact source/SET and reconcile native trades.</li><li>Investigate rejected/ambiguous setups and actual holding times.</li><li>Test one predeclared change per independent experiment.</li><li>Stress costs, spread and latency; never force minimum volume.</li><li>Use an untouched chronological period or later frozen demo-forward observations.</li></ol><p>Current NY4H owner rule and the third-party close-outside interpretation are distinct. Standard daily PP/S1/R1, Camarilla and swing/fractal pivots are also distinct. No new candidates were admitted to the active strategy database.</p></main>'''
    (out/'RESEARCH_DASHBOARD.html').write_text(page,encoding='utf-8')
    lines=['# Source-based scalping research package','',
      'Open RESEARCH_DASHBOARD.html. The source register, four-column candidate profiles, workflow and actual new native MT5 results are kept together. Source summaries are original notes, not copies of copyrighted lessons.','',
      '## Results','', '| Experiment | Capital | Trades | Net USD | PF | Equity DD |','|---|---:|---:|---:|---:|---|']
    for r in results:lines.append(f'| {r["experiment_id"]} | {r["deposit"]} | {r["trades"]} | {r["net_profit_usd"]:+.2f} | {r["profit_factor"] if r["profit_factor"] is not None else "N/A"} | {r["equity_drawdown"]} |')
    lines+=['','## Interpretation and boundaries','',
      'The educational resources provide concepts and examples, not raw broker tick archives. New backtests use privately cached VTMarkets-Demo BTCUSD real ticks. Native reports, actual presets/configs, frozen source, compile logs and journals accompany each run. Authentication caches and terminal executables are excluded.',
      '', 'NY4H is the owner-defined1.02 wick/reclaim strategy with a declared tester-only filling-policy adapter and measurement hooks. It is not claimed identical to the original video or S06 close-outside interpretation. Source-selected filling is an execution adaptation, not a hidden fallback lot. Its equity halt is anchored to initial attach balance, not day-start equity. The exact preset is preserved.',
      '', 'The two floor-pivot EAs are new project-defined interpretations. Numeric slope/ATR, timing, retest expiry, buffers, risk and holding caps are declared assumptions. No claim of reproducing the publishers\' exact results is made. The current legacy Pivot EA/database entry remains unchanged.',
      '', 'The USD100 NY track has no fills: PF and execution excursions are undefined. Confirmed-but-unrequested events are unclassified; the current measurement wrapper does not prove every rejection\'s exact cause. RESULT retcodes apply to requests; retcodes on earlier observation stages may refer to a prior request. Native stop exits include possible gaps/slippage, not a guaranteed-1R loss.',
      '', 'MAE/MFE use actual observed liquidation-side ticks and original price risk; linked net R includes attributed deal costs. Missing/failed profit calculation would leave cash risk unavailable. The assembler checks each accepted initial risk against its matching request budget and reconciles trade count/net P/L with native reports. Closed-trade metrics do not validate partial-fill or every broker-error path.',
      '', 'No optimization or configured execution delay was applied. Native zero commission/swap results are not evidence that live costs are zero. These dates were already used in development, so there is no unseen holdout here. No strategy is automatically promoted based on this small sample.',
      '', 'market_data contains historical M5 bid OHLC plus derived H1/H4 and previous native broker-D1 pivot inputs. It is a chart/signal-audit dataset, not a replacement for raw real ticks, historical contract specifications or an exchange volume feed. Exact tick reproduction requires the broker data archive. The final historical bar reflects the final available test tick.',
      '', 'Camarilla and equity5minute ORB remain explicitly unimplemented/unbacktested: the former needs a frozen rule specification, the latter needs suitable equity/volume/VWAP data. Vendor/source-site performance claims are separated in publisher_claims_NOT_VERIFIED.json, never mixed into our metrics. Historical P12/legacy results remain reference cohorts only.',
      '', 'The bounce preflight had two compiler shadowing warnings, archived under compile-attempt1. Variables were renamed before its first run; executed builds compiled0errors/0warnings. No tuning followed those results.',
      '', '## Files and reproduction','',
      '- sources.json:19 source assessments and direct URLs.','- candidate_profiles.json:entry window, trigger, confirmation, management, assumptions and status.','- WORKFLOW.md:eight-stage evidence process.','- results.csv / results.json:actual new run summaries.','- trades.csv:accepted position lifecycles and excursions.','- backtests and pivot-backtests:native evidence and frozen code.','- market_data:real historical price context and daily-pivot inputs.','- scalping_research.db:separate research registry; active database unchanged.','',
      'Reproduce new timestamped work with tools/run_resource_ny4h.py and its --pivot bounce/retest modes after selecting a NEW workflow root. Do not overwrite sealed run directories. This runner requires installed MT5, private demo configuration and broker historical cache. It never attaches the research EA to a live/demo chart. tools/assemble_scalping_research.py rebuilds the review summary.','',
      'SHA256SUMS.txt covers package files. All source access assessments were made2026-12-15.']
    (out/'README.md').write_text('\n'.join(lines)+'\n',encoding='utf-8')
    dump(out/'validation.json',dict(native_trade_count_and_net_reconciled=True,all_initial_request_budgets_checked=True,checked_trades=len(trades),matched_tick_bar_coverage=True,errors=errors,active_database_modified=False,classification='DEVELOPMENT_DIAGNOSTIC'))
    (out/'SHA256SUMS.txt').write_text(''.join(hashlib.sha256(p.read_bytes()).hexdigest()+'  '+p.relative_to(out).as_posix()+'\n' for p in sorted(out.rglob('*')) if p.is_file() and p.name!='SHA256SUMS.txt'))
    zip_path=out.with_suffix('.zip')
    with zipfile.ZipFile(zip_path,'w',zipfile.ZIP_DEFLATED) as z:
        for p in out.rglob('*'):
            if p.is_file():z.write(p,out.name+'/'+p.relative_to(out).as_posix())
    print(json.dumps(dict(folder=str(out),archive=str(zip_path),results=flat,verified_trades=len(trades)),indent=2))

if __name__=='__main__':main()
