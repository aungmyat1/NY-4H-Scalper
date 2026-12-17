"""Four-strategy chart viewer: recorded fills, reconstructed entry stages, native context."""
import csv,json,re,hashlib,shutil
from collections import defaultdict
from datetime import datetime,timedelta
from decimal import Decimal,ROUND_HALF_UP
from pathlib import Path
from plotly.offline import get_plotlyjs

ROOT=Path(__file__).resolve().parents[1]
def read(p):return json.loads(p.read_text(encoding='utf-8-sig'))
def dt(s):return datetime.strptime(s,'%Y.%m.%d %H:%M:%S')
def ny(s):return (dt(s)-timedelta(hours=7)).isoformat()
def rounded(x):return float(Decimal(str(x)).quantize(Decimal('.01'),rounding=ROUND_HALF_UP))
def dump(p,v):p.write_text(json.dumps(v,indent=2)+'\n',encoding='utf-8')

def aggregate(bars,hours):
    grouped=defaultdict(list)
    for b in bars:
        server=datetime.fromisoformat(b['t'])+timedelta(hours=7)
        key=server.replace(hour=server.hour//hours*hours,minute=0,second=0)
        grouped[key].append(b)
    result=[]
    for key,bs in sorted(grouped.items()):
        assert len(bs)==hours*12
        result.append(dict(t=(key-timedelta(hours=7)).isoformat(),server=key.isoformat(),o=bs[0]['o'],h=max(b['h'] for b in bs),l=min(b['l'] for b in bs),c=bs[-1]['c'],source_m5_bars=len(bs)))
    return result

def legacy_trade(folder,strategy,group):
    j=(folder/'agent-journal.log').read_text(encoding='utf-8-sig')
    entry=re.search(r'(2026\.12\.11 \d\d:\d\d:\d\d)\s+market (buy|sell) ([\d.]+) BTCUSD sl: ([\d.]+) tp: ([\d.]+) \(([\d.]+) / ([\d.]+)\)',j)
    assert entry,folder
    deals=re.findall(r'(2026\.12\.11 \d\d:\d\d:\d\d)\s+deal #(\d+) (buy|sell) ([\d.]+) BTCUSD at ([\d.]+) done',j)
    # A single entry and exit were reported for each of these legacy runs.
    assert len(deals)==2,(folder,deals)
    a,z=deals;direction=1 if entry[2]=='buy' else -1
    result=read(folder/'result.json');risk=abs(float(a[4])-float(entry[4]))
    return dict(strategy=strategy,group=group,trade_id='legacy-'+a[1],entry=ny(a[0]),exit=ny(z[0]),entry_server=a[0],exit_server=z[0],entry_ny=ny(a[0]).replace('T',' '),exit_ny=ny(z[0]).replace('T',' '),direction=str(direction),entry_price=a[4],exit_price=z[4],initial_sl=entry[4],initial_tp=entry[5],volume=entry[3],entry_spread_price=float(entry[7])-float(entry[6]),initial_risk_cash=risk*float(entry[3]),net_profit=result['net_profit_usd'],net_r=result['net_profit_usd']/(risk*float(entry[3])),mae_r=None,mfe_r=None,exit_reason='STOP_LOSS' if 'stop loss triggered' in j else 'NY_SESSION_CUTOFF',provenance=folder.relative_to(ROOT).as_posix(),source_class='Legacy Dec11 USD 100 fixed 0.1 lot diagnostic; different capital/rules from P12')

def main():
    out=Path((ROOT/'backtests/STRATEGY_ENTRY_CHARTS_LATEST.txt').read_text())
    old=Path((ROOT/'backtests/NY4H_TRADE_CHARTS_LATEST.txt').read_text())
    run=Path((ROOT/'backtests/EXP-NY4H-P12-FILL-01_LATEST.txt').read_text())
    candles=read(old/'chart-data.json')['candles']
    with (out/'NY4H_chart_context.csv').open(newline='',encoding='utf-8-sig') as f:contexts=list(csv.DictReader(f))
    context={ny(r['bar_server']):r for r in contexts};index={b['t']:i for i,b in enumerate(candles)}
    d1={}
    for r in contexts:
        day=r['previous_d1_server'][:10].replace('.','-');h,l,c=(float(r[k]) for k in ['previous_d1_high','previous_d1_low','previous_d1_close'])
        pp=rounded((h+l+c)/3);d1[day]=dict(source_day=day,H=h,L=l,C=c,PP=pp,R1=rounded(2*pp-l),S1=rounded(2*pp-h),R2=rounded(pp+h-l),S2=rounded(pp-h+l))
    def pivots(broker_date):
        keys=[d for d in d1 if d<broker_date]
        assert keys,broker_date
        return d1[max(keys)]
    for b in candles:
        server=datetime.fromisoformat(b['t'])+timedelta(hours=7);b['server']=server.isoformat();b['pivot']=pivots(server.date().isoformat())
        r=context.get(b['t']);b['ema21']=float(r['ema21']) if r else None;b['ema55']=float(r['ema55']) if r else None;b['ema100']=float(r['ema100']) if r else None;b['rsi14']=float(r['rsi14']) if r else None
    h1=aggregate(candles,1);h4=aggregate(candles,4)
    h1_ema={ny(r['h1_bar_server']):float(r['h1_ema50']) for r in contexts}
    for b in h1:b['ema50']=h1_ema.get(b['t'])
    for tf in [h1,h4]:
        for b in tf:b['pivot']=pivots(b['server'][:10])
    assert len(candles)==3456 and len(h1)==288 and len(h4)==72
    groups=[];trades=[]
    for arm,label in [('D_combined','P12 Both: H1 + buffer'),('A_control','P12 Control'),('B_regime','P12 H1 only'),('C_buffer','P12 Buffer only')]:
        groups.append(dict(id=arm,strategy='NY4H',label=label,cohort='Nov30–Dec11 · USD 10,000 · risk 0.25% current equity'))
        setup={r['signal_id']:r for r in read(run/arm/'setup-audit.json')['records']}
        for row in read(run/arm/'trades.json')['records']:
            t=dict(row,strategy='NY4H',group=arm,entry=dt(row['entry_ny']).isoformat(),exit=dt(row['exit_ny']).isoformat(),range_high=float(setup[row['signal_id']]['range_high']),range_low=float(setup[row['signal_id']]['range_low']),source_class='P12 USD 10,000 current-equity sizing experiment',provenance=(run/arm).relative_to(ROOT).as_posix());trades.append(t)
    legacy=ROOT/'backtests/first-net-win/20261215T033538191188Z'
    for folder,strategy,gid,label in [('ny-4h-range-5m-reentry','NY4H','ny_legacy','Legacy Dec11: original NY4H'),('pivot-ema-rsi-scalper-v148','Pivot','pivot_legacy','Dec11: Pivot market variant'),('btc-scalp-bias-v300','BTC Bias','btc_legacy','Dec11: BTC Bias'),('tcg-backburner-btc-m5-research','BackBurner','bb_legacy','Dec11: BackBurner v1.01')]:
        groups.append(dict(id=gid,strategy=strategy,label=label,cohort='Dec11 only · USD 100 · fixed 0.1 lot diagnostic'))
        if strategy!='BackBurner':trades.append(legacy_trade(legacy/folder,strategy,gid))
    for t in trades:
        entry=datetime.fromisoformat(t['entry']);conf_time=entry.replace(minute=entry.minute//5*5,second=0)-timedelta(minutes=5)
        i=index[conf_time.isoformat()];bar=candles[i];r=context[bar['t']];buy=int(t['direction'])>0;t['key']=t['group']+'_'+str(t['trade_id']);t['pivot']=pivots((entry+timedelta(hours=7)).date().isoformat());t['context']={k:float(r[k]) for k in ['ema21','ema55','ema100','rsi14','atr14','h1_ema50','h1_ema50_previous','h1_ema50_shift4','h1_atr14','h1_atr14_shift4','h1_close','h1_rsi14']}
        t['evidence_note']='Fill/exit from original tester evidence. Trigger and confirmation candle identities reconstructed from saved source rules and closed M5 prices; indicators from a separate read-only native MT5 context export.'
        if t['strategy']=='NY4H':
            if 'range_high' not in t:
                ref=[b for b in candles if b['t'][:10]==t['entry'][:10] and 0<=int(b['t'][11:13])<4];assert len(ref)==48
                t['range_high']=max(b['h'] for b in ref);t['range_low']=min(b['l'] for b in ref)
            lo,hi=t['range_low'],t['range_high'];assert lo<=bar['c']<=hi
            j=i-1
            outside=lambda b:b['c']<lo if buy else b['c']>hi
            assert outside(candles[j]),(t['key'],'No prior outside candle')
            while j>0 and candles[j-1]['t'][:10]==bar['t'][:10] and int(candles[j-1]['t'][11:13])>=4 and outside(candles[j-1]):j-=1
            trigger=candles[j];assert int(trigger['t'][11:13])>=4
            t['trigger']=dict(bar=trigger['t'],known_at=(datetime.fromisoformat(trigger['t'])+timedelta(minutes=5)).isoformat(),price=trigger['c'],text=f"First M5 close {trigger['c']:.2f} {'below range low '+str(lo) if buy else 'above range high '+str(hi)}")
            t['confirmation']=dict(bar=bar['t'],known_at=(conf_time+timedelta(minutes=5)).isoformat(),price=bar['c'],text=f"Subsequent M5 close {bar['c']:.2f} back inside [{lo:.2f}, {hi:.2f}]. No extra structure-shift rule in this tested version.")
            t['gate']='Completed 00:00–04:00 NY range; P12 H1 gate enabled and passed' if t['group'] in ['D_combined','B_regime'] else 'Completed 00:00–04:00 NY range; no P12 H1 gate in this variant'
            if t['group'] in ['D_combined','B_regime']:
                c=t['context'];slope=(c['h1_ema50']-c['h1_ema50_shift4'])/c['h1_atr14'];ratio=c['h1_atr14']/c['h1_atr14_shift4']
                allowed=(abs(slope)<=.1 and ratio<=1.1) or (buy and c['h1_close']>c['h1_ema50'] and slope>.1) or (not buy and c['h1_close']<c['h1_ema50'] and slope<-.1)
                assert allowed,(t['key'],'H1 regime replay mismatch')
        elif t['strategy']=='Pivot':
            p=t['pivot'];tol=.5*float(r['atr14']);levels=[(name,p[name]) for name in ['S2','S1','PP','R1','R2']]
            assert any(abs(bar['c']-v)<=tol for _,v in levels)
            interacted=next((pair for pair in levels if any(abs(x-pair[1])<=tol for x in [bar['l'],bar['h'],bar['c']]) or bar['l']<=pair[1]<=bar['h']),('close',bar['c']))
            assert float(r['h1_close'])<float(r['h1_ema50']) and float(r['ema21'])<float(r['ema55'])<float(r['ema100']) and 30<=float(r['rsi14'])<=70
            assert bar['c']<bar['o'] and ((bar['h']-max(bar['o'],bar['c']))/(bar['h']-bar['l'])>=.25 or bar['c']<=interacted[1])
            t['trigger']=dict(bar=bar['t'],known_at=entry.isoformat(),price=bar['h'],level=interacted[1],text=f"M5 enters the tolerance zone near {interacted[0]} {interacted[1]:.2f}; close is within 0.5 ATR ({tol:.2f}) of a daily pivot. Exact wick contact is not required by this saved version.")
            t['confirmation']=dict(bar=bar['t'],known_at=entry.isoformat(),price=bar['c'],text=f"Same bearish M5 candle plus EMA21<55<100; RSI14={float(r['rsi14']):.2f} within the tested 30–70 band. Rejection wick ≥ 25% OR close below interacted level.")
            t['gate']='Closed H1 close below EMA50. These are the legacy rules; no new 09:30–10:35 block was applied.'
        else:
            prior=candles[i-20:i];assert len(prior)==20;level=max(b['h'] for b in prior) if not buy else min(b['l'] for b in prior)
            assert bar['h']>level and bar['c']<level and bar['c']<bar['o']
            t['liquidity_level']=level;t['trigger']=dict(bar=bar['t'],known_at=entry.isoformat(),price=bar['h'],text=f"M5 high {bar['h']:.2f} sweeps the preceding 20-bar high {level:.2f}.")
            t['confirmation']=dict(bar=bar['t'],known_at=entry.isoformat(),price=bar['c'],text=f"Same M5 closes bearish at {bar['c']:.2f}, below {level:.2f}. Tested version does not require a second follow-through candle.")
            c,e,prev=float(r['h1_close']),float(r['h1_ema50']),float(r['h1_ema50_previous']);bias='bullish' if c>e and e>=prev else 'bearish' if c<e and e<=prev else 'neutral';assert bias in ['bearish','neutral'];t['gate']=f"Reconstructed closed-H1 bias: {bias}. Legacy version admits neutral; SL was ATR-based and TP 2.5R."
        assert t['trigger']['known_at']<=t['confirmation']['known_at']<=t['entry']
    assert len(trades)==55
    bb_source=legacy/'tcg-backburner-btc-m5-research/agent-journal.log'
    bb_summary=re.search(r'BB_SUMMARY ([^\r\n]+)',bb_source.read_text(encoding='utf-8-sig'))
    assert bb_summary
    bb_counts={k:int(v) for k,v in re.findall(r'(\w+)=(\d+)',bb_summary[1])}
    assert bb_counts['h1_checks']==24 and all(bb_counts[k]==0 for k in ['contexts','arms','confirmations','requests'])
    no_trade=dict(strategy='BackBurner',group='bb_legacy',date='2026-12-11',contexts=0,triggers=0,confirmations=0,requests=0,source=bb_source.relative_to(ROOT).as_posix(),native_counts=bb_counts,text='Native BB_SUMMARY:24 H1 checks,0 contexts,0 arms,0 confirmations,0 requests. No entry candle exists to mark.')
    data=dict(candles=candles,h1=h1,h4=h4,groups=groups,trades=trades,no_trade=no_trade,pivot_basis='Previous completed native broker D1; broker UTC+2; standard floor PP,R1/R2,S1/S2; source PP rounded to2 decimals before deriving levels.',timeframe_basis='H1/H4 aggregate complete M5 bars at native broker boundaries. Broker H4 opens00/04/08/12/16/20, displayed in NY winter time; separate from NY00:00–04:00 reference.')
    template=(ROOT/'tools/templates/strategy_entry_viewer.html').read_text(encoding='utf-8');html=template.replace('__PLOTLY__',get_plotlyjs()).replace('__DATA__',json.dumps(data,separators=(',',':')).replace('</',r'<\/'))
    (out/'Strategy_Entry_Viewer.html').write_text(html,encoding='utf-8');dump(out/'chart-data.json',data)
    dump(out/'validation.json',dict(actual_filled_trades=55,ny4h=53,pivot=1,btc_bias=1,backburner=0,stages_reconstructed=55,m5=3456,h1=288,h4=72,all_aggregate_bars_complete=True,no_lookahead_pivot_source=all(b['pivot']['source_day']<b['server'][:10] for b in candles)))
    print(out/'Strategy_Entry_Viewer.html')

if __name__=='__main__':main()
