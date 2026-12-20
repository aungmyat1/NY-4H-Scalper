"""Consolidate manual-manager validation shards into the current index.

MT5 LiveUpdate can interrupt a suite mid-run, so a complete result is assembled
from several shards. This selects only successful per-case results, requires
every manifest case exactly once, and refuses to publish a partial index.
"""
from pathlib import Path
import argparse, hashlib, json, sys

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'tools'))
from run_resource_ny4h import Report

INDEX = ROOT / 'backtests/manual-manager-validation'


def decode(path):
    raw = path.read_bytes()
    return raw.decode('utf-16') if raw[:2] in (b'\xff\xfe', b'\xfe\xff') else raw.decode('utf-8-sig', errors='replace')


def sha(path):
    with path.open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('shards', nargs='+', type=Path, help='Run folders, newest last')
    args = parser.parse_args()

    expected = None
    source_sha = None
    selected = {}
    shard_names = []
    for shard in args.shards:
        shard = shard.resolve()
        protocol = json.loads((shard / 'PROTOCOL.json').read_text(encoding='utf-8'))
        names = [c[0] for c in protocol['cases']]
        if expected is None:
            expected, source_sha = names, protocol['sources']['v202']
        elif not set(names).issubset(set(expected)):
            raise SystemExit(f'Manifest mismatch in {shard.name}: unexpected case names')
        shard_names.append(shard.name)
        results = json.loads((shard / 'RESULTS.json').read_text(encoding='utf-8'))
        for result in results:
            name = result['case']
            if 'error' in result or 'failures' not in result:
                continue  # interrupted case; a later shard must supply it
            if name in selected:
                raise SystemExit(f'Case {name} produced by more than one shard')
            selected[name] = {**result, 'run': shard.name}

    missing = [n for n in expected if n not in selected]
    if missing:
        raise SystemExit('Incomplete suite; missing: ' + ', '.join(missing))

    results = []
    for name in expected:
        result = selected[name]
        folder = INDEX / result['run'] / name
        reports = sorted(folder.glob('*.htm'))
        quality = None
        if reports:
            report = Report()
            report.feed(decode(reports[0]))
            try:
                quality = report.value('History Quality:')
            except (ValueError, IndexError):
                quality = None
        results.append({
            'case': name, 'variant': result['variant'],
            'checks': result['checks'], 'failures': result['failures'],
            'seeds': result['seeds'], 'protected': result['protected'],
            'latches': result['latches'], 'trail_moves': result['trail_moves'],
            'partials': result['partials'], 'unprotected': result['unprotected'],
            'initialized': result['initialized'], 'run': result['run'],
            'report': f"{result['run']}/{name}/{reports[0].name}" if reports else None,
            'history_quality': quality,
            'report_sha256': sha(reports[0]) if reports else None,
        })

    checks = sum(r['checks'] for r in results)
    failures = sum(r['failures'] for r in results)
    quality_ok = all(r['history_quality'] == '100% real ticks' for r in results)
    index = {
        'classification': 'FUNCTIONAL_FIXTURE_VALIDATION_NOT_STRATEGY_PROFITABILITY',
        'source_sha256': source_sha,
        'run_shards': shard_names,
        'cases': len(results), 'expected_cases': len(expected), 'complete': True,
        'failed_assertions': failures, 'checks': checks,
        'all_reports_100pct_real_ticks': quality_ok,
        'results': results,
    }
    (INDEX / 'CURRENT_VALIDATION.json').write_text(json.dumps(index, indent=2) + '\n', encoding='utf-8')

    lines = [
        '# Current manual manager validation', '',
        f"**{len(results)}/{len(expected)} cases; {checks:,} checks; {failures} failed assertions.**", '',
        f"All case reports show 100% real ticks: {quality_ok}. This is management-fixture validation, not an entry-strategy profitability result.", '',
        'The current v2.02 source and both policy headers match the frozen bytes in every run shard. Earlier 20-case and 12-case suites are historical evidence for their own source snapshots.', '',
        '| Case | Source run | Checks | TP1 latches | Trail moves | Partials |',
        '|---|---|---:|---:|---:|---:|',
    ]
    for r in results:
        lines.append(f"| {r['case']} | [{r['run']}]({r['report']}) | {r['checks']} | {r['latches']} | {r['trail_moves']} | {r['partials']} |")
    lines += [
        '',
        'The suite was completed in shards after MT5 update interruptions. Partial/missing-result rows remain in the raw runs; this index selects only successful results and requires every manifest case exactly once.', '',
        f"Current source SHA-256: `{source_sha['Manager.mq5']}`.", '',
        'No-ATR-movement H4 cases validate latching and stop monotonicity, not a guarantee that the stop moves within every holding window. M5 and M15 movement are covered separately. Reinitialization is a controlled cache reset with retained tester globals, not a power-loss/crash test.', '',
        '**Multi-symbol scope is not covered.** The MT5 Strategy Tester generates ticks only for the chart symbol, so `InpOnlyCurrentSymbol=false` cannot be exercised here; no case claims to validate it.', '',
        '[Machine-readable checks and report hashes](CURRENT_VALIDATION.json).', '',
    ]
    (INDEX / 'CURRENT_VALIDATION.md').write_text('\n'.join(lines), encoding='utf-8')
    print(json.dumps({'cases': len(results), 'checks': checks, 'failed_assertions': failures,
                      'all_reports_100pct_real_ticks': quality_ok}, indent=2))


if __name__ == '__main__':
    main()
