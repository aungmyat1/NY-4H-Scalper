#!/usr/bin/env python3
"""Legacy A/B watermark snapshots and conservative Signal Bus v2 maintenance.

Scalp_AutoEntry_100USD_EA reads NY-dated scanner CSVs and advances a persisted
watermark (Scalp_AutoEntry_State.csv) so each signal row is acted on once. Three
sequential A/B runs would otherwise consume three different windows of the same
file, comparing different trade sets instead of different management policies.

This tool snapshots the watermark and signal files before a batch, and restores
them before each arm, so every arm starts from an identical state.
These snapshot/restore actions are legacy-only; they must not reset v2 ledgers.

The maintenance action archives aged v2 bus files, with plan-only defaults.
Ledger compaction requires an explicit offline assertion and broker server time.

Usage:
    python tools/ab_reset_signals.py snapshot --tag 20261220_vt_demo
    python tools/ab_reset_signals.py restore  --tag 20261220_vt_demo
    python tools/ab_reset_signals.py status   --tag 20261220_vt_demo
    python tools/ab_reset_signals.py maintenance --files-dir "C:/terminal/MQL5/Files"
    python tools/ab_reset_signals.py self-test
"""

from __future__ import annotations

import argparse
import hashlib
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
import csv
import io
import json
from datetime import datetime, timedelta, timezone
from pathlib import Path

LIVE = Path.home() / "AppData/Roaming/MetaQuotes/Terminal/9BB124B7D418C7FB69DF2865535BA9BF"
FILES = LIVE / "MQL5/Files"
COMMON = Path.home() / "AppData/Roaming/MetaQuotes/Terminal/Common/Files"
STATE_NAME = "Scalp_AutoEntry_State.csv"
SNAPSHOT_ROOT = Path(__file__).resolve().parents[1] / "backtests/ab-snapshots"


def folder_for(which: str) -> Path:
    """The live EA reads MQL5\\Files; a Strategy Tester agent can only read the
    terminal-shared Common\\Files. Resetting the wrong one silently does nothing."""
    return COMMON if which == "common" else FILES


def signal_files(root: Path) -> list[Path]:
    """Scanner CSVs, matching the EA's CsvPattern() of '<base>_*.csv'."""
    if not root.exists():
        return []
    return sorted(root.glob("Scalp_Scanner_Signals_*.csv"))


def state_file(root: Path) -> Path | None:
    candidate = root / STATE_NAME
    return candidate if candidate.exists() else None


def snapshot(tag: str, which: str) -> int:
    root = folder_for(which)
    dest = SNAPSHOT_ROOT / tag / which
    if dest.exists():
        sys.exit(f"snapshot already exists: {dest} (delete it or use a new --tag)")
    dest.mkdir(parents=True)

    state = state_file(root)
    if state is None:
        sys.exit(f"no {STATE_NAME} in {root}; run the EA once so it writes its watermark")
    shutil.copy2(state, dest / STATE_NAME)

    files = signal_files(root)
    if not files:
        sys.exit(f"no Scalp_Scanner_Signals_*.csv in {root}")
    for f in files:
        shutil.copy2(f, dest / f.name)

    print(f"snapshot {tag} [{which}]: watermark={state.read_text(encoding='utf-8-sig').strip()!r} "
          f"signals={len(files)} -> {dest}")
    return 0


def restore(tag: str, which: str) -> int:
    root = folder_for(which)
    src = SNAPSHOT_ROOT / tag / which
    if not src.exists():
        sys.exit(f"no snapshot for tag {tag} folder {which} at {src}")

    state = state_file(root)
    if state is None:
        sys.exit(f"no {STATE_NAME} in {root} to restore into")
    shutil.copy2(src / STATE_NAME, state)

    # Remove signal files the previous arm may have added, then restore the snapshot.
    for f in signal_files(root):
        f.unlink()
    restored = 0
    for f in sorted(src.glob("Scalp_Scanner_Signals_*.csv")):
        shutil.copy2(f, root / f.name)
        restored += 1

    print(f"restore {tag} [{which}]: watermark={state.read_text(encoding='utf-8-sig').strip()!r} "
          f"signals={restored}")
    return 0


def status(tag: str, which: str) -> int:
    root = folder_for(which)
    state = state_file(root)
    current = state.read_text(encoding="utf-8-sig").strip() if state else "<none>"
    print(f"current watermark [{which}]: {current!r}")

    src = SNAPSHOT_ROOT / tag / which
    if src.exists():
        snap = (src / STATE_NAME).read_text(encoding="utf-8-sig").strip()
        print(f"snapshot {tag}:{' ' * max(0, 12 - len(tag))} {snap!r}")
        print("MATCH" if snap == current else "DIFFER - restore before the next arm")
    else:
        print(f"no snapshot for tag {tag} folder {which}")
    return 0


def maintenance(files_dir: Path, *, apply: bool = False, keep_days: int = 14,
                compact_offline: bool = False, server_now: str | None = None,
                ledger_keep_days: int = 21) -> dict:
    """Archive old v2 files; compact ledgers only with all consumer EAs STOPPED.

    The v2 consumer rejects bar IDs older than 14 broker days before claiming.
    Keep at least 21 days of IDs and supply broker wall time when compacting.
    Plan mode makes no filesystem changes. This is separate from legacy A/B reset.
    """
    root = files_dir.resolve(strict=True)
    if not root.is_dir() or keep_days < 14 or ledger_keep_days < 21:
        raise ValueError('Require a Files directory, bus retention >=14 days and ledger retention >=21 days')
    if compact_offline and not server_now:
        raise ValueError('--compact-ledger-offline requires --server-now in broker server time; stop ALL consumers first')
    now = datetime.now(timezone.utc)
    cutoff = now.date() - timedelta(days=keep_days + 1)  # One full date cushion for NY rollover.
    archive = root / 'SignalBus_Archive' / now.strftime('%Y%m%dT%H%M%S%fZ')
    planned = []
    for path in sorted(root.glob('Signals_*.csv')):
        match = re.fullmatch(r'Signals_[A-Za-z0-9_-]+_(\d{4}-\d{2}-\d{2})\.csv', path.name)
        if not match or path.is_symlink() or path.resolve().parent != root:
            continue
        try:
            dated = datetime.strptime(match[1], '%Y-%m-%d').date()
        except ValueError:
            continue
        if dated >= cutoff:
            continue
        planned.append(path.name)
        if apply:
            archive.mkdir(parents=True, exist_ok=True)
            destination = archive / path.name
            if destination.exists() or not destination.resolve().is_relative_to(root):
                raise RuntimeError('Unsafe archive destination')
            # Same-filesystem rename; no recursive moves and no overwrite of old evidence.
            path.rename(destination)
    compacted = {}
    if compact_offline:
        broker_now = datetime.strptime(server_now, '%Y.%m.%d %H:%M:%S')
        epoch = datetime(1970, 1, 1)
        oldest = int((broker_now - epoch).total_seconds()) - ledger_keep_days * 86400
        for path in sorted(root.glob('SignalBus_Seen_*.txt')):
            if path.is_symlink() or path.resolve().parent != root:
                continue
            original = path.read_bytes()
            kept = []
            removed = 0
            for line in original.decode('utf-8-sig').splitlines():
                parts = line.split('|')
                valid = len(parts) == 4 and parts[2].isdigit() and parts[3] in ('BUY', 'SELL')
                if valid and 0 < int(parts[2]) < oldest:
                    removed += 1
                else:
                    kept.append(line)  # Unknown/malformed entries remain for investigation.
            compacted[path.name] = {'kept': len(kept), 'removed': removed}
            if apply and removed:
                archive.mkdir(parents=True, exist_ok=True)
                backup = archive / path.name
                backup.write_bytes(original)
                with tempfile.NamedTemporaryFile(dir=root, prefix='SignalBus_Compact_', suffix='.tmp', delete=False) as temp:
                    pending = Path(temp.name)
                    temp.write(('\r\n'.join(kept) + ('\r\n' if kept else '')).encode('utf-8'))
                    temp.flush()
                    os.fsync(temp.fileno())
                try:
                    if hashlib.sha256(path.read_bytes()).digest() != hashlib.sha256(original).digest():
                        raise RuntimeError('Ledger changed during OFFLINE compaction; stop every consumer EA')
                    os.replace(pending, path)  # Atomic replacement; backup remains untouched.
                finally:
                    pending.unlink(missing_ok=True)
    return {'applied': apply, 'archive_bus_files': planned, 'ledger_compaction': compacted,
            'archive_directory': str(archive) if apply and archive.exists() else None}


def self_test() -> None:
    """Isolated fixtures only: never touches terminal or Common files."""
    import unittest

    class MaintenanceTests(unittest.TestCase):
        def test_retention_and_offline_ledger(self):
            with tempfile.TemporaryDirectory() as folder:
                root = Path(folder)
                old = root / 'Signals_BTC_H4RCL_2000-01-01.csv'
                old.write_text('old bus evidence\n')
                recent = root / f'Signals_GOLD_{datetime.now(timezone.utc):%Y-%m-%d}.csv'
                recent.write_text('current bus evidence\n')
                unrelated = root / 'Signals_not_a_daily_bus.csv'
                unrelated.write_text('unrelated\n')
                ledger = root / 'SignalBus_Seen_123.txt'
                epoch = datetime(1970, 1, 1)
                now = datetime(2026, 12, 20, 12)
                key = lambda age: f'BTCUSD|H4_RCL|{int(((now-timedelta(days=age))-epoch).total_seconds())}|BUY'
                original = key(30) + '\n' + key(20) + '\n' + key(1) + '\nmalformed-for-investigation\n'
                ledger.write_text(original)
                plan = maintenance(root)
                self.assertEqual(plan['archive_bus_files'], [old.name])
                self.assertTrue(old.exists())
                self.assertEqual(ledger.read_text(), original)
                self.assertFalse((root / 'SignalBus_Archive').exists())
                result = maintenance(root, apply=True)
                self.assertFalse(old.exists())
                self.assertEqual((Path(result['archive_directory']) / old.name).read_text(), 'old bus evidence\n')
                self.assertTrue(recent.exists() and unrelated.exists())
                self.assertEqual(ledger.read_text(), original)
                compacted = maintenance(root, apply=True, compact_offline=True,
                                        server_now='2026.12.20 12:00:00')
                self.assertEqual(compacted['ledger_compaction'][ledger.name], {'kept': 3, 'removed': 1})
                self.assertNotIn(key(30), ledger.read_text())
                self.assertIn(key(20), ledger.read_text())
                self.assertIn('malformed-for-investigation', ledger.read_text())
                self.assertEqual((Path(compacted['archive_directory']) / ledger.name).read_text(), original)

        def test_unsafe_retention_and_missing_server_clock_rejected(self):
            with tempfile.TemporaryDirectory() as folder:
                root = Path(folder)
                for kwargs in ({'keep_days': 13}, {'ledger_keep_days': 20}, {'compact_offline': True}):
                    with self.assertRaises(ValueError):
                        maintenance(root, **kwargs)

        def test_synthetic_v2_contract_and_replay_horizon(self):
            source = Path(__file__).resolve().parents[1] / 'ea/families_v1/H4RangeReclaim_v1_00_SignalBus.mq5'
            text = source.read_text()
            header = re.search(r'FileWrite\(h,("schema_ver".*?)\)==0', text).group(1)
            fields = re.findall(r'"([a-z_]+)"', header)
            self.assertEqual(len(fields), 15)
            bar = 1797691200
            stamp = lambda epoch: (datetime(1970, 1, 1)+timedelta(seconds=epoch)).strftime('%Y.%m.%d %H:%M:%S')
            row = ['2', f'BTCUSD|H4_RCL|{bar}|BUY', stamp(bar+301), stamp(bar), 'BTCUSD', 'M5',
                   'H4_RCL', 'BTC_H4RCL', 'BUY', 'GOOD', '70', '101', '86', '131', stamp(bar+390)]
            stream = io.StringIO()
            writer = csv.writer(stream)
            writer.writerow(fields)
            writer.writerow(row)
            writer.writerow(row)
            parsed = list(csv.DictReader(io.StringIO(stream.getvalue())))
            self.assertEqual(len({r['signal_id'] for r in parsed}), 1)
            self.assertEqual(parsed[0]['source_tag'], 'BTC_H4RCL')
            self.assertEqual(parsed[0]['valid_until'], stamp(bar+390))
            if os.name == 'nt':
                with tempfile.TemporaryDirectory() as folder:
                    fixture = Path(folder)
                    # Exercise the existing read-only funnel checker on duplicate synthetic bus rows.
                    # This fixture never goes into terminal Files or invokes the trading consumer.
                    registry = 'enabled,source_tag,file_pattern,symbols,allowed_strategies,min_score,producer_version,allowed_status,magic_offset,risk_pct_override,max_spread_sl_pct,shadow\n'
                    registry += '1,BTC_H4RCL,Signals_BTC_H4RCL_*.csv,BTCUSD,H4_RCL,70,test,PRIME;GOOD,10000,0.25,15,1\n'
                    (fixture / 'Signal_Producers.csv').write_text(registry)
                    for day in ('2026-12-19', '2026-12-18'):
                        (fixture / f'Signals_BTC_H4RCL_{day}.csv').write_text(stream.getvalue())
                    checker = source.parents[2] / 'tools/Check_Fresh_Funnel_Gate.ps1'
                    checked = subprocess.run(['powershell', '-NoProfile', '-File', str(checker),
                                              '-TerminalFilesDir', str(fixture), '-CommonFilesDir', str(fixture),
                                              '-Since', '2026-12-19T00:00:00', '-Basket', 'BTCUSD'],
                                             capture_output=True, text=True, timeout=30)
                    self.assertEqual(checked.returncode, 2, checked.stdout + checked.stderr)
                    self.assertRegex(checked.stdout, r'BTCUSD\s+1\s+0')
                    self.assertIn('HOLD (SHADOW)', checked.stdout)
            consumer = source.parents[1] / 'Scalp_AutoEntry_100USD/Scalp_AutoEntry_100USD_EA.mq5'
            consumer_text = consumer.read_text()
            self.assertIn('const int BUS_REPLAY_DAYS=14;', consumer_text)
            guard = consumer_text.index('if(row.barTime<serverNow-BUS_REPLAY_DAYS*86400')
            claim = consumer_text.index('if(!ClaimBusSignal(row))', guard)
            self.assertLess(guard, claim)
            self.assertIn('row.validUntil<=serverNow', consumer_text)

        def test_reviewed_manual_managers_exclude_bus_magics(self):
            root = Path(__file__).resolve().parents[1]
            for family in ('ManualSLTP_1R_PlusCost_Trail_v2', 'ManualSLTP_v202_HardTP'):
                source = root / 'ea/current running EA' / family / 'ManualSLTP_1R_PlusCost_Trail_v2.mq5'
                text = source.read_text(encoding='utf-8')
                self.assertRegex(text, r'input\s+long\s+InpMagicFilter\s*=\s*0;')
                self.assertIn('InpMagicFilter!=0', text)
                self.assertIn('PositionGetInteger(POSITION_MAGIC)==0', text)
                self.assertIn('ACCOUNT_MARGIN_MODE_RETAIL_HEDGING', text)
                self.assertIn('ACCOUNT_TRADE_MODE_DEMO', text)

    suite = unittest.defaultTestLoader.loadTestsFromTestCase(MaintenanceTests)
    result = unittest.TextTestRunner(verbosity=2).run(suite)
    if not result.wasSuccessful():
        raise SystemExit(1)


def native_probe() -> None:
    """Actual MT5 file/parser probe in a NEW private portable tester, never live Files.

    Reuses the project's existing cache and compile helper. Generated fixture sources
    inline current production code; only callbacks/globals are renamed. The fixture
    makes InpEmitCsv mutable for preview testing and makes auto-trading constant false.
    """
    if os.name != 'nt':
        raise RuntimeError('Native probe requires the existing Windows MT5 installation')
    root = Path(__file__).resolve().parents[1]
    sys.path.insert(0, str(root / 'strategy_db'))
    from prepare_backtests import compile_ea
    install = Path('C:/Program Files/VT Markets (Pty) MT5 Terminal')
    cache = Path.home() / 'AppData/Local/NY4H-Backtest/20261214T193020Z'
    stamp = datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%S%fZ')
    out = root / 'backtests/scalp-autotentry' / ('bus-native-probe-' + stamp)
    runtime = cache.parent / ('BUS_PROBE_' + stamp)
    out.mkdir(parents=True)
    runtime.mkdir()
    def digest(path):
        with path.open('rb') as f:
            return hashlib.file_digest(f, 'sha256').hexdigest()
    adapter_path = root / 'ea/families_v1/H4RangeReclaim_v1_00_SignalBus.mq5'
    consumer_path = root / 'ea/Scalp_AutoEntry_100USD/Scalp_AutoEntry_100USD_EA.mq5'
    adapter = adapter_path.read_text(encoding='utf-8')
    consumer = consumer_path.read_text(encoding='utf-8')
    adapter = re.sub(r'(?m)^#property.*$', '', adapter)
    consumer = re.sub(r'(?m)^#property.*$', '', consumer)
    adapter = re.sub(r'\bg_(\w+)', r'a_g_\1', adapter)
    adapter = re.sub(r'\bOn(Init|Deinit|Tick|Timer)\b', r'AdapterOn\1', adapter)
    consumer = re.sub(r'\bOn(Init|Deinit|Tick|Timer)\b', r'ConsumerOn\1', consumer)
    adapter, count = re.subn(r'input\s+bool\s+InpEmitCsv\s*=\s*true;', 'bool InpEmitCsv=true;', adapter)
    if count != 1:
        raise RuntimeError('Preview fixture switch was not found')
    consumer, count = re.subn(r'input\s+bool\s+InpAllowAutoTrading\s*=\s*false;',
                              'const bool InpAllowAutoTrading=false;', consumer)
    if count != 1:
        raise RuntimeError('Hard disarm fixture switch was not found')
    fixture = r'''
int probeFile=INVALID_HANDLE;
int probeFailures=0;
bool probeDone=false;
void CheckProbe(bool passed,string name,string detail="") {
 StringReplace(detail,",",";"); StringReplace(detail,"\r"," "); StringReplace(detail,"\n"," ");
 FileWrite(probeFile,name,passed?1:0,detail); FileFlush(probeFile);
 Print("BUS_NATIVE_PROBE ",name," ",passed?"PASS":"FAIL"," ",detail);
 if(!passed) probeFailures++;
}
void RunProbe(datetime bar) {
 probeFile=FileOpen("Probe_Results.csv",FILE_WRITE|FILE_CSV|FILE_ANSI,',',CP_UTF8);
 if(probeFile==INVALID_HANDLE) { Print("BUS_NATIVE_PROBE_RESULT_OPEN_FAILED"); return; }
 FileWrite(probeFile,"case","passed","detail");
 CheckProbe(AdapterOnInit()==INIT_SUCCEEDED,"producer_init");
 ResetLastError();
 int second=FileOpen("Writer_BTC_H4RCL.lock",FILE_READ|FILE_WRITE|FILE_BIN);
 CheckProbe(second==INVALID_HANDLE,"exclusive_writer_contender",IntegerToString(GetLastError()));
 if(second!=INVALID_HANDLE) FileClose(second);
 second=FileOpen("Lock_BTC_H4RCL.lck",FILE_READ|FILE_WRITE|FILE_BIN);
 CheckProbe(second==INVALID_HANDLE,"exclusive_adapter_contender");
 if(second!=INVALID_HANDLE) FileClose(second);
 MqlTick tick; SymbolInfoTick("BTCUSD",tick);
 double distance=MathMax(SymbolInfoDouble("BTCUSD",SYMBOL_TRADE_TICK_SIZE)*100,(tick.ask-tick.bid)*20);
 a_g_pendingBar=bar; a_g_pendingDirection="BUY"; a_g_pendingScore=100;
 a_g_pendingEntry=tick.ask; a_g_pendingSl=tick.ask-distance; a_g_pendingTp=tick.ask+2*distance;
 string bus="Signals_BTC_H4RCL_"+NyDate(bar)+".csv";
 CheckProbe(!FileIsExist(bus),"clean_bus_sandbox");
 InpEmitCsv=false;
 CheckProbe(EmitRow() && !FileIsExist(bus),"preview_without_bus_mutation");
 InpEmitCsv=true;
 CheckProbe(EmitRow(),"production_emit_row");
 int h=FileOpen(bus,FILE_READ|FILE_TXT|FILE_ANSI|FILE_SHARE_READ,',',CP_UTF8);
 string header="",line="";
 if(h!=INVALID_HANDLE) { header=FileReadString(h); line=FileReadString(h); FileClose(h); }
 string fields[];
 CheckProbe(StringSplit(line,',',fields)==15 && StringFind(line,"\"")<0,"native_csv_15_unquoted_fields",line);
 SignalRow parsed;
 bool parsedOk=ParseRow(line,parsed);
 CheckProbe(parsedOk && parsed.sourceTag=="BTC_H4RCL" && parsed.strategy=="H4_RCL" && parsed.direction=="BUY", "production_consumer_parser");
 AdapterOnDeinit(REASON_REMOVE);
 h=FileOpen("Writer_BTC_H4RCL.lock",FILE_READ|FILE_WRITE|FILE_BIN);
 CheckProbe(h!=INVALID_HANDLE,"writer_reopen_after_deinit"); if(h!=INVALID_HANDLE) FileClose(h);
 h=FileOpen("Lock_BTC_H4RCL.lck",FILE_READ|FILE_WRITE|FILE_BIN);
 CheckProbe(h!=INVALID_HANDLE,"adapter_reopen_after_deinit"); if(h!=INVALID_HANDLE) FileClose(h);
 h=FileOpen("Signal_Producers.csv",FILE_WRITE|FILE_TXT|FILE_ANSI,',',CP_UTF8);
 if(h!=INVALID_HANDLE) {
  FileWriteString(h,"enabled,source_tag,file_pattern,symbols,allowed_strategies,min_score,producer_version,allowed_status,magic_offset,risk_pct_override,max_spread_sl_pct,shadow\r\n");
  FileWriteString(h,"1,BTC_H4RCL,Signals_BTC_H4RCL_*.csv,BTCUSD,H4_RCL,70,test,PRIME;GOOD,10000,0.25,15,1\r\n");
  FileClose(h);
 }
 CheckProbe(ConsumerOnInit()==INIT_SUCCEEDED,"consumer_init_hard_disarmed");
 PollProducerRegistry();
 CheckProbe(g_activeMagic==InpMagicNumber+10000 && MathAbs(g_activeRisk-0.25)<0.000001,"consumer_magic_and_risk_context");
 h=FileOpen("Scalp_AutoEntry_Funnel.csv",FILE_READ|FILE_TXT|FILE_ANSI,',',CP_UTF8);
 string funnel="";
 if(h!=INVALID_HANDLE) { while(!FileIsEnding(h)) funnel+=FileReadString(h)+"\n"; FileClose(h); }
 CheckProbe(StringFind(funnel,"BTC_H4RCL,BTCUSD,H4_RCL,BUY")>=0 && StringFind(funnel,"DISARMED")>=0,"funnel_attribution_disarmed",funnel);
 CheckProbe(parsedOk && !ClaimBusSignal(parsed),"durable_duplicate_claim_rejected");
 CheckProbe(PositionsTotal()==0 && OrdersTotal()==0,"no_orders_or_positions");
 ConsumerOnDeinit(REASON_REMOVE);
 FileClose(probeFile); probeFile=INVALID_HANDLE;
 Print("BUS_NATIVE_PROBE_COMPLETE failures=",probeFailures);
}
int OnInit() { return MQLInfoInteger(MQL_TESTER)?INIT_SUCCEEDED:INIT_FAILED; }
void OnTimer() {}
void OnTick() {
 if(probeDone) return;
 datetime bar=iTime("BTCUSD",PERIOD_M5,1);
 if(bar<=0 || ServerNow()<bar+300 || ServerNow()>=bar+390) return;
 probeDone=true; RunProbe(bar); ExpertRemove();
}
void OnDeinit(const int reason) {
 AdapterOnDeinit(reason); ConsumerOnDeinit(reason);
 if(probeFile!=INVALID_HANDLE) FileClose(probeFile);
}
'''
    native = out / 'BusNativeProbe.mq5'
    # r-string fixture already contains literal C/MQL escapes; do not reinterpret them.
    native.write_text('#property strict\n' + adapter + '\n' + consumer + '\n' + fixture, encoding='utf-8')
    ok, message = compile_ea(install / 'MetaEditor64.exe', native, out / 'compile.log')
    print('NATIVE PROBE COMPILE:', message, flush=True)
    if not ok:
        raise RuntimeError('Native fixture compile failed: ' + str(out / 'compile.log'))
    protocol = {'classification': 'ISOLATED_MECHANICAL_PROBE_NOT_STRATEGY_BACKTEST',
                'adapter_sha256': digest(adapter_path), 'consumer_sha256': digest(consumer_path),
                'fixture_sha256': digest(native), 'runtime': str(runtime),
                'live_terminal_modified': False, 'auto_trading_hard_disabled': True,
                'limits': 'Native same-program file handle contention/reopen; not two charts or an OS crash. Synthetic entry, not real strategy detection or execution.'}
    (out / 'PROTOCOL.json').write_text(json.dumps(protocol, indent=2) + '\n', encoding='utf-8')
    for name in ['terminal64.exe', 'metatester64.exe']:
        shutil.copy2(install / name, runtime / name)
    (runtime / 'config').mkdir()
    for name in ['accounts.dat', 'servers.dat', 'common.ini']:
        shutil.copy2(cache / 'config' / name, runtime / 'config' / name)
    # Private runtime credentials are never copied to workspace evidence.
    for rel in ['symbols', 'history/BTCUSD']:
        shutil.copytree(cache / 'bases/VTMarkets-Demo' / rel, runtime / 'bases/VTMarkets-Demo' / rel)
    ticks = runtime / 'bases/VTMarkets-Demo/ticks/BTCUSD'
    ticks.mkdir(parents=True)
    for name in ['202611.tkc', '202612.tkc', 'ticks.dat']:
        shutil.copy2(cache / 'bases/VTMarkets-Demo/ticks/BTCUSD' / name, ticks / name)
    experts = runtime / 'MQL5/Experts/BusProbe'
    experts.mkdir(parents=True)
    shutil.copy2(native.with_suffix('.ex5'), experts / 'BusNativeProbe.ex5')
    config = '''[Common]
Server=VTMarkets-Demo
Login=1144985
[Experts]
AllowLiveTrading=0
AllowDllImport=0
[Tester]
Expert=BusProbe\\BusNativeProbe.ex5
Symbol=BTCUSD
Period=M5
Model=4
FromDate=2026.12.01
ToDate=2026.12.02
Deposit=10000
Currency=USD
Leverage=1:500
Optimization=0
ForwardMode=0
UseLocal=1
UseRemote=0
UseCloud=0
Visual=0
Report=BusNativeProbe
ReplaceReport=0
ShutdownTerminal=1
'''
    (runtime / 'probe.ini').write_text(config)
    (out / 'tester.ini').write_text(config)
    startup = subprocess.STARTUPINFO()
    startup.dwFlags |= subprocess.STARTF_USESHOWWINDOW
    startup.wShowWindow = 0
    print('STARTED isolated native probe:', out, flush=True)
    # Same bounded cold-start warmup policy as validate_manual_manager.py.
    # Never retry a fixture with results (including failed assertions), only a run with no probe output.
    for attempt in range(2):
        active = runtime / ('probe.ini' if attempt == 0 else 'probe_retry.ini')
        if attempt:
            active.write_text(config.replace('Report=BusNativeProbe', 'Report=BusNativeProbe_retry'))
            (out / 'tester_retry.ini').write_text(active.read_text())
            print('WARMUP RETRY: first portable run produced no fixture output', flush=True)
        proc = subprocess.Popen([str(runtime / 'terminal64.exe'), '/portable', '/config:' + str(active)],
                                creationflags=subprocess.CREATE_NO_WINDOW, startupinfo=startup)
        deadline = time.monotonic() + 180
        while proc.poll() is None:
            if time.monotonic() > deadline:
                proc.terminate()  # Only this newly created private runtime PID.
                proc.wait(timeout=10)
                break
            time.sleep(1)
        if any(runtime.glob('Tester/Agent-*/MQL5/Files/Probe_Results.csv')):
            break
    for pattern, label in [('Tester/Agent-*/logs/*.log', 'agent'), ('Tester/logs/*.log', 'tester'), ('logs/*.log', 'terminal')]:
        for log in runtime.glob(pattern):
            (out / (label + '-' + log.name)).write_text(log.read_bytes().decode('utf-16-le', errors='replace').lstrip('\ufeff'), encoding='utf-8')
    copied = []
    for file in runtime.glob('Tester/Agent-*/MQL5/Files/*'):
        if file.is_file() and (file.name.startswith(('Probe_', 'Signals_', 'Heartbeat_')) or file.name == 'Scalp_AutoEntry_Funnel.csv'):
            shutil.copy2(file, out / file.name)
            copied.append(file.name)
    for file in runtime.glob('BusNativeProbe*'):
        if file.is_file():
            shutil.copy2(file, out / file.name)
    results = list(csv.DictReader((out / 'Probe_Results.csv').open(encoding='utf-8-sig'))) if (out / 'Probe_Results.csv').exists() else []
    passed = bool(results) and all(row['passed'] == '1' for row in results)
    summary = {'passed': passed, 'cases': len(results), 'failures': [r for r in results if r['passed'] != '1'],
               'files': copied, 'live_terminal_modified': False, 'limits': protocol['limits']}
    (out / 'RESULT.json').write_text(json.dumps(summary, indent=2) + '\n', encoding='utf-8')
    print(json.dumps(summary, indent=2), flush=True)
    if not passed:
        raise SystemExit('Native probe did not pass. Inspect evidence: ' + str(out))


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("action", choices=["snapshot", "restore", "status", "maintenance", "self-test", "native-probe"])
    ap.add_argument("--tag")
    ap.add_argument('--files-dir', type=Path, help='Explicit terminal Files directory for v2 maintenance')
    ap.add_argument('--apply', action='store_true', help='Apply maintenance; default is plan only')
    ap.add_argument('--keep-days', type=int, default=14)
    ap.add_argument('--compact-ledger-offline', action='store_true', help='Assert ALL consumer EAs are stopped before compacting')
    ap.add_argument('--server-now', help='Broker wall time YYYY.MM.DD HH:MM:SS, mandatory for offline compaction')
    ap.add_argument('--ledger-keep-days', type=int, default=21)
    ap.add_argument("--folder", choices=["common", "terminal"], default="common",
                    help="common = Strategy Tester shared folder (default); terminal = live MQL5\\Files")
    args = ap.parse_args()
    if args.action == 'native-probe':
        native_probe()
        return
    if args.action == 'self-test':
        self_test()
        return
    if args.action == 'maintenance':
        if not args.files_dir:
            ap.error('maintenance requires --files-dir; no live directory is selected automatically')
        print(json.dumps(maintenance(args.files_dir, apply=args.apply, keep_days=args.keep_days,
                                    compact_offline=args.compact_ledger_offline, server_now=args.server_now,
                                    ledger_keep_days=args.ledger_keep_days), indent=2))
        return
    if not args.tag:
        ap.error('snapshot/restore/status require --tag')
    sys.exit({"snapshot": snapshot, "restore": restore, "status": status}[args.action](args.tag, args.folder))


if __name__ == "__main__":
    main()
