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
            self.assertIn('!BusSignalFresh(row,serverNow)', consumer_text)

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


def record_shared_core_result(root: Path, out: Path, protocol: dict, result: dict) -> None:
    """Refresh mutable current indexes, preserving the former v2.02 record verbatim as history."""
    core = root / 'ea/TradeMgmt_Core.mqh'
    if not result.get('passed') or hashlib.sha256(core.read_bytes()).hexdigest() != protocol['shared_core_sha256']:
        raise RuntimeError('Cannot mark a failed or different shared core as current')
    path = root / 'backtests/manual-manager-validation/CURRENT_VALIDATION.json'
    previous = json.loads(path.read_text(encoding='utf-8')) if path.exists() else {}
    legacy = previous.get('legacy_v202_record', previous if previous.get('classification') != 'UNIFIED_TM100_MECHANICAL_VALIDATION' else {})
    relative = out.relative_to(root).as_posix()
    rows = list(csv.DictReader((out / 'Probe_Results.csv').open(encoding='utf-8-sig')))
    parity = next((r['detail'] for r in rows if r['case']=='manual_auto_stop_and_tp_parity'), '')
    wrapper = (root / 'manual_trade_manager/ManualSLTP_1R_PlusCost_Trail_v2/ManualSLTP_1R_PlusCost_Trail_v2.mq5').read_text(encoding='utf-8-sig')
    version = re.search(r'#property version \"([^\"]+)\"', wrapper).group(1)
    record = {'classification': 'UNIFIED_TM100_MECHANICAL_VALIDATION', 'manual_version': version,
              'native_cases': result['cases'], 'failed_assertions': 0, 'native_result': relative+'/RESULT.json',
              'shared_core_sha256': protocol['shared_core_sha256'], 'parity': parity,
              'fixture_limits': protocol['limits'], 'live_deployed': False,
              'legacy_v202_record': legacy}
    path.write_text(json.dumps(record, indent=2)+'\n', encoding='utf-8')
    current = root / 'backtests/manual-manager-validation/CURRENT_VALIDATION.md'
    current.write_text(f'''# Current shared manager validation — TM100 / v{version}

**{result['cases']}/{result['cases']} native mechanical checks passed; zero failed assertions.**

[Native result](../../{relative}/RESULT.json) · [Funnel actions](../../{relative}/Scalp_AutoEntry_Funnel.csv)

This tests the one production `ea/TradeMgmt_Core.mqh` called by both wrappers. Manual fixtures start without stops and receive cash-budget protection. Auto fixtures supply the same SL/TP as an entry EA would, then the core freezes and manages them. Both modes demonstrate BE, full-volume ratchets, identical SL/TP ({parity}), preview without state/broker mutation and foreign-magic exclusion. A second-symbol fixture (ETHUSD, seeded on its first tradable tick) confirms `InpOnlyCurrentSymbol=false` protects every symbol in scope through one instance. Two cutover fixtures confirm a complete legacy `MST2_*` plan is adopted with its frozen prices while an incomplete one is refused and paused without inventing a replacement risk.

Shared core SHA256: `{protocol['shared_core_sha256']}`.

{protocol['limits']}

The default 1.25 ATR attempt verified initial protection/BE/parity but did not observe a ratchet before returning to BE. Its unsuccessful result remains under `shared-core-20261220T155103075965Z`; no production parameter was tuned to claim profitable strategy results. 58 additional pure shared-policy cases cover BUY/SELL symmetry, tick rounding, +1R, BE clearance, monotonic stops and the cost-aware hard-TP overlay (`TMCostTarget`, `TMSpreadOverlayPrice`).

This is not full inherited coverage of the previous manager. Crash/restart, current-wrapper stale/error injection and default-profile ratchet coverage remain pending. This fixture does not deploy files or reload charts. v3.02 account policy is tested natively; the netting-history walk additionally has nine mock-history production-function cases. Native broker-netting and non-USD account execution remain unverified.

## Historical v2.02 evidence

The previous 23-case / 2,309,551-check result applies only to its frozen v2.02 sources in the 20261219 run shards. Its complete record is preserved as `legacy_v202_record` in CURRENT_VALIDATION.json. It does not validate the new v3.01/TM100 implementation. Run `tools/validate_manual_manager.py --legacy-v202` only to reproduce that frozen implementation.
''', encoding='utf-8')
    (current.parent / 'LATEST.txt').write_text(str(out)+'\n', encoding='utf-8')


def native_probe(management: bool = False) -> None:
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
    out = (root / 'backtests/manual-manager-validation' / ('shared-core-' + stamp)) if management else root / 'backtests/scalp-autotentry' / ('bus-native-probe-' + stamp)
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
    core_path = root / 'ea/TradeMgmt_Core.mqh'
    if core_path.exists():
        shutil.copy2(core_path, out / 'TradeMgmt_Core.mqh')
        consumer = consumer.replace('#include "../TradeMgmt_Core.mqh"', '#include "TradeMgmt_Core.mqh"')
    adapter = re.sub(r'\bg_(\w+)', r'a_g_\1', adapter)
    # Both production programs may expose the same configuration names; isolate fixture globals.
    for name in re.findall(r'(?m)^input\s+\w+\s+(Inp\w+)\s*=', adapter):
        if name != 'InpEmitCsv':
            adapter = re.sub(r'\b' + re.escape(name) + r'\b', 'Adapter_' + name, adapter)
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
 CheckProbe(parsedOk && BusSignalFresh(parsed,bar+389) && !BusSignalFresh(parsed,bar+390),"consumer_89_90_second_expiry_boundary");
 CheckProbe(parsedOk && !BusSignalFresh(parsed,bar+299),"consumer_blocks_forming_bar");
 if(ArraySize(fields)==15) {
  fields[14]=Stamp(bar+300+3600); string extended="";
  for(int i=0;i<15;i++) extended+=(i==0?"":",")+fields[i];
  SignalRow limited; CheckProbe(ParseRow(extended,limited) && limited.validUntil==bar+390,"consumer_caps_producer_validity_at_90_seconds");
 }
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
    if management:
        fixture = r'''
CTradeMgmtCore probeManual,probeAuto;
CTrade fixtureTrade;
int probeFile=INVALID_HANDLE,probeFailures=0;
bool seeded=false,finished=false,previewOK=false,initialOK=false,foreignOK=true,volumeOK=true,parityOK=true;
bool manualBE=false,autoBE=false,manualTrail=false,autoTrail=false;
bool multiSymbolOK=false,multiSymbolSeen=false,multiSymbolSeeded=false,btcSeededOK=false,positionsCreatedOK=false;
datetime lastXauAttempt=0,xauSeededAt=0;
double multiAge=-1,btcAge=-1,fxAge=-1;
bool legacySeeded=false,legacyAdoptOK=false,legacyRefuseOK=false,legacyPreviewOK=false;
ulong legacyAdoptId=0,legacyRefuseId=0;
double legacyAdoptSL=0,legacyAdoptTP=0,legacyRefuseBrokerSL=0,legacyRefuseLegacySL=0;
int parityChecks=0;
datetime started=0;
// Reproduces the core's rolling hash so the fixture can address the legacy
// MST2_<login>_<hash>_ namespace the v2.03 manager used.
uint FixtureHash(string value) { uint n=17; for(int i=0;i<StringLen(value);i++) n=n*31+(uint)StringGetCharacter(value,i); return n; }
string LegacyPrefix(ulong id) { return "MST2_"+(string)AccountInfoInteger(ACCOUNT_LOGIN)+"_"+(string)FixtureHash(AccountInfoString(ACCOUNT_SERVER))+"_"+(string)id+"_"; }
string TmPrefix(ulong magic,ulong id) { return "TM100_"+(string)AccountInfoInteger(ACCOUNT_LOGIN)+"_"+(string)FixtureHash(AccountInfoString(ACCOUNT_SERVER))+"_"+(string)magic+"_"+(string)id+"_"; }
ulong FindNewPosition(ulong magic,string sym,ulong excludeA,ulong excludeB) {
 for(int i=0;i<PositionsTotal();i++) {
  ulong t=PositionGetTicket(i); if(t==0) continue;
  if((ulong)PositionGetInteger(POSITION_MAGIC)!=magic || PositionGetString(POSITION_SYMBOL)!=sym) continue;
  ulong id=(ulong)PositionGetInteger(POSITION_IDENTIFIER);
  if(id==excludeA || id==excludeB) continue;
  return id;
 }
 return 0;
}
// Snapshot of every position id present before the legacy fixtures were opened,
// so the new ids can be identified without relying on order or deal numbers.
ulong preLegacyIds[];
void SnapshotPositions() {
 ArrayResize(preLegacyIds,0);
 for(int i=0;i<PositionsTotal();i++) {
  ulong t=PositionGetTicket(i); if(t==0) continue;
  int n=ArraySize(preLegacyIds); ArrayResize(preLegacyIds,n+1);
  preLegacyIds[n]=(ulong)PositionGetInteger(POSITION_IDENTIFIER);
 }
}
bool IsPreLegacy(ulong id) {
 for(int i=0;i<ArraySize(preLegacyIds);i++) if(preLegacyIds[i]==id) return true;
 return false;
}
ulong FindNewMagicZeroPosition(string sym,ulong exclude) {
 for(int i=0;i<PositionsTotal();i++) {
  ulong t=PositionGetTicket(i); if(t==0) continue;
  if((ulong)PositionGetInteger(POSITION_MAGIC)!=0 || PositionGetString(POSITION_SYMBOL)!=sym) continue;
  ulong id=(ulong)PositionGetInteger(POSITION_IDENTIFIER);
  if(id==exclude || IsPreLegacy(id)) continue;
  return id;
 }
 return 0;
}
void CheckProbe(bool passed,string name,string detail="") {
 StringReplace(detail,",",";"); StringReplace(detail,"\r"," "); StringReplace(detail,"\n"," ");
 FileWrite(probeFile,name,passed?1:0,detail); FileFlush(probeFile);
 Print("SHARED_CORE_PROBE ",name," ",passed?"PASS":"FAIL"," ",detail);
 if(!passed) probeFailures++;
}
ulong FindFixture(ulong magic,int side) {
 for(int i=0;i<PositionsTotal();i++) {
  ulong t=PositionGetTicket(i);
  if(t>0 && (ulong)PositionGetInteger(POSITION_MAGIC)==magic &&
     (PositionGetInteger(POSITION_TYPE)==POSITION_TYPE_BUY?1:-1)==side) return t;
 }
 return 0;
}
void FinishProbe() {
 if(finished || !seeded) return; finished=true;
 CheckProbe(positionsCreatedOK,"fixture_positions_created_in_tester_only");
 CheckProbe(previewOK,"preview_does_not_attach_or_freeze");
 CheckProbe(initialOK,"both_modes_attach_initial_sl_and_hard_tp");
 CheckProbe(manualBE,"manual_secures_be_buffer_at_virtual_1r");
 CheckProbe(autoBE,"auto_secures_be_buffer_at_virtual_1r");
 CheckProbe(manualTrail,"manual_trails_beyond_be");
 CheckProbe(autoTrail,"auto_trails_beyond_be");
 CheckProbe(volumeOK,"100_percent_volume_no_partial_reductions");
 CheckProbe(parityOK && parityChecks>0,"manual_auto_stop_and_tp_parity","comparisons="+(string)parityChecks);
 CheckProbe(foreignOK,"foreign_magic_remains_unmodified");
 CheckProbe(multiSymbolSeen && multiSymbolOK,"multi_symbol_scope_manages_every_symbol","symbols="+(string)multiSymbolSeen+" multiAge="+(string)multiAge+" btcAge="+(string)btcAge+" fxAge="+(string)fxAge);
 CheckProbe(legacyAdoptOK,"legacy_mst2_plan_adopted_with_frozen_prices","id="+(string)legacyAdoptId+" brokerSL="+(string)legacyAdoptSL+" brokerTP="+(string)legacyAdoptTP);
 CheckProbe(legacyRefuseOK,"legacy_mst2_incomplete_plan_refused","id="+(string)legacyRefuseId+" brokerSL="+(string)legacyRefuseBrokerSL+" legacySL="+(string)legacyRefuseLegacySL);
 CheckProbe(legacyPreviewOK,"legacy_adoption_preview_does_not_mutate_state");
 CheckProbe(TMManualAccountAllowed(0,42,ACCOUNT_TRADE_MODE_REAL,ACCOUNT_MARGIN_MODE_RETAIL_NETTING,true),"portable_real_netting_account_policy");
 CheckProbe(TMManualAccountAllowed(0,42,ACCOUNT_TRADE_MODE_DEMO,ACCOUNT_MARGIN_MODE_RETAIL_HEDGING,false),"portable_demo_hedging_account_policy");
 CheckProbe(!TMManualAccountAllowed(43,42,ACCOUNT_TRADE_MODE_REAL,ACCOUNT_MARGIN_MODE_RETAIL_HEDGING,true),"portable_optional_login_restriction");
 CheckProbe(!TMManualDealAllowed(DEAL_TYPE_BUY,1144985) && TMCashRisk(10,25)==25,"portable_ownership_and_legacy_cash_policy");
 FileClose(probeFile); probeFile=INVALID_HANDLE;
 Print("SHARED_CORE_PROBE_COMPLETE failures=",probeFailures);
}
int OnInit() {
 if(!MQLInfoInteger(MQL_TESTER)) return INIT_FAILED;
 STM_Config cfg; TMDefaultConfig(cfg); cfg.initial_cash_risk=10; cfg.hard_tp_r=10;
 cfg.atr_mult=0.25; cfg.min_delta_atr=0;
 // Diagnostic tight-gap fixture exercises broker ratchets; production defaults stay 1.25 / 0.25.
 cfg.manual_only=true;
 probeFile=FileOpen("Probe_Results.csv",FILE_WRITE|FILE_CSV|FILE_ANSI,',',CP_UTF8);
 if(probeFile==INVALID_HANDLE) return INIT_FAILED;
 FileWrite(probeFile,"case","passed","detail");
 CheckProbe(probeManual.Init(cfg),"manual_core_initializes");
 cfg.manual_only=false; cfg.initial_cash_risk=0; // AutoEntry requires the supplied broker SL.
 CheckProbe(probeAuto.Init(cfg),"auto_core_initializes");
 CheckProbe(!probeManual.AcquireScope(1154985),"manual_rejects_bus_magic_scope");
 CheckProbe(!probeAuto.AcquireScope(0),"auto_rejects_manual_magic_scope");
 CheckProbe(!probeAuto.AcquireScope(777),"auto_rejects_foreign_magic_scope");
 fixtureTrade.SetAsyncMode(false); fixtureTrade.SetDeviationInPoints(20); fixtureTrade.SetTypeFillingBySymbol("BTCUSD");
 // Multi-symbol scope fixture needs the second symbol selected in the tester.
 SymbolSelect("XAUUSD-VIP",true);
 return INIT_SUCCEEDED;
}
void OnTimer() {}
void OnTick() {
 if(finished) return;
 if(!seeded) {
  bool opened=true;
  fixtureTrade.SetExpertMagicNumber(0);
  opened=fixtureTrade.Buy(0.1,"BTCUSD",0,0,0,"manual fixture buy") && opened;
  opened=fixtureTrade.Sell(0.1,"BTCUSD",0,0,0,"manual fixture sell") && opened;
  // Multi-symbol scope fixture: InpOnlyCurrentSymbol=false must manage a
  // second symbol through the same single instance. ETHUSD is closed at the
  // window open, so it is seeded on the first tick where it is tradable.
  seeded=true; started=TimeCurrent();
  int globalsBefore=GlobalVariablesTotal();
  probeManual.ProcessScope(0,"PROBE_MANUAL",true);
  previewOK=GlobalVariablesTotal()==globalsBefore;
  for(int i=0;i<PositionsTotal();i++) if(PositionGetTicket(i)>0 &&
      (PositionGetDouble(POSITION_SL)!=0 || PositionGetDouble(POSITION_TP)!=0)) previewOK=false;
  probeManual.ProcessScope(0,"PROBE_MANUAL",false);
  double buySL=0,buyTP=0,sellSL=0,sellTP=0;
  ulong buy=FindFixture(0,1),sell=FindFixture(0,-1);
  if(buy>0) { PositionSelectByTicket(buy); buySL=PositionGetDouble(POSITION_SL); buyTP=PositionGetDouble(POSITION_TP); }
  if(sell>0) { PositionSelectByTicket(sell); sellSL=PositionGetDouble(POSITION_SL); sellTP=PositionGetDouble(POSITION_TP); }
  opened=opened && buySL>0 && buyTP>0 && sellSL>0 && sellTP>0;
  fixtureTrade.SetExpertMagicNumber(1154985);
  opened=fixtureTrade.Buy(0.1,"BTCUSD",0,buySL,buyTP,"auto supplied-stop buy") && opened;
  opened=fixtureTrade.Sell(0.1,"BTCUSD",0,sellSL,sellTP,"auto supplied-stop sell") && opened;
  fixtureTrade.SetExpertMagicNumber(777);
  opened=fixtureTrade.Buy(0.1,"BTCUSD",0,0,0,"foreign exclusion fixture") && opened;
  btcSeededOK=opened && PositionsTotal()==5;
  globalsBefore=GlobalVariablesTotal(); probeAuto.ProcessScope(1154985,"PROBE_AUTO",true);
  previewOK=previewOK && GlobalVariablesTotal()==globalsBefore;
 }
 if(!multiSymbolSeeded && TimeCurrent()-lastXauAttempt>=60) {
  // ETHUSD is closed at the window open; seed it on the first tradable tick.
  lastXauAttempt=TimeCurrent();
  fixtureTrade.SetExpertMagicNumber(0);
  fixtureTrade.SetTypeFillingBySymbol("ETHUSD");
  multiSymbolSeeded=fixtureTrade.Buy(0.1,"ETHUSD",0,0,0,"manual multi-symbol fixture");
  if(multiSymbolSeeded) { xauSeededAt=TimeCurrent(); positionsCreatedOK=btcSeededOK && PositionsTotal()==6; }
 }
 if(multiSymbolSeeded && multiAge<0) {
  MqlTick xq; if(SymbolInfoTick("ETHUSD",xq) && xq.time>0) multiAge=(double)(TimeTradeServer()-xq.time);
  MqlTick eq; if(SymbolInfoTick("BTCUSD",eq) && eq.time>0) btcAge=(double)(TimeTradeServer()-eq.time);
  MqlTick fq; if(SymbolInfoTick("EURUSD-VIP",fq) && fq.time>0) fxAge=(double)(TimeTradeServer()-fq.time);
 }
 if(!legacySeeded && multiSymbolSeeded) {
  // Cutover fixture: two magic-0 positions carrying legacy MST2_* plans. One is
  // complete and must be adopted with its frozen prices; one is missing SIDE/TP1
  // and must be refused without inventing a replacement risk.
  legacySeeded=true;
  fixtureTrade.SetExpertMagicNumber(0);
  fixtureTrade.SetTypeFillingBySymbol("BTCUSD");
  SnapshotPositions();
  double bid=SymbolInfoDouble("BTCUSD",SYMBOL_BID);
  int btcDigits=(int)SymbolInfoInteger("BTCUSD",SYMBOL_DIGITS);
  double adoptSL=NormalizeDouble(bid-100,btcDigits);
  double adoptTP=NormalizeDouble(bid+200,btcDigits);
  double refuseSL=NormalizeDouble(bid-150,btcDigits);
  if(fixtureTrade.Buy(0.1,"BTCUSD",0,adoptSL,0,"legacy adopt fixture")) {
   legacyAdoptId=FindNewMagicZeroPosition("BTCUSD",0);
   if(legacyAdoptId>0) {
    PositionSelectByTicket(legacyAdoptId);
    double adoptEntry=PositionGetDouble(POSITION_PRICE_OPEN);
    string lp=LegacyPrefix(legacyAdoptId);
    GlobalVariableSet(lp+"POLICY",1); GlobalVariableSet(lp+"ENTRY",adoptEntry);
    GlobalVariableSet(lp+"SIDE",1); GlobalVariableSet(lp+"V0",0.1);
    GlobalVariableSet(lp+"SL",adoptSL); GlobalVariableSet(lp+"TP1",adoptTP);
    GlobalVariableSet(lp+"CASHR",10); GlobalVariableSet(lp+"CNT",0);
    GlobalVariableSet(lp+"QUOTE",0); GlobalVariableSet(lp+"HIT",0);
    GlobalVariableSet(lp+"PART",0); GlobalVariableSet(lp+"READY",201);
    GlobalVariablesFlush();
   }
  }
  if(fixtureTrade.Buy(0.1,"BTCUSD",0,refuseSL,0,"legacy refuse fixture")) {
   legacyRefuseId=FindNewMagicZeroPosition("BTCUSD",legacyAdoptId);
   if(legacyRefuseId>0) {
    PositionSelectByTicket(legacyRefuseId);
    double refuseEntry=PositionGetDouble(POSITION_PRICE_OPEN);
    string lp=LegacyPrefix(legacyRefuseId);
    // Deliberately incomplete: SIDE, TP1, CNT, QUOTE, HIT and PART are absent.
    GlobalVariableSet(lp+"POLICY",1); GlobalVariableSet(lp+"ENTRY",refuseEntry);
    GlobalVariableSet(lp+"V0",0.1); GlobalVariableSet(lp+"SL",refuseSL);
    GlobalVariableSet(lp+"CASHR",10); GlobalVariableSet(lp+"READY",201);
    GlobalVariablesFlush();
   }
  }
  // Preview must not adopt or freeze anything, even with a valid legacy plan.
  int globalsBeforeLegacy=GlobalVariablesTotal();
  probeManual.ProcessScope(0,"PROBE_MANUAL",true);
  legacyPreviewOK=GlobalVariablesTotal()==globalsBeforeLegacy;
  probeManual.ProcessScope(0,"PROBE_MANUAL",false);
 }
 if(legacySeeded && legacyAdoptId>0 && !legacyAdoptOK) {
  if(PositionSelectByTicket(legacyAdoptId)) {
   legacyAdoptSL=PositionGetDouble(POSITION_SL); legacyAdoptTP=PositionGetDouble(POSITION_TP);
   // Adoption is proven by the TM100 plan carrying the legacy frozen prices.
   string tp=TmPrefix(0,legacyAdoptId), lp=LegacyPrefix(legacyAdoptId);
   if(GlobalVariableCheck(tp+"READY") && GlobalVariableGet(tp+"READY")==100 &&
      GlobalVariableGet(tp+"SL0")==GlobalVariableGet(lp+"SL") &&
      GlobalVariableGet(tp+"TP")==GlobalVariableGet(lp+"TP1")) legacyAdoptOK=true;
  }
 }
 if(legacySeeded && legacyRefuseId>0 && !legacyRefuseOK) {
  if(PositionSelectByTicket(legacyRefuseId)) {
   legacyRefuseBrokerSL=PositionGetDouble(POSITION_SL);
   legacyRefuseLegacySL=GlobalVariableGet(LegacyPrefix(legacyRefuseId)+"SL");
   // Refusal is proven by no TM100 plan and an untouched broker stop.
   if(!GlobalVariableCheck(TmPrefix(0,legacyRefuseId)+"READY") &&
      MathAbs(legacyRefuseBrokerSL-legacyRefuseLegacySL)<0.0000001) legacyRefuseOK=true;
  }
 }
 probeManual.ProcessScope(0,"PROBE_MANUAL",false);
 probeAuto.ProcessScope(1154985,"PROBE_AUTO",false);
 double tick=SymbolInfoDouble("BTCUSD",SYMBOL_TRADE_TICK_SIZE),point=SymbolInfoDouble("BTCUSD",SYMBOL_POINT);
 bool attached=true;
 for(int i=0;i<PositionsTotal();i++) {
  ulong t=PositionGetTicket(i); if(t==0) continue;
  ulong magic=(ulong)PositionGetInteger(POSITION_MAGIC);
  string sym=PositionGetString(POSITION_SYMBOL);
  double sl=PositionGetDouble(POSITION_SL),tp=PositionGetDouble(POSITION_TP),entry=PositionGetDouble(POSITION_PRICE_OPEN);
  if(magic==777) { if(sl!=0 || tp!=0) foreignOK=false; continue; }
  if(magic!=0 && magic!=1154985) continue;
  // The legacy cutover fixtures are asserted separately and must not be folded
  // into the initial-protection or parity checks.
  ulong pid=(ulong)PositionGetInteger(POSITION_IDENTIFIER);
  if(pid==legacyAdoptId || pid==legacyRefuseId) continue;
  if(sym=="ETHUSD") {
   // The multi-symbol fixture must receive the same protection as BTCUSD.
   multiSymbolSeen=true;
   if(sl>0 && tp>0) multiSymbolOK=true;
   continue;
  }
  if(MathAbs(PositionGetDouble(POSITION_VOLUME)-0.1)>0.0000001) volumeOK=false;
  if(sl<=0 || tp<=0) attached=false;
  int side=PositionGetInteger(POSITION_TYPE)==POSITION_TYPE_BUY?1:-1;
  if(sl>0 && side*(sl-entry)>=5*point-tick*0.25) { if(magic==0) manualBE=true; else autoBE=true; }
  if(sl>0 && side*(sl-entry)>5*point+tick) { if(magic==0) manualTrail=true; else autoTrail=true; }
 }
 if(attached && PositionsTotal()==8) initialOK=true;
 for(int side=-1;side<=1;side+=2) {
  ulong m=FindFixture(0,side),a=FindFixture(1154985,side);
  if(m==0 || a==0) continue;
  PositionSelectByTicket(m); double me=PositionGetDouble(POSITION_PRICE_OPEN),ms=PositionGetDouble(POSITION_SL),mt=PositionGetDouble(POSITION_TP);
  PositionSelectByTicket(a); double ae=PositionGetDouble(POSITION_PRICE_OPEN),as=PositionGetDouble(POSITION_SL),at=PositionGetDouble(POSITION_TP);
  if(MathAbs(me-ae)<tick*0.25) {
   parityChecks++; if(MathAbs(ms-as)>tick*0.5 || MathAbs(mt-at)>tick*0.5) parityOK=false;
  }
 }
 if(manualTrail && autoTrail && multiSymbolSeen && multiSymbolOK && TimeCurrent()-started>=60 && parityChecks>=100) { FinishProbe(); ExpertRemove(); }
}
void OnDeinit(const int reason) {
 FinishProbe(); probeManual.Shutdown(); probeAuto.Shutdown();
 // Fixture cleanup only. Neither production manager contains an entry/close/partial API.
 for(int i=PositionsTotal()-1;i>=0;i--) { ulong t=PositionGetTicket(i); if(t>0) fixtureTrade.PositionClose(t); }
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
    protocol = {'classification': 'ISOLATED_SHARED_MANAGEMENT_PROBE' if management else 'ISOLATED_MECHANICAL_PROBE_NOT_STRATEGY_BACKTEST',
                'adapter_sha256': digest(adapter_path), 'consumer_sha256': digest(consumer_path),
                'fixture_sha256': digest(native), 'runtime': str(runtime),
                'shared_core_sha256': digest(core_path) if core_path.exists() else None,
                'live_terminal_modified': False, 'auto_trading_hard_disabled': True,
                'limits': ('Tester-only fixture entries, USD10 initial price risk, 10R hard TP, diagnostic M5/14/0.25 ATR with zero ATR minimum delta to exercise ratchets, BE5 points. Production defaults remain 1.25 ATR/0.25 delta. Not strategy profitability or live chart validation.' if management else 'Native same-program file handle contention/reopen; not two charts or an OS crash. Synthetic entry, not real strategy detection or execution.')}
    (out / 'PROTOCOL.json').write_text(json.dumps(protocol, indent=2) + '\n', encoding='utf-8')
    for name in ['terminal64.exe', 'metatester64.exe']:
        shutil.copy2(install / name, runtime / name)
    (runtime / 'config').mkdir()
    for name in ['accounts.dat', 'servers.dat', 'common.ini']:
        shutil.copy2(cache / 'config' / name, runtime / 'config' / name)
    # Private runtime credentials are never copied to workspace evidence.
    for rel in ['symbols', 'history/BTCUSD', 'history/ETHUSD']:
        shutil.copytree(cache / 'bases/VTMarkets-Demo' / rel, runtime / 'bases/VTMarkets-Demo' / rel)
    for sym in ['BTCUSD', 'ETHUSD']:
        ticks = runtime / 'bases/VTMarkets-Demo/ticks' / sym
        ticks.mkdir(parents=True)
        for name in ['202611.tkc', '202612.tkc', 'ticks.dat']:
            source = cache / 'bases/VTMarkets-Demo/ticks' / sym / name
            if source.exists():
                shutil.copy2(source, ticks / name)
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
        existing = list(runtime.glob('Tester/Agent-*/MQL5/Files/Probe_Results.csv'))
        if existing:
            with existing[0].open(encoding='utf-8-sig') as stream:
                rows = list(csv.DictReader(stream))
            if not management or any(r['case']=='fixture_positions_created_in_tester_only' for r in rows):
                break
            shutil.copy2(existing[0],out/'warmup_probe_results.csv')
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
    expected = 23 if management else 18
    passed = len(results)==expected and all(row['passed'] == '1' for row in results)
    summary = {'passed': passed, 'cases': len(results), 'failures': [r for r in results if r['passed'] != '1'],
               'files': copied, 'live_terminal_modified': False, 'limits': protocol['limits']}
    (out / 'RESULT.json').write_text(json.dumps(summary, indent=2) + '\n', encoding='utf-8')
    if management and passed:
        record_shared_core_result(root, out, protocol, summary)
    print(json.dumps(summary, indent=2), flush=True)
    if not passed:
        raise SystemExit('Native probe did not pass. Inspect evidence: ' + str(out))


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("action", choices=["snapshot", "restore", "status", "maintenance", "self-test", "native-probe", "shared-core-probe"])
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
    if args.action in ('native-probe', 'shared-core-probe'):
        native_probe(args.action == 'shared-core-probe')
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
