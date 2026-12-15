"""Additive profile import, mapping, windows and immutable-ledger regression tests."""
import contextlib
from contextlib import closing
import copy
import hashlib
import io
import json
from pathlib import Path
import sqlite3
import tempfile
import unittest

import build_db
import import_standardized_profiles as profiles

ROOT=Path(__file__).resolve().parent


class StandardizedProfilesTests(unittest.TestCase):
    def setUp(self):
        self.conn=sqlite3.connect(":memory:")
        self.addCleanup(self.conn.close)
        self.conn.execute("PRAGMA foreign_keys=ON")
        for name in ["schema.sql","research_schema.sql","standardized_schema.sql"]:
            self.conn.executescript((ROOT/name).read_text(encoding="utf-8"))
        ids=[parent for parent,_ in profiles.MAP.values()]+["fxa-ema8-21-m5-pullback"]
        for i,sid in enumerate(ids):
            self.conn.execute("INSERT INTO strategies(id,code,name,version,status,source) VALUES(?,?,?,?,?,?)",
                (sid,"CODE"+str(i),sid,"fixture","PARKED" if i==4 else "DRAFT","fixture"))
        self.conn.execute("INSERT INTO research_versions(version_id,strategy_id,label,snapshot_json,snapshot_sha256) VALUES(?,?,?,?,?)",
                          ("immutable-fixture",ids[0],"fixture",'{"preserve":true}',"a"*64))
        self.conn.commit()
        self.rows=json.loads((ROOT/"standardized_strategies.json").read_text(encoding="utf-8"))
        self.sha=hashlib.sha256((ROOT/"standardized_strategies.json").read_bytes()).hexdigest()

    def apply(self):
        with self.conn:
            return profiles.apply_profiles(self.conn,self.rows,self.sha)

    def test_four_profiles_link_existing_five_without_changing_core_or_ledger(self):
        tables=["strategies","strategy_lifecycle","research_versions"]
        before={t:self.conn.execute("SELECT * FROM "+t+" ORDER BY rowid").fetchall() for t in tables}
        self.assertEqual(self.apply(),4)
        for table in tables:
            self.assertEqual(before[table],self.conn.execute("SELECT * FROM "+table+" ORDER BY rowid").fetchall())
        self.assertEqual(self.conn.execute("SELECT count(*) FROM trading_strategies").fetchone()[0],4)
        self.assertEqual(self.conn.execute("PRAGMA foreign_key_check").fetchall(),[])

    def test_import_is_idempotent_without_duplicate_audit(self):
        self.assertEqual(self.apply(),4)
        before=list(self.conn.iterdump())
        self.assertEqual(self.apply(),0)
        self.assertEqual(before,list(self.conn.iterdump()))

    def test_four_columns_are_structured_and_risk_is_supplied_cap(self):
        self.apply()
        row=self.conn.execute("SELECT entry_window,trigger,confirmation,trade_management FROM strategy_rulebook_four_columns WHERE strategy_id='ny4h_fakeout'").fetchone()
        window=json.loads(row[0]);management=json.loads(row[3])
        self.assertEqual(window["htf_regime_gate"],self.rows[0]["htf_context_gate"])
        self.assertEqual(window["clock_windows"][0]["start_minute"],240)
        self.assertEqual(window["clock_windows"][0]["end_minute_exclusive"],960)
        self.assertEqual(management["max_risk_pct"],0.5)
        self.assertTrue(all(k in management for k in ["SL","TP","Exit"]))

    def test_targeted_ny_update_leaves_other_profiles_and_provenance_untouched(self):
        self.apply()
        tables=['trading_strategies','trading_strategy_profile_meta','trading_strategy_entry_windows']
        before={t:self.conn.execute("SELECT * FROM "+t+" WHERE strategy_id!='ny4h_fakeout' ORDER BY rowid").fetchall() for t in tables}
        rows=copy.deepcopy(self.rows)
        rows[0]['stop_loss_rule']+=' (fixture update)'
        with self.conn:
            changed=profiles.apply_profiles(self.conn,rows,'c'*64,['ny4h_fakeout'])
        self.assertEqual(changed,1)
        for t in tables:
            self.assertEqual(before[t],self.conn.execute("SELECT * FROM "+t+" WHERE strategy_id!='ny4h_fakeout' ORDER BY rowid").fetchall())
        self.assertEqual(profiles.apply_profiles(self.conn,rows,'c'*64,['ny4h_fakeout']),0)

    def test_ny_first_four_hours_and_fixed_2r_are_explicit(self):
        self.apply()
        r=self.conn.execute("SELECT htf_context_gate,entry_window_est,blocked_window_est,trigger_rule,confirmation_rule,take_profit_rule FROM trading_strategies WHERE strategy_id='ny4h_fakeout'").fetchone()
        self.assertIn('00:00-04:00',r[0]);self.assertEqual(r[1],'04:00-16:00');self.assertEqual(r[2],'00:00-04:00')
        self.assertIn('closes outside',r[3]);self.assertIn('closes back inside',r[4]);self.assertIn('2x SL (2R)',r[5])
        self.assertNotIn('structure',r[4]);self.assertNotIn('midpoint',r[5])

    def test_pivot_split_windows_and_full_day_backburner(self):
        self.apply()
        result=self.conn.execute("SELECT start_minute,end_minute FROM trading_strategy_entry_windows WHERE strategy_id='pivot_market_variant' ORDER BY window_no").fetchall()
        self.assertEqual(result,[(420,570),(635,840)])
        self.assertEqual(self.conn.execute("SELECT start_minute,end_minute FROM trading_strategy_entry_windows WHERE strategy_id='backburner_rsi_pullback'").fetchall(),[(0,1440)])
        btc=json.loads(self.conn.execute("SELECT trade_management FROM strategy_rulebook_four_columns WHERE strategy_id='btc_bias_20bar_sweep'").fetchone()[0])
        bb=json.loads(self.conn.execute("SELECT trade_management FROM strategy_rulebook_four_columns WHERE strategy_id='backburner_rsi_pullback'").fetchone()[0])
        self.assertIn("Time-stop",btc['Exit']['time_stop_rule'])
        self.assertEqual(bb['Exit']['setup_expiry_hours'],3.0)

    def test_unknown_asian_window_and_trailing_ambiguity_recorded(self):
        self.apply()
        asian=self.conn.execute("SELECT unresolved_json FROM trading_strategy_profile_meta WHERE strategy_id='btc_bias_20bar_sweep'").fetchone()[0]
        trailing=self.conn.execute("SELECT unresolved_json FROM trading_strategy_profile_meta WHERE strategy_id='backburner_rsi_pullback'").fetchone()[0]
        self.assertIn("unspecified",asian)
        self.assertIn("freeze_stop_after_entry",trailing)
        self.assertEqual(self.conn.execute("SELECT implementation_status FROM trading_strategy_profile_meta GROUP BY implementation_status").fetchall(),[("PROPOSED_REQUIRES_ALIGNMENT",)])

    def test_invalid_duplicate_and_nonfinite_risk_rejected_before_writes(self):
        for mutate in [lambda r:r.__setitem__(1,copy.deepcopy(r[0])),
                       lambda r:r[0]["risk_gates"].__setitem__("max_risk_pct",float("nan")),
                       lambda r:r[0]["risk_gates"].__setitem__("allow_neutral_htf",1),
                       lambda r:r[0].__setitem__("entry_window_est","11:00-15:30")]:
            rows=copy.deepcopy(self.rows);mutate(rows)
            with self.assertRaises(ValueError):
                profiles.apply_profiles(self.conn,rows,self.sha)
        self.assertEqual(self.conn.execute("SELECT count(*) FROM trading_strategies").fetchone()[0],0)

    def test_unrelated_profile_is_preserved(self):
        self.apply()
        names=[r[1] for r in self.conn.execute("PRAGMA table_info(trading_strategies)")]
        row=list(self.conn.execute("SELECT * FROM trading_strategies WHERE strategy_id='ny4h_fakeout'").fetchone());row[0]="manual-other-profile"
        self.conn.execute("INSERT INTO trading_strategies VALUES("+",".join("?" for _ in names)+")",row)
        self.conn.commit()
        self.assertEqual(self.apply(),0)
        self.assertEqual(tuple(row),self.conn.execute("SELECT * FROM trading_strategies WHERE strategy_id='manual-other-profile'").fetchone())

    def test_missing_parent_rolls_back_schema_and_preserves_database(self):
        with tempfile.TemporaryDirectory() as d:
            path=Path(d)/"missing.db"
            with closing(sqlite3.connect(path)) as conn:
                conn.executescript((ROOT/"schema.sql").read_text(encoding="utf-8"))
            with self.assertRaisesRegex(ValueError,"parent strategy missing"):
                profiles.import_database(path,ROOT/"standardized_strategies.json")
            with closing(sqlite3.connect(path)) as conn:
                self.assertIsNone(conn.execute("SELECT name FROM sqlite_master WHERE name='trading_strategies'").fetchone())
            self.assertEqual(len(list(Path(d).glob('*.before-standardized-*.db'))),1)

    def test_rebuild_preserves_imported_profiles(self):
        with tempfile.TemporaryDirectory() as d:
            path=Path(d)/"rebuild.db"
            with contextlib.redirect_stdout(io.StringIO()):
                build_db.build(path)
            profiles.import_database(path,ROOT/"standardized_strategies.json")
            with contextlib.redirect_stdout(io.StringIO()):
                build_db.build(path)
            with closing(sqlite3.connect(path)) as conn:
                self.assertEqual(conn.execute("SELECT count(*) FROM trading_strategies").fetchone()[0],4)
                self.assertEqual(conn.execute("SELECT count(*) FROM trading_strategy_profile_meta").fetchone()[0],4)
                self.assertEqual(conn.execute("PRAGMA foreign_key_check").fetchall(),[])


if __name__=="__main__":
    unittest.main()
