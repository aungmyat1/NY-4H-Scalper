"""Isolated MT5 mechanical validation. Fixture entries are Strategy Tester only."""
from pathlib import Path
from datetime import datetime, timezone
import argparse, hashlib, json, os, re, shutil, subprocess, sys, time

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'strategy_db'))
from prepare_backtests import compile_ea

INSTALL = Path('C:/Program Files/VT Markets (Pty) MT5 Terminal')
CACHE = Path.home() / 'AppData/Local/NY4H-Backtest/20261214T193020Z'
LIVE = Path.home() / 'AppData/Roaming/MetaQuotes/Terminal/9BB124B7D418C7FB69DF2865535BA9BF'

def dump(path, value):
    path.write_text(json.dumps(value, indent=2) + '\n', encoding='utf-8')

def sha(path):
    with path.open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()

def decode(path):
    raw = path.read_bytes()
    return raw.decode('utf-16') if raw[:2] in (b'\xff\xfe', b'\xfe\xff') else raw.decode('utf-8-sig', errors='replace')

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--pilot', action='store_true')
    parser.add_argument('--scalper', action='store_true')
    parser.add_argument('--only', default='', help='Comma-separated case-name substrings to run')
    parser.add_argument('--legacy-v202', action='store_true', help='Reproduce the frozen v2.02 suite, not the active shared engine')
    args = parser.parse_args()
    if not args.legacy_v202:
        if args.pilot or args.scalper or args.only:
            parser.error('Legacy case filters require --legacy-v202. The default validates the current shared TM100 engine.')
        from ab_reset_signals import native_probe
        native_probe(management=True)
        return
    stamp = datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%S%fZ')
    out = ROOT / 'backtests/manual-manager-validation' / stamp
    out.mkdir(parents=True)
    (out.parent / 'LATEST.txt').write_text(str(out), encoding='utf-8')
    runtime = CACHE.parent / ('MST_VALIDATION_' + stamp)
    runtime.mkdir()
    print('OUTPUT', out, flush=True)
    sources = {
        'v202': ROOT / 'backtests/manual-manager-validation/20261219T214311008998Z/source/v202',
    }
    wrapper = '''#property strict
input int TestCalcFailure=0;
input bool TestQuoteStale=false;
bool ManagerSymbolInfoTick(const string symbol,MqlTick &tick)
{
 bool ok=SymbolInfoTick(symbol,tick);
 if(ok && TestQuoteStale)tick.time-=60;
 return ok;
}
bool ManagerOrderCalcProfit(ENUM_ORDER_TYPE type,const string symbol,double volume,double open,double close,double &profit)
{
 if(!MQLInfoInteger(MQL_TESTER))return false;
 if(TestCalcFailure==1)return false;
 return OrderCalcProfit(type,symbol,volume,open,close,profit);
}
#define OrderCalcProfit ManagerOrderCalcProfit
#define SymbolInfoTick ManagerSymbolInfoTick
#define OnInit ManagerInit
#define OnTick ManagerTick
#define OnDeinit ManagerDeinit
#include "Manager.mq5"
#undef OnInit
#undef OnTick
#undef OnDeinit
#undef OrderCalcProfit
#undef SymbolInfoTick
#include "HarnessBody.mqh"
'''
    frozen = {}
    for variant, origin in sources.items():
        folder = out / 'source' / variant
        folder.mkdir(parents=True)
        for name in ['MST2_Policy.mqh', 'MM131_Policy.mqh']:
            shutil.copy2(origin / name, folder / name)
        shutil.copy2(origin / 'Manager.mq5', folder / 'Manager.mq5')
        shutil.copy2(origin / 'HarnessBody.mqh', folder / 'HarnessBody.mqh')
        (folder / 'Validation.mq5').write_text(wrapper, encoding='utf-8')
        ok, message = compile_ea(INSTALL / 'MetaEditor64.exe', folder / 'Validation.mq5', folder / 'compile.log')
        print('COMPILE', variant, ok, message, flush=True)
        if not ok:
            print(decode(folder / 'compile.log')[-6000:], flush=True)
            raise RuntimeError('Harness compilation failed')
        frozen[variant] = {p.name: sha(p) for p in folder.iterdir() if p.is_file()}

    cases = [
        ('v202_hard_buy', 'v202', {'TestSide': 1}),
        ('v202_hard_sell', 'v202', {'TestSide': -1}),
        ('v202_runner_buy', 'v202', {'TestSide': 1, 'InpTargetMode': 1, 'InpEnableTrailAfterTP1': True, 'TestRequireLatch': True, 'TestDuplicateCallbacks': True}),
        ('v202_runner_sell', 'v202', {'TestSide': -1, 'InpTargetMode': 1, 'InpEnableTrailAfterTP1': True, 'TestRequireLatch': True}),
        # Same as v202_runner_sell but with the duplicate-callback probe enabled, so
        # the buy/sell check counts are measured under identical per-tick work.
        ('v202_runner_sell_dup', 'v202', {'TestSide': -1, 'InpTargetMode': 1, 'InpEnableTrailAfterTP1': True, 'TestRequireLatch': True, 'TestDuplicateCallbacks': True}),
        ('v202_preview', 'v202', {'TestScenario': 1, 'InpDryRun': True, 'TestMaxPositions': 1, 'TestHoldSeconds': 60}),
        ('v202_disabled', 'v202', {'TestScenario': 2, 'InpEnableManagement': False, 'TestMaxPositions': 1, 'TestHoldSeconds': 60}),
        ('v202_foreign_magic', 'v202', {'TestScenario': 3, 'TestMaxPositions': 1, 'TestHoldSeconds': 60}),
        ('v202_existing_excluded', 'v202', {'TestScenario': 4, 'InpAdoptExisting': False, 'TestHoldSeconds': 60}),
        ('v202_existing_adopted', 'v202', {'TestScenario': 4, 'InpAdoptExisting': True}),
        ('v202_lock_excluded', 'v202', {'TestScenario': 5}),
        ('v202_invalid_modes', 'v202', {'TestScenario': 6, 'InpEnableTrailAfterTP1': True, 'InpTargetMode': 3}),
        ('v202_math_fail_closed', 'v202', {'TestScenario': 8, 'TestCalcFailure': 1, 'TestMaxPositions': 1, 'TestHoldSeconds': 60}),
        ('v202_existing_sl_fallback', 'v202', {'TestScenario': 0, 'TestCalcFailure': 1, 'TestSeedWithSL': True, 'TestExpectedExtraCash': 0, 'TestMaxPositions': 1}),
        ('v202_partial_runner', 'v202', {'InpTargetMode': 1, 'InpEnableTrailAfterTP1': True, 'InpPartialPctAtTP1': 50, 'TestRequireLatch': True, 'TestRequirePartial': True, '__period': 'M5'}),
        ('v202_runner_m5', 'v202', {'InpTargetMode': 1, 'InpEnableTrailAfterTP1': True, 'TestRequireLatch': True, 'TestRequireTrail': True, '__period': 'M5'}),
        ('v202_reinitialize', 'v202', {'TestReinitializeOnce': True, 'TestMaxPositions': 2}),
        ('v202_stale_quote', 'v202', {'TestScenario': 9, 'TestQuoteStale': True, 'TestMaxPositions': 1, 'TestHoldSeconds': 60}),
        ('v202_delay_250ms', 'v202', {'TestMaxPositions': 5, '__delay': 250}),
        # F07: a preserved existing SL under an exceeded budget must not raise a
        # false unprotected alarm. The fixture supplies its own SL, so the manager
        # keeps it and never reaches the skip paths that set the UNPROT marker.
        ('v202_preserved_sl_no_false_alarm', 'v202', {'TestScenario': 0, 'TestSeedWithSL': True, 'TestSeedSLDistance': 100.0, 'TestExpectedExtraCash': 2, 'TestMaxPositions': 1, 'TestRequireNoUnprotected': True, 'InpRiskUSD': 1.0, 'TestHoldSeconds': 300}),
        # Mode 1 spread overlay: TP1 = rulesTP + side*spread with the overlay
        # cash-capped. Asserts the realised overlay cash never exceeds the cap.
        ('v202_spread_cap_mode1', 'v202', {'InpTargetMode': 1, 'InpMaxSpreadCashForTP': 1.50, 'TestSpreadCapCash': 1.50, 'TestMaxPositions': 3, '__period': 'M5'}),
        ('v202_spread_cap_mode1_gold', 'v202', {'InpTargetMode': 1, 'InpMaxSpreadCashForTP': 1.50, 'InpSymbolSpreadCapMap': 'XAUUSD-VIP:2.50', 'TestSpreadCapCash': 2.50, 'TestMaxPositions': 3, '__symbol': 'XAUUSD-VIP', '__period': 'M5', '__from': '2026.12.11', '__to': '2026.12.12'}),
        # M15 coverage: the live manager chart is BTCUSD M15, so the ATR(14) series
        # that actually feeds the trail distance must be exercised on M15, not only
        # on the H4 and M5 cases above.
        ('v202_runner_m15', 'v202', {'InpTargetMode': 1, 'InpEnableTrailAfterTP1': True, 'TestRequireLatch': True, 'TestRequireTrail': True, '__period': 'M15'}),
    ]
    # Scalper-context cases: same manager, but on the symbols and M5 timeframe the
    # Scalp_AutoEntry scalper actually trades. Fixture entries remain test-only.
    scalper_cases = [
        ('scalper_eurusd_m5_hard', 'v202', {'TestSide': 1, '__symbol': 'EURUSD-VIP', '__period': 'M5', '__from': '2026.12.11', '__to': '2026.12.12'}),
        ('scalper_xauusd_m5_hard', 'v202', {'TestSide': 1, '__symbol': 'XAUUSD-VIP', '__period': 'M5', '__from': '2026.12.11', '__to': '2026.12.12'}),
        ('scalper_btcusd_m5_hard', 'v202', {'TestSide': 1, '__symbol': 'BTCUSD', '__period': 'M5', '__from': '2026.12.11', '__to': '2026.12.12'}),
        ('scalper_eurusd_m5_runner', 'v202', {'TestSide': 1, 'InpTargetMode': 1, 'InpEnableTrailAfterTP1': True, 'TestRequireLatch': True, '__symbol': 'EURUSD-VIP', '__period': 'M5', '__from': '2026.12.11', '__to': '2026.12.12'}),
        ('scalper_xauusd_m5_runner', 'v202', {'TestSide': 1, 'InpTargetMode': 1, 'InpEnableTrailAfterTP1': True, 'TestRequireLatch': True, '__symbol': 'XAUUSD-VIP', '__period': 'M5', '__from': '2026.12.11', '__to': '2026.12.12'}),
        ('scalper_eurusd_m5_sell', 'v202', {'TestSide': -1, '__symbol': 'EURUSD-VIP', '__period': 'M5', '__from': '2026.12.11', '__to': '2026.12.12'}),
        ('scalper_xauusd_m5_sell', 'v202', {'TestSide': -1, '__symbol': 'XAUUSD-VIP', '__period': 'M5', '__from': '2026.12.11', '__to': '2026.12.12'}),
        ('scalper_eurusd_m5_adopted', 'v202', {'TestScenario': 4, 'InpAdoptExisting': True, '__symbol': 'EURUSD-VIP', '__period': 'M5', '__from': '2026.12.11', '__to': '2026.12.12'}),
        ('scalper_xauusd_m5_adopted', 'v202', {'TestScenario': 4, 'InpAdoptExisting': True, 'TestHoldSeconds': 300, '__symbol': 'XAUUSD-VIP', '__period': 'M5', '__from': '2026.12.11', '__to': '2026.12.12'}),
        ('scalper_eurusd_m5_fallback', 'v202', {'TestScenario': 0, 'TestCalcFailure': 1, 'TestSeedWithSL': True, 'TestSeedSLDistance': 0.01, 'TestExpectedExtraCash': 0, 'TestMaxPositions': 1, 'TestHoldSeconds': 300, '__symbol': 'EURUSD-VIP', '__period': 'M5', '__from': '2026.12.11', '__to': '2026.12.12'}),
        ('scalper_xauusd_m5_fallback', 'v202', {'TestScenario': 0, 'TestCalcFailure': 1, 'TestSeedWithSL': True, 'TestSeedSLDistance': 4.0, 'TestExpectedExtraCash': 0, 'TestMaxPositions': 1, 'TestHoldSeconds': 300, '__symbol': 'XAUUSD-VIP', '__period': 'M5', '__from': '2026.12.11', '__to': '2026.12.12'}),
        ('scalper_eurusd_m5_partial', 'v202', {'InpTargetMode': 1, 'InpEnableTrailAfterTP1': True, 'InpPartialPctAtTP1': 50, 'TestRequireLatch': True, 'TestRequirePartial': True, '__symbol': 'EURUSD-VIP', '__period': 'M5', '__from': '2026.12.11', '__to': '2026.12.12'}),
    ]
    if args.scalper:
        cases = scalper_cases
    if args.pilot:
        cases = [cases[0], cases[2]]
    if args.only:
        wanted = [t.strip() for t in args.only.split(',') if t.strip()]
        cases = [c for c in cases if any(w in c[0] for w in wanted)]
        if not cases:
            raise SystemExit('--only matched no cases')
    protocol = {
        'classification': 'FUNCTIONAL_FIXTURE_VALIDATION_NOT_STRATEGY_PROFITABILITY',
        'suite': 'scalper' if args.scalper else 'core',
        'symbol': 'per-case (see cases)', 'period': 'per-case (see cases)',
        'from_broker': '2026.12.11', 'to_broker_exclusive': '2026.12.12',
        'model': 4, 'deposit_usd': 10000, 'leverage': '1:100', 'execution_delay_ms': 0,
        'native_fees': 'broker tester settings; no extra synthetic fee/spread stress in this suite',
        'fixture_volume': 0.1, 'sources': frozen, 'cases': cases,
        'scope': 'Production manager source unchanged. Event names renamed by wrapper. Tester-only OrderCalcProfit and quote hooks support explicit error injection. Reinitialization fixture resets volatile caches and retains GVs; not an OS crash test.',
        'terminal_isolation': str(runtime), 'live_terminal_modified': False,
    }
    dump(out / 'PROTOCOL.json', protocol)
    for name in ['terminal64.exe', 'metatester64.exe']:
        shutil.copy2(INSTALL / name, runtime / name)
    (runtime / 'config').mkdir()
    for name in ['accounts.dat', 'servers.dat', 'common.ini']:
        shutil.copy2(CACHE / 'config' / name, runtime / 'config' / name)
    # Credentials stay in the private temporary runtime; never copy them to evidence.
    for rel, origin in [('symbols', LIVE), ('history/BTCUSD', CACHE), ('ticks/BTCUSD', CACHE)]:
        shutil.copytree(origin / 'bases/VTMarkets-Demo' / rel, runtime / 'bases/VTMarkets-Demo' / rel)
    # Copy every cached symbol so a case can select its own symbol and timeframe.
    for kind in ['history', 'ticks']:
        src = CACHE / 'bases/VTMarkets-Demo' / kind
        if src.is_dir():
            for sym in src.iterdir():
                if sym.is_dir():
                    dest = runtime / 'bases/VTMarkets-Demo' / kind / sym.name
                    if not dest.exists():
                        shutil.copytree(sym, dest)
    protocol['dataset_files'] = {}
    for p in (runtime / 'bases/VTMarkets-Demo').rglob('*'):
        if p.is_file() and p.suffix in ['.tkc', '.hcc', '.dat']:
            protocol['dataset_files'][p.relative_to(runtime).as_posix()] = {'bytes': p.stat().st_size, 'sha256': sha(p)}
    dump(out / 'PROTOCOL.json', protocol)
    experts = runtime / 'MQL5/Experts/MSTValidation'
    experts.mkdir(parents=True)
    profiles = runtime / 'MQL5/Profiles/Tester'
    profiles.mkdir(parents=True)
    for variant in sources:
        shutil.copy2(out / 'source' / variant / 'Validation.ex5', experts / (variant + '.ex5'))
    results = []
    # A cold portable runtime can report 0 ticks on its first case for a symbol.
    # Warm each distinct symbol/timeframe once with a throwaway run first.
    warmed = set()
    for name, variant, overrides in cases:
        symbol = overrides.get('__symbol', 'BTCUSD')
        period = overrides.get('__period', 'H4')
        key = (symbol, period)
        if key in warmed:
            continue
        warmed.add(key)
        warm = runtime / 'warm.ini'
        warm.write_text(f'''[Common]
Server=VTMarkets-Demo
Login=1144985
[Experts]
AllowLiveTrading=0
AllowDllImport=0
[Tester]
Expert=MSTValidation\\{variant}.ex5
ExpertParameters=Candidate.set
Symbol={symbol}
Period={period}
Model=4
FromDate=2026.12.11
ToDate=2026.12.12
Deposit=10000
Currency=USD
Leverage=1:100
Optimization=0
ForwardMode=0
UseLocal=1
UseRemote=0
UseCloud=0
Visual=0
Report=warmup
ReplaceReport=1
ShutdownTerminal=1
''', encoding='utf-8')
        startup = subprocess.STARTUPINFO()
        startup.dwFlags |= subprocess.STARTF_USESHOWWINDOW
        startup.wShowWindow = 0
        print('WARMUP', symbol, period, flush=True)
        proc = subprocess.Popen([str(runtime / 'terminal64.exe'), '/portable', '/config:' + str(warm)],
                                creationflags=subprocess.CREATE_NO_WINDOW, startupinfo=startup)
        deadline = time.monotonic() + 300
        while proc.poll() is None:
            if time.monotonic() > deadline:
                proc.terminate(); proc.wait(timeout=20)
                raise TimeoutError('Owned isolated warmup timed out: ' + symbol)
            time.sleep(1)
    for name, variant, overrides in cases:
        folder = out / name
        folder.mkdir()
        values = dict(InpAllowedLogin=1144985, InpDryRun=False, InpEnableManagement=True,
                      InpOnlyCurrentSymbol=True, InpMagicFilter=0, InpAdoptExisting=False,
                      InpRiskUSD=10, InpPartialPctAtTP1=0, TestMaxPositions=20,
                      TestExpectedExtraCash=2, InpEnableTrailAfterTP1=False)
        values.update(overrides)
        period = values.pop('__period', 'H4')
        delay = values.pop('__delay', 0)
        symbol = values.pop('__symbol', 'BTCUSD')
        from_date = values.pop('__from', '2026.12.11')
        to_date = values.pop('__to', '2026.12.12')
        preset = ''.join(f'{k}={str(v).lower() if isinstance(v, bool) else v}\n' for k, v in values.items())
        (profiles / 'Candidate.set').write_text(preset, encoding='utf-16')
        shutil.copy2(profiles / 'Candidate.set', folder / 'inputs.set')
        for p in runtime.glob('Tester/Agent-*/MQL5/Files/MST_*'):
            if p.is_file() and p.name in ['MST_SUMMARY.json', 'MST_VALIDATION.csv']:
                p.unlink()
        config = f'''[Common]
Server=VTMarkets-Demo
Login=1144985
[Experts]
AllowLiveTrading=0
AllowDllImport=0
[Tester]
Expert=MSTValidation\\{variant}.ex5
ExpertParameters=Candidate.set
Symbol={symbol}
Period={period}
Model=4
ExecutionMode={delay}
FromDate={from_date}
ToDate={to_date}
Deposit=10000
Currency=USD
Leverage=1:100
Optimization=0
ForwardMode=0
UseLocal=1
UseRemote=0
UseCloud=0
Visual=0
Report={name}
ReplaceReport=1
ShutdownTerminal=1
'''
        (runtime / 'test.ini').write_text(config, encoding='utf-8')
        (folder / 'tester.ini').write_text(config, encoding='utf-8')
        startup = subprocess.STARTUPINFO()
        startup.dwFlags |= subprocess.STARTF_USESHOWWINDOW
        startup.wShowWindow = 0
        print('START', name, flush=True)
        proc = subprocess.Popen([str(runtime / 'terminal64.exe'), '/portable', '/config:' + str(runtime / 'test.ini')],
                                creationflags=subprocess.CREATE_NO_WINDOW, startupinfo=startup)
        deadline = time.monotonic() + 300
        while proc.poll() is None:
            if time.monotonic() > deadline:
                # This PID belongs only to the newly created private portable runtime.
                proc.terminate()
                proc.wait(timeout=20)
                raise TimeoutError('Owned isolated tester timed out: ' + name)
            time.sleep(1)
        for pattern in ['Tester/Agent-*/MQL5/Files/MST_*', name + '*']:
            for p in runtime.glob(pattern):
                if p.is_file():
                    shutil.copy2(p, folder / p.name)
        for kind, pattern in [('agent', 'Tester/Agent-*/logs/*.log'), ('tester', 'Tester/logs/*.log'), ('terminal', 'logs/*.log')]:
            for p in runtime.glob(pattern):
                text=decode(p)
                text=re.sub(r'(?<![\d.])(?!127\.0\.0\.1\b)(?:\d{1,3}\.){3}\d{1,3}(?![\d.])', '[redacted IP]', text)
                (folder / (kind + '-journal.log')).write_text(text, encoding='utf-8')
        summary_file = folder / 'MST_SUMMARY.json'
        summary = json.loads(summary_file.read_text(encoding='utf-8-sig')) if summary_file.exists() else {'error': 'No tester summary'}
        result = {'case': name, 'variant': variant, **summary}
        results.append(result)
        dump(out / 'RESULTS.json', results)
        print('RESULT', json.dumps(result), flush=True)
        if not summary_file.exists():
            print((folder / 'terminal-journal.log').read_text()[-3000:], flush=True)
            break
    # Completion gate: a premature client exit (e.g. an MT5 LiveUpdate) or a crash
    # leaves fewer case directories than the manifest. Fail loudly instead of
    # reporting a partial suite as if it were complete.
    produced = [c[0] for c in cases if (out / c[0] / 'MST_SUMMARY.json').exists()]
    missing = [c[0] for c in cases if c[0] not in produced]
    dump(out / 'COMPLETION.json', {'expected': len(cases), 'produced': len(produced),
                                   'missing': missing, 'complete': not missing})
    if missing:
        print(f'INCOMPLETE {len(produced)}/{len(cases)} cases; missing: {", ".join(missing)}', flush=True)
        print(f'Resume with: python tools/validate_manual_manager.py --legacy-v202 --only {",".join(missing)}', flush=True)
        raise SystemExit(2)
    print('FINISHED', out, flush=True)

if __name__ == '__main__':
    main()
