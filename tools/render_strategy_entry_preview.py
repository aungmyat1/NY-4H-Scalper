"""Render a static preview of the upgraded entry-stage viewer using Plotly."""
from datetime import datetime,timedelta
from pathlib import Path
import json
import plotly.graph_objects as go

ROOT=Path(__file__).resolve().parents[1]
def main():
    out=Path((ROOT/'backtests/STRATEGY_ENTRY_CHARTS_LATEST.txt').read_text())
    data=json.loads((out/'chart-data.json').read_text(encoding='utf-8'))
    t=next(t for t in data['trades'] if t['strategy']=='Pivot');entry=datetime.fromisoformat(t['entry'])
    bars=[b for b in data['candles'] if (entry-timedelta(minutes=45)).isoformat()<=b['t']<=(entry+timedelta(minutes=40)).isoformat()]
    middle=lambda s:(datetime.fromisoformat(s)+timedelta(minutes=2,seconds=30)).isoformat()
    fig=go.Figure(go.Candlestick(x=[middle(b['t']) for b in bars],open=[b['o'] for b in bars],high=[b['h'] for b in bars],low=[b['l'] for b in bars],close=[b['c'] for b in bars],name='BTCUSD M5',increasing_line_color='#44c8ab',decreasing_line_color='#e47785'))
    for stage,name,color,symbol,pos in [('trigger','TRIGGER: near S1','#bf93f5','diamond','top left'),('confirmation','CONFIRM: bearish close','#67d9ef','circle','bottom left')]:
        v=t[stage];fig.add_trace(go.Scatter(x=[middle(v['bar'])],y=[v['price']],mode='markers+text',text=[name],textposition=pos,marker=dict(color=color,symbol=symbol,size=14),name=name))
    for x,y,name,symbol,color,pos in [(t['entry'],t['entry_price'],'SELL','triangle-down','#f5cb68','bottom right'),(t['exit'],t['exit_price'],'EXIT / SL','x','#e3e9f5','top right')]:
        fig.add_trace(go.Scatter(x=[x],y=[float(y)],mode='markers+text',text=[name],textposition=pos,marker=dict(symbol=symbol,color=color,size=15),name=name))
    low=min(b['l'] for b in bars);high=max(b['h'] for b in bars);pad=(high-low)*.15
    for key in ['PP','R1','R2','S1','S2']:
        if low-pad<=t['pivot'][key]<=high+pad:fig.add_hline(y=t['pivot'][key],line_color='#b388d9',line_dash='dot',annotation_text=f"Daily {key} {t['pivot'][key]:.2f}",annotation_position='right')
    fig.add_hline(y=float(t['initial_sl']),line_color='#f18291',line_dash='dash',annotation_text='Original SL',annotation_position='right')
    fig.update_layout(template='plotly_dark',paper_bgcolor='#111720',plot_bgcolor='#080d13',width=1550,height=830,title=dict(text='Pivot market variant · M5 · December 11, 2026<br><sup>Trigger + confirmation on the same candle → actual sell → stop-loss exit · Legacy USD100 fixed-lot run</sup>',font_size=22),xaxis=dict(title='New York time (UTC−5)',rangeslider_visible=False),yaxis=dict(title='BTCUSD bid',range=[low-pad,high+pad]),legend=dict(orientation='h',y=1.05,font_size=11),margin=dict(l=80,r=160,t=155,b=80))
    fig.write_image(out/'Trigger_Confirmation_Pivot_Preview.png',scale=1.2)
    fig.write_image(out/'Trigger_Confirmation_Pivot_Preview.svg')
    print('Rendered upgraded chart preview')

if __name__=='__main__':main()
