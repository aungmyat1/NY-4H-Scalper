"""Reconcile isolated P12 experiment artifacts and build a review summary."""
import csv,json,hashlib
from collections import Counter
from pathlib import Path
from run_ny4h_multiday import ROOT,analyze,dump,protected,checksums

def main():
    runs=[]
    for namespace in ['ny4h-p12-diag-02','ny4h-p12-fill-01']:
        root=ROOT/'backtests'/namespace;protocol=json.loads((root/'PROTOCOL.json').read_text());exp=protocol['experiment_id']
        out=Path((ROOT/'backtests'/f'{exp}_LATEST.txt').read_text());results=[]
        for arm in protocol['arms']:
            label=arm['arm'];folder=out/label;r=analyze(folder,exp,label)
            signals=json.loads((folder/'signals.json').read_text())['records'];trades=json.loads((folder/'trades.json').read_text())['records']
            byid={}
            for s in signals:byid.setdefault(s['signal_id'],[]).append(s)
            setup_audits=[]
            for sid,events in byid.items():
                final=events[-1];audit=next((s for s in events if s['phase']=='ENTRY_ATTEMPT'),events[0])
                reason={'FILLED':'none','BLOCK_REGIME':'h1_regime','BLOCK_SPREAD':'spread_cap','BLOCK_MARGIN':'margin','ORDER_REJECT':'order_reject'}.get(final['phase'],final['reason'])
                if final['phase']=='BLOCK_RISK':reason='min_lot_risk' if float(audit['min_lot_stop_loss_usd'])>float(audit['dynamic_risk_budget_usd']) else 'risk_rounding_or_calculation'
                setup_audits.append(dict(audit,rejection_reason=reason,final_phase=final['phase'],event_phases=[e['phase'] for e in events]))
            dump(folder/'setup-audit.json',dict(experiment_id=exp,records=setup_audits))
            requests={s['signal_id']:s for s in signals if s['phase']=='REQUEST'}
            point=float(r['broker_specs'][0]['point']);minvol=float(r['broker_specs'][0]['volume_min']);step=float(r['broker_specs'][0]['volume_step'])
            errors=list(r['validation_errors'])
            r.update(p1=arm['p1'],p2=arm['p2'],initial_deposit_usd=protocol['initial_balance'],classification=protocol['classification'])
            if float(r['broker_specs'][0]['initial_balance'])!=protocol['initial_balance']:errors.append('Initial deposit mismatch')
            if float(r['broker_specs'][0]['risk_pct'])!=.25:errors.append('Risk fraction mismatch')
            prep=json.loads((folder/'prepared.json').read_text())
            for key,name in [('source_sha256','NY4H_P12_ExecutionTelemetry.mq5'),('binary_sha256','NY4H_P12_ExecutionTelemetry.ex5')]:
                if hashlib.sha256((out/'source'/name).read_bytes()).hexdigest()!=prep[key]:errors.append('Prepared artifact hash mismatch')
            for t in trades:
                req=requests[t['signal_id']];direction=int(t['direction']);entry=float(t['entry_price']);sl=float(t['initial_sl']);exit=float(t['exit_price']);risk=float(t['initial_risk_price'])
                t.update(trade_id=t['position_id'],entry_slippage_pts=float(t['entry_slippage_price'])/point,
                   modeled_budget_at_request=float(req['dynamic_risk_budget_usd']),
                   actual_initial_risk_cash_over_request_budget=float(t['initial_risk_cash'])>float(req['dynamic_risk_budget_usd'])+1e-8,
                   target_distance_r_at_fill=abs(float(t['initial_tp'])-entry)/risk,
                   stop_fill_adverse_slippage_pts=((sl-exit)*direction)/point if t['exit_reason']=='STOP_LOSS' else None)
                volume=float(t['volume'])
                if volume<minvol-1e-8 or abs(volume/step-round(volume/step))>1e-6:errors.append('Invalid executed lot lattice')
                hour=int(t['entry_ny'][11:13])
                if not 4<=hour<16:errors.append('Entry outside NY04-16')
                if abs(t['target_distance_r_at_fill']-2)>point/risk+1e-6:errors.append('Target differs from 2R beyond rounding tolerance')
            with next(folder.glob('*_lifecycle.csv')).open(newline='',encoding='utf-8-sig') as f:life=list(csv.DictReader(f))
            first_by_day={}
            for row in life:first_by_day.setdefault(row['ny_time'][:10],row)
            r['daily_reset_snapshot_checks']={day:row['daily_fill_count']=='0' and row['daily_net_winner_halt']=='false' and row['daily_2pct_equity_halt']=='false' for day,row in first_by_day.items() if day>='2026.11.30'}
            if not all(r['daily_reset_snapshot_checks'].values()):errors.append('Daily snapshot reset failed')
            for t in trades:
                if float(t['net_profit'])>0 and any(other['entry_ny'][:10]==t['exit_ny'][:10] and other['entry_server']>t['exit_server'] for other in trades):errors.append('Entry after same-day net winner')
            r['rejection_reasons']=dict(Counter(s['rejection_reason'] for s in setup_audits))
            r['entry_adverse_slippage_pts']=[t['entry_slippage_pts'] for t in trades]
            r['stop_fill_adverse_slippage_pts']=[t['stop_fill_adverse_slippage_pts'] for t in trades if t['exit_reason']=='STOP_LOSS']
            r['fill_risk_over_request_budget_count']=sum(t['actual_initial_risk_cash_over_request_budget'] for t in trades)
            r['observed_min_lot_risk_range_usd']=[min(float(s['min_lot_stop_loss_usd']) for s in setup_audits if float(s['min_lot_stop_loss_usd'])>=0),max(float(s['min_lot_stop_loss_usd']) for s in setup_audits if float(s['min_lot_stop_loss_usd'])>=0)]
            r['validation_errors']=errors
            dump(folder/'trades.json',dict(experiment_id=exp,records=trades));dump(folder/'result.json',r);checksums(folder);results.append(r)
            if errors:raise RuntimeError(errors)
        if len({(r['ticks'],r['bars'],r['history_quality']) for r in results})!=1:raise RuntimeError('Arm coverage mismatch')
        settings=[]
        for arm in protocol['arms']:
            vals=dict(line.split('=',1) for line in (out/arm['arm']/'inputs.set').read_text().splitlines())
            for key in ['InpExperimentId','InpArmLabel','InpP12RegimeGate','InpP12BufferedStop']:vals.pop(key)
            settings.append(vals)
        if not all(s==settings[0] for s in settings):raise RuntimeError('Unmatched arm settings')
        lines=[f'# {exp} — matched multi-day P1/P2 test','',
          f'BTCUSD M5, broker dates November 30–December 11, 2026 inclusive; initial USD {protocol["initial_balance"]:,}; 0.25% of current equity. Ten weekdays and both weekend dates included. Same compiled binary in all arms. Prior December 11 artifacts remain unchanged.','',
          '| Arm | Setups | Fills | Net USD | PF | Equity DD | SL / TP / cutoff | Mean MAE / MFE (R) |',
          '|---|---:|---:|---:|---:|---|---|---|']
        for r in results:
            ex=r['exit_breakdown'];lines.append(f'| {r["arm"]} | {r["phases"].get("SETUP",0)} | {r["trades"]} | {r["net_profit_usd"]:+.2f} | {r["profit_factor"] if r["profit_factor"] is not None else "N/A"} | {r["equity_drawdown"]} | {ex.get("STOP_LOSS",0)} / {ex.get("TAKE_PROFIT_2R",0)} / {ex.get("NY_SESSION_CUTOFF",0)} | '+(f'{r["mean_mae_r"]:.3f} / {r["mean_mfe_r"]:.3f}' if r['trades'] else 'N/A')+' |')
        lines+=['','## Gate funnel','','| Arm | Native cap/position | Daily halt/session | H1 | Spread | Risk | Margin | Order reject |','|---|---:|---:|---:|---:|---:|---:|---:|']
        for r in results:
            ph=r['phases'];lines.append('| '+r['arm']+' | '+' | '.join(str(ph.get(k,0)) for k in ['BLOCK_NATIVE','BLOCK_SESSION_OR_HALT','BLOCK_REGIME','BLOCK_SPREAD','BLOCK_RISK','BLOCK_MARGIN','ORDER_REJECT'])+' |')
        lines+=['','## Daily lifecycle','','| NY date | Arm | M5 observations | Setups | Fills | Net USD | Winner halt | Equity halt |','|---|---|---:|---:|---:|---:|---|---|']
        for r in results:
            for d in r['days']:lines.append(f'| {d["ny_date"]} | {r["arm"]} | {d["m5_observations"]} | {d["setups"]} | {d["fills"]} | {d["net_profit"]:+.2f} | {d["net_winner_halt_observed"]} | {d["equity_halt_observed"]} |')
        lines+=['','## Interpretation and limits','',
          'These are development diagnostics, not a holdout or evidence of a durable edge. No P3 fast reclaim, structure-shift gate, P4 partials, breakeven or trailing changes were added. A lower spread/SL ratio from a wider stop is not proof of improved entries.',
          '', 'Native reports and linked-position CSVs agree on trade counts and net P/L. Signal budgets equal 0.25% of mark-to-market equity; size floors to the broker volume step, with minimum-volume overshoots rejected. Planned stop risk is not a guaranteed loss cap after gaps, fees or slippage. Zero-fill PF, expectancy and excursions are undefined.',
          '', 'Per-day entry halts reset at the first tick of each new NY date. The native three-fill counter resets through the original NY-date range synchronization. The 16:00 cutoff is executed on the first available tick at/after the scheduled entry-date cutoff. Lifecycle rows sample observed M5 bars; their reset/cutoff timestamps are observed timestamps, not invented ticks. The broker-date interval also supplies a partial November 29 NY warm-up evening and ends December 11 at17:00 NY; all twelve requested entry sessions are covered.',
          '', 'MAE is signed adverse liquidation-price movement (negative or zero), MFE is positive or zero, both divided by actual initial entry-to-stop price risk. Exit fills are included, so stop slippage can push MAE below −1R. Realized R uses linked-deal net P/L including attributed commission/swap/fees divided by modeled initial cash stop loss. Native PF uses native report accounting.',
          '', 'Raw broker filling flags are stored in specs.csv; actual request filling modes are observed only in filled runs. Entry and stop-fill slippage in points, per-direction P/L/win rate, streaks, daily observations and budget sequences are in result.json and trades.json. The zero-fill diagnostic does not establish execution quality. A strategy never entering may have gate telemetry only.',
          '', 'The December 11 10:25 long is audited by timestamp in each result.json. Its availability can change with earlier daily winners or the daily fill cap, so this batch does not force that counterfactual trade or infer regime-filter value from one signal.',
          '', 'Reproduce: `python tools/run_ny4h_multiday.py --checks-only`, then `python tools/run_ny4h_multiday.py`; analyze: `python tools/audit_ny4h_multiday.py`. New invocations use new isolated directories and do not overwrite the original baseline. No terminal account caches are exported and no live/demo orders are sent.']
        (out/'RESULTS.md').write_text('\n'.join(lines)+'\n',encoding='utf-8')
        dump(out/'comparison.json',dict(experiment_id=exp,results=results));dump(out/'baseline-integrity.json',dict(experiment_id=exp,protected_files=protected(root),unchanged=True,matched_arm_coverage=True,matched_inputs_except_p1_p2_identifiers=True))
        for name in ['run_ny4h_multiday.py','audit_ny4h_multiday.py']:shutil_source=ROOT/'tools'/name; (out/name).write_bytes(shutil_source.read_bytes())
        dump(out/'chart-manifest.json',dict(experiment_id=exp,charts=[dict(experiment_id=exp,file=p.relative_to(out).as_posix(),sha256=hashlib.sha256(p.read_bytes()).hexdigest()) for p in out.rglob('*.png')]))
        checksums(out);runs.append((exp,out,results,settings[0]))
    if runs[0][3]!=runs[1][3]:raise RuntimeError('Cross-capital EA settings differ')
    if len({(r['ticks'],r['bars'],r['history_quality']) for _,_,results,_ in runs for r in results})!=1:raise RuntimeError('Cross-capital coverage mismatch')
    print(json.dumps([dict(experiment_id=exp,output=str(out),arms=[{k:r[k] for k in ['arm','trades','net_profit_usd','profit_factor','exit_breakdown','mean_mae_r','mean_mfe_r','rejection_reasons','budgets_observed']} for r in results]) for exp,out,results,_ in runs],indent=2))

if __name__=='__main__':main()
