"""Run the three signal indicators in an isolated, order-free native MT5 fixture."""
from pathlib import Path
from datetime import datetime, timezone
import argparse
import csv
import hashlib
import json
import math
import os
import re
import shutil
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'strategy_db'))
from prepare_backtests import compile_ea


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--cache', type=Path, default=Path.home() / 'AppData/Local/NY4H-Backtest/20261214T193020Z',
                        help='Read-only source runtime with broker history and tick cache')
    args = parser.parse_args()
    if os.name != 'nt':
        raise SystemExit('Requires the existing Windows MT5 installation and broker cache.')
    install = Path('C:/Program Files/VT Markets (Pty) MT5 Terminal')
    cache = args.cache.resolve()
    stamp = datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%S%fZ')
    out = ROOT / 'backtests/indicator-validation' / stamp
    runtime = cache.parent / ('INDICATOR_PROBE_' + stamp)
    out.mkdir(parents=True)
    runtime.mkdir()
    sources = out / 'source'
    sources.mkdir()
    digests = {}
    names = ['SuperScalp_Pro_Mode1_Signals', 'Scalp_1R_Room_Check']
    for name in names:
        source = ROOT / 'indicators/current running indicator' / name / (name + '.mq5')
        digests[name] = hashlib.sha256(source.read_bytes()).hexdigest()
        body = source.read_text(encoding='utf-8-sig')
        if name == 'Scalp_1R_Room_Check':
            # Tester-only delivery switches; gate/detector expressions are unchanged.
            body = re.sub(r'(input bool\s+Bus_Enabled\s*=\s*)false', r'\g<1>true', body)
            body = body.replace('= "R1RRC";', '= "ROOM_PROBE";')
            body = re.sub(r'(input bool\s+(?:Enable_Alerts|Bus_PopupAlert)\s*=\s*)true', r'\g<1>false', body)
        target = sources / (name + '.mq5')
        target.write_text(body, encoding='utf-8')
        ok, msg = compile_ea(install / 'MetaEditor64.exe', target, sources / (name + '.compile.log'))
        print('COMPILE', name, ok, msg, flush=True)
        if not ok:
            raise SystemExit('Indicator fixture compile failed: ' + str(out))
    scanner = ROOT / 'indicators/Scalp_MultiSymbol_Scanner.mq5'
    digests['Scalp_MultiSymbol_Scanner'] = hashlib.sha256(scanner.read_bytes()).hexdigest()
    digests['AI_SnapshotWriter'] = hashlib.sha256(scanner.with_name('AI_SnapshotWriter.mqh').read_bytes()).hexdigest()
    body = re.sub(r'^#property.*$', '', scanner.read_text(encoding='utf-8-sig'), flags=re.M)
    for old, new in [('OnInit', 'ScannerInit'), ('OnDeinit', 'ScannerDeinit'), ('OnTimer', 'ScannerTimer'), ('OnCalculate', 'ScannerCalculate')]:
        body = re.sub(r'\b' + old + r'\b', new, body)
    (sources / 'ScannerSource.mqh').write_text(body, encoding='utf-8')
    shutil.copy2(scanner.with_name('Scalp_Scanner_Reclaim.mqh'), sources)
    shutil.copy2(scanner.with_name('AI_SnapshotWriter.mqh'), sources)
    native = sources / 'IndicatorProbe.mq5'
    native.write_text(r'''#property strict
#property tester_indicator "SignalProbe\\SuperScalp_Pro_Mode1_Signals.ex5"
#property tester_indicator "SignalProbe\\Scalp_1R_Room_Check.ex5"
#include "ScannerSource.mqh"
int hpSS=INVALID_HANDLE,hpST7=INVALID_HANDLE,hpRoom=INVALID_HANDLE,hpAtr=INVALID_HANDLE;
int probeSamples=0,probeBuys=0,probeSells=0,probePrices=0,probeBadPrices=0,probeRoom=0;
bool probeSTDiff=false,probeFormingEmpty=true,probeHistory=false;
double probeMaxBandDiff=0,probeBand14=0,probeBand7=0;
datetime probeBar=0;
int OnInit()
  {
   if(!MQLInfoInteger(MQL_TESTER)) return INIT_FAILED;
   int init=ScannerInit(); if(init!=INIT_SUCCEEDED) return init;
   hpSS=iCustom(_Symbol,PERIOD_M5,"SignalProbe\\SuperScalp_Pro_Mode1_Signals");
   // MT5 counts input-group headings as slots when passing custom inputs.
   hpST7=iCustom(_Symbol,PERIOD_M5,"SignalProbe\\SuperScalp_Pro_Mode1_Signals","",7);
   hpRoom=iCustom(_Symbol,PERIOD_M5,"SignalProbe\\Scalp_1R_Room_Check");
   hpAtr=iATR(_Symbol,PERIOD_M5,14);
   return hpSS!=INVALID_HANDLE && hpST7!=INVALID_HANDLE && hpRoom!=INVALID_HANDLE && hpAtr!=INVALID_HANDLE ? INIT_SUCCEEDED : INIT_FAILED;
  }
void OnTimer() { ScannerTimer(); }
void OnTick()
  {
   datetime bar=iTime(_Symbol,PERIOD_M5,0); if(bar<=0 || bar==probeBar) return;
   double buy[],sell[],buy7[],sl[],tp[],atr[],close[],up14[],up7[],room[];
   int n=500;
   if(CopyBuffer(hpSS,0,1,n,buy)!=n || CopyBuffer(hpSS,1,1,n,sell)!=n ||
      CopyBuffer(hpSS,2,1,n,sl)!=n || CopyBuffer(hpSS,3,1,n,tp)!=n ||
      CopyBuffer(hpAtr,0,1,n,atr)!=n || CopyClose(_Symbol,PERIOD_M5,1,n,close)!=n ||
      CopyBuffer(hpST7,0,1,n,buy7)!=n ||
      CopyBuffer(hpSS,4,1,n,up14)!=n || CopyBuffer(hpST7,4,1,n,up7)!=n ||
      CopyBuffer(hpRoom,0,1,1,room)!=1) return;
   probeBar=bar; probeSamples++; probeHistory=true;
   if(room[0]>0 && room[0]!=EMPTY_VALUE && MathIsValidNumber(room[0])) probeRoom++;
   for(int i=0;i<n;i++)
     {
      probeMaxBandDiff=MathMax(probeMaxBandDiff,MathAbs(up14[i]-up7[i]));
      probeBand14=up14[i]; probeBand7=up7[i];
      if(up14[i]>0 && up7[i]>0 && MathAbs(up14[i]-up7[i])>_Point) probeSTDiff=true;
      if(buy[i]==EMPTY_VALUE && sell[i]==EMPTY_VALUE) continue;
      if(buy[i]!=EMPTY_VALUE) probeBuys++; else probeSells++;
      int side=buy[i]!=EMPTY_VALUE?1:-1; probePrices++;
      if(MathAbs(sl[i]-(close[i]-side*1.5*atr[i]))>_Point ||
         MathAbs(tp[i]-(close[i]+side*6.0*atr[i]))>_Point) probeBadPrices++;
     }
   double liveBuy[],liveSell[];
   if(CopyBuffer(hpSS,0,0,1,liveBuy)==1 && CopyBuffer(hpSS,1,0,1,liveSell)==1)
      if(liveBuy[0]!=EMPTY_VALUE || liveSell[0]!=EMPTY_VALUE) probeFormingEmpty=false;
  }
void ProbeCheck(int file,bool ok,string name,string detail="")
  { FileWrite(file,name,ok?1:0,detail); }
void OnDeinit(const int reason)
  {
   int file=FileOpen("Indicator_Probe_Results.csv",FILE_WRITE|FILE_CSV|FILE_ANSI,',',CP_UTF8);
   if(file!=INVALID_HANDLE)
     {
      FileWrite(file,"case","passed","detail");
      ProbeCheck(file,probeSamples>10,"native_history_calculation",(string)probeSamples);
      ProbeCheck(file,probeBuys+probeSells>0,"superscalp_discrete_arrows_observed",StringFormat("buy=%d sell=%d (overlapping history samples)",probeBuys,probeSells));
      ProbeCheck(file,probePrices>0 && probeBadPrices==0,"superscalp_atr_sl_tp_prices",(string)probeBadPrices);
      ProbeCheck(file,probeSTDiff,"supertrend_period_changes_native_bands",StringFormat("maxDiff=%.8f up14=%.8f up7=%.8f",probeMaxBandDiff,probeBand14,probeBand7));
      ProbeCheck(file,probeHistory && probeFormingEmpty,"closed_mode_has_no_forming_arrow");
      ProbeCheck(file,probeRoom>0,"room_closed_h1_ema_output",(string)probeRoom);
      ProbeCheck(file,OrdersTotal()==0 && PositionsTotal()==0,"no_orders_or_positions");
      ProbeCheck(file,ArraySize(g_items)==7,"scanner_seven_symbol_scope");
      FileClose(file);
     }
   ScannerDeinit(reason);
   if(hpSS!=INVALID_HANDLE) IndicatorRelease(hpSS);
   if(hpST7!=INVALID_HANDLE) IndicatorRelease(hpST7);
   if(hpRoom!=INVALID_HANDLE) IndicatorRelease(hpRoom);
   if(hpAtr!=INVALID_HANDLE) IndicatorRelease(hpAtr);
  }
''', encoding='utf-8')
    ok, msg = compile_ea(install / 'MetaEditor64.exe', native, sources / 'IndicatorProbe.compile.log')
    print('COMPILE native', ok, msg, flush=True)
    if not ok:
        raise SystemExit('Native compile failed: ' + str(out))
    for name in ['terminal64.exe', 'metatester64.exe']:
        shutil.copy2(install / name, runtime / name)
    (runtime / 'config').mkdir()
    for name in ['accounts.dat', 'servers.dat', 'common.ini']:
        shutil.copy2(cache / 'config' / name, runtime / 'config' / name)
    symbols = ['EURUSD-VIP', 'GBPUSD-VIP', 'USDJPY-VIP', 'USDCHF-VIP', 'XAUUSD-VIP', 'BTCUSD', 'ETHUSD']
    base = Path('bases/VTMarkets-Demo')
    shutil.copytree(cache / base / 'symbols', runtime / base / 'symbols')
    for symbol in symbols:
        shutil.copytree(cache / base / 'history' / symbol, runtime / base / 'history' / symbol)
        tickdest = runtime / base / 'ticks' / symbol
        tickdest.mkdir(parents=True)
        for name in ['202612.tkc', 'ticks.dat']:
            source = cache / base / 'ticks' / symbol / name
            if source.exists():
                shutil.copy2(source, tickdest / name)
    experts = runtime / 'MQL5/Experts/SignalProbe'
    indicators = runtime / 'MQL5/Indicators/SignalProbe'
    experts.mkdir(parents=True)
    indicators.mkdir(parents=True)
    shutil.copy2(native.with_suffix('.ex5'), experts)
    for name in names:
        shutil.copy2(sources / (name + '.ex5'), indicators)
    config = '''[Common]
Server=VTMarkets-Demo
Login=1144985
[Experts]
AllowLiveTrading=0
AllowDllImport=0
[Tester]
Expert=SignalProbe\\IndicatorProbe.ex5
Symbol=BTCUSD
Period=M5
Model=4
FromDate=2026.12.11
ToDate=2026.12.12
Deposit=10000
Currency=USD
Leverage=1:500
Optimization=0
UseLocal=1
UseRemote=0
UseCloud=0
Visual=0
Report=IndicatorProbe
ShutdownTerminal=1
[TesterInputs]
InpSymbols=EURUSD-VIP,GBPUSD-VIP,USDJPY-VIP,USDCHF-VIP,XAUUSD-VIP,BTCUSD,ETHUSD
InpCsvSourceTag=SCANNER_PROBE
InpPopupAlert=false
InpPushAlert=false
InpScanIntervalSec=60
InpAutoDstNY=false
InpNyServerShift=-7
'''
    (out / 'tester.ini').write_text(config, encoding='utf-8')
    protocol = {'sources_sha256': digests, 'runtime': str(runtime), 'live_terminal_modified': False,
                'cache_source': str(cache),
                'classification': 'NATIVE_INDICATOR_FUNCTIONAL_PROBE_NOT_PROFITABILITY',
                'limits': 'One BTC M5 tester day; seven-symbol scanner; Room bus toggled on only in isolated snapshot. No entry code. Not live arrival, mobile delivery, crash/restart or seven-symbol strategy coverage.'}
    (out / 'PROTOCOL.json').write_text(json.dumps(protocol, indent=2), encoding='utf-8')
    print('OUTPUT', out, flush=True)
    for attempt in range(2):
        ini = runtime / ('probe.ini' if attempt == 0 else 'probe_retry.ini')
        ini.write_text(config.replace('Report=IndicatorProbe', 'Report=IndicatorProbe' + ('_retry' if attempt else '')), encoding='utf-8')
        startup = subprocess.STARTUPINFO()
        startup.dwFlags |= subprocess.STARTF_USESHOWWINDOW
        startup.wShowWindow = 0
        proc = subprocess.Popen([str(runtime / 'terminal64.exe'), '/portable', '/config:' + str(ini)],
                                creationflags=subprocess.CREATE_NO_WINDOW, startupinfo=startup)
        deadline = time.monotonic() + 360
        while proc.poll() is None and time.monotonic() < deadline:
            time.sleep(1)
        if proc.poll() is None:
            proc.terminate()  # Only the new isolated PID created above.
            proc.wait(timeout=10)
        emitted = list(runtime.glob('Tester/Agent-*/MQL5/Files/Indicator_Probe_Results.csv'))
        agent_logs = list(runtime.glob('Tester/Agent-*/logs/*.log'))
        zero_tick_warmup = any('0 ticks, 0 bars generated' in log.read_bytes().decode('utf-16', errors='replace') for log in agent_logs)
        if emitted:
            # MT5 can call OnDeinit during its zero-tick cold synchronization run.
            # Retry only that explicit warmup state, never a real assertion failure.
            if attempt == 0 and zero_tick_warmup:
                shutil.copy2(emitted[0], out / 'warmup_Indicator_Probe_Results.csv')
                for log in agent_logs:
                    (out / ('warmup-agent-' + log.name)).write_bytes(log.read_bytes())
            else:
                break
        print('No fixture result; retrying isolated warmup' if attempt == 0 else 'No fixture output after retry', flush=True)
    for pattern, label in [('Tester/Agent-*/logs/*.log', 'agent'), ('Tester/logs/*.log', 'tester'), ('logs/*.log', 'terminal')]:
        for log in runtime.glob(pattern):
            raw = log.read_bytes()
            text = raw.decode('utf-16') if raw.startswith((b'\xff\xfe', b'\xfe\xff')) else raw.decode('utf-8', errors='replace')
            (out / (label + '-' + log.name)).write_text(text, encoding='utf-8')
    for file in runtime.glob('Tester/Agent-*/MQL5/Files/*'):
        if file.is_file() and (file.name.startswith(('Indicator_', 'Signals_', 'Heartbeat_', 'Scanner_Diagnostics_'))):
            shutil.copy2(file, out / file.name)
    snapshot_dir = out / 'AI_Agent/signals'
    for file in runtime.glob('Tester/Agent-*/MQL5/Files/AI_Agent/signals/*.json'):
        snapshot_dir.mkdir(parents=True, exist_ok=True)
        shutil.copy2(file, snapshot_dir / file.name)
    snapshots = []
    snapshot_valid = True
    for file in snapshot_dir.glob('*.json'):
        try:
            data = json.loads(file.read_text(encoding='utf-8'))
            stamp = lambda key: datetime.strptime(data[key], '%Y.%m.%d %H:%M:%S')
            prices = [data[key] for key in ('m5_open', 'm5_high', 'm5_low', 'm5_close', 'h1_close', 'h1_ema50', 'm5_atr14')]
            expected_name = 'S_' + data['broker_symbol'].encode('utf-16-be').hex().upper() + '.json'
            age = (stamp('server_time') - stamp('tick_time_broker')).total_seconds()
            snapshot_valid &= (
                data['schema_version'] == 1 and file.name == expected_name and
                data['execution_timeframe'] == 'M5' and data['bias_timeframe'] == 'H1' and
                data['ema_period'] == 50 and data['atr_period'] == 14 and
                data['trade_mutations'] == 'none' and data['verdict_tag'] == 'EVALUATED' and
                all(math.isfinite(price) and price > 0 for price in prices) and
                data['m5_high'] >= max(data['m5_open'], data['m5_close']) and
                data['m5_low'] <= min(data['m5_open'], data['m5_close']) and
                (stamp('server_time') - stamp('bar_time_broker')).total_seconds() >= 300 and
                (stamp('bar_time_broker') - stamp('h1_bar_time_broker')).total_seconds() >= 3300 and
                0 <= age <= 120 and data['spread_points'] >= 0 and
                data['historical_offset_verified'] is False and
                data['offset_status'] in ('estimated_current_diff', 'unknown_unavailable') and
                data['commission'] is None and data['swaps_funding'] is None)
            snapshots.append(data)
        except (KeyError, ValueError, TypeError, OverflowError):
            snapshot_valid = False
    snapshot_valid = bool(snapshots) and snapshot_valid
    resultfile = out / 'Indicator_Probe_Results.csv'
    rows = list(csv.DictReader(resultfile.open(encoding='utf-8-sig'))) if resultfile.exists() else []
    signal_files = list(out.glob('Signals_SCANNER_PROBE_*.csv'))
    signals = [row for file in signal_files for row in csv.DictReader(file.open(encoding='utf-8-sig'))]
    def valid_rows(records):
        seen = set()
        for row in records:
            try:
                side = 1 if row['direction'] == 'BUY' else -1 if row['direction'] == 'SELL' else 0
                entry, sl, tp = (float(row[key]) for key in ('entry', 'sl', 'tp'))
                bar, event, expiry = (datetime.strptime(row[key], '%Y.%m.%d %H:%M:%S') for key in ('bar_time', 'event_time', 'valid_until'))
                expected_id = '|'.join((row['symbol'], row['strategy'], str(int(bar.replace(tzinfo=timezone.utc).timestamp())), row['direction']))
                if (row['schema_ver'] != '2' or row['tf'] not in ('M5', 'PERIOD_M5') or side == 0 or
                        not all(math.isfinite(value) for value in (entry, sl, tp)) or min(entry, sl, tp) <= 0 or
                        side * (entry - sl) <= 0 or side * (tp - entry) <= 0 or
                        not 0 <= float(row['score']) <= 100 or row['signal_id'] != expected_id or
                        row['signal_id'] in seen or not 300 <= (event - bar).total_seconds() < 390 or
                        (expiry - bar).total_seconds() != 390 or event >= expiry):
                    return False
                seen.add(row['signal_id'])
            except (KeyError, ValueError, OverflowError):
                return False
        return bool(records)
    signal_valid = valid_rows(signals)
    room_signals = [row for file in out.glob('Signals_ROOM_PROBE_*.csv') for row in csv.DictReader(file.open(encoding='utf-8-sig'))]
    room_valid = valid_rows(room_signals)
    results = {'passed': len(rows) == 8 and all(row['passed'] == '1' for row in rows) and signal_valid and room_valid and snapshot_valid,
               'native_checks': rows, 'scanner_signals': len(signals), 'scanner_v2_rows_valid': signal_valid,
               'scanner_strategies_observed': sorted({row.get('strategy') for row in signals}),
               'scanner_symbols_observed': sorted({row.get('symbol') for row in signals}),
               'room_signals': len(room_signals), 'room_v2_rows_valid': room_valid,
               'ai_snapshots': len(snapshots), 'ai_snapshots_valid': snapshot_valid,
               'ai_snapshot_symbols': sorted({data.get('broker_symbol') for data in snapshots}),
               'live_terminal_modified': False, 'limits': protocol['limits']}
    (out / 'RESULT.json').write_text(json.dumps(results, indent=2), encoding='utf-8')
    print(json.dumps(results, indent=2), flush=True)
    if not results['passed']:
        raise SystemExit('Native signal probe did not pass: ' + str(out))


if __name__ == '__main__':
    main()
