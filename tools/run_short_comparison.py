"""Run the other two EAs against the completed NY4H diagnostic environment."""
from pathlib import Path
from datetime import datetime, timezone
import hashlib
import json
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "strategy_db"))
from prepare_backtests import compile_ea


def main():
    previous = Path((ROOT / "backtests/SHORT_RUN_LATEST.txt").read_text().strip())
    runtime = Path(json.loads((previous / "execution.json").read_text())["runtime"])
    editor = Path("C:/Program Files/VT Markets (Pty) MT5 Terminal/MetaEditor64.exe")
    stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%S%fZ")
    out = ROOT / "backtests/comparisons" / stamp
    out.mkdir(parents=True)
    (ROOT / "backtests/COMPARISON_LATEST.txt").write_text(str(out))
    (out / "baseline.json").write_text(json.dumps({"ny4h_result": str(previous), "runtime": str(runtime)}, indent=2))
    for sid, name in [("pivot-ema-rsi-scalper-v148", "PivotEmaRsiScalper_v148"),
                      ("btc-scalp-bias-v300", "BTCUSD_Scalp_Bias_EA")]:
        package = ROOT / "review/package" / sid
        folder = out / sid
        folder.mkdir()
        relative = Path("ExternalStrategies/ProjectDatabase/ThreeWay") / stamp / sid
        stage = runtime / "MQL5/Experts" / relative
        stage.mkdir(parents=True)
        for filename in [name + ".mq5", "BacktestControls.mqh"]:
            src = ROOT / "ea" / filename
            if src.read_bytes() != (package / filename).read_bytes():
                raise RuntimeError(f"Source differs from reviewed preset package: {filename}")
            shutil.copy2(src, stage / filename)
            shutil.copy2(src, folder / filename)
        ok, detail = compile_ea(editor, stage / (name + ".mq5"), folder / "compile.log")
        if not ok:
            raise RuntimeError(detail)
        shutil.copy2(stage / (name + ".ex5"), folder / (name + ".ex5"))
        preset = f"ThreeWay_{sid}_{stamp}.set"
        shutil.copy2(package / "comparison.set", runtime / "MQL5/Profiles/Tester" / preset)
        shutil.copy2(package / "comparison.set", folder / "inputs.set")
        config = (package / "tester.ini").read_text()
        values = {"Expert": str(relative / (name + ".ex5")).replace("/", "\\"),
                  "ExpertParameters": preset, "Leverage": "1:500", "Visual": "0",
                  "Report": f"ThreeWay_{sid}_{stamp}", "ShutdownTerminal": "1"}
        config = "[Common]\nServer=VTMarkets-Demo\n" + "\n".join(
            key + "=" + values[key] if "=" in line and (key := line.split("=", 1)[0]) in values else line
            for line in config.splitlines()) + "\n"
        path = runtime / "comparison.ini"
        path.write_text(config)
        (folder / "tester-effective.ini").write_text(config)
        offsets = {str(f): f.stat().st_size for f in runtime.glob("Tester/**/logs/*.log")}
        process = subprocess.Popen([str(runtime / "terminal64.exe"), "/portable", f"/config:{path}"],
                                   creationflags=subprocess.CREATE_NO_WINDOW)
        print(f"STARTED {sid} pid={process.pid}", flush=True)
        try:
            process.wait(timeout=120)
        except subprocess.TimeoutExpired:
            raise RuntimeError(f"Tester did not finish for {sid}; inspect isolated process {process.pid}")
        for f in runtime.glob("Tester/**/logs/*.log"):
            raw = f.read_bytes()
            new = raw[offsets.get(str(f), 0):]
            if new:
                label = "agent" if "Agent-" in str(f) else "tester"
                (folder / (label + "-journal.log")).write_text(new.decode("utf-16-le", errors="replace").lstrip("\ufeff"), encoding="utf-8")
        reports = list(runtime.glob(values["Report"] + "*"))
        for f in reports:
            shutil.copy2(f, folder / f.name)
        journal = (folder / "agent-journal.log").read_text(encoding="utf-8")
        if "leverage 1:500" not in journal or "651328 ticks, 288 bars generated" not in journal:
            raise RuntimeError(f"Unexpected tester leverage/data coverage for {sid}; inspect saved evidence")
        if not any(f.suffix == ".htm" for f in reports):
            raise RuntimeError(f"Missing native report for {sid}")
        hashes = [hashlib.sha256(f.read_bytes()).hexdigest() + "  " + f.name for f in sorted(folder.iterdir()) if f.is_file()]
        (folder / "SHA256SUMS.txt").write_text("\n".join(hashes) + "\n")
        print(f"COMPLETED {sid}: {folder}", flush=True)
    print(f"COMPARISON {out}", flush=True)


if __name__ == "__main__":
    main()
