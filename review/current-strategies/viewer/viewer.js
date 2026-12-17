

const DATA=window.CHART_DATA;

const el=id=>document.getElementById(id),strategy=el('strategy'),group=el('group'),sel=el('trade');

let active=[],timeframe='M5',fullDay=false;

const money=n=>(Number(n)>=0?'+':'−')+'$'+Math.abs(Number(n)).toFixed(2),f=n=>Number(n).toFixed(2),ms=s=>new Date(s+'Z').getTime(),iso=n=>new Date(n).toISOString().slice(0,19),stamp=s=>s.replace('T',' '),esc=s=>String(s).replaceAll('&','&amp;').replaceAll('<','&lt;').replaceAll('>','&gt;');

function resetStrategy(){const gs=DATA.groups.filter(g=>g.strategy===strategy.value);group.innerHTML=gs.map(g=>`<option value="${g.id}">${g.label}</option>`).join('');el('indicators').checked=['Pivot','BackBurner'].includes(strategy.value);resetGroup();}

function resetGroup(){active=DATA.trades.filter(t=>t.group===group.value);sel.disabled=!active.length;el('prev').disabled=!active.length;el('next').disabled=!active.length;sel.innerHTML=active.length?active.map((t,i)=>`<option value="${i}">${i+1} · ${stamp(t.entry).slice(5,16)} · ${Number(t.direction)>0?'BUY':'SELL'} · ${money(t.net_profit)}</option>`).join(''):'<option value="0">No fills — inspect December11</option>';el('rows').innerHTML=active.map((t,i)=>`<tr data-i="${i}"><td>${i+1}</td><td>${stamp(t.entry)}</td><td>${Number(t.direction)>0?'BUY':'SELL'}</td><td>${stamp(t.trigger.bar)}</td><td>${stamp(t.confirmation.bar)}</td><td class="${Number(t.net_profit)>=0?'profit':'loss'}">${money(t.net_profit)}</td></tr>`).join('');document.querySelectorAll('tr[data-i]').forEach(row=>row.onclick=()=>{sel.value=row.dataset.i;render();el('chart').scrollIntoView({behavior:'smooth',block:'center'})});render();}

function stageCard(title,body,cls=''){return `<section class="card ${cls}"><h3>${title}</h3>${body}</section>`}

function updateInfo(t,g){
 if(!t && strategy.value==='NY4H'){
 const r=DATA.ny_four_columns;el('cohort').textContent=g.cohort;
 el('stats').innerHTML='<b>NY4H replacement ? DRAFT / NOT BACKTESTED</b><br>Compile: 0 errors / 0 warnings. Candles are historical context only; there are no validated replacement trades.';
 el('steps').innerHTML=stageCard('1 ? Operating window',esc(r.entry_window))+stageCard('2 ? Trigger',esc(r.trigger),'trigger')+stageCard('3 ? Confirmation',esc(r.confirmation),'confirm')+stageCard('4 ? Trade management',esc(r.trade_management));
 el('review-notes').innerHTML='<h3>Review before backtesting</h3><p><strong>Aligned rules1.02:</strong> A wick breakout is sufficient; an M5 close strictly inside both boundaries confirms, including the same sweep candle. Stops are at least one trade tick beyond the tracked extreme. Final rounded-volume monetary risk is rechecked. No replacement backtest has yet been run.</p><ul>'+r.limitations.map(x=>'<li>'+esc(x)+'</li>').join('')+'</ul><p>Current source: <a href="../../../ea/First4H_RangeReclaim_EA.mq5">EA</a> ? <a href="../../../ea/First4H_RangeReclaim_Core.mqh">Core</a> ? <a href="../../../ea/First4H_RangeReclaim_BTC_M5.set">Preset</a></p>';
 return;
 }
 el('review-notes').innerHTML='';



 el('cohort').textContent=g.cohort+' · '+g.label;

 if(!t){el('stats').innerHTML='<b>BackBurner · No entry in the saved December11 run</b><br><span class="muted">24 H1 checks → 0 qualifying contexts → 0 RSI setups → 0 confirmations → 0 orders.</span>';el('steps').innerHTML=stageCard('1 · Context','Strong bullish H1 breakout impulse required.<br><strong>No qualifying context recorded.</strong>')+stageCard('2 · Trigger','First M5 RSI dip below30 after a valid impulse.<br><strong>Not armed.</strong>','trigger')+stageCard('3 · Confirmation','Later bullish recovery with RSI back≥30.<br><strong>No confirmation or entry exists.</strong>','confirm')+stageCard('4 · Management','No position; no entry, SL, TP or exit marker is invented.');return;}

 const c=t.context;el('stats').innerHTML=`<b>${strategy.value} · ${Number(sel.value)+1}/${active.length} · ${Number(t.direction)>0?'BUY':'SELL'}</b> &nbsp; <span class="${Number(t.net_profit)>=0?'profit':'loss'}">${money(t.net_profit)} · ${f(t.net_r)}R</span><br><span class="muted">Entry ${stamp(t.entry)} NY @ ${f(t.entry_price)} · Exit ${stamp(t.exit)} @ ${f(t.exit_price)} · ${t.exit_reason.replaceAll('_',' ')} · ${Number(t.volume)} lots</span>`;

 el('steps').innerHTML=stageCard('1 · Entry window / context',esc(t.gate)+`<br><span class="muted">Closed H1 close ${f(c.h1_close)} / EMA50 ${f(c.h1_ema50)}</span>`)+stageCard('2 · Trigger',esc(t.trigger.text)+`<br><strong>Bar ${stamp(t.trigger.bar)}</strong><br><span class="muted">Known after close: ${stamp(t.trigger.known_at)}</span>`,'trigger')+stageCard('3 · Confirmation',esc(t.confirmation.text)+`<br><strong>Bar ${stamp(t.confirmation.bar)}</strong><br><span class="muted">Known after close: ${stamp(t.confirmation.known_at)}<br>M5 RSI14 ${f(c.rsi14)}</span>`,'confirm')+stageCard('4 · Trade management',`Original SL <strong>${f(t.initial_sl)}</strong><br>Original TP <strong>${f(t.initial_tp)}</strong> (${f(Math.abs(Number(t.initial_tp)-Number(t.entry_price))/Math.abs(Number(t.entry_price)-Number(t.initial_sl)))}R from fill)<br>Initial modeled stop risk $${f(t.initial_risk_cash)}<br><span class="muted">${t.mae_r===null?'Tick MAE/MFE not captured for this legacy trade.':`MAE ${f(t.mae_r)}R / MFE ${f(t.mfe_r)}R`}</span>`);

}

function render(){

 const t=active[Number(sel.value)||0]||null,g=DATA.groups.find(g=>g.id===group.value);updateInfo(t,g);

 const anchor=t?t.entry:'2026-12-11T08:00:00',exit=t?t.exit:'2026-12-11T16:00:00',minutes=timeframe==='M5'?5:timeframe==='H1'?60:240,source=timeframe==='M5'?DATA.candles:timeframe==='H1'?DATA.h1:DATA.h4;

 let left=ms(anchor)-(timeframe==='M5'?90:timeframe==='H1'?1080:4320)*60000,right=ms(exit)+(timeframe==='M5'?90:timeframe==='H1'?720:2880)*60000;

 if(t&&timeframe==='M5')left=Math.min(left,ms(t.trigger.bar)-20*60000);

 if(fullDay){left=ms(anchor.slice(0,10)+'T00:00:00');right=left+24*3600000-1;}

 const bars=source.filter(b=>ms(b.t)+minutes*60000>left&&ms(b.t)<=right),xs=bars.map(b=>iso(ms(b.t)+minutes*30000));

 const traces=[{type:'candlestick',name:'BTCUSD '+timeframe+' bid',x:xs,open:bars.map(b=>b.o),high:bars.map(b=>b.h),low:bars.map(b=>b.l),close:bars.map(b=>b.c),text:bars.map(b=>`Bar open ${stamp(b.t)} NY<br>O ${f(b.o)} · H ${f(b.h)}<br>L ${f(b.l)} · C ${f(b.c)}`),hoverinfo:'text',increasing:{line:{color:'#4acbb0'},fillcolor:'#15866d'},decreasing:{line:{color:'#ee7e87'},fillcolor:'#9f3d4d'}}];

 const shapes=[],annotations=[],marker=(x,y,name,symbol,color,pos='top center')=>traces.push({type:'scatter',mode:'markers+text',name,x:[x],y:[Number(y)],text:[name],textposition:pos,textfont:{color,size:11},marker:{symbol,size:14,color,line:{width:1,color:'#dce8f7'}},hovertemplate:name+'<br>%{x}<br>%{y:.2f}<extra></extra>'});

 if(t){if(timeframe==='M5'){marker(iso(ms(t.trigger.bar)+150000),t.trigger.price,'1 TRIGGER','diamond','#bd91ff');marker(iso(ms(t.confirmation.bar)+150000),t.confirmation.price,'2 CONFIRM','circle','#66deef','bottom center');}

 marker(t.entry,t.entry_price,Number(t.direction)>0?'BUY':'SELL',Number(t.direction)>0?'triangle-up':'triangle-down','#f6ce68',Number(t.direction)>0?'top right':'bottom right');marker(t.exit,t.exit_price,'EXIT','x','#c9d6ec','bottom right');

 shapes.push({type:'line',xref:'x',yref:'paper',x0:t.entry,x1:t.entry,y0:0,y1:1,line:{color:'#d9b861',width:1,dash:'dot'}});

 if(t.strategy==='NY4H'){for(const [v,label] of [[t.range_high,'NY range high'],[t.range_low,'NY range low']]){traces.push({type:'scatter',mode:'lines',name:label,x:[t.entry.slice(0,10)+'T04:00:00',t.entry.slice(0,10)+'T16:00:00'],y:[v,v],line:{color:'#86b9ee',dash:'dot',width:1.5}});}}

 if(t.liquidity_level)traces.push({type:'scatter',mode:'lines',name:'Prior20-bar high',x:[iso(ms(t.confirmation.bar)-100*60000),t.entry],y:[t.liquidity_level,t.liquidity_level],line:{color:'#b491ee',width:1.4,dash:'dot'}});

 for(const [v,label,color] of [[Number(t.initial_sl),'Original SL','#ff7787'],[Number(t.initial_tp),'Original TP','#50d5a0']]){shapes.push({type:'line',xref:'x',yref:'y',x0:t.entry,x1:t.exit,y0:v,y1:v,line:{color,width:1.5,dash:'dash'}});}

 }

 if(el('pivots').checked){for(const level of ['PP','R1','R2','S1','S2'])traces.push({type:'scatter',mode:'lines',name:'Daily '+level,x:xs,y:bars.map(b=>b.pivot[level]),line:{color:level==='PP'?'#cd9ffb':level[0]==='R'?'#b18d9b':'#8ba6a1',width:level==='PP'?1.6:1,dash:level==='PP'?'solid':'dot',shape:'hv'},hovertemplate:level+' %{y:.2f}<extra></extra>'});}

 const indicators=el('indicators').checked&&timeframe==='M5';if(indicators){for(const [key,color] of [['ema21','#f4c86b'],['ema55','#cd9bf8'],['ema100','#79a7ed']])traces.push({type:'scatter',mode:'lines',name:key.toUpperCase(),x:xs,y:bars.map(b=>b[key]),line:{color,width:1}});traces.push({type:'scatter',mode:'lines',name:'RSI14',x:xs,y:bars.map(b=>b.rsi14),yaxis:'y2',line:{color:'#c3b0f5',width:1.5}});for(const y of [30,50,70])shapes.push({type:'line',xref:'paper',x0:0,x1:1,yref:'y2',y0:y,y1:y,line:{color:'#4d5c72',dash:'dot',width:1}});}

 if(el('indicators').checked&&timeframe==='H1')traces.push({type:'scatter',mode:'lines',name:'H1 EMA50',x:xs,y:bars.map(b=>b.ema50),line:{color:'#d9b76b',width:1.4}});

 let low=Math.min(...bars.map(b=>b.l)),high=Math.max(...bars.map(b=>b.h));if(t){low=Math.min(low,Number(t.initial_sl));high=Math.max(high,Number(t.initial_sl));if(el('fit').checked){low=Math.min(low,Number(t.initial_tp));high=Math.max(high,Number(t.initial_tp));}}const pad=Math.max((high-low)*.12,1);

 const p=t?t.pivot:bars.find(b=>b.t.slice(0,10)==='2026-12-11')?.pivot||bars[0].pivot;el('levels').innerHTML=`<span class="level">Previous broker D1: ${p.source_day}</span>`+['PP','R1','R2','S1','S2'].map(k=>`<span class="level">${k} ${f(p[k])}</span>`).join('');

 Plotly.react('chart',traces,{paper_bgcolor:'#080d13',plot_bgcolor:'#080d13',font:{color:'#b5c5d8'},margin:{l:80,r:30,t:55,b:60},xaxis:{type:'date',rangeslider:{visible:false},gridcolor:'#253142',title:{text:'New York time (UTC−5)'}},yaxis:{title:{text:'BTCUSD'},range:[low-pad,high+pad],gridcolor:'#253142',domain:indicators?[.28,1]:[0,1],fixedrange:false},yaxis2:{visible:indicators,range:[0,100],domain:[0,.16],gridcolor:'#253142',title:{text:'RSI'},anchor:'x'},legend:{orientation:'h',y:1.12,font:{size:10}},shapes,annotations,hovermode:'closest',dragmode:'zoom'},{responsive:true,scrollZoom:true,displaylogo:false});

 el('symbol-title').textContent='BTCUSD · '+timeframe+' · '+strategy.value;el('chart-note').textContent=(!t&&strategy.value==='NY4H')?'Historical context only ? replacement has no trades':timeframe==='M5'?'Trigger → Confirmation → Actual fill':'Broker '+timeframe+' candles · M5 stages detailed below';el('context').textContent=fullDay?'Trade context':'Full NY day';for(const tf of ['M5','H1','H4']){el('tf-'+tf).classList.toggle('active',tf===timeframe);el('tf-'+tf).setAttribute('aria-selected',String(tf===timeframe));}document.querySelectorAll('tr[data-i]').forEach(row=>row.classList.toggle('selected',row.dataset.i===sel.value));

}

strategy.onchange=resetStrategy;group.onchange=resetGroup;sel.onchange=render;el('prev').onclick=()=>{sel.value=Math.max(0,Number(sel.value)-1);render()};el('next').onclick=()=>{sel.value=Math.min(active.length-1,Number(sel.value)+1);render()};el('context').onclick=()=>{fullDay=!fullDay;render()};for(const id of ['pivots','indicators','fit'])el(id).onchange=render;for(const tf of ['M5','H1','H4'])el('tf-'+tf).onclick=()=>{timeframe=tf;render();};resetStrategy();

