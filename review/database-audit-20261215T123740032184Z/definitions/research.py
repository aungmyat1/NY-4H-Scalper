"""Immutable research ledger. Never starts MT5 or places orders."""
from __future__ import annotations
import argparse
from datetime import datetime
import hashlib
import json
from pathlib import Path
import sqlite3

ROOT = Path(__file__).resolve().parent
TABLES = {
    "strategy_rules": "step_no,rule_key",
    "strategy_parameters": "param_key",
    "strategy_setups": "setup_code,direction",
    "strategy_sessions": "window_key",
    "strategy_lifecycle": "phase",
    "strategy_opportunity_controls": "strategy_id",
    "strategy_artifacts": "path",
}
def canonical(value):
    return json.dumps(value,sort_keys=True,separators=(",",":"),ensure_ascii=False,allow_nan=False)
def digest(text):
    return hashlib.sha256(text.encode("utf-8")).hexdigest()
def file_record(path):
    p=Path(path).resolve(strict=True)
    if not p.is_file(): raise ValueError(f"Not a file: {p}")
    data=p.read_bytes()
    return {"path":str(p),"sha256":hashlib.sha256(data).hexdigest(),"bytes":len(data)}

def snapshot(conn,strategy_id):
    conn.row_factory=sqlite3.Row
    parent=conn.execute("SELECT * FROM strategies WHERE id=?",(strategy_id,)).fetchone()
    if parent is None: raise ValueError(f"Unknown strategy: {strategy_id}")
    parent=dict(parent)
    parent.pop("created_at",None)
    parent.pop("updated_at",None)
    payload={"strategy":parent}
    for table,ordering in TABLES.items():
        rows=conn.execute(f"SELECT * FROM {table} WHERE strategy_id=? ORDER BY {ordering}",(strategy_id,))
        payload[table]=[{k:row[k] for k in row.keys() if k!="id"} for row in rows]
    text=canonical(payload)
    sha=digest(text)
    version_id=strategy_id+"@"+sha
    existing=conn.execute("SELECT version_id FROM research_versions WHERE strategy_id=? AND snapshot_sha256=?",
                          (strategy_id,sha)).fetchone()
    if existing: return existing[0]
    conn.execute("""INSERT INTO research_versions
      (version_id,strategy_id,label,snapshot_json,snapshot_sha256)
      VALUES (?,?,?,?,?) ON CONFLICT(strategy_id,snapshot_sha256) DO NOTHING""",
      (version_id,strategy_id,parent["version"],text,sha))
    return version_id

def text_required(data,*keys):
    for key in keys:
        if not isinstance(data.get(key),str) or not data[key].strip():
            raise ValueError(f"Required nonempty text: {key}")
def number(data,key,minimum=0,strict=False):
    value=data.get(key)
    if isinstance(value,bool) or not isinstance(value,(float,int)):
        raise ValueError(f"Required number: {key}")
    if value<minimum or (strict and value==minimum): raise ValueError(f"Invalid {key}")
    canonical(value)
    return value
def object_required(data,key):
    if not isinstance(data.get(key),dict) or not data[key]:
        raise ValueError(f"Required nonempty object: {key}")

def add_experiment(conn,d):
    text_required(d,"experiment_id","version_id","hypothesis","change_reason")
    object_required(d,"acceptance")
    conn.execute("""INSERT INTO research_experiments
      (experiment_id,version_id,hypothesis,change_reason,acceptance_json)
      VALUES (?,?,?,?,?)""",(d["experiment_id"],d["version_id"],d["hypothesis"],
      d["change_reason"],canonical(d["acceptance"])))

def add_run(conn,d):
    text_required(d,"run_id","experiment_id","version_id","run_type","split_role")
    m=dict(d["manifest"])
    text_required(m,"terminal_build","broker","server","symbol","timeframe",
                  "tick_model","account_currency","account_mode","timezone_schedule",
                  "data_source","data_coverage")
    start,end=(datetime.fromisoformat(m[k]) for k in ("period_from","period_to"))
    if start.tzinfo is None or end.tzinfo is None or end<=start:
        raise ValueError("Run dates require ordered ISO timestamps with UTC offsets")
    number(m,"deposit",strict=True)
    number(m,"leverage",strict=True)
    for key in ("symbol_spec","cost_model","data_split","risk_limits"): object_required(m,key)
    for key in ("tick_size","point","volume_min","volume_max","volume_step"):
        number(m["symbol_spec"],key,strict=True)
    if m["symbol_spec"]["volume_max"]<m["symbol_spec"]["volume_min"]:
        raise ValueError("volume_max < volume_min")
    text_required(m["cost_model"],"spread","commission","swap","slippage","fill_policy")
    text_required(m["data_split"],"training","validation","holdout","selection_policy")
    text_required(m["risk_limits"],"per_trade","max_positions","max_daily_loss","disable_conditions")
    for key in ("ea_source","ea_binary","inputs_file"): m[key]=file_record(m[key])
    version=conn.execute("SELECT snapshot_json FROM research_versions WHERE version_id=?",
                         (d["version_id"],)).fetchone()
    if version is None: raise ValueError("Unknown version")
    records=json.loads(version[0])["strategy_artifacts"]
    if not any(r["kind"]=="ea_source" and r["sha256"].lower()==m["ea_source"]["sha256"] for r in records):
        raise ValueError("EA source does not match snapshot; update artifact and snapshot again")
    manifest=canonical(m)
    conn.execute("""INSERT INTO research_runs
      (run_id,experiment_id,version_id,run_type,split_role,manifest_json,manifest_sha256)
      VALUES (?,?,?,?,?,?,?)""",(d["run_id"],d["experiment_id"],d["version_id"],
      d["run_type"],d["split_role"],manifest,digest(manifest)))

def add_result(conn,d):
    text_required(d,"run_id","outcome","notes")
    if type(d.get("trade_count")) is not int or d["trade_count"]<0:
        raise ValueError("trade_count must be a nonnegative integer")
    if d["outcome"]=="COMPLETED":
        text_required(d,"currency")
        canonical(d.get("net_profit"))
        if not isinstance(d.get("net_profit"),(float,int)) or isinstance(d["net_profit"],bool):
            raise ValueError("Completed result requires net_profit")
        number(d,"max_drawdown_pct")
        if d["trade_count"] and (isinstance(d.get("expectancy_r"),bool) or
                                not isinstance(d.get("expectancy_r"),(float,int))):
            raise ValueError("Traded result requires expectancy_r")
    artifacts=d["artifacts"]
    if not artifacts: raise ValueError("Result requires report or journal evidence")
    for item in artifacts:
        text_required(item,"artifact_id","kind","path")
        f=file_record(item["path"])
        conn.execute("INSERT INTO research_artifacts VALUES (?,?,?,?,?,?)",
          (item["artifact_id"],d["run_id"],item["kind"],f["path"],f["sha256"],f["bytes"]))
    canonical(d)
    conn.execute("""INSERT INTO research_results
      (run_id,outcome,trade_count,net_profit,currency,expectancy_r,max_drawdown_pct,
       commission,swap_net,rejection_count,metrics_json,evidence_artifact_id,notes)
      VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)""",
      tuple(d.get(k) for k in ("run_id","outcome","trade_count","net_profit","currency",
        "expectancy_r","max_drawdown_pct","commission","swap_net","rejection_count"))
      +(canonical(d.get("metrics",{})),d["evidence_artifact_id"],d["notes"]))

def add_decision(conn,d):
    text_required(d,"version_id","stage","verdict","reviewer","rationale","evidence_path")
    evidence=file_record(d["evidence_path"])
    conn.execute("""INSERT INTO research_decisions
      (version_id,stage,verdict,reviewer,rationale,evidence_path,evidence_sha256,run_id)
      VALUES (?,?,?,?,?,?,?,?)""",(d["version_id"],d["stage"],d["verdict"],d["reviewer"],
      d["rationale"],evidence["path"],evidence["sha256"],d.get("run_id")))

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--db",type=Path,default=ROOT/"strategies.db")
    sub=parser.add_subparsers(dest="command",required=True)
    sub.add_parser("snapshot").add_argument("strategy_id")
    for name in ("experiment","run","result","decision"):
        sub.add_parser(name).add_argument("json_file",type=Path)
    sub.add_parser("summary")
    args=parser.parse_args()
    conn=sqlite3.connect(args.db)
    conn.execute("PRAGMA foreign_keys=ON")
    try:
        with conn:
            if args.command=="snapshot": print(snapshot(conn,args.strategy_id))
            elif args.command=="summary":
                conn.row_factory=sqlite3.Row
                print(json.dumps([dict(r) for r in conn.execute("SELECT * FROM research_run_summary")],indent=2))
            else:
                data=json.loads(args.json_file.read_text(encoding="utf-8-sig"),
                  parse_constant=lambda v: (_ for _ in ()).throw(ValueError(v)))
                {"experiment":add_experiment,"run":add_run,"result":add_result,
                 "decision":add_decision}[args.command](conn,data)
                print(f"Recorded {args.command}; no terminal action performed.")
            if args.command!="summary":
                conn.execute("""INSERT INTO strategy_audit_log(actor,action,detail)
                  VALUES ('research.py',?,?)""",(args.command.upper(),
                  str(getattr(args,"json_file",getattr(args,"strategy_id","")))))
    finally: conn.close()

if __name__=="__main__": main()
