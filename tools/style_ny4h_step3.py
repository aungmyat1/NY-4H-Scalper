"""Apply a line-only STEP3 presentation to the historical rule demonstration."""
from pathlib import Path
import hashlib
ROOT=Path(__file__).resolve().parents[1]
PATCH=r'''
// STEP3: show the setup as known at entry; future candles are optional.
const stepMinutes=frame==='M5'?5:frame==='H1'?60:240;
const et=new Date(s.entry+'Z').getTime(),toISO=n=>new Date(n).toISOString().slice(0,19);
const pre=frame==='M5'?180:frame==='H1'?1440:4320,post=frame==='M5'?90:frame==='H1'?720:2160;
const start=toISO(et-pre*60000),end=toISO(et+post*60000),bracket=toISO(et+post*.92*60000),cap=post*.04*60000;
if(!document.getElementById('future').checked){
 const c=f.data[0],indices=c.x.map((x,i)=>[new Date(x+'Z').getTime()+stepMinutes*30000,i]).filter(v=>v[0]<=et).map(v=>v[1]);
 for(const k of ['x','open','high','low','close','text'])if(Array.isArray(c[k]))c[k]=indices.map(i=>c[k][i]);
}
f.layout.xaxis.range=[start,end];f.layout.title={text:'STEP 3 · BTCUSD · '+frame+' · '+side+' sample',font:{size:24,color:'#f0f1f4'}};
f.layout.showlegend=false;f.layout.margin={l:65,r:180,t:65,b:55};f.layout.plot_bgcolor='#080d13';f.layout.paper_bgcolor='#080d13';
f.layout.xaxis.showgrid=false;f.layout.yaxis.showgrid=false;
f.layout.shapes=[];f.layout.annotations=[];
const line=(x0,x1,y0,y1,color,width=1.3,dash='solid')=>f.layout.shapes.push({type:'line',xref:'x',yref:'y',x0,x1,y0,y1,line:{color,width,dash}});
for(const [price,label] of [[s.range_high,'Range high'],[s.range_low,'Range low']]){
 line(start,end,price,price,'#f1f2f5',1.7);
 f.layout.annotations.push({x:end,y:price,text:label+' '+price.toFixed(2),showarrow:false,xanchor:'left',font:{color:'#e6e9ef',size:11}});
}
line(s.entry,bracket,s.entry_price,s.entry_price,'#f0ca70',1.5);
for(const [price,label] of [[s.sl,'SL'],[s.tp,'TP 2R']]){
 line(s.entry,bracket,price,price,'#b8c3d3',1.2,'dash');line(bracket,bracket,s.entry_price,price,'#c8d1dc');
 line(toISO(new Date(bracket+'Z').getTime()-cap),bracket,price,price,'#c8d1dc');
 f.layout.annotations.push({x:bracket,y:price,text:label+' '+price.toFixed(2),showarrow:false,xanchor:'left',font:{color:'#d9e1ed',size:12}});
}
const stopPct=s.risk_price/s.entry_price*100;
f.layout.annotations.push({x:s.entry,y:s.sl,text:'Stop distance '+s.risk_price.toFixed(2)+' ('+stopPct.toFixed(2)+'%)',showarrow:false,xanchor:'left',yshift:side==='SELL'?16:-18,font:{color:'#e0d3b7',size:11}});
f.layout.annotations.push({x:bracket,y:(s.entry_price+s.tp)/2,text:'Reward / risk = 2',showarrow:false,xanchor:'left',font:{color:'#cdd9e8',size:12}});
const low=Math.min(...f.data[0].low,s.range_low,s.sl,s.tp),high=Math.max(...f.data[0].high,s.range_high,s.sl,s.tp),pad=(high-low)*.09;
f.layout.yaxis.range=[low-pad,high+pad];
'''
def main():
    p=ROOT/'review/current-strategies/NY4H_BUY_SELL_DEMO.html'
    s=p.read_text(encoding='utf-8')
    if '// STEP3: show the setup' in s:return
    s=s.replace("let side='BUY',frame='M5'","let side=location.hash.toUpperCase()==='#BUY'?'BUY':'SELL',frame='M5'")
    s=s.replace("const s=DATA.samples[side],f=DATA.figures[side][frame];Plotly.react", "const s=DATA.samples[side],f=JSON.parse(JSON.stringify(DATA.figures[side][frame]));"+PATCH+"Plotly.react")
    s=s.replace('<div id="chart"></div>','<p><label><input id="future" type="checkbox" onchange="show()"> Show candles after the reference entry</label> <span class="muted">Default: setup as known at entry. No colored zones.</span></p><div id="chart"></div>')
    s=s.replace('Full historical higher-timeframe candles include prices after entry and are displayed only as context.','By default only candles completed by entry are displayed. Enable the future-candle checkbox to inspect later historical context; it does not simulate an exit.')
    p.write_text(s,encoding='utf-8')
    base=p.parent
    files=[p,base/'NY4H_BUY_SELL_DEMO.json',base/'NY4H_RULE_REVIEW.html',base/'NY4H_HISTORICAL_SAMPLE.html',base/'historical-sample-data.json',base/'viewer/viewer.html',base/'viewer/viewer.js',base/'viewer/data.json',base/'viewer/data.js']
    (base/'HTML_REVIEW_SHA256.txt').write_text(''.join(hashlib.sha256(f.read_bytes()).hexdigest()+'  '+f.relative_to(base).as_posix()+'\n' for f in files))
    print(p)
if __name__=='__main__':main()
