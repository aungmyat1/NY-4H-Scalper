"""Execute the latest prepared BackBurner in the isolated diagnostic terminal."""
from pathlib import Path
from datetime import datetime, timezone
import hashlib
import json
import shutil
import subprocess

ROOT = Path(__file__).resolve().parents[1]


def main():
    package = Path((ROOT / "backtests/BACKBURNER_LATEST.txt").read_text().strip())
    prepared = json.loads((package / "manifest.json").read_text())
    baseline = Path((ROOT / "backtests/SHORT_RUN_LATEST.txt").read_text().strip())
    runtime = Path(json.loads((baseline / "execution.json").read_text())["runtime"])
    stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%S%fZ")
    out = package / "runs" / stamp
    out.mkdir(parents=True)
    expert = runtime / "MQL5/Experts" / Path(prepared["expert"])
    expert.parent.mkdir(parents=True, exist_ok=True)
    for name in ["TCG_BackBurner_BTC_M5_Research.ex5", "TCG_BackBurner_BTC_M5_Research.mq5", "BacktestControls.mqh"]:
        shutil.copy2(package / name, expert.parent / name)
    preset = Path(prepared["installed_preset"]).name
    shutil.copy2(package / "inputs.set", runtime / "MQL5/Profiles/Tester" / preset)
    shutil.copy2(package / "inputs.set", out / "inputs.set")
    report = "BackBurner_run_" + stamp
    config = "[Common]\nServer=VTMarkets-Demo\n" + "\n".join(
        "Visual=0" if line.startswith("Visual=") else
        "ShutdownTerminal=1" if line.startswith("ShutdownTerminal=") else
        "Report=" + report if line.startswith("Report=") else line
        for line in (package / "tester.ini").read_text().splitlines()) + "\n"
    path = runtime / "backburner.ini"
    path.write_text(config)
    (out / "tester-effective.ini").write_text(config)
    offsets = {str(f): f.stat().st_size for f in runtime.glob("Tester/**/logs/*.log")}
    process = subprocess.Popen([str(runtime / "terminal64.exe"), "/portable", f"/config:{path}"],
                               creationflags=subprocess.CREATE_NO_WINDOW)
    (out / "execution.json").write_text(json.dumps(dict(package=str(package), runtime=str(runtime),
        pid=process.pid, report=report, visual=False), indent=2))
    (ROOT / "backtests/BACKBURNER_RUN_LATEST.txt").write_text(str(out))
    print(f"Started tester {process.pid}", flush=True)
    process.wait(timeout=110)
    for f in runtime.glob("Tester/**/logs/*.log"):
        new = f.read_bytes()[offsets.get(str(f), 0):]
        if new:
            label = "agent" if "Agent-" in str(f) else "tester"
            (out / (label + "-journal.log")).write_text(new.decode("utf-16-le", errors="replace").lstrip("\ufeff"), encoding="utf-8")
    for f in runtime.glob(report + "*"):
        shutil.copy2(f, out / f.name)
    journal = (out / "agent-journal.log").read_text(encoding="utf-8")
    if "leverage 1:500" not in journal or "651328 ticks, 288 bars generated" not in journal:
        raise RuntimeError("Unexpected tester leverage/coverage; inspect saved journals")
    if not list(out.glob("*.htm")):
        raise RuntimeError("Native MT5 report missing")
    (out / "SHA256SUMS.txt").write_text("".join(hashlib.sha256(f.read_bytes()).hexdigest() + "  " + f.name + "\n"
        for f in sorted(out.iterdir()) if f.is_file()))
    print(f"Completed: {out}", flush=True)


if __name__ == "__main__":
    main()
