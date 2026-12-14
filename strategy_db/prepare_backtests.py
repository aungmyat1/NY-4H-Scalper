"""Prepare/compile database EAs for MT5. Does not launch the terminal."""
from __future__ import annotations
import argparse
from datetime import datetime,timezone
import hashlib
import json
from pathlib import Path
import re
import shutil
import sqlite3
import subprocess
from research import snapshot,add_decision,add_experiment,file_record

ROOT=Path(__file__).resolve().parent
PROJECT=ROOT.parent
ENUMS={"NY_TIME_AUTO_GMT_DST":"0","NY_TIME_MANUAL_SHIFT":"1",
       "PERIOD_CURRENT":"0","PERIOD_M5":"5","PERIOD_H1":"16385",
       "EXEC_MARKET_ORDERS":"0","EXEC_LIMIT_ORDERS":"1",
       "MGMT_ADVANCED":"0","MGMT_SIMPLE_1R":"1","PRICE_CLOSE":"1"}

def default_inputs(source,include):
    result={}
    for path in (source,include):
        text=path.read_text(encoding="utf-8-sig")
        for typ,name,value in re.findall(r"^\s*input\s+(\w+)\s+(\w+)\s*=\s*([^;]+);",text,re.M):
            value=value.strip()
            if value in ENUMS: value=ENUMS[value]
            elif not re.fullmatch(r"-?\d+(\.\d+)?|true|false",value):
                raise ValueError(f"Unresolved input expression {name}={value}")
            result[name]=value
    return result

def compile_ea(editor,source,log):
    # Windows CreateProcess command, shell=False. Paths come from trusted workspace.
    for path in (editor,source,log):
        if '"' in str(path): raise ValueError("Invalid quote in path")
    command=f'"{editor}" /compile:"{source}" /log:"{log}"'
    process=subprocess.Popen(command,creationflags=getattr(subprocess,"CREATE_NO_WINDOW",0))
    try: process.wait(timeout=50)
    except subprocess.TimeoutExpired:
        # Do not terminate an editor process that could be shared.
        return False,"Compile timed out; inspect editor/log manually"
    if not log.exists(): return False,"Compiler did not produce log"
    raw=log.read_bytes()
    text=raw.decode("utf-16") if raw.startswith((b"\xff\xfe",b"\xfe\xff")) else raw.decode("utf-8",errors="replace")
    passed=bool(re.search(r"Result:\s*0 errors,\s*0 warnings",text)) and source.with_suffix(".ex5").exists()
    return passed,text.splitlines()[-1] if text.splitlines() else "Empty log"

def prepare(terminal,settings_path):
    settings=json.loads(settings_path.read_text(encoding="utf-8-sig"))
    origin=(terminal/"origin.txt").read_text(encoding="utf-16" if
       (terminal/"origin.txt").read_bytes().startswith(b"\xff\xfe") else "utf-8-sig").strip()
    editor=Path(origin)/"MetaEditor64.exe"
    if not editor.is_file(): raise ValueError(f"MetaEditor missing: {editor}")
    stamp=datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%S%fZ")
    out=PROJECT/"backtests"/"prepared"/stamp
    out.mkdir(parents=True)
    shutil.copy2(settings_path,out/"comparison_settings.json")
    conn=sqlite3.connect(ROOT/"strategies.db")
    conn.execute("PRAGMA foreign_keys=ON")
    conn.row_factory=sqlite3.Row
    inventory=[]
    try:
        rows=conn.execute("SELECT id,code,name FROM strategies WHERE status NOT IN ('PARKED','RETIRED') ORDER BY id").fetchall()
        for row in rows:
            sid=row["id"]
            version=snapshot(conn,sid)
            folder=out/sid
            folder.mkdir()
            sources=conn.execute("SELECT path FROM strategy_artifacts WHERE strategy_id=? AND kind='ea_source'",(sid,)).fetchall()
            record={"strategy_id":sid,"version_id":version,"status":"BLOCKED","compiled":False,
                    "source":None,"ini":None,"blockers":[]}
            if not sources:
                record["blockers"]=["No EA source/implementation. FXA specification is scoped to EURUSD; BTCUSD needs a separate adaptation."]
                (folder/"BLOCKED.md").write_text("\n".join(record["blockers"]),encoding="utf-8")
                inventory.append(record)
                continue
            if len(sources)!=1: raise ValueError(f"Ambiguous EA sources: {sid}")
            source=Path(sources[0]["path"])
            include=PROJECT/"ea"/"BacktestControls.mqh"
            if not include.exists(): raise ValueError("Missing tester controls dependency")
            # A content-addressed directory keeps earlier prepared builds unchanged.
            codehash=hashlib.sha256(source.read_bytes()+include.read_bytes()).hexdigest()
            relative=Path("ExternalStrategies")/"ProjectDatabase"/sid/codehash[:16]/stamp
            stage=terminal/"MQL5"/"Experts"/relative
            stage.mkdir(parents=True,exist_ok=True)
            for src in (source,include):
                dest=stage/src.name
                if dest.exists() and dest.read_bytes()!=src.read_bytes():
                    raise ValueError(f"Refusing to overwrite different staged source: {dest}")
                shutil.copy2(src,dest)
                shutil.copy2(src,folder/src.name)
            staged_source=stage/source.name
            log=stage/("compile-"+stamp+".log")
            ok,detail=compile_ea(editor,staged_source,log)
            if log.exists(): shutil.copy2(log,folder/"compile.log")
            record.update(source=str(source),compiled=ok,compile_detail=detail)
            if not ok:
                record["blockers"].append("Compile not verified: "+detail)
                inventory.append(record)
                continue
            shutil.copy2(staged_source.with_suffix(".ex5"),folder/source.with_suffix(".ex5").name)
            inputs=default_inputs(source,include)
            inputs.update(InpBTEnable="true",InpBTFixedLots=str(settings["fixed_lots"]),
                InpBTWindowStart=settings["broker_start"],InpBTWindowEnd=settings["broker_end"],
                InpBTMaxEntries=str(settings["max_entries"]),
                InpBTCloseAtEnd=str(settings["close_at_end"]).lower())
            if "InpDryRun" in inputs:
                inputs.update(InpDryRun="false",InpNYTimeMode="1",InpManualNYShiftHours="-7")
            if "InpTimeframe" in inputs:
                inputs.update(InpTimeframe="5",InpManageManualTrades="false",InpGateManualTrades="true")
            preset=f"ProjectDB_{sid}_{codehash[:12]}_{stamp}.set"
            preset_text="; Tester-only BTCUSD comparison; original strategy defaults except documented overrides.\n"
            preset_text+="\n".join(f"{k}={v}" for k,v in inputs.items())+"\n"
            (folder/"comparison.set").write_text(preset_text,encoding="utf-8")
            presets=terminal/"MQL5"/"Profiles"/"Tester"
            presets.mkdir(parents=True,exist_ok=True)
            (presets/preset).write_text(preset_text,encoding="utf-8")
            report=folder/"report"
            expert=str(relative/source.with_suffix(".ex5").name).replace("/","\\")
            ini=f"""[Experts]
AllowLiveTrading=0
AllowDllImport=0
[Tester]
Expert={expert}
ExpertParameters={preset}
Symbol={settings['symbol']}
Period=M5
Model=4
Optimization=0
ForwardMode=0
FromDate={settings['period_from'][:10].replace('-','.')}
ToDate={settings['period_to'][:10].replace('-','.')}
Deposit={settings['deposit']}
Currency={settings['currency']}
Leverage=1:{settings['leverage']}
UseLocal=1
UseRemote=0
UseCloud=0
Visual=0
Report={report}
ReplaceReport=0
ShutdownTerminal=0
"""
            ini_path=folder/"tester.ini"
            ini_path.write_text(ini,encoding="utf-8")
            record.update(status="PREPARED_FOR_DIAGNOSTIC",ini=str(ini_path),
               installed_expert=str(staged_source.with_suffix(".ex5")),
               installed_inputs=str(presets/preset),
               ea_sha256=file_record(staged_source.with_suffix(".ex5"))["sha256"])
            if sid.startswith("ny-"):
                record["blockers"].append("Trustworthy performance not validated: incomplete-range and order-confirmation issues remain. Tester window overrides original cutoff; signal rules unchanged.")
            elif sid.startswith("pivot-"):
                record["blockers"].append("Default 500-point BE buffer retained. Verify pending/partial/filling behavior in tester; no independent daily-loss halt.")
            if sid.startswith("btc-"):
                record["blockers"].append("Neutral HTF bias permits both directions; daily loss gate is not latched; inspect broker retcodes and partial-close behavior.")
            if sid.startswith("tcg-"):
                record["blockers"].append("Independent BackBurner-inspired research adaptation, not official trader EA; numeric filters/exits proposed and no news filter implemented. Runtime/edge unvalidated.")
            experiment_id=f"{sid}-diagnostic-{stamp}"
            add_experiment(conn,dict(experiment_id=experiment_id,version_id=version,
              hypothesis="Compare observed EA behavior in one common BTCUSD NY session at fixed volume.",
              change_reason="Owner requested $100, leverage1:500, 0.1lot and one NY session; tester-only adapter.",
              acceptance={"scope":"diagnostic only; no profitability or edge approval",
                "checks":["all entries within configured window","requested volume0.1 or explicit rejection",
                          "protective orders and execution journal inspected","positions closed at common cutoff"]}))
            add_decision(conn,dict(version_id=version,stage="COMPILE",verdict="PASS",
              reviewer="Automated MetaEditor log check",rationale="Matching staged source/include compiled with 0 errors and 0 warnings.",
              evidence_path=str(folder/"compile.log")))
            record["experiment_id"]=experiment_id
            draft=json.loads((ROOT/"examples"/"run.json.example").read_text(encoding="utf-8"))
            draft.update(run_id=f"{sid}-{stamp}",experiment_id=experiment_id,version_id=version,
                         run_type="BACKTEST",split_role="DIAGNOSTIC")
            m=draft["manifest"]
            m.update(symbol=settings["symbol"],timeframe="M5",broker=settings["broker"],
              server=settings["server"],deposit=settings["deposit"],leverage=settings["leverage"],
              account_currency=settings["currency"],tick_model=settings["tick_model"],
              period_from=settings["period_from"],period_to=settings["period_to"],
              timezone_schedule=settings["timezone_schedule"],
              ea_source=str(source),ea_binary=str(staged_source.with_suffix(".ex5")),
              inputs_file=str(presets/preset),fixed_lots=settings["fixed_lots"],
              symbol_spec=settings["symbol_spec_observed"],
              terminal_build=str(settings["terminal_observed"]["build"]),
              account_mode=settings["terminal_observed"]["account_mode"],
              data_source="VTMarkets-Demo terminal history (real ticks)",
              data_coverage=settings["data_coverage_observed"]["evidence"],
              cost_model=settings["cost_model_observed"],
              data_split={"training":"none","validation":"none","holdout":"none",
                          "selection_policy":"Single selected diagnostic session; no selection based on observed profitability."},
              risk_limits={"per_trade":"fixed0.1lot; percentage varies with stop",
                 "max_positions":"EA-specific","max_daily_loss":"not imposed by comparison adapter",
                 "disable_conditions":"entry cutoff23:00 server, common session-end close"})
            (folder/"run-manifest.DRAFT.json").write_text(json.dumps(draft,indent=2),encoding="utf-8")
            inventory.append(record)
        conn.execute("INSERT INTO strategy_audit_log(actor,action,detail) VALUES ('prepare_backtests.py','PREPARE',?)",(str(out),))
        conn.commit()
    except Exception:
        conn.rollback()
        raise
    finally: conn.close()
    (out/"inventory.json").write_text(json.dumps(inventory,indent=2),encoding="utf-8")
    lines=["# Prepared BTCUSD diagnostic comparison","",
      "No backtest has run. No terminal was started, stopped or reconfigured.",
      "NY session: "+settings["ny_session"],
      "Broker entry window: "+settings["broker_start"]+" to "+settings["broker_end"],
      "Deposit100 USD; leverage500; fixed0.1lot; real-tick model.",
      "Shared tester-only cutoff closes remaining exposure and cancels pending orders.",
      "This can override the original hold duration; it is an explicit comparison variant.",""]
    for r in inventory:
        lines+=["## "+r["strategy_id"],r["status"]]+["- "+b for b in r["blockers"]]+[""]
    lines+=["## Run manually in the existing MT5 terminal",
      "Ctrl+R, select staged EA, BTCUSD/M5, dates2026.12.11-2026.12.12, deposit100, leverage1:500.",
      "Load the matching installed ProjectDB preset and verify window/volume inputs.",
      "Select Every tick based on real ticks; run one EA at a time.",
      "Save report and journal into its prepared folder.",
      "Confirm actual symbol-specific margin and resulting lot size; requested leverage is not a guarantee.",
      "The terminal is currently in use. Do not assume /config is applied to an already-running instance.",
      "INI files have ShutdownTerminal=0 and are not launched by this script.",
      "Manifest drafts require actual build, account mode, data coverage and cost/fill settings before research.py admission.",
      "Partial results, absent trades and rejected orders are valid observations; do not invent fills."]
    (out/"README.md").write_text("\n".join(lines)+"\n",encoding="utf-8")
    (PROJECT/"backtests"/"LATEST.txt").write_text(str(out),encoding="utf-8")
    print(json.dumps({"package":str(out),"inventory":inventory},indent=2))

if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--terminal",type=Path,default=Path(r"C:\Users\aungp\AppData\Roaming\MetaQuotes\Terminal\9BB124B7D418C7FB69DF2865535BA9BF"))
    parser.add_argument("--settings",type=Path,default=PROJECT/"backtests"/"comparison_settings.json")
    args=parser.parse_args()
    prepare(args.terminal,args.settings)
