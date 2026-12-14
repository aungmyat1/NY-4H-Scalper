"""Validate lifecycle migration, defaults, constraints and seed repeatability."""
import sqlite3
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent

class LifecycleTests(unittest.TestCase):
    def setUp(self):
        self.db = sqlite3.connect(":memory:")
        self.db.executescript((ROOT / "schema.sql").read_text(encoding="utf-8"))
        self.seed = (ROOT / "seed_ny_4h_range_5m_reentry.sql").read_text(encoding="utf-8")
        self.db.executescript(self.seed)

    def tearDown(self):
        self.db.close()

    def test_new_strategy_gets_seven_explicit_unknowns(self):
        self.db.execute("""INSERT INTO strategies
          (id,code,name,version,status,source)
          VALUES ('new','NEW','New','1','DRAFT','test')""")
        self.assertEqual(self.db.execute("""SELECT count(*) FROM strategy_lifecycle
          WHERE strategy_id='new' AND status='UNKNOWN'""").fetchone()[0], 7)

    def test_reseed_preserves_history_and_evidence_count(self):
        self.db.execute("""INSERT INTO strategy_validation_runs(strategy_id,run_id)
          VALUES ('ny-4h-range-5m-reentry','retention-test')""")
        self.db.commit()
        self.db.executescript(self.seed)
        self.assertEqual(self.db.execute("SELECT count(*) FROM strategy_validation_runs").fetchone()[0], 1)
        self.assertEqual(self.db.execute("SELECT count(*) FROM strategy_evidence").fetchone()[0], 4)
        self.assertEqual(self.db.execute("SELECT count(*) FROM strategy_lifecycle").fetchone()[0], 7)

    def test_unresolved_decisions_are_visible(self):
        phases = {r[0] for r in self.db.execute("SELECT phase FROM strategy_lifecycle_gaps")}
        self.assertEqual(phases, {"opportunity_window", "session_eligibility"})

    def test_constraints_and_missing_phase_detection(self):
        with self.assertRaises(sqlite3.IntegrityError):
            self.db.execute("UPDATE strategy_lifecycle SET status='READY'")
        with self.assertRaises(sqlite3.IntegrityError):
            self.db.execute("UPDATE strategy_lifecycle SET specification=' '")
        self.db.execute("DELETE FROM strategy_lifecycle WHERE phase='execution'")
        self.assertIn(("execution","MISSING"), self.db.execute(
            "SELECT phase,status FROM strategy_lifecycle_gaps").fetchall())

    def test_sourced_candidate_has_all_features_and_explicit_provenance(self):
        self.db.executescript((ROOT / "research_schema.sql").read_text(encoding="utf-8-sig"))
        self.db.executescript((ROOT / "seed_fxa_ema821_m5.sql").read_text(encoding="utf-8"))
        sid="fxa-ema8-21-m5-pullback"
        self.assertEqual(self.db.execute(
            "SELECT count(*) FROM strategy_lifecycle WHERE strategy_id=? AND status='DEFINED'",
            (sid,)).fetchone()[0],7)
        self.assertEqual(self.db.execute(
            "SELECT status FROM strategies WHERE id=?",(sid,)).fetchone()[0],"PARKED")
        controls=self.db.execute(
            "SELECT status,rearm_rule FROM strategy_opportunity_controls WHERE strategy_id=?",
            (sid,)).fetchone()
        self.assertEqual(controls[0],"DEFINED")
        self.assertIn("PROPOSED",controls[1])
        self.assertEqual(self.db.execute(
            "SELECT count(*) FROM strategy_artifacts WHERE strategy_id=? AND kind='ea_source'",
            (sid,)).fetchone()[0],0)

    def test_external_trader_record_distinguishes_source_from_project_rules(self):
        self.db.executescript((ROOT/"research_schema.sql").read_text(encoding="utf-8-sig"))
        self.db.executescript((ROOT/"seed_tcg_backburner_btc_m5.sql").read_text(encoding="utf-8"))
        sid="tcg-backburner-btc-m5-research"
        record=self.db.execute("SELECT status,source,source_ref FROM strategies WHERE id=?",(sid,)).fetchone()
        self.assertEqual(record[0],"DRAFT")
        self.assertIn("Dan McDermitt",record[1])
        self.assertIn("chartguys.com",record[2])
        self.assertEqual(self.db.execute(
            "SELECT count(*) FROM strategy_lifecycle WHERE strategy_id=?",(sid,)).fetchone()[0],7)
        confirmation=self.db.execute(
            "SELECT specification FROM strategy_lifecycle WHERE strategy_id=? AND phase='entry_confirmation'",(sid,)).fetchone()[0]
        self.assertIn("PROJECT ADDITION",confirmation)
        self.assertEqual(self.db.execute(
            "SELECT direction FROM strategy_setups WHERE strategy_id=?",(sid,)).fetchone()[0],"LONG")

    def test_schema_migration_is_repeatable(self):
        self.db.executescript((ROOT / "schema.sql").read_text(encoding="utf-8"))
        self.assertEqual(self.db.execute("SELECT count(*) FROM strategy_lifecycle").fetchone()[0], 7)
        self.assertEqual(self.db.execute("PRAGMA foreign_key_check").fetchall(), [])

if __name__ == "__main__":
    unittest.main()
