"""Historical BUY/SELL illustrations of proposed NY4H rules, not execution results."""
from pathlib import Path
from datetime import datetime,timedelta,date
import json,hashlib
import plotly.graph_objects as go
from plotly.offline import get_plotlyjs

ROOT=Path(__file__).resolve().parents[1]
def main():
    out=ROOT/'review/current-strategies'
    data=json.loads((out/'viewer/data.json').read_text(encoding='utf-8'))
    source=ROOT/'audit-packages/ALL_STRATEGIES_20261215T132853Z/evidence/backtests/ny4h-p12-fill-01/20261215T053347422987Z/A_control/signals.json'
    quotes={r['ny_time'].replace('.','-').replace(' ','T'):r for r in json.loads(source.read_text())['records'] if r['phase']=='REQUEST'}
    days={}
    for b in data['candles']:days.setdefault(b['t'][:10],[]).append(b)
    samples={}
    for day,bars in days.items():
        if date.fromisoformat(day).weekday()>=5:continue
        ref=[b for b in bars if int(b['t'][11:13])<4]
        if len(ref)!=48:continue
        high=max(b['h'] for b in ref);low=min(b['l'] for b in ref);state=0;extreme=0;trigger=None
        for i,b in enumerate(bars[:-1]):
            if not 4<=int(b['t'][11:13])<16:continue
            upper=b['h']>high;lower=b['l']<low
            if upper and lower:state=0;continue
            if state==0:
                if upper:state=1;extreme=b['h'];trigger=b
                elif lower:state=-1;extreme=b['l'];trigger=b
            if state:
                extreme=max(extreme,b['h']) if state==1 else min(extreme,b['l'])
                if low<b['c']<high:
                    side='SELL' if state==1 else 'BUY';entry=bars[i+1]['t'];q=quotes.get(entry)
                    if side not in samples and q:
                        price=float(q['ask'] if side=='BUY' else q['bid']);sl=round(extreme+(.01 if side=='SELL' else -.01),2);risk=abs(price-sl);tp=round(price+(2*risk if side=='BUY' else -2*risk),2)
                        assert (sl<price<tp) if side=='BUY' else (tp<price<sl)
                        samples[side]=dict(side=side,date=day,entry=entry,entry_price=price,sl=sl,tp=tp,risk_price=risk,range_high=high,range_low=low,extreme=extreme,trigger=dict(trigger,event_price=trigger['h'] if side=='SELL' else trigger['l']),confirmation=b,buffer_price=.01,not_backtested=True)
                    state=0
        if len(samples)==2:break
    assert len(samples)==2
    figures={}
    for side,s in samples.items():
        figures[side]={};entry=datetime.fromisoformat(s['entry']);cutoff=s['date']+'T16:00:00'
        for tf,key,minutes,pre,post in [('M5','candles',5,120,120),('H1','h1',60,1440,720),('H4','h4',240,4320,1440)]:
            bars=[b for b in data[key] if entry-timedelta(minutes=pre)<=datetime.fromisoformat(b['t'])<=entry+timedelta(minutes=post)]
            mid=lambda t:(datetime.fromisoformat(t)+timedelta(minutes=minutes/2)).isoformat()
            f=go.Figure(go.Candlestick(x=[mid(b['t']) for b in bars],open=[b['o'] for b in bars],high=[b['h'] for b in bars],low=[b['l'] for b in bars],close=[b['c'] for b in bars],text=[b['t']+' NY' for b in bars],name='BTCUSD bid '+tf,increasing_line_color='#57c6aa',decreasing_line_color='#db7e8c'))
            for bar,label,symbol,color,pos in [(s['trigger'],'1 TRIGGER','diamond','#bb99ec','top left'),(s['confirmation'],'2 CONFIRM','circle','#72d6e9','bottom left')]:
                t=(datetime.fromisoformat(bar['t'])+timedelta(minutes=2,seconds=30)).isoformat()
                f.add_trace(go.Scatter(x=[t],y=[bar.get('event_price',bar['c'])],mode='markers+text',text=[label],textposition=pos,marker=dict(symbol=symbol,size=13,color=color),name=label))
            f.add_trace(go.Scatter(x=[s['entry']],y=[s['entry_price']],mode='markers+text',text=[side+' reference quote'],textposition='top right',marker=dict(symbol='triangle-up' if side=='BUY' else 'triangle-down',color='#f2cc73',size=15),name=side+' reference quote'))
            for value,label,color,dash in [(s['range_high'],'NY range high','#e2e4eb','solid'),(s['range_low'],'NY range low','#e2e4eb','solid'),(s['sl'],'Planned SL','#bca3d5','dash'),(s['tp'],'Planned TP 2R','#8fb9db','dash')]:
                start=s['date']+'T04:00:00' if label.startswith('NY') else s['entry']
                f.add_shape(type='line',x0=start,x1=cutoff,y0=value,y1=value,line=dict(color=color,width=1.3,dash=dash))
                f.add_annotation(x=cutoff,y=value,text=f'{label} {value:.2f}',showarrow=False,xanchor='left',font=dict(color=color,size=11))
            lo=min(min(b['l'] for b in bars),s['range_low'],s['sl'],s['tp']);hi=max(max(b['h'] for b in bars),s['range_high'],s['sl'],s['tp']);pad=(hi-lo)*.08
            f.update_layout(template='plotly_dark',paper_bgcolor='#15161e',plot_bgcolor='#15161e',height=650,title=f'BTCUSD / {tf} - {side} demonstration - {s["date"]}',xaxis=dict(title='New York time (UTC-5)',rangeslider_visible=False,range=[bars[0]['t'],(datetime.fromisoformat(bars[-1]['t'])+timedelta(minutes=minutes)).isoformat()]),yaxis=dict(title='BTCUSD bid',range=[lo-pad,hi+pad]),margin=dict(l=80,r=180,t=80,b=65),legend=dict(orientation='h',y=1.12))
            assert all(x['type']=='line' for x in f.to_plotly_json()['layout']['shapes'])
            figures[side][tf]=json.loads(f.to_json())
    payload=dict(samples=samples,figures=figures)
    html='''<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>NY4H BUY and SELL demonstrations</title><style>body{background:#15161e;color:#dce4f1;font:15px system-ui;margin:22px}button{background:#253248;color:#dce4f1;border:1px solid #53677f;padding:11px 28px;cursor:pointer}button.active{background:#3d5877;border-bottom:3px solid #8bc8fa}p{line-height:1.6}#rules{display:grid;grid-template-columns:repeat(4,1fr);gap:10px}.card{background:#202b3a;padding:12px;border:1px solid #3a4960;border-radius:4px}.muted{color:#a9b8cd;font-size:13px}@media(max-width:800px){#rules{grid-template-columns:1fr 1fr}}#chart{min-height:600px}</style><h2>NY4H - BUY and SELL on real historical candles</h2><p><b>Proposed-rule demonstration, not a new backtest.</b> No live feed, no colored zones and no claimed exit/P&amp;L. The entry is a recorded historical bid/ask quote; SL/TP are illustrative planned levels.</p><nav><button id="side-BUY" onclick="choose('BUY')">BUY sample</button><button id="side-SELL" onclick="choose('SELL')">SELL sample</button></nav><div id="chart"></div><nav><button id="tf-M5" onclick="tf('M5')">M5</button><button id="tf-H1" onclick="tf('H1')">H1</button><button id="tf-H4" onclick="tf('H4')">H4</button></nav><p id="numbers"></p><section id="rules"></section><p class="muted">Demonstration assumptions: strict interior confirmation (boundary equality excluded) and a positive one-tick buffer of0.01 beyond the tracked extreme, including the confirmation wick. These wick-trigger, inside-close and minimum-tick stop rules match current EA1.02. No replacement backtest has been run. The positive buffer demonstrates “beyond”; it is not an optimized or broker-sufficient setting. No lot sizing, spread/margin admission or order execution is simulated here.</p><p class="muted">Candles use saved BTCUSD CFD bid data. BUY entry uses the saved ask, SELL the saved bid. H1/H4 aggregate real M5 candles at broker boundaries; broker H4 is separate from the NY00:00-04:00 range. Full historical higher-timeframe candles include prices after entry and are displayed only as context. Trigger/confirmation markers identify the underlying M5 candles even on larger timeframes. Source: archived EXP-NY4H-P12-FILL-01 quotes and candle export; those old trades are not presented as replacement-strategy results.</p><script>__LIB__</script><script>const DATA=__DATA__;let side='BUY',frame='M5';function choose(s){side=s;show()}function tf(s){frame=s;show()}function show(){const s=DATA.samples[side],f=DATA.figures[side][frame];Plotly.react('chart',f.data,f.layout,{responsive:true,scrollZoom:true,displaylogo:false});for(const k of ['BUY','SELL'])document.getElementById('side-'+k).classList.toggle('active',k===side);for(const k of ['M5','H1','H4'])document.getElementById('tf-'+k).classList.toggle('active',k===frame);document.getElementById('numbers').textContent=side+' reference entry '+s.entry.replace('T',' ')+' NY @ '+s.entry_price.toFixed(2)+' | Planned SL '+s.sl.toFixed(2)+' | Planned TP '+s.tp.toFixed(2)+' | Price risk '+s.risk_price.toFixed(2);document.getElementById('rules').innerHTML='<div class="card"><b>1. Operating window</b><p>00:00-04:00 NY range complete.<br>Entries04:00-16:00; shown day is a weekday.</p></div><div class="card"><b>2. Trigger</b><p>'+s.trigger.t.replace('T',' ')+' M5 wick crosses '+(side==='BUY'?'below range low':'above range high')+' at '+s.trigger.event_price.toFixed(2)+'.</p></div><div class="card"><b>3. Confirmation</b><p>'+s.confirmation.t.replace('T',' ')+' M5 closes at '+s.confirmation.c.toFixed(2)+', strictly between '+s.range_low.toFixed(2)+' and '+s.range_high.toFixed(2)+'.</p></div><div class="card"><b>4. Management illustration</b><p>SL beyond extreme '+s.extreme.toFixed(2)+' by0.01.<br>TP=2x entry-to-stop distance.<br>16:00 NY cutoff policy.</p></div>';}show();</script>'''
    html=html.replace('__LIB__',get_plotlyjs()).replace('__DATA__',json.dumps(payload).replace('</',r'<\/'))
    target=out/'NY4H_BUY_SELL_DEMO.html';target.write_text(html,encoding='utf-8');(out/'NY4H_BUY_SELL_DEMO.json').write_text(json.dumps(payload,indent=2)+'\n')
    review=out/'NY4H_RULE_REVIEW.html';s=review.read_text(encoding='utf-8');link='<p><a href="NY4H_BUY_SELL_DEMO.html">Open BUY and SELL historical demonstrations - M5 / H1 / H4</a></p>'
    if link not in s:s=s.replace('<h1>Current strategy register</h1>','<h1>Current strategy register</h1>'+link)
    review.write_text(s,encoding='utf-8')
    print(target)
    for side,s in samples.items():print(side,s['entry'],s['entry_price'],s['sl'],s['tp'])

if __name__=='__main__':main()
