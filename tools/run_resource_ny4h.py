"""Freeze and run the owner-defined NY4H1.02 with a declared tester execution adapter."""
import argparse,csv,hashlib,json,re,shutil,subprocess,sys,time
from datetime import datetime,timezone
from html.parser import HTMLParser
from pathlib import Path

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'strategy_db'))
from prepare_backtests import compile_ea

class Report(HTMLParser):
    def __init__(self):super().__init__();self.items=[]
    def handle_data(self,s):
        if s.strip():self.items.append(s.strip())
    def value(self,k):return self.items[self.items.index(k)+1]
def dump(p,v):p.write_text(json.dumps(v,indent=2)+'\n',encoding='utf-8')
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def main():
    parser=argparse.ArgumentParser();parser.add_argument('--pivot',choices=['bounce','retest']);args=parser.parse_args()
    pivot=args.pivot
    base=Path((ROOT/'research/SCALPING_WORKFLOW_LATEST.txt').read_text().strip())
    out=base/'pivot-backtests'/pivot if pivot else base/'backtests';out.mkdir(parents=True,exist_ok=True)
    experiment='EXP-RESOURCE-PIVOT-'+pivot.upper()+'-01' if pivot else 'EXP-RESOURCE-NY4H102-01'
    src=out/'source';src.mkdir(exist_ok=True)
    for name in ['First4H_RangeReclaim_EA.mq5','First4H_RangeReclaim_Core.mqh','First4H_RangeReclaim_BTC_M5.set']:
        shutil.copy2(ROOT/'ea'/name,src/name)
    source=src/'First4H_RangeReclaim_EA.mq5';raw=source.read_text(encoding='utf-8')
    # Measurement hooks do not change predicates or order prices/volume.
    measured=raw.replace('   // Entry window gate:', '   RStage("CONFIRM",reclaim_buy_signal?1:-1,0,0,0);\n   // Entry window gate:')
    measured=measured.replace('   bool sent = false;','   RStage("REQUEST",ord_type==ORDER_TYPE_BUY?1:-1,sl_price,tp_price,volume);\n   bool sent = false;')
    measured=measured.replace('   if(sent && (g_trade.ResultRetcode()', '   RStage("RESULT",ord_type==ORDER_TYPE_BUY?1:-1,sl_price,tp_price,volume);\n   if(sent && (g_trade.ResultRetcode()')
    assert measured!=raw and measured.count('RStage(')==3
    if pivot:
        measured=(ROOT/'ea/experiments/resources/ResourcePivotResearch.mqh').read_text(encoding='utf-8')
        (src/'First4H_RangeReclaim_BTC_M5.set').write_text('InpMode='+('0' if pivot=='bounce' else '1')+'\nInpNyUtcOffsetHours=-7\nInpEntryStartHourNY=8\nInpEntryEndHourNY=16\nInpSkipWeekendsNY=true\nInpRiskPctEquity=0.25\nInpMaxMinLotRiskUsd=35\nInpMaxSpreadToSlPct=15\nInpMaxFillsPerDay=3\nInpSlopeATR=0.1\nInpRetestBars=3\nInpToleranceATR=0.1\nInpBufferATR=0.1\nInpMinRR=1.5\nInpMaxHoldMinutes=60\nInpMagicNumber='+('2026121601' if pivot=='bounce' else '2026121602')+'\n')
    (src/'MeasuredSource.mq5').write_text(measured,encoding='utf-8')
    (src/'ResourceNYResearch.mq5').write_text(WRAPPER.replace('EXP-RESOURCE-NY4H102-01',experiment),encoding='utf-8')
    protocol=dict(experiment_id='EXP-RESOURCE-NY4H102-01',classification='DEVELOPMENT_DIAGNOSTIC_NOT_HOLDOUT',symbol='BTCUSD',timeframe='M5',from_broker='2026.11.30',to_broker_exclusive='2026.12.12',model=4,risk_pct=.25,deposit_tracks=[100,10000],leverage='1:500',rules='Owner-defined1.02 wick breakout / same-or-later strict interior close / minimum1tick stop /2R',parameters='Exact First4H_RangeReclaim_BTC_M5.set',weekends='Skipped, as preset',equity_halt='2% below initial attach balance; flag resets daily but anchor does not',winner_halt=False,adapter='Tester-only guard; CTrade.SetTypeFillingBySymbol for symbol-supported filling; observation hooks. No entry/stop/target/volume predicate changes.',sources={p.name:sha(p) for p in src.iterdir() if p.suffix!=".ex5"},cost_limit='Native historical reported costs; no configured execution delay; live cost/latency realism unverified',frozen_utc=datetime.now(timezone.utc).isoformat())
    if pivot:protocol.update(experiment_id=experiment,deposit_tracks=[10000],rules='Project-defined daily floor-pivot '+pivot+'; see candidate profile; not a verbatim publisher implementation',equity_halt='None; maximum3 fills/day;60minute/16NY exits',parameters='Exact inputs in supplied SET; source sources-map in candidate_profiles.json',source_field_warning='In signal CSV range_high means daily R1, range_low means daily S1; not NY4H range')
    dump(out/'PROTOCOL.json',protocol)
    install=Path('C:/Program Files/VT Markets (Pty) MT5 Terminal')
    ok,detail=compile_ea(install/'metaeditor64.exe',src/'ResourceNYResearch.mq5',out/'compile.log');print('COMPILE',ok,detail,flush=True)
    if not ok:raise RuntimeError(detail)
    cache=Path.home()/'AppData/Local/NY4H-Backtest/20261214T193020Z';results=[]
    for deposit in ([10000] if pivot else [100,10000]):
        label='USD'+str(deposit);folder=out/label;folder.mkdir()
        clean=cache.parent/('RSC102_'+datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%S%fZ')+'_'+label);clean.mkdir()
        for name in ['terminal64.exe','metatester64.exe']:shutil.copy2(install/name,clean/name)
        (clean/'config').mkdir()
        for name in ['accounts.dat','servers.dat','common.ini']:shutil.copy2(cache/'config'/name,clean/'config'/name)
        for rel in ['symbols','history/BTCUSD','ticks/BTCUSD']:shutil.copytree(cache/'bases/VTMarkets-Demo'/rel,clean/'bases/VTMarkets-Demo'/rel)
        dest=clean/'MQL5/Experts/Resource';dest.mkdir(parents=True);shutil.copy2(src/'ResourceNYResearch.ex5',dest/'ResourceNYResearch.ex5')
        profiles=clean/'MQL5/Profiles/Tester';profiles.mkdir(parents=True);preset='Resource_'+label+'.set';inputs=(src/'First4H_RangeReclaim_BTC_M5.set').read_text()+'\nInpResearchTrack='+label+'\n';(profiles/preset).write_text(inputs);(folder/'inputs.set').write_text(inputs)
        report='ResourceNY102_'+label
        cfg=f'''[Common]
Server=VTMarkets-Demo
Login=1144985
[Experts]
AllowLiveTrading=0
AllowDllImport=0
[Tester]
Expert=Resource\\ResourceNYResearch.ex5
ExpertParameters={preset}
Symbol=BTCUSD
Period=M5
Model=4
FromDate=2026.11.30
ToDate=2026.12.12
Deposit={deposit}
Currency=USD
Leverage=1:500
Optimization=0
ForwardMode=0
UseLocal=1
UseRemote=0
UseCloud=0
Visual=0
Report={report}
ReplaceReport=0
ShutdownTerminal=1
'''
        (clean/'test.ini').write_text(cfg);(folder/'tester.ini').write_text(cfg)
        print('STARTED',label,flush=True);p=subprocess.Popen([str(clean/'terminal64.exe'),'/portable','/config:'+str(clean/'test.ini')],creationflags=subprocess.CREATE_NO_WINDOW)
        deadline=time.monotonic()+600
        while p.poll() is None:
            if time.monotonic()>deadline:raise TimeoutError(str(clean))
            time.sleep(1)
        for f in clean.glob('Tester/**/logs/*.log'):
            kind='agent' if 'Agent-' in str(f) else 'tester';(folder/(kind+'-journal.log')).write_text(f.read_bytes().decode('utf-16-le',errors='replace').lstrip('\ufeff'),encoding='utf-8')
        for f in clean.glob(report+'*'):shutil.copy2(f,folder/f.name)
        for f in clean.glob('Tester/Agent-*/MQL5/Files/Resource_*.csv'):shutil.copy2(f,folder/f.name)
        h=next(folder.glob('*.htm'));r=Report();r.feed(h.read_bytes().decode('utf-16'))
        with next(folder.glob('*_trades.csv')).open(newline='',encoding='utf-8-sig') as f:trades=list(csv.DictReader(f))
        with next(folder.glob('*_signals.csv')).open(newline='',encoding='utf-8-sig') as f:signals=list(csv.DictReader(f))
        row=dict(experiment_id=protocol['experiment_id'],track=label,deposit=deposit,trades=int(r.value('Total Trades:')),net_profit_usd=float(r.value('Total Net Profit:')),profit_factor=r.value('Profit Factor:') if trades else None,equity_drawdown=r.value('Equity Drawdown Maximal:'),ticks=int(r.value('Ticks:')),bars=int(r.value('Bars:')),quality=r.value('History Quality:'),leverage=r.value('Leverage:'),signal_events=len(signals),trade_records=trades,source_protocol='../PROTOCOL.json',report=h.name)
        assert row['trades']==len(trades),(row['trades'],len(trades))
        assert abs(sum(float(t['net_usd']) for t in trades)-row['net_profit_usd'])<.011
        assert row['quality']=='100% real ticks' and row['leverage']=='1:500'
        dump(folder/'result.json',row);results.append(row);dump(out/'comparison.json',dict(experiment_id=protocol['experiment_id'],results=results));print('COMPLETED',label,row['trades'],row['net_profit_usd'],flush=True)
    assert len({(r['ticks'],r['bars']) for r in results})==1
    print('RESULTS',out,flush=True)

WRAPPER=r'''#property strict
#property version "1.00"
void RStage(string stage,int direction,double sl,double tp,double volume);
#define OnInit SourceOnInit
#define OnTick SourceOnTick
#define OnDeinit SourceOnDeinit
#define OnTradeTransaction SourceTransaction
#include "MeasuredSource.mq5"
#undef OnInit
#undef OnTick
#undef OnDeinit
#undef OnTradeTransaction
input string InpResearchTrack="USD10000";
int rf=INVALID_HANDLE,rs=INVALID_HANDLE;bool active=false;ulong pid=0;int dir=0;
double ep=0,sl0=0,tp0=0,vol=0,risk=0,cash=0,mae=0,mfe=0,entrySpread=0;datetime et=0;
bool confirmed=false,requested=false;
string T(datetime t){return TimeToString(t,TIME_DATE|TIME_SECONDS);}
string NY(datetime t){return T(t+InpNyUtcOffsetHours*3600);}
void RStage(string stage,int direction,double sl,double tp,double volume)
{
 if(stage=="CONFIRM")confirmed=true;if(stage=="REQUEST")requested=true;
 MqlTick q;SymbolInfoTick(_Symbol,q);
 FileWrite(rs,"EXP-RESOURCE-NY4H102-01",InpResearchTrack,stage,T(TimeCurrent()),NY(TimeCurrent()),direction,q.bid,q.ask,sl,tp,volume,AccountInfoDouble(ACCOUNT_EQUITY),AccountInfoDouble(ACCOUNT_EQUITY)*InpRiskPctEquity/100,g_ctx.high,g_ctx.low,g_ctx.daily_fills,g_ctx.equity_halt_active,g_ctx.winner_halt_active,g_trade.ResultRetcode());
}
bool SelectMine(){for(int i=PositionsTotal()-1;i>=0;i--)if(PositionGetTicket(i)>0&&PositionGetString(POSITION_SYMBOL)==_Symbol&&(ulong)PositionGetInteger(POSITION_MAGIC)==InpMagicNumber)return true;return false;}
void Extreme(double p){if(risk<=0)return;double r=dir*(p-ep)/risk;mae=MathMin(mae,r);mfe=MathMax(mfe,r);}
void Capture(){if(!SelectMine())return;pid=(ulong)PositionGetInteger(POSITION_IDENTIFIER);ep=PositionGetDouble(POSITION_PRICE_OPEN);sl0=PositionGetDouble(POSITION_SL);tp0=PositionGetDouble(POSITION_TP);vol=PositionGetDouble(POSITION_VOLUME);et=(datetime)PositionGetInteger(POSITION_TIME);dir=PositionGetInteger(POSITION_TYPE)==POSITION_TYPE_BUY?1:-1;risk=MathAbs(ep-sl0);double v=0;cash=OrderCalcProfit(dir>0?ORDER_TYPE_BUY:ORDER_TYPE_SELL,_Symbol,vol,ep,sl0,v)&&v<0?-v:0;mae=0;mfe=0;active=true;MqlTick q;SymbolInfoTick(_Symbol,q);entrySpread=q.ask-q.bid;Extreme(dir>0?q.bid:q.ask);}
void Finish(){if(!active||!HistorySelect(et,TimeCurrent()))return;double net=0,xp=0;datetime xt=0;long reason=-1;for(int i=0;i<HistoryDealsTotal();i++){ulong d=HistoryDealGetTicket(i);if((ulong)HistoryDealGetInteger(d,DEAL_POSITION_ID)!=pid)continue;net+=HistoryDealGetDouble(d,DEAL_PROFIT)+HistoryDealGetDouble(d,DEAL_COMMISSION)+HistoryDealGetDouble(d,DEAL_SWAP)+HistoryDealGetDouble(d,DEAL_FEE);long e=HistoryDealGetInteger(d,DEAL_ENTRY);if(e==DEAL_ENTRY_OUT||e==DEAL_ENTRY_OUT_BY){xt=(datetime)HistoryDealGetInteger(d,DEAL_TIME);xp=HistoryDealGetDouble(d,DEAL_PRICE);reason=HistoryDealGetInteger(d,DEAL_REASON);}}if(xt==0)return;Extreme(xp);FileWrite(rf,"EXP-RESOURCE-NY4H102-01",InpResearchTrack,pid,dir,T(et),NY(et),ep,sl0,tp0,vol,cash,entrySpread,T(xt),NY(xt),xp,EnumToString((ENUM_DEAL_REASON)reason),net,cash>0?DoubleToString(net/cash,8):"",mae,mfe);FileFlush(rf);active=false;}
int OnInit(){if(!MQLInfoInteger(MQL_TESTER))return INIT_FAILED;int result=SourceOnInit();if(result!=INIT_SUCCEEDED)return result;if(!g_trade.SetTypeFillingBySymbol(_Symbol))return INIT_FAILED;rf=FileOpen("Resource_"+InpResearchTrack+"_trades.csv",FILE_WRITE|FILE_CSV|FILE_ANSI,',');rs=FileOpen("Resource_"+InpResearchTrack+"_signals.csv",FILE_WRITE|FILE_CSV|FILE_ANSI,',');if(rf==INVALID_HANDLE||rs==INVALID_HANDLE)return INIT_FAILED;FileWrite(rf,"experiment_id","track","position_id","direction","entry_server","entry_ny","entry","sl","tp","volume","initial_risk_cash","entry_spread","exit_server","exit_ny","exit","exit_reason","net_usd","net_r","mae_r","mfe_r");FileWrite(rs,"experiment_id","track","stage","server","ny","direction","bid","ask","sl","tp","volume","equity","budget","range_high","range_low","daily_fills","equity_halt","winner_halt","retcode");Print("RESOURCE_ADAPTER tester only; symbol-supported filling; measurement hooks only");return INIT_SUCCEEDED;}
void OnTick(){bool open=SelectMine();if(active&&!open)Finish();if(open&&!active)Capture();if(active&&open){MqlTick q;SymbolInfoTick(_Symbol,q);Extreme(dir>0?q.bid:q.ask);}confirmed=false;requested=false;SourceOnTick();if(confirmed&&!requested)RStage("BLOCKED_AFTER_CONFIRM_UNCLASSIFIED",0,0,0,0);if(!active&&SelectMine())Capture();}
void OnTradeTransaction(const MqlTradeTransaction &t,const MqlTradeRequest &q,const MqlTradeResult &r){SourceTransaction(t,q,r);}
void OnDeinit(const int reason){if(active&&!SelectMine())Finish();PrintFormat("RESOURCE_TELEMETRY unclosed=%d",active);if(rf!=INVALID_HANDLE)FileClose(rf);if(rs!=INVALID_HANDLE)FileClose(rs);SourceOnDeinit(reason);}
'''
if __name__=='__main__':main()
