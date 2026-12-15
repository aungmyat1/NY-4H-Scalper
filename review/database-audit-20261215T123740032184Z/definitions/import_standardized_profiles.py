"""Import four supplied profiles additively; never promote strategy/test status."""
import argparse
from contextlib import closing
from datetime import datetime, timezone
import hashlib
import json
import math
import re
from pathlib import Path
import sqlite3

ROOT = Path(__file__).resolve().parent
MAP = {
 "ny4h_fakeout": ("ny-4h-range-5m-reentry", [(240,960)]),
 "pivot_market_variant": ("pivot-ema-rsi-scalper-v148", [(420,570),(635,840)]),
 "btc_bias_20bar_sweep": ("btc-scalp-bias-v300", [(180,960)]),
 "backburner_rsi_pullback": ("tcg-backburner-btc-m5-research", [(0,1440)]),
}
DIFFERENCES = {
 "ny4h_fakeout": ["Current owner profile restores NY00:00-04:00 reference and04:00-16:00 eligibility; V2 still uses08:00-12:00 reference and post-noon entries",
   "Requested outside close then subsequent inside close; V2 accepts wick-only sweeps and additionally requires a minor structure break within3 bars",
   "Requested fixed2R target; V2 NY target remains range midpoint or opposite boundary",
   "Original pre-V2 NY4H already used00:00-04:00 and a2R target. Its historical target was not reached before the configured16:00 cutoff",
   "Optional1R partial is stored as an unselected option, not enabled by this database update"],
 "pivot_market_variant": ["Requested07:00-09:30 and10:35-14:00 NY; V2 uses08:00-16:00 with the same open exclusion",
   "Requested14:00 cutoff; V2 uses60-minute hold/16:00 cutoff",
   "Requested Daily/Weekly pivots; V2 uses prior broker-D1 pivots only",
   "Requested H1/Pivot swing stop; V2 uses pivot plus previous5 M5 extremes",
   "V2 additionally requires directional M5 EMA/RSI; its wick rejection does not implement an engulfing-only alternative",
   "Optional1R partial/breakeven is not implemented in Pivot V2"],
 "btc_bias_20bar_sweep": ["Requested03:00-16:00 plus active Asian trend; V2 uses08:00-16:00 only",
   "V2 selects fixed2R with30-minute stall check and60-minute maximum hold; requested opposing-liquidity alternative is not selected"],
 "backburner_rsi_pullback": ["Requested24/7 event eligibility with no session cutoff; V2 still gates entries08:00-16:00 NY and exits at16:00/60-minute hold",
   "Requested high-volume strong impulse; V2 defines strength by H1 ATR range and does not verify high volume",
   "V2 selects RSI40 for strong contexts,0.25 M5 ATR key-level proximity, half at1R and a2R runner; incoming text leaves alternatives open"],
}
UNRESOLVED = {
 "ny4h_fakeout": ["Uncensored Trader screenshot/video attribution is user-supplied; original media was not independently inspected",
   "16:00 cutoff and risk/spread caps are retained project conventions, not independently verified screenshot rules",
   "Select whether optional1R partial is enabled, and freeze exact buffer and setup expiry definitions"],
 "pivot_market_variant": ["Select daily versus weekly pivot construction and exact H1 swing lookback",
   "Select pin-bar versus engulfing definition, target and optional partial/breakeven policy"],
 "btc_bias_20bar_sweep": ["Active Asian trend hours/regime algorithm are unspecified; do not invent an extra clock window",
   "Select structural target versus2R and exact stall condition"],
 "backburner_rsi_pullback": ["Define high-volume threshold and choose35 versus40 strong-impulse RSI threshold",
   "Define bounce/resistance scale-out event and exact fading/expiry rules",
   "Clarify freeze_stop_after_entry=true versus higher-low trailing: preserve the supplied flag without interpreting it as a ban on tightening"],
}
RISK_KEYS = ("allow_neutral_htf","max_risk_pct","max_spread_to_sl_pct","max_impulse_age_hrs","freeze_stop_after_entry")
TEXT_KEYS = ("strategy_id","strategy_name","timeframe_base","htf_context_gate","entry_window_est","entry_window_mmt",
             "blocked_window_est","blocked_window_mmt","session_cutoff_est","session_cutoff_mmt",
             "trigger_rule","confirmation_rule","stop_loss_rule","take_profit_rule","trailing_or_scale_rule")
NULLABLE = {"blocked_window_est","blocked_window_mmt","session_cutoff_est","session_cutoff_mmt","trailing_or_scale_rule"}


def validate(rows):
    if not isinstance(rows,list) or len(rows)!=4:
        raise ValueError("Exactly four mapped strategy profiles required")
    if {r.get("strategy_id") for r in rows if isinstance(r,dict)} != set(MAP):
        raise ValueError("Profile IDs must match the four declared aliases without duplicates")
    for row in rows:
        if set(row)!=set(TEXT_KEYS)|{"risk_gates"}:
            raise ValueError("Unexpected/missing profile fields")
        for key in TEXT_KEYS:
            value=row[key]
            if value is None and key in NULLABLE:
                continue
            if not isinstance(value,str) or not value.strip():
                raise ValueError("Required nonempty text: "+key)
        clock=[]
        for h1,m1,h2,m2 in re.findall(r"(\d{2}):(\d{2})-(\d{2}):(\d{2})",row["entry_window_est"]):
            if any(int(h)>23 for h in (h1,h2)) or any(int(m)>59 for m in (m1,m2)):
                raise ValueError("Invalid clock window")
            clock.append((int(h1)*60+int(m1),int(h2)*60+int(m2)))
        if row["strategy_id"]=="backburner_rsi_pullback" and clock==[(0,1439)]:
            clock=[(0,1440)] # Supplied24/7 display; exclusive next-midnight boundary.
        if clock!=MAP[row["strategy_id"]][1]:
            raise ValueError("Clock text differs from declared normalized windows; update the mapping explicitly")
        risk=row["risk_gates"]
        if not isinstance(risk,dict) or set(risk)!=set(RISK_KEYS):
            raise ValueError("Invalid risk_gates fields")
        for key in ["allow_neutral_htf","freeze_stop_after_entry"]:
            if not isinstance(risk[key],bool):
                raise ValueError("Required boolean: "+key)
        for key in ["max_risk_pct","max_spread_to_sl_pct","max_impulse_age_hrs"]:
            value=risk[key]
            if value is None and key=="max_impulse_age_hrs":
                continue
            if isinstance(value,bool) or not isinstance(value,(float,int)) or not math.isfinite(value) or value<=0:
                raise ValueError("Required positive finite number: "+key)
            if key!="max_impulse_age_hrs" and value>100:
                raise ValueError("Percentage out of range: "+key)
    return rows


def apply_profiles(conn,rows,source_sha,profile_ids=None):
    validate(rows)
    if len(source_sha)!=64 or any(c not in "0123456789abcdef" for c in source_sha):
        raise ValueError("Invalid source hash")
    selected=set(MAP) if profile_ids is None else set(profile_ids)
    if not selected or not selected.issubset(MAP):
        raise ValueError("Unknown/empty profile selection")
    registered={r[0] for r in conn.execute("SELECT id FROM strategies")}
    if any(MAP[sid][0] not in registered for sid in selected):
        raise ValueError("Mapped parent strategy missing; build core registry first")
    changed=0
    columns=TEXT_KEYS+RISK_KEYS
    for row in rows:
        sid=row["strategy_id"]
        if sid not in selected:
            continue
        values=tuple(row[k] for k in TEXT_KEYS)+tuple(int(row["risk_gates"][k]) if isinstance(row["risk_gates"][k],bool) else row["risk_gates"][k] for k in RISK_KEYS)
        common=["Supplied max risk cap is0.5%; V2 diagnostics used0.25% planned stop risk. No EA sizing/preset change occurs on import",
                "This is a declarative proposed profile, not an executable or backtest-validated implementation"]
        version="user-ny4h-first4h-20261215" if sid=="ny4h_fakeout" else "user-standardized-20261215"
        meta=(sid,MAP[sid][0],version,"PROPOSED_REQUIRES_ALIGNMENT","America/New_York","Asia/Rangoon",
              "EST/MMT text is a UTC-5 winter example; derive other dates using IANA zones",source_sha,
              json.dumps(common+DIFFERENCES[sid],ensure_ascii=False),json.dumps(UNRESOLVED[sid],ensure_ascii=False))
        old=conn.execute("SELECT "+",".join(columns)+" FROM trading_strategies WHERE strategy_id=?",(sid,)).fetchone()
        oldmeta=conn.execute("SELECT strategy_id,registered_strategy_id,profile_version,implementation_status,timezone_basis,mmt_timezone,display_basis,source_sha256,differences_json,unresolved_json FROM trading_strategy_profile_meta WHERE strategy_id=?",(sid,)).fetchone()
        windows=[(i,start,end,"America/New_York") for i,(start,end) in enumerate(MAP[sid][1],1)]
        oldwindows=conn.execute("SELECT window_no,start_minute,end_minute,timezone FROM trading_strategy_entry_windows WHERE strategy_id=? ORDER BY window_no",(sid,)).fetchall()
        if old==values and oldmeta==meta and oldwindows==windows:
            continue
        placeholders=",".join("?" for _ in columns)
        assignments=",".join(k+"=excluded."+k for k in columns if k!="strategy_id")
        conn.execute("INSERT INTO trading_strategies ("+",".join(columns)+") VALUES ("+placeholders+") ON CONFLICT(strategy_id) DO UPDATE SET "+assignments,values)
        conn.execute("""INSERT INTO trading_strategy_profile_meta
          (strategy_id,registered_strategy_id,profile_version,implementation_status,timezone_basis,mmt_timezone,display_basis,source_sha256,differences_json,unresolved_json)
          VALUES (?,?,?,?,?,?,?,?,?,?) ON CONFLICT(strategy_id) DO UPDATE SET
          registered_strategy_id=excluded.registered_strategy_id,profile_version=excluded.profile_version,
          implementation_status=excluded.implementation_status,timezone_basis=excluded.timezone_basis,
          mmt_timezone=excluded.mmt_timezone,display_basis=excluded.display_basis,source_sha256=excluded.source_sha256,
          differences_json=excluded.differences_json,unresolved_json=excluded.unresolved_json,updated_at=datetime('now')""",meta)
        conn.execute("DELETE FROM trading_strategy_entry_windows WHERE strategy_id=?",(sid,))
        conn.executemany("INSERT INTO trading_strategy_entry_windows VALUES (?,?,?,?,?)",[(sid,*w) for w in windows])
        conn.execute("INSERT INTO strategy_audit_log(actor,action,strategy_id,detail) VALUES (?,?,?,?)",
                     ("import_standardized_profiles.py","IMPORT_RULEBOOK_PROFILE",MAP[sid][0],json.dumps(dict(profile_id=sid,source_sha256=source_sha,status="PROPOSED_REQUIRES_ALIGNMENT"))))
        changed+=1
    return changed


def import_database(db_path,json_path,profile_ids=None):
    db_path=Path(db_path)
    raw=Path(json_path).read_bytes()
    rows=validate(json.loads(raw.decode("utf-8-sig")))
    source_sha=hashlib.sha256(raw).hexdigest()
    if not db_path.is_file():
        raise ValueError("Existing core database required")
    stamp=datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%S%fZ")
    backup=db_path.with_name(db_path.stem+".before-standardized-"+stamp+".db")
    with closing(sqlite3.connect(db_path.resolve().as_uri()+"?mode=ro",uri=True)) as src, closing(sqlite3.connect(backup)) as dst:
        src.backup(dst)
    conn=sqlite3.connect(db_path)
    try:
        conn.execute("PRAGMA foreign_keys=ON")
        conn.executescript("BEGIN IMMEDIATE;\n"+(ROOT/"standardized_schema.sql").read_text(encoding="utf-8"))
        changed=apply_profiles(conn,rows,source_sha,profile_ids)
        if conn.execute("PRAGMA integrity_check").fetchone()[0]!="ok" or conn.execute("PRAGMA foreign_key_check").fetchall():
            raise ValueError("Database integrity check failed")
        conn.commit()
        return dict(database=str(db_path),backup=str(backup),source_sha256=source_sha,profiles_changed=changed,
                    registered_strategies=conn.execute("SELECT count(*) FROM strategies").fetchone()[0],
                    profiles=conn.execute("SELECT count(*) FROM trading_strategies").fetchone()[0])
    except Exception:
        conn.rollback()
        raise
    finally:
        conn.close()


def export_four_columns(db_path,output_path):
    with closing(sqlite3.connect(Path(db_path).resolve().as_uri()+"?mode=ro",uri=True)) as conn:
        data=[]
        for row in conn.execute("SELECT strategy_id,strategy_name,entry_window,trigger,confirmation,trade_management FROM strategy_rulebook_four_columns ORDER BY strategy_id"):
            sid,name,window,trigger,confirmation,management=row
            meta=conn.execute("SELECT registered_strategy_id,implementation_status,source_sha256,differences_json,unresolved_json FROM trading_strategy_profile_meta WHERE strategy_id=?",(sid,)).fetchone()
            data.append(dict(strategy_id=sid,strategy_name=name,registered_strategy_id=meta[0],
                implementation_status=meta[1],source_sha256=meta[2],
                entry_window=json.loads(window),trigger=trigger,confirmation=confirmation,
                trade_management=json.loads(management),differences_from_v2=json.loads(meta[3]),unresolved=json.loads(meta[4])))
    output_path=Path(output_path)
    output_path.parent.mkdir(parents=True,exist_ok=True)
    output_path.write_text(json.dumps(data,indent=2,ensure_ascii=False)+"\n",encoding="utf-8")
    return len(data)


if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--db",type=Path,default=ROOT/"strategies.db")
    parser.add_argument("--json",type=Path,default=ROOT/"standardized_strategies.json")
    parser.add_argument("--export",type=Path,default=ROOT/"exports/standardized_four_columns.json")
    parser.add_argument("--strategy-id",action="append",choices=sorted(MAP),
                        help="Update only these profile IDs; preserve all other records/provenance")
    args=parser.parse_args()
    result=import_database(args.db,args.json,args.strategy_id)
    result["exported_profiles"]=export_four_columns(args.db,args.export)
    result["export"]=str(args.export)
    print(json.dumps(result,indent=2))
