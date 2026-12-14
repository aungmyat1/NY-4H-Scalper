"""Stage NY4H one-session diagnostic without changing the DB or launching MT5."""
import hashlib
import json
from datetime import datetime, timezone
from pathlib import Path
import shutil
import sys

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "strategy_db"))
from prepare_backtests import compile_ea, default_inputs


def main():
    terminal = Path.home() / "AppData/Roaming/MetaQuotes/Terminal/9BB124B7D418C7FB69DF2865535BA9BF"
    raw = (terminal / "origin.txt").read_bytes()
    origin = Path(raw.decode("utf-16" if raw.startswith(b"\xff\xfe") else "utf-8-sig").strip())
    stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%S%fZ")
    out = ROOT / "backtests/short" / stamp
    out.mkdir(parents=True)
    relative = Path("ExternalStrategies/ProjectDatabase/NY4H_Short") / stamp
    stage = terminal / "MQL5/Experts" / relative
    stage.mkdir(parents=True)
    source = ROOT / "ea/NY_4H_Range_5M_Reentry_EA.mq5"
    include = ROOT / "ea/BacktestControls.mqh"
    for src in (source, include):
        shutil.copy2(src, stage / src.name)
        shutil.copy2(src, out / src.name)
    ok, detail = compile_ea(origin / "MetaEditor64.exe", stage / source.name, out / "compile.log")
    if not ok:
        raise RuntimeError(detail)
    shutil.copy2((stage / source.name).with_suffix(".ex5"), out / source.with_suffix(".ex5").name)
    probe = ROOT / "ea/BrokerSpecProbe.mq5"
    probe_stage = terminal / "MQL5/Scripts/ProjectDatabase" / stamp
    probe_stage.mkdir(parents=True)
    shutil.copy2(probe, probe_stage / probe.name)
    ok, probe_detail = compile_ea(origin / "MetaEditor64.exe", probe_stage / probe.name, out / "probe-compile.log")
    if not ok:
        raise RuntimeError(probe_detail)
    for ext in (".mq5", ".ex5"):
        shutil.copy2((probe_stage / probe.name).with_suffix(ext), out / probe.with_suffix(ext).name)
    inputs = default_inputs(source, include)
    inputs.update(InpDryRun="false", InpNYTimeMode="1", InpManualNYShiftHours="-7",
                  InpBTEnable="true", InpBTFixedLots="0.1",
                  InpBTWindowStart="2026.12.11 15:00:00", InpBTWindowEnd="2026.12.11 23:00:00",
                  InpBTCloseAtEnd="true", InpBTMaxEntries="0")
    preset = "NY4H_Short_" + stamp + ".set"
    text = "; One-session diagnostic, provisional comparison window\n" + "\n".join(f"{k}={v}" for k, v in inputs.items()) + "\n"
    (out / "short.set").write_text(text, encoding="utf-8")
    preset_path = terminal / "MQL5/Profiles/Tester" / preset
    preset_path.parent.mkdir(parents=True, exist_ok=True)
    preset_path.write_text(text, encoding="utf-8")
    expert = str(relative / source.with_suffix(".ex5").name).replace("/", "\\")
    (out / "tester.ini").write_text(f"""[Experts]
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
Visual=1
Report={out / 'report'}
ReplaceReport=0
ShutdownTerminal=0
""", encoding="utf-8")
    manifest = dict(status="PREPARED_DIAGNOSTIC_ONLY", backtest_executed=False,
                    expert=expert, installed_preset=str(preset_path), probe=str(probe_stage / probe.name),
                    compile=detail, probe_compile=probe_detail,
                    raw_tick_size=0.0, effective_tick_size=None,
                    blockers=["Raw tick size zero; broker calculations not yet captured",
                              "Opportunity/session rules provisional; not performance admission",
                              "Real tick coverage, costs and historical UTC+2 alignment require runtime verification"])
    (out / "manifest.json").write_text(json.dumps(manifest, indent=2), encoding="utf-8")
    (out / "README.md").write_text(f"""# NY4H short diagnostic

Fresh compilation: EA and read-only probe each 0 errors, 0 warnings.
No test executed. No trading rules changed. No research run admitted.

1. In MT5 Navigator refresh Scripts. Run ProjectDatabase/{stamp}/BrokerSpecProbe on a BTCUSD chart. It only logs specifications and OrderCalcProfit/OrderCalcMargin calculations; it submits no orders. Save Experts lines here as broker-probe.txt. Failed calculations leave the unit issue unresolved. A point is a platform unit; 100 points at point 0.01 is a price move of 1.00, not 100.00. Never replace observed zero tick size with point as if broker verified it.
2. Ctrl+R: select `{expert}`, BTCUSD, M5, custom dates **2026.12.11 to 2026.12.12**, Every tick based on real ticks, visual mode, USD 100, requested leverage 1:500. Load `{preset_path}`. Refresh Navigator if needed. Do not attach this EA to a chart.
3. Verify manual NY shift -7. This assumes historical broker UTC+2 and NY UTC-5. Reference range is 07:00-11:00 broker = 00:00-04:00 NY, requiring 48 M5 bars. Entry window is 15:00-23:00 broker = 08:00-16:00 NY; this is a provisional comparison variant. Simulated volume is fixed 0.1, max 3 entries per NY day, max 1 open position, 2R target. Fixed lots overrides percentage sizing. Margin rejection on USD100 is a valid observation; do not silently increase deposit or substitute lots.
4. Start the diagnostic after recording the broker checks. Inspect range lines, range-lock message, actual lot size, retcodes, historical tick coverage and close at first tick at/after 23:00 broker. A range not locked or zero trades is a finding, not proof of failure or success. Stop for wrong time alignment or unexplained units/fills.
5. Save tester HTML report, actual input SET and full tester/agent journal in this folder. Record actual tester build, account mode, commissions, spread and available real ticks. Keep this separate from performance results until blockers are resolved. One session cannot establish profitability.

The INI is prepared for a separate config launch, but has not been applied to the running terminal. Use the manual steps above for the existing instance. Source/EX5 hashes are in SHA256SUMS.txt. Prior packages, raw observations and database are preserved.
""", encoding="utf-8")
    hashes = [f"{hashlib.sha256(p.read_bytes()).hexdigest()}  {p.name}" for p in sorted(out.iterdir()) if p.is_file()]
    (out / "SHA256SUMS.txt").write_text("\n".join(hashes) + "\n", encoding="utf-8")
    (ROOT / "backtests/SHORT_LATEST.txt").write_text(str(out) + "\n", encoding="utf-8")
    print(json.dumps(dict(package=str(out), **manifest), indent=2))


if __name__ == "__main__":
    main()
