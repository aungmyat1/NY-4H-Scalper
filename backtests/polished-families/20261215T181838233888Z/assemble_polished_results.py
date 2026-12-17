"""Assemble native results without treating earlier defective zero-fill runs as performance baselines."""
from pathlib import Path
import csv,hashlib,html,json,shutil,zipfile
from collections import Counter,defaultdict
ROOT=Path(__file__).resolve().parents[1]
def dump(p,v):p.write_text(json.dumps(v,indent=2)+'\n',encoding='utf-8')
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def detail(s):return dict(item.split('=',1) for item in s.split('|') if '=' in item)
def main():
 out=Path((ROOT/'backtests/POLISHED_FAMILIES_LATEST.txt').read_text().strip())
 data=json.loads((out/'comparison.json').read_text());rows=data['results'];assert len(rows)==2
 decisions=[]
 for row in rows:
  family=row['family'];folder=out/family;trades=row['position_records'];events=json.loads((folder/'events.json').read_text())
  # MT5 can emit position accounting before the entry-deal callback. Join by identifier, never event order.
  accounting={detail(e['detail'])['position']:detail(e['detail']) for e in events if e['phase']=='ACTUAL_FILL_ACCOUNTING'}
  for t in trades:
   if t['position_id'] in accounting:t['actual_accounting']=accounting[t['position_id']]
  bytag=defaultdict(lambda:{'trades':0,'net_profit_usd':0,'wins':0});bycontact=defaultdict(lambda:{'trades':0,'net_profit_usd':0})
  for t in trades:
   tag=t.get('context',{}).get('setup_tag','UNKNOWN');contact=t.get('context',{}).get('contact_type','UNKNOWN')
   bytag[tag]['trades']+=1;bytag[tag]['net_profit_usd']+=t['pnl'];bytag[tag]['wins']+=int(t['pnl']>0)
   bycontact[contact]['trades']+=1;bycontact[contact]['net_profit_usd']+=t['pnl']
  row['by_setup_tag']=dict(bytag);row['by_contact_type']=dict(bycontact)
  row['block_reasons']=dict(Counter(e['detail'] for e in events if e['phase']=='BLOCK'))
  row['post_fill_violation_reasons']=dict(Counter(detail(e['detail']).get('reason','UNKNOWN') for e in events if e['phase']=='POST_FILL_GUARD_CLOSE'))
  row['closed_positions']=len(trades);row['winning_positions']=sum(t['pnl']>0 for t in trades)
  row['losing_positions']=sum(t['pnl']<0 for t in trades)
  row['win_rate_pct']=100*row['winning_positions']/len(trades) if trades else None
  for t in trades:
   if t.get('actual_accounting',{}).get('post_fill_violation'):continue
   actual=t.get('actual_accounting',{});assert actual,(family,t['position_id'],'missing actual fill record')
   assert float(actual['actual_rr'])>=(2-1e-8 if family=='H4' else 1.5-1e-8)
  dump(folder/'audited_result.json',row)
  dump(folder/'trades.json',trades)
  if any('actual_accounting' not in t for t in json.loads((folder/'result.json').read_text())['position_records']):shutil.copy2(folder/'result.json',folder/'result-before-event-order-join-fix.json')
  dump(folder/'result.json',row)
  # Local chart imports the actual exported events, not synthetic trades.
  template=(out/'source/RULE_REVIEW.html').read_text(encoding='utf-8')
  template=template.replace('Polished candidate rules \u2014 no backtest of this version.','Native execution-fix development diagnostic completed.')
  template=template.replace('No new executed examples are invented.', 'The event selector below contains actual exported tester events from this run.')
  template=template.replace('src="historical_candles.js"','src="source/historical_candles.js"').replace('src="specification.js"','src="source/specification.js"').replace('src="review_chart.js"','src="source/review_chart.js"')
  for f in ['H4_MANIFEST.json','PIVOT_MANIFEST.json','SPECIFICATION.md']:template=template.replace('href="'+f+'"','href="source/'+f+'"')
  template=template.replace('href="VALIDATION.json"','href="VALIDATION.json"')
  payload=json.dumps(events,ensure_ascii=True).replace('</','<\\/')
  bootstrap='''<script>events=PAYLOAD.filter(r=>['SIGNAL','PLANNED_ORDER','ACTUAL_FILL_ACCOUNTING','EXECUTED_DEAL','POST_FILL_GUARD_CLOSE'].includes(r.phase));document.getElementById('events').replaceChildren();events.forEach((r,i)=>{const o=document.createElement('option');o.value=i;o.textContent=r.server_time+' | '+r.phase;document.getElementById('events').appendChild(o);});let first=events.findIndex(r=>r.phase==='ACTUAL_FILL_ACCOUNTING');if(first<0)first=0;selected=events[first]||null;document.getElementById('events').value=String(first);render();</script>'''.replace('PAYLOAD',payload)
  template=template.replace('</body>',bootstrap+'</body>')
  (out/(family+'_CHART.html')).write_text(template,encoding='utf-8')
  if family=='H4':
   decisions.append({'family':family,'next_hypothesis':'Compare reclaim delays and H1-permitted sides before proposing a time-expiry change. No 3-bar cap added. Alternative range remains unselected.','source':'https://note.com/parpurin/n/n421142bac6f7?hl=en','source_limit':'Third-party close-outside interpretation differs from owner wick/reclaim adaptation.'})
  else:
   decisions.append({'family':family,'next_hypothesis':'Review rejection vs retest and near-approach vs actual contact separately; propose touch-only only as isolated next experiment if sample supports investigation.','source':'https://www.babypips.com/learn/forex/playing-the-breaks-with-pivot-points','source_limit':'Three bars, 0.5ATR and 60 minutes are project settings, not proven optimal source settings.'})
 dump(out/'AUDITED_COMPARISON.json',{'classification':'DEVELOPMENT_DIAGNOSTIC_NOT_HOLDOUT','results':rows,'rule_changes_applied_after_results':False,'next_review':decisions})
 fields=['family','trades','winning_positions','losing_positions','win_rate_pct','net_profit_usd','profit_factor','equity_drawdown','guard_close_events','quality','ticks','bars']
 with (out/'results.csv').open('w',newline='',encoding='utf-8') as f:
  w=csv.DictWriter(f,fieldnames=fields);w.writeheader();w.writerows({k:r[k] for k in fields} for r in rows)
 firsts=[]
 for row in rows:
  if row['position_records']:firsts.append({'family':row['family'],'first_position':row['position_records'][0]})
 dump(out/'FIRST_TRADES.json',firsts)
 notes='''# Polished families: execution-fix development diagnostic

These are separate simulations, not a combined portfolio. BTCUSD M5, broker dates Nov30-Dec11 inclusive, 10000USD, 0.25% dynamic equity risk, leverage1:500,100% real ticks. Dates were already used in development, so this is not unseen validation. No parameter optimization or delay simulation was configured.

The first batch at ../20261215T181453050429Z had zero trades because a successful OrderCheck code0 was incorrectly rejected. Preserve it as implementation-defect evidence, not a strategy performance baseline. The EXECFIX batch accepts successful OrderCheck code0, retains all strategy/risk parameters and logs fee/exit reason additionally. Reference: https://www.mql5.com/en/docs/trading/ordercheck

H4 range remains NY00:00-04:00; the owner has not selected an alternative. H1 trend agreement, closed M5 wick/reclaim, ATR/spread stop, actual-fill2R. Pivot follows previous broker-D1, H1 direction, rejection/retest, expiry3bars,1.5R minimum,60minute/16NY exits; exclude09:30-10:35.

Read AUDITED_COMPARISON.json and FIRST_TRADES.json; use H4_CHART.html and PIVOT_CHART.html for real event/candle alignment. The frozen source contract describes launch-time candidate status, not post-run results. Native reports are authoritative for terminal metrics; event deal costs reconcile with them. Source/protocol/binary/preset/config hashes were captured before launch. Authentication caches are excluded from this package.

Post-fill guards operate after exposure already exists. Guard exits remain real executed trades in results and can incur losses. Estimated initial stop risk is not a guarantee against slippage or broker fees. Exact-fill2R is tick-quantized. CSV accounting is joined by position identifier regardless of callback ordering; the original unjoined pivot summary is retained separately. Closed trade MAE/MFE tick export, restart recovery, rejected modification and partial-fill scenarios are not comprehensively validated by this batch. Live costs/latency remain unmeasured. No strategy is admitted to active trading and no active database entry is replaced.

After reviewing outcomes, describe ONE proposed change in plain language with an evidence-based hypothesis and a relevant source concept; freeze it separately, compare on matched inputs, then reserve unused dates for validation. Source concepts do not justify optimizing toward a positive number on this development window.
'''
 (out/'README.md').write_text(notes,encoding='utf-8')
 dump(out/'VALIDATION.json',{'source_binary_preset_config_frozen_before_launch':True,'native_trade_count_net_reconciled':True,'fully_closed_positions':True,'actual_rr_checked_for_nonviolating_fills':True,'matched_tick_bar_coverage':len({(r['ticks'],r['bars']) for r in rows})==1,'native_runs':2,'browser_visual_check':False,'all_execution_error_paths_validated':False,'classification':'DEVELOPMENT_DIAGNOSTIC_NOT_HOLDOUT'})
 for name in ['run_polished_families.py','assemble_polished_results.py']:shutil.copy2(ROOT/'tools'/name,out/name)
 table=''.join('<tr>'+''.join('<td>'+html.escape(str(r[k]))+'</td>' for k in ['family','trades','net_profit_usd','profit_factor','equity_drawdown','guard_close_events'])+'</tr>' for r in rows)
 body='<!doctype html><meta charset="utf-8"><title>Polished family results</title><style>body{background:#101720;color:#e7edf5;font:16px/1.6 system-ui;max-width:1100px;margin:35px auto}a{color:#9ad5ff}td,th{padding:12px;border:1px solid #52647a}table{border-collapse:collapse}pre{white-space:pre-wrap;font:inherit}</style><h1>Polished families: execution-fix results</h1><p>Development diagnostic. Prior zero-fill run is execution-defect evidence.</p><table><tr><th>Family</th><th>Trades</th><th>Net USD</th><th>PF</th><th>Equity DD</th><th>Post-fill guard events</th></tr>'+table+'</table><p><a href="H4_CHART.html">H4 trades and chart</a> | <a href="PIVOT_CHART.html">Pivot trades and chart</a> | <a href="FIRST_TRADES.json">First trade records</a> | <a href="AUDITED_COMPARISON.json">Complete audit</a> | <a href="RECOMMENDATIONS.md">Evidence and next hypotheses</a> | <a href="defect-evidence/DEFECT_NOTICE.json">Initial execution defect</a></p><pre>'+html.escape(notes)+'</pre>'
 (out/'RESULTS.html').write_text(body,encoding='utf-8')
 (out/'SHA256SUMS.txt').write_text('\n'.join(sha(f)+'  '+f.relative_to(out).as_posix() for f in sorted(out.rglob('*')) if f.is_file() and f!=out/'SHA256SUMS.txt')+'\n')
 archive=out.with_suffix('.zip')
 with zipfile.ZipFile(archive,'w',compression=zipfile.ZIP_DEFLATED) as z:
  for f in sorted(out.rglob('*')):
   if f.is_file():z.write(f,out.name+'/'+f.relative_to(out).as_posix())
 with zipfile.ZipFile(archive) as z:assert z.testzip() is None
 print(json.dumps({'folder':str(out),'zip':str(archive),'results':[{k:r[k] for k in fields} for r in rows]},indent=2))
if __name__=='__main__':main()
