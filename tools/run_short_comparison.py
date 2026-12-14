"""Run the other two EAs against the completed NY4H diagnostic environment."""
from pathlib import Path
import argparse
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
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--pivot-spread-limit", type=float,
                        help="Run Pivot only with this explicit spread/SL percentage variant")
    parser.add_argument("--pivot-market", action="store_true",
                        help="Run Pivot only using its native market-entry mode")
    args = parser.parse_args()
    if args.pivot_spread_limit is not None and not 0 < args.pivot_spread_limit <= 100:
        parser.error("Pivot spread limit must be greater than zero and at most 100")
    previous = Path((ROOT / "backtests/SHORT_RUN_LATEST.txt").read_text().strip())
    runtime = Path(json.loads((previous / "execution.json").read_text())["runtime"])
    editor = Path("C:/Program Files/VT Markets (Pty) MT5 Terminal/MetaEditor64.exe")
    stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%S%fZ")
    variant = args.pivot_spread_limit is not None or args.pivot_market
    out = ROOT / ("backtests/pivot-session" if variant else "backtests/comparisons") / stamp
    out.mkdir(parents=True)
    pointer = "PIVOT_SESSION_LATEST.txt" if variant else "COMPARISON_LATEST.txt"
    (ROOT / "backtests" / pointer).write_text(str(out))
    (out / "baseline.json").write_text(json.dumps({"ny4h_result": str(previous), "runtime": str(runtime)}, indent=2))
    candidates = [("pivot-ema-rsi-scalper-v148", "PivotEmaRsiScalper_v148")]
    if not variant:
        candidates.append(("btc-scalp-bias-v300", "BTCUSD_Scalp_Bias_EA"))
    for sid, name in candidates:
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
        preset_text = (package / "comparison.set").read_text(encoding="utf-8")
        if variant:
            if args.pivot_spread_limit is not None:
                original = "InpMaxSpreadToSL=15.0"
                if preset_text.count(original) != 1:
                    raise RuntimeError("Unexpected baseline spread limit")
                preset_text = preset_text.replace(original, f"InpMaxSpreadToSL={args.pivot_spread_limit:g}")
            if args.pivot_market:
                if preset_text.count("InpExecutionMode=1") != 1:
                    raise RuntimeError("Unexpected baseline execution mode")
                preset_text = preset_text.replace("InpExecutionMode=1", "InpExecutionMode=0")
            (folder / "variant.json").write_text(json.dumps({
                "status": "DIAGNOSTIC_VARIANT", "baseline_spread_limit_pct": 15,
                "variant_spread_limit_pct": args.pivot_spread_limit if args.pivot_spread_limit is not None else 15,
                "execution_mode": "market" if args.pivot_market else "limit",
                "reason": "User requested Pivot to trade the NY session; inspect spread/SL and immediate limit-cancellation behavior",
                "selection": "Changed after inspecting this session; not an independent performance test",
                "signal_rules_changed": False}, indent=2))
        (runtime / "MQL5/Profiles/Tester" / preset).write_text(preset_text, encoding="utf-8")
        (folder / "inputs.set").write_text(preset_text, encoding="utf-8")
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
