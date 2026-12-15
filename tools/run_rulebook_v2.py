"""Compile/stage V2 rulebooks and run the declared one-day diagnostic batch."""
import argparse
from datetime import datetime, timezone
from html.parser import HTMLParser
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "strategy_db"))
from prepare_backtests import compile_ea, default_inputs


class ReportText(HTMLParser):
    def __init__(self):
        super().__init__()
        self.values = []

    def handle_data(self, data):
        if data.strip():
            self.values.append(data.strip())

    def value(self, label):
        return self.values[self.values.index(label) + 1]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--resume", action="store_true")
    parser.add_argument("--ny-execution-check", action="store_true",
                        help="Supplement latest batch with NY4H fixed 0.01-lot execution check; not risk-compliant")
    args = parser.parse_args()
    stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%S%fZ")
    pointer = ROOT / "backtests/RULEBOOK_V2_LATEST.txt"
    out = Path(pointer.read_text().strip()) if args.resume or args.ny_execution_check else ROOT / "backtests/rulebook-v2" / stamp
    out.mkdir(parents=True, exist_ok=True)
    pointer.write_text(str(out))
    baseline = Path((ROOT / "backtests/SHORT_RUN_LATEST.txt").read_text().strip())
    cache = Path(json.loads((baseline / "execution.json").read_text())["runtime"])
    install = Path("C:/Program Files/VT Markets (Pty) MT5 Terminal")
    terminal = Path.home() / "AppData/Roaming/MetaQuotes/Terminal/9BB124B7D418C7FB69DF2865535BA9BF"
    rows = json.loads((out / "comparison.json").read_text())["results"] if args.ny_execution_check else []
    candidates = [("checks", "RulebookChecks"), ("ny", "NY4H_Rulebook_V2"),
                        ("pivot", "Pivot_Rulebook_V2"), ("bias", "BTCBias_Rulebook_V2"),
                        ("bb", "BackBurner_Rulebook_V2")]
    if args.ny_execution_check:
        candidates = [("nyexec", "NY4H_Rulebook_V2")]
    for short, name in candidates:
        folder = out / short
        folder.mkdir(exist_ok=True)
        if args.ny_execution_check and (folder / "result.json").exists():
            raise RuntimeError("Execution check already preserved; use a new primary batch for another comparison")
        if args.resume and (folder / "result.json").exists():
            rows.append(json.loads((folder / "result.json").read_text()))
            print(f"PRESERVED {short}", flush=True)
            continue
        clean = cache.parent / ("U2_" + stamp + "_" + short)
        clean.mkdir(parents=True)
        for filename in ["terminal64.exe", "metatester64.exe"]:
            shutil.copy2(install / filename, clean / filename)
        (clean / "config").mkdir()
        for filename in ["accounts.dat", "servers.dat", "common.ini"]:
            shutil.copy2(cache / "config" / filename, clean / "config" / filename)
        for relative in ["symbols", "history/BTCUSD", "ticks/BTCUSD"]:
            server = Path("bases/VTMarkets-Demo")
            shutil.copytree(cache / server / relative, clean / server / relative)
        relative = Path("U2") / stamp / short
        stage = clean / "MQL5/Experts" / relative
        stage.mkdir(parents=True)
        for filename in [name + ".mq5", "UpgradeEngine.mqh", "RulebookMath.mqh"]:
            shutil.copy2(ROOT / "ea/upgraded" / filename, stage / filename)
            shutil.copy2(ROOT / "ea/upgraded" / filename, folder / filename)
        shutil.copy2(ROOT / "ea/BacktestControls.mqh", stage / "BacktestControls.mqh")
        shutil.copy2(ROOT / "ea/BacktestControls.mqh", folder / "BacktestControls.mqh")
        ok, detail = compile_ea(install / "metaeditor64.exe", stage / (name + ".mq5"), folder / "compile.log")
        if not ok:
            raise RuntimeError(detail)
        shutil.copy2(stage / (name + ".ex5"), folder / (name + ".ex5"))
        inputs = default_inputs(ROOT / "ea/upgraded/UpgradeEngine.mqh", ROOT / "ea/BacktestControls.mqh")
        inputs.update(InpBTEnable="true", InpBTWindowStart="2026.12.11 15:00:00",
                      InpBTWindowEnd="2026.12.11 23:00:00", InpBTStopAfterFirstNetWin="true",
                      InpBTEquityLossHaltPct="2", InpRiskPct="0.25", InpDiagnosticFixedLots="false")
        inputs["InpBTFixedLots"]="0.01" # Dormant in risk mode; never suggest0.1 as a primary default.
        if args.ny_execution_check:
            inputs.update(InpDiagnosticFixedLots="true", InpBTFixedLots="0.01")
        text = "; V2 declared diagnostic: risk-sized, no hindsight parameter search\n" + "\n".join(f"{k}={v}" for k, v in inputs.items()) + "\n"
        preset = f"U2_{short}_{stamp}.set"
        (clean / "MQL5/Profiles/Tester").mkdir(parents=True)
        (clean / "MQL5/Profiles/Tester" / preset).write_text(text)
        (folder / "inputs.set").write_text(text)
        if short != "checks":
            installed = terminal / "MQL5/Experts" / relative
            installed.mkdir(parents=True)
            for f in stage.iterdir():
                if f.is_file():
                    shutil.copy2(f, installed / f.name)
            (terminal / "MQL5/Profiles/Tester" / preset).write_text(text)
            (folder / "installed.json").write_text(json.dumps(dict(expert=str(installed / (name + ".ex5")),
                preset=str(terminal / "MQL5/Profiles/Tester" / preset)), indent=2))
        report = f"U2_{short}_{stamp}"
        expert = str(relative / (name + ".ex5")).replace("/", "\\")
        config = f"""[Common]
Server=VTMarkets-Demo
Login=1144985
[Experts]
AllowLiveTrading=0
AllowDllImport=0
[Tester]
Expert={expert}
ExpertParameters={preset}
Symbol=BTCUSD
Period=M5
Model=4
Optimization=0
ForwardMode=0
FromDate=2026.12.11
ToDate=2026.12.12
Deposit=100
Currency=USD
Leverage=1:500
UseLocal=1
UseRemote=0
UseCloud=0
Visual=0
Report={report}
ReplaceReport=0
ShutdownTerminal=1
"""
        path = clean / "test.ini"
        path.write_text(config)
        (folder / "tester-effective.ini").write_text(config)
        process = subprocess.Popen([str(clean / "terminal64.exe"), "/portable", f"/config:{path}"],
                                   creationflags=subprocess.CREATE_NO_WINDOW)
        print(f"STARTED {short} pid={process.pid} compile={detail}", flush=True)
        process.wait(timeout=150)
        for f in clean.glob("Tester/**/logs/*.log"):
            raw = f.read_bytes()
            label = "agent" if "Agent-" in str(f) else "tester"
            (folder / (label + "-journal.log")).write_text(raw.decode("utf-16-le", errors="replace").lstrip("\ufeff"), encoding="utf-8")
        for f in clean.glob(report + "*"):
            shutil.copy2(f, folder / f.name)
        journal = (folder / "agent-journal.log").read_text(encoding="utf-8")
        if short == "checks" and "RULEBOOK_CHECKS checks=29 failures=0" not in journal:
            raise RuntimeError("Rulebook regression checks failed")
        reports = list(folder.glob("*.htm"))
        if len(reports) != 1:
            raise RuntimeError("Missing/ambiguous native report for " + short)
        raw = reports[0].read_bytes()
        p = ReportText()
        p.feed(raw.decode("utf-16" if raw.startswith(b"\xff\xfe") else "utf-8", errors="replace"))
        row = dict(strategy=short, diagnostic_fixed_lots=args.ny_execution_check, compile=detail, trades=int(p.value("Total Trades:")),
                   net_profit_usd=float(p.value("Total Net Profit:")), ticks=int(p.value("Ticks:")),
                   bars=int(p.value("Bars:")), leverage=p.value("Leverage:"),
                   max_equity_drawdown=p.value("Equity Drawdown Maximal:"),
                   history_quality=p.value("History Quality:"), report=reports[0].relative_to(out).as_posix())
        if row["ticks"] != 651328 or row["bars"] != 288 or row["leverage"] != "1:500":
            raise RuntimeError("Unexpected test coverage/settings for " + short)
        (folder / "result.json").write_text(json.dumps(row, indent=2))
        (folder / "SHA256SUMS.txt").write_text("".join(hashlib.sha256(f.read_bytes()).hexdigest() + "  " + f.name + "\n"
            for f in sorted(folder.iterdir()) if f.is_file() and f.name != "SHA256SUMS.txt"))
        rows.append(row)
        print(f"COMPLETED {short}: trades={row['trades']} net={row['net_profit_usd']}", flush=True)
    supplement = out / "nyexec/result.json"
    if supplement.exists() and not any(row["strategy"] == "nyexec" for row in rows):
        rows.append(json.loads(supplement.read_text()))
    (out / "comparison.json").write_text(json.dumps(dict(status="DIAGNOSTIC_ONLY", results=rows), indent=2))
    print(f"RESULTS {out}", flush=True)


if __name__ == "__main__":
    main()
