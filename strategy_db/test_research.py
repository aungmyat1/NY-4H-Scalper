"""Research-ledger integrity and migration tests; no MT5 execution."""
import contextlib
from contextlib import closing
import io
import json
from pathlib import Path
import sqlite3
import tempfile
import unittest
import build_db
from research import snapshot, file_record, add_experiment, add_run, add_result, add_decision

ROOT=Path(__file__).resolve().parent
SID="ny-4h-range-5m-reentry"

class ResearchTests(unittest.TestCase):
    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root=Path(self.tmp.name)
        self.db=sqlite3.connect(":memory:")
        self.addCleanup(self.db.close)
        for path in ("schema.sql","research_schema.sql","seed_ny_4h_range_5m_reentry.sql"):
            self.db.executescript((ROOT/path).read_text(encoding="utf-8-sig"))
        for name in ("ea.mq5","ea.ex5","inputs.set","report.html"):
            (self.root/name).write_text("test fixture "+name,encoding="utf-8")
        f=file_record(self.root/"ea.mq5")
        self.db.execute("""INSERT INTO strategy_artifacts(strategy_id,kind,path,sha256,bytes)
          VALUES (?,?,?,?,?)""",(SID,"ea_source",f["path"],f["sha256"],f["bytes"]))
        self.version=snapshot(self.db,SID)
        add_experiment(self.db,dict(experiment_id="e",version_id=self.version,
          hypothesis="Test",change_reason="Baseline",acceptance={"criterion":"fixture only"}))
        self.run=dict(run_id="r",experiment_id="e",version_id=self.version,
          run_type="BACKTEST",split_role="DIAGNOSTIC",manifest=dict(
          terminal_build="test",broker="fixture",server="fixture",symbol="TEST",timeframe="M5",
          tick_model="real ticks",account_currency="USD",account_mode="hedging",
          timezone_schedule="UTC fixture",data_source="fixture",data_coverage="complete fixture",
          period_from="2026-01-01T00:00:00+00:00",period_to="2026-02-01T00:00:00+00:00",
          deposit=10000,leverage=100,symbol_spec=dict(tick_size=.01,point=.01,volume_min=.01,
          volume_max=100,volume_step=.01),cost_model=dict(spread="historical",commission="zero fixture",
          swap="zero fixture",slippage="none fixture",fill_policy="FOK"),
          data_split=dict(training="none",validation="none",holdout="none",
          selection_policy="diagnostic only"),risk_limits=dict(per_trade="0.25%",
          max_positions="1",max_daily_loss="not implemented",disable_conditions="stop test"),
          ea_source=str(self.root/"ea.mq5"),ea_binary=str(self.root/"ea.ex5"),
          inputs_file=str(self.root/"inputs.set")))

    def result(self):
        return dict(run_id="r",outcome="COMPLETED",trade_count=0,net_profit=0,
          currency="USD",max_drawdown_pct=0,notes="fixture",
          artifacts=[dict(artifact_id="report",kind="REPORT",path=str(self.root/"report.html"))],
          evidence_artifact_id="report")

    def test_snapshot_stable_and_immutable(self):
        self.assertEqual(snapshot(self.db,SID),self.version)
        for statement in ("UPDATE research_versions SET label='changed'",
                          "DELETE FROM research_versions"):
            with self.assertRaises(sqlite3.IntegrityError): self.db.execute(statement)
        self.db.execute("UPDATE strategy_parameters SET param_value='changed' WHERE param_key='reward_to_risk'")
        self.assertNotEqual(snapshot(self.db,SID),self.version)
        self.assertEqual(self.db.execute("SELECT count(*) FROM research_versions").fetchone()[0],2)

    def test_replace_cannot_bypass_history_guards(self):
        with self.assertRaises(sqlite3.IntegrityError):
            self.db.execute("""INSERT OR REPLACE INTO research_versions
              SELECT version_id,strategy_id,'tampered',snapshot_json,snapshot_sha256,created_at
              FROM research_versions""")

    def test_manifest_hashes_and_result_evidence(self):
        add_run(self.db,self.run)
        m=json.loads(self.db.execute("SELECT manifest_json FROM research_runs").fetchone()[0])
        self.assertEqual(m["ea_source"]["sha256"],file_record(self.root/"ea.mq5")["sha256"])
        add_result(self.db,self.result())
        self.assertEqual(self.db.execute("SELECT outcome FROM research_run_summary").fetchone()[0],"COMPLETED")
        with self.assertRaises(sqlite3.IntegrityError):
            self.db.execute("UPDATE research_results SET trade_count=3")

    def test_missing_settings_and_changed_source_rejected(self):
        self.run["manifest"].pop("cost_model")
        with self.assertRaises(ValueError): add_run(self.db,self.run)
        self.assertEqual(self.db.execute("SELECT count(*) FROM research_runs").fetchone()[0],0)
        self.run["manifest"]["cost_model"]=dict(spread="a",commission="b",swap="c",slippage="d",fill_policy="e")
        (self.root/"ea.mq5").write_text("changed")
        with self.assertRaises(ValueError): add_run(self.db,self.run)

    def test_experiment_version_mismatch_rejected(self):
        self.db.execute("UPDATE strategy_parameters SET param_value='other' WHERE param_key='reward_to_risk'")
        v=snapshot(self.db,SID)
        self.run["version_id"]=v
        with self.assertRaises(sqlite3.IntegrityError): add_run(self.db,self.run)

    def test_pass_requires_completed_appropriate_run(self):
        add_run(self.db,self.run)
        d=dict(version_id=self.version,stage="BACKTEST",verdict="PASS",reviewer="test",
               rationale="fixture",evidence_path=str(self.root/"report.html"),run_id="r")
        with self.assertRaises(sqlite3.IntegrityError): add_decision(self.db,d)
        add_result(self.db,self.result())
        add_decision(self.db,d)
        d["stage"]="FORWARD"
        with self.assertRaises(sqlite3.IntegrityError): add_decision(self.db,d)

    def test_result_cannot_reference_other_run_evidence(self):
        add_run(self.db,self.run)
        self.run["run_id"]="r2"
        add_run(self.db,self.run)
        self.db.execute("INSERT INTO research_artifacts VALUES ('other','r2','REPORT','x',?,1)",("a"*64,))
        d=self.result()
        d["evidence_artifact_id"]="other"
        with self.assertRaises(sqlite3.IntegrityError): add_result(self.db,d)

    def test_opportunity_requires_all_defined_controls(self):
        with self.assertRaises(sqlite3.IntegrityError):
            self.db.execute("UPDATE strategy_opportunity_controls SET status='DEFINED'")
        self.db.execute("""INSERT INTO strategies(id,code,name,version,status,source)
          VALUES ('new','N','New','1','DRAFT','fixture')""")
        self.assertEqual(self.db.execute("SELECT status FROM strategy_opportunity_controls WHERE strategy_id='new'").fetchone()[0],"UNKNOWN")

    def test_atomic_build_and_repeatability(self):
        path=self.root/"migration.db"
        with contextlib.redirect_stdout(io.StringIO()):
            build_db.build(path)
            build_db.build(path)
        with closing(sqlite3.connect(path)) as conn:
            self.assertEqual(conn.execute("SELECT count(*) FROM research_versions").fetchone()[0],
                             conn.execute("SELECT count(*) FROM strategies").fetchone()[0])
            self.assertEqual(conn.execute("SELECT count(*) FROM strategy_evidence WHERE strategy_id=?", (SID,)).fetchone()[0],4)
        bad=self.root/"seed_bad.sql"
        bad.write_text("UPDATE strategies SET name='CORRUPTED'; INVALID SQL;")
        with contextlib.redirect_stdout(io.StringIO()):
            with self.assertRaises(sqlite3.Error): build_db.build(path,seeds=[bad])
        with closing(sqlite3.connect(path)) as conn:
            self.assertNotEqual(conn.execute("SELECT name FROM strategies").fetchone()[0],"CORRUPTED")
            self.assertEqual(conn.execute("PRAGMA integrity_check").fetchone()[0],"ok")

    def test_rebuild_drops_rows_removed_from_seeds(self):
        """A rebuild must reproduce the seeds, not accumulate stale seed rows."""
        path=self.root/"stale.db"
        with contextlib.redirect_stdout(io.StringIO()): build_db.build(path)
        with closing(sqlite3.connect(path)) as conn:
            conn.execute("""UPDATE strategy_opportunity_controls SET status='DEFINED',
              admission_condition='a',opening_event='b',expiry_rule='c',
              invalidation_rule='d',consumption_rule='e',rearm_rule='f',
              source_ref='stale fixture' WHERE strategy_id=?""",(SID,))
            conn.execute("""INSERT INTO strategy_rules
              (strategy_id,step_no,rule_key,rule_text) VALUES (?,99,'stale','stale fixture')""",(SID,))
            conn.commit()
        with contextlib.redirect_stdout(io.StringIO()): build_db.build(path)
        with closing(sqlite3.connect(path)) as conn:
            self.assertEqual(conn.execute(
              "SELECT status FROM strategy_opportunity_controls WHERE strategy_id=?",(SID,)).fetchone()[0],
              "UNKNOWN")
            self.assertEqual(conn.execute(
              "SELECT count(*) FROM strategy_rules WHERE rule_key='stale'").fetchone()[0],0)
            self.assertEqual(conn.execute(
              "SELECT count(*) FROM strategy_audit_log WHERE action='SEED'").fetchone()[0],1)

    def test_rebuild_preserves_unseeded_manual_strategy(self):
        """A source-seed refresh must not erase unrelated manual records."""
        path=self.root/"unseeded.db"
        with contextlib.redirect_stdout(io.StringIO()): build_db.build(path)
        with closing(sqlite3.connect(path)) as conn:
            conn.execute("PRAGMA foreign_keys=ON")
            conn.execute("""INSERT INTO strategies(id,code,name,version,status,source)
              VALUES ('manual-research','MANUAL','Unseeded research','1','DRAFT','fixture')""")
            conn.execute("""INSERT INTO strategy_rules(strategy_id,step_no,rule_key,rule_text)
              VALUES ('manual-research',1,'custom','Must survive seed rebuild')""")
            conn.execute("""INSERT INTO strategy_audit_log(actor,action,strategy_id,detail)
              VALUES ('fixture','SEED','manual-research','Manual SEED audit must survive')""")
            conn.commit()
        with contextlib.redirect_stdout(io.StringIO()): build_db.build(path)
        with closing(sqlite3.connect(path)) as conn:
            self.assertEqual(conn.execute("""SELECT rule_text FROM strategy_rules
              WHERE strategy_id='manual-research' AND rule_key='custom'""").fetchone()[0],
              "Must survive seed rebuild")
            self.assertEqual(conn.execute("""SELECT count(*) FROM strategy_lifecycle
              WHERE strategy_id='manual-research'""").fetchone()[0],7)
            self.assertEqual(conn.execute("""SELECT count(*) FROM strategy_audit_log
              WHERE action='SEED' AND strategy_id='manual-research'""").fetchone()[0],1)

    def test_rebuild_preserves_research_history(self):
        """Clearing seed-owned tables must not delete the research ledger."""
        path=self.root/"history.db"
        with contextlib.redirect_stdout(io.StringIO()): build_db.build(path)
        with closing(sqlite3.connect(path)) as conn:
            conn.execute("PRAGMA foreign_keys=ON")
            before=conn.execute("SELECT count(*) FROM research_versions").fetchone()[0]
            conn.execute("""INSERT INTO strategy_audit_log(actor,action,detail)
              VALUES ('fixture','MANUAL','must survive rebuild')""")
            conn.commit()
        with contextlib.redirect_stdout(io.StringIO()): build_db.build(path)
        with closing(sqlite3.connect(path)) as conn:
            self.assertEqual(conn.execute("SELECT count(*) FROM research_versions").fetchone()[0],before)
            self.assertEqual(conn.execute(
              "SELECT count(*) FROM strategy_audit_log WHERE action='MANUAL'").fetchone()[0],1)

if __name__=="__main__": unittest.main()
