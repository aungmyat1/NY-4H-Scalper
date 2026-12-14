"""Read-only integrity check for the frozen GitHub review export.

Does not start MetaEditor, MT5, Strategy Tester, or mutate the SQLite snapshot.
"""
from __future__ import annotations

from datetime import datetime, timedelta, timezone
import hashlib
import json
from pathlib import Path
import sqlite3
from zoneinfo import ZoneInfo

ROOT = Path(__file__).resolve().parents[1]
REVIEW = ROOT / "review"
PACKAGE = REVIEW / "package"
DATABASE = REVIEW / "database" / "strategies.snapshot.db"
EXPECTED = {
    "ny-4h-range-5m-reentry",
    "pivot-ema-rsi-scalper-v148",
    "btc-scalp-bias-v300",
    "tcg-backburner-btc-m5-research",
}


def verify_hash_manifest():
    lines = (REVIEW / "MANIFEST.sha256").read_text(encoding="utf-8-sig").splitlines()
    assert lines, "Empty review SHA256 manifest"
    for row in lines:
        expected_hash, relative = row.split("  ", 1)
        path = (REVIEW / relative).resolve()
        assert path.is_relative_to(REVIEW.resolve()), f"Escaped review directory: {relative}"
        assert path.is_file(), f"Missing exported artifact: {relative}"
        actual = hashlib.sha256(path.read_bytes()).hexdigest()
        assert actual == expected_hash.lower(), f"SHA256 mismatch: {relative}"
    print(f"PASS: {len(lines)} exported SHA256 artifacts verified")


def verify_database():
    assert DATABASE.is_file(), "Missing database snapshot"
    conn = sqlite3.connect(DATABASE.resolve().as_uri() + "?mode=ro", uri=True)
    try:
        conn.execute("PRAGMA foreign_keys=ON")
        assert conn.execute("PRAGMA integrity_check").fetchone()[0] == "ok"
        assert conn.execute("PRAGMA foreign_key_check").fetchall() == []
        records = dict(conn.execute("SELECT id,status FROM strategies"))
        active = {sid for sid, status in records.items()
                  if status not in ("PARKED", "RETIRED")}
        assert active == EXPECTED, f"Actual active set differs: {active}"
        assert records.get("fxa-ema8-21-m5-pullback") == "PARKED"
        inventory = json.loads((PACKAGE / "inventory.json").read_text(encoding="utf-8"))
        assert {x["strategy_id"] for x in inventory} == active
        for item in inventory:
            sid = item["strategy_id"]
            count = conn.execute(
                "SELECT count(*) FROM strategy_lifecycle WHERE strategy_id=?", (sid,)
            ).fetchone()[0]
            assert count == 7, f"{sid}: expected exactly seven lifecycle phases, got {count}"
            version = conn.execute(
                "SELECT snapshot_sha256 FROM research_versions WHERE version_id=?",
                (item["version_id"],)
            ).fetchone()
            assert version is not None, f"Unregistered version: {sid}"
            gaps = list(conn.execute(
                "SELECT phase,status FROM strategy_lifecycle_gaps WHERE strategy_id=?",
                (sid,)
            ))
            print(f"STRATEGY: {sid} DB status={records[sid]} lifecycle=7 gaps={gaps}")
        for table in ("research_runs", "research_results"):
            count = conn.execute(f"SELECT count(*) FROM {table}").fetchone()[0]
            assert count == 0, f"{table} has unexpected records: {count}"
        print("PASS: SQLite integrity, FK, active/PARKED lifecycle, version linkage and empty runs/results")
    finally:
        conn.close()


def verify_packages():
    inventory = json.loads((PACKAGE / "inventory.json").read_text(encoding="utf-8"))
    settings = json.loads((PACKAGE / "comparison_settings.json").read_text(encoding="utf-8"))
    assert settings["symbol"] == "BTCUSD"
    assert settings["timeframe"] == "M5"
    assert settings["deposit"] == 100
    assert settings["leverage"] == 500
    assert settings["fixed_lots"] == 0.1
    for item in inventory:
        sid = item["strategy_id"]
        folder = PACKAGE / sid
        src_name = item["source"].replace("\\", "/").split("/")[-1]
        assert (ROOT / "ea" / src_name).read_bytes() == (folder / src_name).read_bytes()
        assert (ROOT / "ea" / "BacktestControls.mqh").read_bytes() == (
            folder / "BacktestControls.mqh").read_bytes()
        assert (folder / Path(src_name).with_suffix(".ex5").name).is_file()
        raw_log = (folder / "compile.log").read_bytes()
        log = raw_log.decode("utf-16") if raw_log.startswith((b"\\xff\\xfe", b"\\xfe\\xff")) else raw_log.decode("utf-8-sig")
        assert "Result: 0 errors, 0 warnings" in log, sid
        ini = (folder / "tester.ini").read_text(encoding="utf-8-sig")
        preset = (folder / "comparison.set").read_text(encoding="utf-8-sig")
        assert "Symbol=BTCUSD" in ini and "Period=M5" in ini and "Model=4" in ini
        assert "InpBTEnable=true" in preset and "InpBTFixedLots=0.1" in preset
        assert "InpBTWindowStart=2026.12.11 15:00:00" in preset
        assert "InpBTWindowEnd=2026.12.11 23:00:00" in preset
        draft = json.loads((folder / "run-manifest.DRAFT.json").read_text(encoding="utf-8"))
        assert draft["version_id"] == item["version_id"]
        assert draft["manifest"]["symbol_spec"]["tick_size"] == 0.0
        print(f"PACKAGE: {sid} copied source parity PASS, compile-log PASS, manifest admission BLOCKED (raw tick_size=0)")
    print("PASS: exported source copies, captured compilation logs and presets (not fresh MetaEditor compilation)")


def verify_session():
    ny = ZoneInfo("America/New_York")
    broker = timezone(timedelta(hours=2))
    start = datetime(2026, 12, 11, 8, 0, tzinfo=ny)
    end = datetime(2026, 12, 11, 16, 0, tzinfo=ny)
    assert start.utcoffset() == timedelta(hours=-5)
    assert (start.astimezone(broker).hour, end.astimezone(broker).hour) == (15, 23)
    print("PASS: Dec 11 NY 08:00-16:00 EST = 15:00-23:00 fixed UTC+2 (historical server offset independent)")


if __name__ == "__main__":
    verify_hash_manifest()
    verify_database()
    verify_packages()
    verify_session()
    print("EXPORT VERIFIED; research run admission, MT5 runtime and performance NOT validated")
