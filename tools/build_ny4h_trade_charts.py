"""Build an offline Plotly candlestick viewer from native MT5 candles and trade fills."""
import csv,json,hashlib
from datetime import datetime,timedelta
from pathlib import Path
from plotly.offline import get_plotlyjs

ROOT=Path(__file__).resolve().parents[1]
def main():
    out=Path((ROOT/'backtests/NY4H_TRADE_CHARTS_LATEST.txt').read_text())
    run=Path((ROOT/'backtests/EXP-NY4H-P12-FILL-01_LATEST.txt').read_text())
    with (out/'NY4H_chart_M5.csv').open(newline='',encoding='utf-8-sig') as f:bars=list(csv.DictReader(f))
    candles=[]
    for b in bars:
        t=datetime.strptime(b['server_time'],'%Y.%m.%d %H:%M:%S')-timedelta(hours=7)
        candles.append(dict(t=t.isoformat(),o=float(b['open']),h=float(b['high']),l=float(b['low']),c=float(b['close'])))
    assert len(candles)==3456 and len({b['t'] for b in candles})==3456
    assert all(b['l']<=min(b['o'],b['c'])<=max(b['o'],b['c'])<=b['h'] for b in candles)
    trades=[]
    for arm in ['A_control','B_regime','C_buffer','D_combined']:
        records=json.loads((run/arm/'trades.json').read_text())['records']
        setups={s['signal_id']:s for s in json.loads((run/arm/'setup-audit.json').read_text())['records']}
        for row in records:
            tr=dict(row)
            tr['entry']=datetime.strptime(row['entry_ny'],'%Y.%m.%d %H:%M:%S').isoformat()
            tr['exit']=datetime.strptime(row['exit_ny'],'%Y.%m.%d %H:%M:%S').isoformat()
            tr['range_high']=float(setups[row['signal_id']]['range_high']);tr['range_low']=float(setups[row['signal_id']]['range_low'])
            assert any(b['t']<=tr['entry']<=(datetime.fromisoformat(b['t'])+timedelta(minutes=5)).isoformat() for b in candles)
            trades.append(tr)
    assert len(trades)==52
    payload=json.dumps(dict(candles=candles,trades=trades),separators=(',',':')).replace('</',r'<\/')
    html=TEMPLATE.replace('__PLOTLY__',get_plotlyjs()).replace('__DATA__',payload)
    (out/'NY4H_Trade_Entries.html').write_text(html,encoding='utf-8')
    (out/'chart-data.json').write_text(json.dumps(dict(symbol='BTCUSD',timeframe='M5',timezone='New York UTC-5 (winter)',broker_shift_hours=-7,price_basis='MT5 bid OHLC; fill markers use actual bid/ask execution prices',candles=candles,trades=trades),indent=2)+'\n',encoding='utf-8')
    (out/'README.md').write_text('# NY4H trade-entry candlestick viewer\n\nOpen `NY4H_Trade_Entries.html` in a browser. It works offline. Choose an arm, then a trade; use the full-day button for context. All52 actual filled trades and3,456 native M5 bid candles are included. Execution markers use actual fill prices, so buys may sit above bid candles by the spread. New York timestamps are winter UTC−5, derived from broker time−7 hours. Range lines show the completed00:00–04:00 NY range. SL/TP lines are the original fixed levels, not simulated changes.\n\nThe candle exporter is a separate, non-trading tester EA. It does not rerun any strategy or change earlier results. Native exporter report and journals are retained. Last bar is the final bar available at the test-end tick. The viewer is a visual aid; original execution reports remain authoritative.\n\nRebuild after exporting candles: `python tools/build_ny4h_trade_charts.py`.\n',encoding='utf-8')
    preview(out,candles,next(t for t in trades if t['arm']=='D_combined'))
    (out/'SHA256SUMS.txt').write_text(''.join(hashlib.sha256(p.read_bytes()).hexdigest()+'  '+p.name+'\n' for p in sorted(out.iterdir()) if p.is_file() and p.name!='SHA256SUMS.txt'))
    print(out/'NY4H_Trade_Entries.html')

def preview(out,candles,t):
    import plotly.graph_objects as go
    start=datetime.fromisoformat(t['entry'])-timedelta(minutes=90)
    end=datetime.fromisoformat(t['exit'])+timedelta(minutes=90)
    b=[r for r in candles if start.isoformat()<=r['t']<=end.isoformat()]
    f=go.Figure(go.Candlestick(x=[r['t'] for r in b],open=[r['o'] for r in b],high=[r['h'] for r in b],low=[r['l'] for r in b],close=[r['c'] for r in b],name='BTCUSD bid M5',increasing_line_color='#169a75',decreasing_line_color='#d85a69'))
    buy=int(t['direction'])>0
    for x,y,label,symbol,color,pos in [(t['entry'],float(t['entry_price']),'BUY' if buy else 'SELL','triangle-up' if buy else 'triangle-down','#d39709','top center'),(t['exit'],float(t['exit_price']),'EXIT','x','#334e7d','bottom right')]:
        f.add_trace(go.Scatter(x=[x],y=[y],mode='markers+text',text=[label],textposition=pos,marker=dict(symbol=symbol,size=17,color=color),name=label))
    low=min(min(r['l'] for r in b),float(t['initial_sl']),float(t['initial_tp']));high=max(max(r['h'] for r in b),float(t['initial_sl']),float(t['initial_tp']));pad=(high-low)*.12
    for y,text,color,dash in [(float(t['initial_sl']),'SL','#cb4557','solid'),(float(t['initial_tp']),'TP 2R','#159876','solid'),(t['range_high'],'NY range high','#5883b8','dot'),(t['range_low'],'NY range low','#5883b8','dot')]:
        if low-pad<=y<=high+pad:f.add_hline(y=y,line_color=color,line_dash=dash,annotation_text=f'{text} {y:.2f}',annotation_position='right')
    f.update_layout(template='plotly_white',title=dict(text=f"NY4H · Both P1/P2 · First trade · {t['entry_ny'][:10]}<br><sup>Actual entry {float(t['entry_price']):,.2f} → exit {float(t['exit_price']):,.2f} · Net ${float(t['net_profit']):+.2f} · {t['exit_reason']}</sup>",font_size=23),width=1400,height=760,xaxis=dict(title='New York time (UTC−5) · M5 bid candles',rangeslider_visible=False),yaxis=dict(title='BTCUSD',range=[low-pad,high+pad]),legend=dict(orientation='h',y=1.03),margin=dict(l=85,r=170,t=125,b=80))
    f.write_image(out/'First_Combined_Trade.png',scale=1.5)
    f.write_image(out/'First_Combined_Trade.svg')

TEMPLATE=r'''<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>NY4H · Trade entries</title>
<style>body{font:15px system-ui;margin:0;background:#101724;color:#e4edf9}main{max-width:1500px;margin:auto;padding:24px}h1{font-size:25px;margin:0 0 8px}.muted{color:#aab9cc;font-size:13px}nav{display:flex;gap:12px;flex-wrap:wrap;margin:20px 0}select,button{font:inherit;background:#202e43;color:#e4edf9;border:1px solid #475972;border-radius:6px;padding:9px;max-width:100%}button{cursor:pointer}#stats{padding:12px 0;line-height:1.8}#chart{height:68vh;min-height:460px}table{border-collapse:collapse;width:100%;margin-top:25px}td,th{text-align:left;padding:9px;border-bottom:1px solid #29384d}tr[data-i]{cursor:pointer}tr[data-i]:hover,tr.selected{background:#26364b}.profit{color:#4bd7a0}.loss{color:#ff8289}a{color:#93c5ff}small{line-height:1.6}</style>
<script>__PLOTLY__</script></head><body><main><h1>NY4H · Trade-entry candlesticks</h1><div class="muted">BTCUSD · M5 · November 30–December 11, 2026 · $10,000 experiment · Actual backtest fills</div>
<nav><label>Arm <select id="arm"><option value="D_combined">Both: H1 + buffered stop</option><option value="A_control">Control</option><option value="B_regime">H1 regime only</option><option value="C_buffer">Buffered stop only</option></select></label><label>Trade <select id="trade"></select></label><button id="prev">← Previous</button><button id="next">Next →</button><button id="context">Show full NY day</button></nav>
<div id="stats"></div><div id="chart"></div><p class="muted">▲ Buy entry · ▼ Sell entry · ✕ Exit · Red: original SL · Green: original 2R TP · Dashed blue: 00:00–04:00 NY range. All times: New York (UTC−5). Candles use bid prices; actual buy fills include the ask/spread.</p>
<p class="muted">Drag to zoom, double-click to reset, or use the toolbar. Select a table row to inspect that trade. The $100 diagnostic had no filled trades.</p><table><thead><tr><th>Trade</th><th>NY entry</th><th>Side</th><th>Entry</th><th>Exit reason</th><th>Net USD</th></tr></thead><tbody id="rows"></tbody></table><p><small class="muted">Historical visual evidence only. All four arms lost money. This view does not change the original results.</small></p></main>
<script>
const DATA=__DATA__, arm=document.getElementById('arm'), sel=document.getElementById('trade');let active=[],fullDay=false;
const names={A_control:'Control',B_regime:'H1 regime only',C_buffer:'Buffer only',D_combined:'Both: H1 + buffer'};
const money=n=>(Number(n)>=0?'+':'−')+'$'+Math.abs(Number(n)).toFixed(2);
function resetArm(){active=DATA.trades.filter(t=>t.arm===arm.value);sel.innerHTML=active.map((t,i)=>`<option value="${i}">${i+1} · ${t.entry_ny.slice(5,16)} NY · ${Number(t.direction)>0?'BUY':'SELL'} · ${money(t.net_profit)}</option>`).join('');document.getElementById('rows').innerHTML=active.map((t,i)=>`<tr data-i="${i}"><td>${i+1} / ID ${t.trade_id}</td><td>${t.entry_ny}</td><td>${Number(t.direction)>0?'BUY':'SELL'}</td><td>${Number(t.entry_price).toFixed(2)}</td><td>${t.exit_reason.replaceAll('_',' ')}</td><td class="${Number(t.net_profit)>=0?'profit':'loss'}">${money(t.net_profit)}</td></tr>`).join('');document.querySelectorAll('tr[data-i]').forEach(el=>el.onclick=()=>{sel.value=el.dataset.i;render();document.getElementById('chart').scrollIntoView({behavior:'smooth',block:'center'})});render();}
function render(){const t=active[Number(sel.value)||0], buy=Number(t.direction)>0;const entry=new Date(t.entry+'Z').getTime(),exit=new Date(t.exit+'Z').getTime();let lo=entry-90*60000,hi=exit+90*60000;if(fullDay){lo=new Date(t.entry.slice(0,10)+'T00:00:00Z').getTime();hi=lo+24*3600000-1;}const bs=DATA.candles.filter(b=>{let d=new Date(b.t+'Z').getTime();return d>=lo&&d<=hi});const x=bs.map(b=>b.t),left=x[0],right=x[x.length-1];const traces=[{type:'candlestick',name:'BTCUSD bid M5',x,open:bs.map(b=>b.o),high:bs.map(b=>b.h),low:bs.map(b=>b.l),close:bs.map(b=>b.c),increasing:{line:{color:'#46c9a0'},fillcolor:'#20886b'},decreasing:{line:{color:'#f07c85'},fillcolor:'#ae414c'}},{type:'scatter',mode:'markers+text',name:buy?'BUY entry':'SELL entry',x:[t.entry],y:[Number(t.entry_price)],text:[buy?'BUY':'SELL'],textposition:buy?'bottom center':'top center',marker:{symbol:buy?'triangle-up':'triangle-down',size:17,color:'#f8d66c',line:{color:'#fff',width:1}},hovertemplate:'Actual entry %{x}<br>Price %{y:.2f}<extra></extra>'},{type:'scatter',mode:'markers+text',name:'Exit',x:[t.exit],y:[Number(t.exit_price)],text:['EXIT'],textposition:'top right',marker:{symbol:'x',size:13,color:'#d9e3ff'},hovertemplate:'Actual exit %{x}<br>Price %{y:.2f}<extra></extra>'}];
const shapes=[],annotations=[];for(const [level,color,title,dash] of [[Number(t.initial_sl),'#ff7587','SL','solid'],[Number(t.initial_tp),'#53d7a3','TP 2R','solid'],[t.range_high,'#83b5ff','NY range high','dot'],[t.range_low,'#83b5ff','NY range low','dot']]){shapes.push({type:'line',xref:'x',yref:'y',x0:left,x1:right,y0:level,y1:level,line:{color,width:1.3,dash}});annotations.push({xref:'paper',x:1,yref:'y',y:level,text:title+' '+level.toFixed(2),showarrow:false,xanchor:'left',font:{color,size:11},bgcolor:'#101724'});}shapes.push({type:'line',xref:'x',yref:'y',x0:t.entry,x1:t.exit,y0:Number(t.entry_price),y1:Number(t.exit_price),line:{color:'#e1be67',width:1,dash:'dash'}});
document.getElementById('stats').innerHTML=`<b>${names[t.arm]} · Trade ${Number(sel.value)+1}/${active.length} · ${buy?'BUY':'SELL'}</b> &nbsp; <span class="${Number(t.net_profit)>=0?'profit':'loss'}">${money(t.net_profit)} (${Number(t.net_r).toFixed(2)}R)</span><br><span class="muted">Entry ${t.entry_ny} NY @ ${Number(t.entry_price).toFixed(2)} · Exit ${t.exit_ny} NY @ ${Number(t.exit_price).toFixed(2)} · ${t.exit_reason.replaceAll('_',' ')} · ${t.volume} lots<br>Entry spread $${Number(t.entry_spread_price).toFixed(2)} · Initial stop risk $${Number(t.initial_risk_cash).toFixed(2)} · MAE ${Number(t.mae_r).toFixed(2)}R · MFE ${Number(t.mfe_r).toFixed(2)}R</span>`;
const pymin=Math.min(...bs.map(b=>b.l),Number(t.initial_sl),Number(t.initial_tp)),pymax=Math.max(...bs.map(b=>b.h),Number(t.initial_sl),Number(t.initial_tp)),pypad=(pymax-pymin)*0.1;
Plotly.react('chart',traces,{paper_bgcolor:'#101724',plot_bgcolor:'#101724',font:{color:'#c6d4e7'},margin:{l:75,r:175,t:20,b:70},xaxis:{title:{text:'New York time (UTC−5)'},rangeslider:{visible:false},gridcolor:'#263348',type:'date'},yaxis:{title:{text:'BTCUSD'},gridcolor:'#263348',fixedrange:false,range:[pymin-pypad,pymax+pypad]},shapes,annotations,legend:{orientation:'h',y:1.12},dragmode:'zoom',hovermode:'closest'},{responsive:true,displaylogo:false,scrollZoom:true});document.querySelectorAll('tr[data-i]').forEach(el=>el.classList.toggle('selected',el.dataset.i===sel.value));document.getElementById('context').textContent=fullDay?'Show trade context':'Show full NY day';}
arm.onchange=resetArm;sel.onchange=render;document.getElementById('prev').onclick=()=>{sel.value=Math.max(0,Number(sel.value)-1);render()};document.getElementById('next').onclick=()=>{sel.value=Math.min(active.length-1,Number(sel.value)+1);render()};document.getElementById('context').onclick=()=>{fullDay=!fullDay;render()};resetArm();
</script></body></html>'''

if __name__=='__main__':main()
