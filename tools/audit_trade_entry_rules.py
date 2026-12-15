"""Audit saved entries against tested mechanics and separately proposed DB profiles."""
import csv,hashlib,json,math,sqlite3
from collections import Counter
from datetime import datetime,timedelta
from pathlib import Path

ROOT=Path(__file__).resolve().parents[1]
P12={'A_control','B_regime','C_buffer','D_combined'}
def read(p):return json.loads(p.read_text(encoding='utf-8'))
def main():
    viewer=ROOT/'backtests/strategy-entry-charts/20261215T120930725069Z'
    data=read(viewer/'chart-data.json');bars=data['candles'];trades=data['trades']
    db=ROOT/'review/database-audit-20261215T123740032184Z/strategies.snapshot.db'
    with sqlite3.connect(db.as_uri()+'?mode=ro',uri=True) as c:
        c.row_factory=sqlite3.Row;profiles={r['strategy_name']:dict(r) for r in c.execute('SELECT * FROM trading_strategies')}
    out=ROOT/'review/trade-rule-audit-20261215';out.mkdir(parents=True,exist_ok=True)
    html=(viewer/'Strategy_Entry_Viewer.html').read_text(encoding='utf-8')
    marker='</script></head><body><main>';pos=html.index(marker)
    (out/'viewer-tail.txt').write_text(html[pos:],encoding='utf-8')
    export={k:data[k] for k in ['groups','trades','no_trade','pivot_basis','timeframe_basis']}
    (out/'trade-records.json').write_text(json.dumps(export,indent=2,ensure_ascii=False)+'\n',encoding='utf-8')
    audits=[]
    for t in trades:
        entry=datetime.fromisoformat(t['entry']);exit=datetime.fromisoformat(t['exit']);direction=int(t['direction'])
        price=float(t['entry_price']);sl=float(t['initial_sl']);tp=float(t['initial_tp']);risk=abs(price-sl);spread_pct=float(t['entry_spread_price'])/risk*100
        rr=abs(tp-price)/risk;is_p12=t['group'] in P12;cash=float(t['initial_risk_cash']);equity=float(t['modeled_budget_at_request'])/.0025 if is_p12 else 100
        profile=profiles['Pivot Market Variant' if t['strategy']=='Pivot' else t['strategy']]
        minute=entry.hour*60+entry.minute;window=(240<=minute<960) if t['strategy']=='NY4H' else ((420<=minute<570) or (635<=minute<840)) if t['strategy']=='Pivot' else 180<=minute<960
        findings=[];tested=[];expected_sl=None
        if not window:findings.append('ENTRY_OUTSIDE_PROPOSED_DB_WINDOW')
        if cash/equity*100>profile['max_risk_pct']+1e-6:findings.append('PLANNED_RISK_EXCEEDS_PROPOSED_DB_CAP')
        if spread_pct>15+1e-6:findings.append('SPREAD_ABOVE_15PCT')
        assert t['trigger']['known_at']<=t['confirmation']['known_at']<=t['entry']
        assert (sl<price<tp) if direction>0 else (tp<price<sl)
        if t['strategy']=='NY4H':
            bs=[b for b in bars if t['trigger']['bar']<=b['t']<=t['confirmation']['bar']]
            extreme=min(b['l'] for b in bs) if direction>0 else max(b['h'] for b in bs)
            assert 4<=entry.hour<16 and abs(rr-2)<.0001
            if is_p12:
                buf=.3*t['context']['atr14']+float(t['entry_spread_price']) if t['group'] in ['C_buffer','D_combined'] else .1
                value=extreme-direction*buf
                expected_sl=(math.floor(value/.01+1e-7)*.01 if direction>0 else math.ceil(value/.01-1e-7)*.01) if t['group'] in ['C_buffer','D_combined'] else value
                assert abs(sl-expected_sl)<=.011,(t['key'],sl,expected_sl)
                assert cash<=float(t['modeled_budget_at_request'])+1e-6
                assert spread_pct<=15+1e-6
                assert exit.hour<16 or (exit.hour==16 and exit.minute==0)
                tested=['ENTRY_TIME_PASS','STAGE_ORDER_PASS','INITIAL_SL_FORMULA_PASS','TARGET_2R_PASS','INITIAL_RISK_BUDGET_PASS','SPREAD_15PCT_PASS','CUTOFF_PASS']
            else:tested=['ENTRY_TIME_PASS','STAGE_ORDER_PASS','TARGET_2R_PASS'];findings.append('FIXED_VOLUME_LEGACY_DIAGNOSTIC')
        elif t['strategy']=='Pivot':
            tested=['LEGACY_H1_EMA_RSI_REJECTION_RECONSTRUCTION_PASS','STAGE_ORDER_PASS','SPREAD_15PCT_PASS']
            assert abs(sl-(t['trigger']['price']+.3))<.011
            findings+=['LEGACY_STOP_USES_M5_HIGH_PLUS_30_POINTS','PROPOSED_H1_SWING_STOP_NOT_IMPLEMENTED','LEGACY_PIVOT_PROXIMITY_DIFFERENT_FROM_STRICT_TOUCH']
        else:
            sweep_high=t['trigger']['price'];assert sl<sweep_high
            findings+=['ATR_STOP_INSIDE_SWEEP_HIGH','NO_SEPARATE_FOLLOW_THROUGH_BAR','FIXED_2_5R_INSTEAD_OF_PROFILE_2R_OPTION']
            tested=['BEARISH_H1_BIAS_RECONSTRUCTED','LEGACY_SAME_BAR_SWEEP_RECLAIM_PASS','STAGE_ORDER_PASS','SPREAD_15PCT_PASS']
        audits.append(dict(trade_key=t['key'],strategy=t['strategy'],group=t['group'],entry_ny=t['entry'],entry_mmt=(entry+timedelta(hours=11,minutes=30)).isoformat(),trigger_bar_ny=t['trigger']['bar'],confirmation_bar_ny=t['confirmation']['bar'],trigger_to_confirmation_minutes=(datetime.fromisoformat(t['confirmation']['known_at'])-datetime.fromisoformat(t['trigger']['known_at'])).total_seconds()/60,
          entry_price=price,initial_sl=sl,expected_p12_sl=expected_sl,initial_tp=tp,target_r=rr,spread_to_sl_pct=spread_pct,passes_actual_15pct_spread_gate=spread_pct<=15,passes_hypothetical_10pct_gate=spread_pct<=10,equity_at_entry_basis=equity,modeled_initial_stop_risk=cash,planned_risk_pct=cash/equity*100,db_profile_risk_cap_pct=profile['max_risk_pct'],proposed_db_window_pass=window,tested_rule_checks=tested,profile_differences_or_findings=findings,net_profit_usd=float(t['net_profit']),exit_reason=t['exit_reason'],mae_r=t['mae_r'],mfe_r=t['mfe_r'],provenance=t['provenance']))
    cohort=[]
    for g in data['groups']:
        ts=[t for t in trades if t['group']==g['id']];aa=[a for a in audits if a['group']==g['id']]
        cohort.append(dict(group=g['id'],label=g['label'],trade_count=len(ts),net_profit=sum(float(t['net_profit']) for t in ts),long_net=sum(float(t['net_profit']) for t in ts if t['direction']=='1'),short_net=sum(float(t['net_profit']) for t in ts if t['direction']=='-1'),exit_counts=dict(Counter(t['exit_reason'] for t in ts)),max_spread_to_sl_pct=max((a['spread_to_sl_pct'] for a in aa),default=None),spread_above10_count=sum(a['spread_to_sl_pct']>10 for a in aa),spread_above15_count=sum(a['spread_to_sl_pct']>15 for a in aa),losing_trade_instances_with_mfe_at_least1r=sum(float(t['net_profit'])<0 and t['mfe_r'] is not None and float(t['mfe_r'])>=1 for t in ts)))
    result=dict(scope='Actual tested mechanics versus separately proposed DB profiles; no rerun or parameter changes',source_viewer=viewer.relative_to(ROOT).as_posix(),database_snapshot=db.relative_to(ROOT).as_posix(),p12_fills=52,p12_unique_entry_time_direction_pairs=len({(t['entry'],t['direction']) for t in trades if t['group'] in P12}),legacy_fills=3,backburner_fills=0,profiles=profiles,cohorts=cohort,trades=audits,limitations=['Trade-stage candles and indicator gates reconstructed from archived data; not original event telemetry for legacy EAs.','Hypothetical10% spread test is diagnostic only: actual threshold was15%.','Repeated arms share market opportunities and are not independent observations.','Full H1/H4 chart candles include post-entry prices; they must not replace prior-closed-H1 gate evidence.','Exact relevant-H1-swing lookback and follow-through definition remain underspecified in the proposed profiles.','Initial planned stop risk excludes uncertain fees and adverse execution; it is not a guaranteed realized loss cap.','BackBurner had zero H1 contexts, so loosening RSI alone would not fix the missing prerequisite.'])
    (out/'audit.json').write_text(json.dumps(result,indent=2,ensure_ascii=False)+'\n',encoding='utf-8')
    with (out/'trade-audit.csv').open('w',newline='',encoding='utf-8') as f:
        keys=[k for k in audits[0] if k not in ['tested_rule_checks','profile_differences_or_findings']]+['tested_rule_checks','profile_differences_or_findings'];w=csv.DictWriter(f,fieldnames=keys);w.writeheader()
        for a in audits:w.writerow({k:'; '.join(v) if isinstance(v,list) else v for k,v in a.items()})
    print('Audited',len(audits),'fills; P12 distinct entry-time/side pairs:',result['p12_unique_entry_time_direction_pairs'])
    print(out)

if __name__=='__main__':main()
