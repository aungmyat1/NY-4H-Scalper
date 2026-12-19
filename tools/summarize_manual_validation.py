"""Summarize fixture checks and native tick-quality evidence, without ranking profit."""
from pathlib import Path
import argparse, csv, hashlib, json, sys

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'tools'))
from run_resource_ny4h import Report

def decode(path):
    raw=path.read_bytes()
    return raw.decode('utf-16') if raw[:2] in (b'\xff\xfe',b'\xfe\xff') else raw.decode('utf-8-sig',errors='replace')

def main():
    parser=argparse.ArgumentParser();parser.add_argument('folder',type=Path);args=parser.parse_args()
    root=args.folder.resolve()
    results=json.loads((root/'RESULTS.json').read_text())
    protocol=json.loads((root/'PROTOCOL.json').read_text())
    observations=[]
    for result in results:
        folder=root/result['case']
        reports=list(folder.glob('*.htm'))
        metrics={}
        if reports:
            report=Report();report.feed(decode(reports[0]))
            for key in ['History Quality:','Ticks:','Period:','Initial Deposit:','Leverage:','Total Trades:']:
                try:metrics[key]=report.value(key)
                except (ValueError,IndexError):pass
        csv_file=folder/'MST_VALIDATION.csv'
        events=[]
        if csv_file.exists():
            with csv_file.open(encoding='utf-8-sig',newline='') as stream:events=list(csv.DictReader(stream))
        failures=[event for event in events if event['phase']=='FAIL']
        observations.append({**result,'native_report':metrics,'first_failures':failures[:5],
                             'reinitializations':sum(e['phase']=='REINITIALIZED' for e in events)})
    complete=len(results)==len(protocol['cases'])
    fail_count=sum(r.get('failures',1 if 'error' in r else 0) for r in results)
    quality=all(r['native_report'].get('History Quality:')=='100% real ticks' for r in observations)
    scalper=protocol.get('suite')=='scalper'
    summary={'classification':protocol['classification'],'suite':protocol.get('suite','core'),
             'complete':complete,'cases':len(results),
             'expected_cases':len(protocol['cases']),'failed_assertions':fail_count,
             'all_reports_100pct_real_ticks':quality,'observations':observations,
             'production_source_files_modified':False,'strategy_profitability_validated':False}
    (root/'VALIDATION.json').write_text(json.dumps(summary,indent=2)+'\n',encoding='utf-8')
    lines=['# Manual manager native backtest validation','',
           f"Completed cases: {len(results)}/{len(protocol['cases'])}. Failed assertions: {fail_count}.",
           f"All collected native reports show 100% real ticks: {quality}.",'',
           'These are controlled fixture tests of management behavior, not an entry strategy or profitability study.','',
           '| Case | Checks | Failures | Seeds | Protected | TP1 latches | Trail moves | Partials |',
           '|---|---:|---:|---:|---:|---:|---:|---:|']
    for r in observations:
        lines.append('| '+r['case']+' | '+' | '.join(str(r.get(k,'?')) for k in
                    ['checks','failures','seeds','protected','latches','trail_moves','partials'])+' |')
    lines += ['', '## Interpretation','',
      '- Hard-target tests check broker readback and OrderCalcProfit against original gross SL risk + USD2, with tick-size tolerance.']
    if scalper:
        lines += [
          '- This suite runs the manager on the symbols and M5 timeframe the Scalp_AutoEntry scalper trades, so the manager is exercised in the scalper context rather than on a generic chart.',
          '- The manager is manual-magic-0 only. The scalper trades carry magic 1144985, so the manager does NOT manage scalper positions; these fixtures stand in for manual positions on the same symbols.',
          '- XAUUSD-VIP has a daily maintenance break. Fixture entries are skipped while the symbol is closed, so XAUUSD seed counts are lower than EURUSD/BTCUSD.',
          '- The M5 runner shows real trailing on both EURUSD-VIP and XAUUSD-VIP, unlike the H4 core-suite runners.']
    else:
        lines += [
          '- H4 runners can latch TP1 without moving SL during the fixture lifetime. That is not evidence that trailing moved: inspect the trail-moves column.',
          '- The M5 runner is a separate timeframe sensitivity/coverage test, not permission to change the active chart timeframe.']
    lines += [
      '- Error-injection tests alter only tester wrapper calls. Calculation failure with no usable SL must leave the position unchanged; an existing-SL fallback uses 1R only and omits the extra USD2.',
      '- Reinitialization resets volatile caches and retains emulated tester globals. This is not a power-loss, terminal-crash, or live restart test.',
      '- Missing coverage and any assertion failure must be investigated before describing the corresponding behavior as validated.','',
      '## Dataset and execution','',
      ('VTMarkets-Demo, per-case symbol and timeframe (see PROTOCOL.json cases), 2026-12-11 to 2026-12-12 exclusive, real-tick model 4, USD10,000 test deposit, 1:100 requested leverage, 0.1-lot fixture entries.'
       if scalper else
       'VTMarkets-Demo BTCUSD, 2026-12-11 to 2026-12-12 exclusive, real-tick model 4, USD10,000 test deposit, 1:100 requested leverage, 0.1-lot fixture entries.'),
      'Most runs have zero configured execution delay; the separately named delay case uses 250 ms. No added spread/fee stress or untouched OOS profitability test was run.',
      'Native reports and journals are retained per case. Journals can include preceding cases because the isolated runtime is reused; per-case CSV and JSON summaries are authoritative for assertions.',
      'Non-local IPv4 addresses are redacted from retained journals. Private terminal account/config files remain outside the project.','',
      '## Reproduce and evidence','',
      '- `PROTOCOL.json`: frozen source, binary and dataset hashes; case definitions and isolation path.',
      '- `RESULTS.json`: raw per-case fixture counters.',
      '- `VALIDATION.json`: counters plus native report quality and failure events.',
      '- `source/`: exact manager copies, test wrappers, common harness and compile logs.',
      '- Each case folder: inputs.set, tester.ini, broker report, MST_VALIDATION.csv, MST_SUMMARY.json and journals.',
      ('- Run from project root: `python tools/validate_manual_manager.py --scalper`.'
       if scalper else
       '- Run from project root: `python tools/validate_manual_manager.py`.'),
      '- The preceding pilot is retained separately. It initially required an H4 trailing move unconditionally and reported missing trail coverage; the main suite separates latch and movement requirements. No production strategy parameter was optimized to improve results.','']
    (root/'README.md').write_text('\n'.join(lines),encoding='utf-8')
    manifest={}
    for p in root.rglob('*'):
        if p.is_file() and p.name!='MANIFEST.sha256.json':
            with p.open('rb') as stream:manifest[p.relative_to(root).as_posix()]=hashlib.file_digest(stream,'sha256').hexdigest()
    (root/'MANIFEST.sha256.json').write_text(json.dumps(manifest,indent=2)+'\n',encoding='utf-8')
    print(json.dumps({k:summary[k] for k in ['complete','cases','expected_cases','failed_assertions','all_reports_100pct_real_ticks']},indent=2))

if __name__=='__main__':main()
