const fs=require('fs'),path=require('path'),vm=require('vm'),assert=require('assert');
const root=fs.readFileSync('backtests/POLISHED_FAMILIES_LATEST.txt','utf8').trim();
for(const family of ['H4','PIVOT']){
 const nodes={};const draw=new Proxy({}, {get:(t,k)=>t[k]??(()=>{}),set:(t,k,v)=>(t[k]=v,true)});
 const node=id=>nodes[id]??=(id==='chart'?{clientWidth:1100,getContext:()=>draw}:{textContent:'',value:'',checked:false,replaceChildren(){},appendChild(){}});
 const ctx={window:{devicePixelRatio:1,addEventListener(){}},document:{getElementById:node,querySelectorAll:()=>[],createElement:()=>({})},console};vm.createContext(ctx);
 const html=fs.readFileSync(path.join(root,family+'_CHART.html'),'utf8');
 for(const match of html.matchAll(/<script(?: src="([^"]+)")?>([\s\S]*?)<\/script>/g))vm.runInContext(match[1]?fs.readFileSync(path.join(root,match[1]),'utf8'):match[2],ctx);
 assert(nodes.status.textContent.includes('Imported ACTUAL_FILL_ACCOUNTING'));
 const actual=JSON.parse(nodes.details.textContent);assert(Number(actual.accounting.actual_fill)>0);assert(Number(actual.context.signal_bar_server)>0);
 for(const timeframe of ['candles','h1','h4'])vm.runInContext('timeframe='+JSON.stringify(timeframe)+';render();',ctx);
 console.log(family+' actual CSV event/bootstrap and M5/H1/H4 rendering paths passed; first fill '+actual.accounting.actual_fill);
}
