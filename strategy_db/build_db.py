"""Atomically migrate, seed, hash source artifacts and snapshot strategy versions."""
from __future__ import annotations
from datetime import datetime, timezone
from contextlib import closing
from pathlib import Path
import sqlite3
import os
import re
from research import file_record, snapshot

ROOT=Path(__file__).resolve().parent
DB_PATH=ROOT/"strategies.db"
EA_SOURCE=ROOT.parent/"ea"/"NY_4H_Range_5M_Reentry_EA.mq5"

# Tables whose contents are fully defined by the seed files. They are cleared
# before re-seeding so a rebuild reproduces the seeds exactly instead of
# accumulating rows that were later removed from a seed. Research ledger tables
# (versions, experiments, runs, results, decisions, artifacts) and the
# validation/trade/audit history are never cleared.
SEED_OWNED_TABLES=("strategy_rules","strategy_parameters","strategy_setups",
    "strategy_evidence","strategy_artifacts","strategy_fit_checks",
    "strategy_sessions","strategy_links","strategy_changelog",
    "strategy_lifecycle","strategy_opportunity_controls")

def read_sql(path):
    """Resolve the original author's seed paths against this checkout."""
    text=Path(path).read_text(encoding="utf-8-sig")
    original_root="E:" + chr(92) + "4NY Sclap"
    local_root=str(ROOT.parent).replace("'", "''")
    text=text.replace(original_root,local_root)
    # On POSIX convert every separator in seed path literals, not just the
    # separator immediately after the original Windows project root.
    if os.sep=="/":
        text=re.sub(re.escape(local_root)+r"\\[^'\r\n]*",
                    lambda match: match.group(0).replace(chr(92),os.sep),text)
    return text

def build(db_path=DB_PATH, seeds=None):
    db_path=Path(db_path)
    if db_path.exists():
        stamp=datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%S%fZ")
        backup=db_path.with_name(db_path.stem+".backup-"+stamp+".db")
        with closing(sqlite3.connect(db_path)) as src, closing(sqlite3.connect(backup)) as dst:
            src.backup(dst)
        print(f"backup: {backup}")
    conn=sqlite3.connect(db_path)
    try:
        conn.execute("PRAGMA foreign_keys=ON")
        schema=[ROOT/"schema.sql", ROOT/"research_schema.sql"]
        seeds=list(sorted(ROOT.glob("seed_*.sql")) if seeds is None else seeds)
        # executescript normally commits pending work. One explicit transaction
        # around all scripts ensures migrations and seeds roll back together.
        # Schema first, then clear seed-owned tables, then re-seed: a rebuild
        # reproduces the seeds exactly and cannot retain rows that a seed no
        # longer defines. Research ledger and audit history are preserved.
        schema_sql="\n".join(read_sql(p) for p in schema)
        seed_sql="\n".join(read_sql(p) for p in seeds)
        # Resolve seeded IDs using the same SQL in an isolated in-memory DB.
        # Refresh only those IDs; unseeded/manual strategy records survive.
        with closing(sqlite3.connect(":memory:")) as seed_probe:
            seed_probe.execute("PRAGMA foreign_keys=ON")
            seed_probe.executescript(schema_sql+"\n"+seed_sql)
            seed_ids=[row[0] for row in seed_probe.execute("SELECT id FROM strategies")]
        if not seed_ids:
            raise ValueError("No strategy seeds resolved; refusing an unscoped rebuild")
        scope=",".join("'"+sid.replace("'","''")+"'" for sid in seed_ids)
        sql=schema_sql
        for table in SEED_OWNED_TABLES:
            sql+=f"\nDELETE FROM {table} WHERE strategy_id IN ({scope});"
        sql+=f"\nDELETE FROM strategy_audit_log WHERE action='SEED' AND strategy_id IN ({scope});\n"
        # Re-establish the UNKNOWN default for any strategy whose seed does not
        # define opportunity controls, so every strategy keeps exactly one row.
        sql+="INSERT OR IGNORE INTO strategy_opportunity_controls(strategy_id) SELECT id FROM strategies;\n"
        sql+="\n".join(read_sql(p) for p in seeds)
        conn.executescript("BEGIN IMMEDIATE;\n"+sql)
        if EA_SOURCE.exists() and conn.execute(
            "SELECT 1 FROM strategies WHERE id='ny-4h-range-5m-reentry'").fetchone():
            f=file_record(EA_SOURCE)
            conn.execute("""INSERT INTO strategy_artifacts
              (strategy_id,kind,path,sha256,bytes) VALUES (?,?,?,?,?)
              ON CONFLICT(strategy_id,path) DO UPDATE SET
              kind=excluded.kind,sha256=excluded.sha256,bytes=excluded.bytes""",
              ("ny-4h-range-5m-reentry","ea_source",f["path"],f["sha256"],f["bytes"]))
        # Refresh every registered local source/spec/dependency before snapshotting.
        artifacts=conn.execute("SELECT id,path FROM strategy_artifacts WHERE kind IN ('ea_source','ea_include','spec','ea_source_original')").fetchall()
        for artifact_id,path in artifacts:
            f=file_record(path)
            conn.execute("UPDATE strategy_artifacts SET sha256=?,bytes=? WHERE id=?",
                         (f["sha256"],f["bytes"],artifact_id))
        missing=conn.execute("""SELECT s.id,p.phase FROM strategies s
          CROSS JOIN lifecycle_phase_types p LEFT JOIN strategy_lifecycle l
          ON l.strategy_id=s.id AND l.phase=p.phase WHERE l.phase IS NULL""").fetchall()
        if missing: raise ValueError(f"Missing lifecycle phases: {missing}")
        for row in conn.execute("SELECT * FROM strategy_lifecycle_gaps"):
            print("UNRESOLVED:",tuple(row))
        ids=[r[0] for r in conn.execute("SELECT id FROM strategies ORDER BY id")]
        for strategy_id in ids: print("snapshot:",snapshot(conn,strategy_id))
        if conn.execute("PRAGMA foreign_key_check").fetchall():
            raise ValueError("Foreign key violations")
        integrity=conn.execute("PRAGMA integrity_check").fetchone()[0]
        if integrity!="ok": raise ValueError(integrity)
        conn.execute("""INSERT INTO strategy_audit_log(actor,action,detail)
          VALUES ('build_db.py','BUILD','Atomic schema/seed migration and immutable snapshots')""")
        conn.commit()
        for table in ("strategies","strategy_lifecycle","research_versions",
                      "research_experiments","research_runs","research_results",
                      "research_decisions"):
            print(table,conn.execute(f"SELECT count(*) FROM {table}").fetchone()[0])
        print("Integrity: ok; no FK violations")
        return ids
    except Exception:
        conn.rollback()
        raise
    finally: conn.close()

if __name__=="__main__":
    build()
