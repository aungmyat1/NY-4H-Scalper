"""Prepare and run four tester-only first-net-winner profiles; no live orders."""
from datetime import datetime, timezone
import argparse
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "strategy_db"))
from prepare_backtests import compile_ea


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--resume", action="store_true", help="Resume the latest batch, keeping completed tests")
    args = parser.parse_args()
    baseline = Path((ROOT / "backtests/SHORT_RUN_LATEST.txt").read_text().strip())
    runtime = Path(json.loads((baseline / "execution.json").read_text())["runtime"])
    terminal = Path.home() / "AppData/Roaming/MetaQuotes/Terminal/9BB124B7D418C7FB69DF2865535BA9BF"
    editor = Path("C:/Program Files/VT Markets (Pty) MT5 Terminal/MetaEditor64.exe")
    stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%S%fZ")
    out = Path((ROOT / "backtests/FIRST_NET_WIN_LATEST.txt").read_text().strip()) if args.resume else ROOT / "backtests/first-net-win" / stamp
    out.mkdir(parents=True, exist_ok=True)
    (ROOT / "backtests/FIRST_NET_WIN_LATEST.txt").write_text(str(out))
    candidates = [("ny-4h-range-5m-reentry", "NY_4H_Range_5M_Reentry_EA", 2),
                  ("pivot-ema-rsi-scalper-v148", "PivotEmaRsiScalper_v148", 2),
                  ("btc-scalp-bias-v300", "BTCUSD_Scalp_Bias_EA", 2),
                  ("tcg-backburner-btc-m5-research", "TCG_BackBurner_BTC_M5_Research", 2),
                  ("ny-4h-range-5m-reentry", "NY_4H_Range_5M_Reentry_EA", 0)]
    for sid, name, loss_halt in candidates:
        label = sid if loss_halt else sid + "-winner-gate-check"
        folder = out / label
        if args.resume and list(folder.glob("*.htm")) and (folder / "SHA256SUMS.txt").exists():
            print(f"PRESERVED {label}", flush=True)
            continue
        folder.mkdir(exist_ok=True)
        if args.resume and (folder / "agent-journal.log").exists():
            archive = folder / "failed-attempts" / stamp
            archive.mkdir(parents=True)
            for existing in folder.iterdir():
                if existing.is_file():
                    shutil.copy2(existing, archive / existing.name)
        # A fresh private process directory avoids a previously queued terminal
        # self-update intercepting /config before the historical test is loaded.
        short = {"ny-4h-range-5m-reentry": "ny4h", "pivot-ema-rsi-scalper-v148": "pivot",
                 "btc-scalp-bias-v300": "bias", "tcg-backburner-btc-m5-research": "bb"}[sid]
        if not loss_halt:
            short = "gatecheck"
        clean = runtime.parent / ("FW_" + stamp + "_" + short)
        clean.mkdir(parents=True)
        install = editor.parent
        for filename in ["terminal64.exe", "metatester64.exe"]:
            shutil.copy2(install / filename, clean / filename)
        (clean / "config").mkdir()
        for filename in ["accounts.dat", "servers.dat", "common.ini"]:
            shutil.copy2(runtime / "config" / filename, clean / "config" / filename)
        server = Path("bases/VTMarkets-Demo")
        for relative_data in ["symbols", "history/BTCUSD", "ticks/BTCUSD"]:
            shutil.copytree(runtime / server / relative_data, clean / server / relative_data)
        (clean / "MQL5/Profiles/Tester").mkdir(parents=True)
        relative = Path("FirstWin") / stamp / short
        stage = clean / "MQL5/Experts" / relative
        stage.mkdir(parents=True)
        for filename in [name + ".mq5", "BacktestControls.mqh"]:
            shutil.copy2(ROOT / "ea" / filename, stage / filename)
            shutil.copy2(ROOT / "ea" / filename, folder / filename)
        passed, detail = compile_ea(editor, stage / (name + ".mq5"), folder / "compile.log")
        if not passed:
            raise RuntimeError(detail)
        shutil.copy2(stage / (name + ".ex5"), folder / (name + ".ex5"))
        reviewed = ROOT / "review/package" / sid
        preset_text = (reviewed / "comparison.set").read_text(encoding="utf-8")
        if sid.startswith("pivot"):
            preset_text = preset_text.replace("InpExecutionMode=1", "InpExecutionMode=0")
        preset_text += f"\nInpBTStopAfterFirstNetWin=true\nInpBTEquityLossHaltPct={loss_halt}\n"
        preset = f"FirstNetWin_{label}_{stamp}.set"
        (folder / "inputs.set").write_text(preset_text, encoding="utf-8")
        (clean / "MQL5/Profiles/Tester" / preset).write_text(preset_text, encoding="utf-8")
        # Stage for future manual reuse without attaching anything to the user's charts.
        installed = terminal / "MQL5/Experts" / relative
        installed.mkdir(parents=True)
        for filename in [name + ".mq5", name + ".ex5", "BacktestControls.mqh"]:
            shutil.copy2(stage / filename, installed / filename)
        (terminal / "MQL5/Profiles/Tester" / preset).write_text(preset_text, encoding="utf-8")
        (folder / "profile.json").write_text(json.dumps(dict(strategy=sid, equity_entry_halt_pct=loss_halt,
            stop_after_first_net_win=True, supplemental_check=loss_halt == 0,
            installed_expert=str(installed / (name + ".ex5")),
            installed_preset=str(terminal / "MQL5/Profiles/Tester" / preset)), indent=2))
        report = "FirstNetWin_" + label + "_" + stamp
        values = dict(Expert=str(relative / (name + ".ex5")).replace("/", "\\"),
                      ExpertParameters=preset, Leverage="1:500", Visual="0", Report=report, ShutdownTerminal="1")
        config = "[Common]\nServer=VTMarkets-Demo\n" + "\n".join(
            key + "=" + values[key] if "=" in line and (key := line.split("=", 1)[0]) in values else line
            for line in (reviewed / "tester.ini").read_text().splitlines()) + "\n"
        path = clean / "firstnetwin.ini"
        path.write_text(config)
        (folder / "tester-effective.ini").write_text(config)
        offsets = {str(f): f.stat().st_size for f in clean.glob("Tester/**/logs/*.log")}
        process = subprocess.Popen([str(clean / "terminal64.exe"), "/portable", f"/config:{path}"],
                                   creationflags=subprocess.CREATE_NO_WINDOW)
        print(f"STARTED {label} pid={process.pid}", flush=True)
        process.wait(timeout=110)
        for f in clean.glob("Tester/**/logs/*.log"):
            new = f.read_bytes()[offsets.get(str(f), 0):]
            if new:
                log = "agent" if "Agent-" in str(f) else "tester"
                (folder / (log + "-journal.log")).write_text(new.decode("utf-16-le", errors="replace").lstrip("\ufeff"), encoding="utf-8")
        for f in clean.glob(report + "*"):
            shutil.copy2(f, folder / f.name)
        journal = (folder / "agent-journal.log").read_text(encoding="utf-8")
        if "leverage 1:500" not in journal or "651328 ticks, 288 bars generated" not in journal:
            raise RuntimeError("Unexpected coverage/leverage; inspect " + str(folder))
        if not list(folder.glob("*.htm")):
            raise RuntimeError("Missing native report")
        (folder / "SHA256SUMS.txt").write_text("".join(hashlib.sha256(f.read_bytes()).hexdigest() + "  " + f.name + "\n"
            for f in sorted(folder.iterdir()) if f.is_file()))
        print(f"COMPLETED {label}", flush=True)
    print(f"RESULTS {out}", flush=True)


if __name__ == "__main__":
    main()
