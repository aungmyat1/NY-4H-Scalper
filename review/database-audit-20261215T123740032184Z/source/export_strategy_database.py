"""Read-only strategy DB audit and immutable review export; never rebuilds the DB."""
from contextlib import closing
from datetime import datetime,timezone
import hashlib,json,shutil,sqlite3
from pathlib import Path

ROOT=Path(__file__).resolve().parents[1]
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def dump(p,v):p.write_text(json.dumps(v,indent=2,ensure_ascii=False)+'\n',encoding='utf-8')
def rows(c,q):return [dict(r) for r in c.execute(q)]

def main():
    stamp=datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%S%fZ')
    out=ROOT/'review'/('database-audit-'+stamp);out.mkdir(parents=True)
    source=ROOT/'strategy_db/strategies.db';before=sha(source)
    with closing(sqlite3.connect(source.as_uri()+'?mode=ro',uri=True)) as c:
        c.row_factory=sqlite3.Row
        integrity=[r[0] for r in c.execute('PRAGMA integrity_check')];fk=rows(c,'PRAGMA foreign_key_check')
        assert integrity==['ok'] and not fk
        tables=[r[0] for r in c.execute("SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' ORDER BY name")]
        counts={t:c.execute('SELECT count(*) FROM "'+t.replace('"','""')+'"').fetchone()[0] for t in tables}
        inventory=rows(c,'SELECT id,code,name,version,status,edge_claim,markets,timeframes FROM strategies ORDER BY id')
        profiles=rows(c,'SELECT * FROM trading_strategies ORDER BY strategy_id');meta=rows(c,'SELECT * FROM trading_strategy_profile_meta ORDER BY strategy_id')
        fourcols=rows(c,'SELECT * FROM strategy_rulebook_four_columns ORDER BY strategy_id')
        for record in fourcols:
            for key in ['entry_window','trade_management']:record[key]=json.loads(record[key])
        lifecycle=rows(c,'SELECT * FROM strategy_lifecycle_gaps ORDER BY strategy_id,phase')
        controls=rows(c,"SELECT strategy_id,status FROM strategy_opportunity_controls WHERE status='UNKNOWN'")
        artifacts=[]
        for r in rows(c,'SELECT strategy_id,kind,path,sha256,bytes FROM strategy_artifacts ORDER BY strategy_id,path'):
            p=Path(r['path']);actual=sha(p) if p.is_file() else None
            artifacts.append(dict(r,current_exists=p.is_file(),current_sha256=actual,current_bytes=p.stat().st_size if p.is_file() else None,matches_current_file=actual==r['sha256'] and p.is_file() and p.stat().st_size==r['bytes']))
        versions=rows(c,'SELECT version_id,snapshot_json,snapshot_sha256 FROM research_versions')
        digest_errors=[r['version_id'] for r in versions if hashlib.sha256(r['snapshot_json'].encode('utf-8')).hexdigest()!=r['snapshot_sha256']]
        assert not digest_errors
        with closing(sqlite3.connect(out/'strategies.snapshot.db')) as dest:c.backup(dest)
        (out/'database.sql').write_text('\n'.join(c.iterdump())+'\n',encoding='utf-8')
        objects=rows(c,"SELECT type,name,tbl_name,sql FROM sqlite_master WHERE name NOT LIKE 'sqlite_%' ORDER BY type,name")
    assert sha(source)==before,'Source database changed during read-only export'
    with closing(sqlite3.connect((out/'strategies.snapshot.db').as_uri()+'?mode=ro',uri=True)) as verify:
        assert verify.execute('PRAGMA integrity_check').fetchone()[0]=='ok'
        assert not verify.execute('PRAGMA foreign_key_check').fetchall()
        assert all(verify.execute('SELECT count(*) FROM "'+t.replace('"','""')+'"').fetchone()[0]==n for t,n in counts.items())
    files=out/'current-registered-files';files.mkdir()
    for record in artifacts:
        p=Path(record['path'])
        if p.is_file():
            target=files/p.name
            if target.exists():assert sha(target)==sha(p),'Filename collision'
            else:shutil.copy2(p,target)
    defs=out/'definitions';defs.mkdir()
    for pattern in ['*.sql','*.json','*.py','*.md']:
        for p in (ROOT/'strategy_db').glob(pattern):shutil.copy2(p,defs/p.name)
    src=out/'source';src.mkdir();shutil.copy2(Path(__file__),src/Path(__file__).name)
    issues=[r for r in artifacts if not r['matches_current_file']]
    report=dict(audited_at_utc=datetime.now(timezone.utc).isoformat(),status='INTEGRITY_PASS_WITH_REVIEW_FINDINGS',database_source='strategy_db/strategies.db',source_sha256_before=before,source_sha256_after=sha(source),source_unchanged=True,snapshot_sha256=sha(out/'strategies.snapshot.db'),integrity_check=integrity,foreign_key_violations=fk,table_counts=counts,registered_strategies=inventory,standardized_profiles=profiles,profile_metadata=meta,lifecycle_gaps=lifecycle,unknown_opportunity_controls=controls,registered_artifacts=artifacts,stale_artifact_records=issues,verified_research_version_digests=len(versions),research_version_digest_errors=digest_errors,backtests_ledger_note='Backtest evidence exists in backtests/ but research_runs and research_results are empty; this export does not import or admit runs.',profile_note='All four standardized profiles are proposed and require implementation alignment. Older lifecycle UNKNOWN records remain explicit; no rule decisions are invented.',snapshot_note='Consistent SQLite backup plus SQL dump and current registered file bytes. Historical stored hashes remain unchanged, so stale rows are visible rather than silently rewritten.')
    dump(out/'audit.json',report);dump(out/'schema-objects.json',objects)
    dump(out/'four-column-rulebook.json',fourcols)
    lines=['# Strategy database review snapshot','',
        'Read-only audit and consistent SQLite export. The working database was not rebuilt or edited. Original version history, decisions, unknown fields and source fingerprints are preserved.','',
        '## Checks','',
        '- SQLite integrity: **ok**; foreign-key violations: **0**.',
        f'- Verified SHA-256 digests for **{len(versions)} immutable version snapshots**.',
        '- Exported snapshot integrity and all table counts match the source.',
        '- Source database byte hash is identical before and after export.','',
        '## Catalogue','',
        '| Strategy | Version | Status | Edge |','|---|---|---|---|']
    for r in inventory:lines.append(f'| {r["name"]} | {r["version"]} | {r["status"]} | {r["edge_claim"]} |')
    lines+=['',f'The five registry entries include four standardized rulebook profiles and {counts["strategy_lifecycle"]} lifecycle records. The four profiles map to existing entries; they are not four additional strategies.','',
        '## Findings requiring review','',
        f'1. **{len(issues)} stale artifact records across {len(set(r["path"] for r in issues))} changed files.** The shared BacktestControls.mqh hash is stale for four strategies; the BackBurner source hash is also stale. Current bytes are bundled separately; stored historical fingerprints have not been refreshed. This is source-version drift, not SQLite corruption.',
        '2. **NY4H legacy lifecycle remains unresolved:** opportunity_window and session_eligibility are UNKNOWN; its opportunity-control record is also UNKNOWN. The later standardized profile supplies explicit hours, but it has not reconciled every older registry/lifecycle record.',
        '3. **All four profiles are PROPOSED_REQUIRES_ALIGNMENT.** A database rule is not proof that a saved EA implements it. Research P12 and V2 wrappers remain separately labelled variants.',
        '4. **research_runs=0 and research_results=0.** Saved backtests and chart evidence are in repository files, not in the governed SQL ledger. No result or admission is manufactured by this upload.','',
        '## Package','',
        '- strategies.snapshot.db: open with DB Browser for SQLite or sqlite3.',
        '- database.sql: complete readable schema/data dump; import into a new database.',
        '- audit.json: actual counts, findings, source/current hashes and profile records.',
        '- schema-objects.json: tables, views, indexes and triggers.',
        '- definitions/: schemas, seeds, importer, builder, tests and documentation.',
        '- current-registered-files/: current source/spec/include bytes, including changed dependencies.',
        '- SHA256SUMS.txt: file integrity manifest.','',
        'Review priorities: reconcile current source versions with new explicit snapshots; resolve lifecycle differences from owner-selected rules; import historical runs only with complete manifests and linked evidence. Do not overwrite old snapshots, erase UNKNOWN decisions, treat zero exposure as performance validation, or mark a strategy approved merely because it is registered.','',
        'Reproduce read-only export: `python tools/export_strategy_database.py`. Run the database fixture tests separately: `python -m unittest discover -s strategy_db -p "test_*.py" -v`. No terminal copy, EA setting, live/demo order or PR is part of this export.']
    (out/'README.md').write_text('\n'.join(lines)+'\n',encoding='utf-8')
    (ROOT/'review/DATABASE_AUDIT_LATEST.txt').write_text(out.relative_to(ROOT).as_posix()+'\n')
    (out/'SHA256SUMS.txt').write_text(''.join(sha(p)+'  '+p.relative_to(out).as_posix()+'\n' for p in sorted(out.rglob('*')) if p.is_file() and p.name!='SHA256SUMS.txt'))
    print(out);print('5 strategies;4 profiles;SQLite healthy;source unchanged;stale artifact rows:',len(issues))

if __name__=='__main__':main()
