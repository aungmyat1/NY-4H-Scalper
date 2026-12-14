"""Compile/stage BackBurner for the one-session comparison; never launch MT5."""
from datetime import datetime, timezone
import hashlib
import json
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
    folder = ROOT / "backtests/backburner" / stamp
    folder.mkdir(parents=True)
    relative = Path("ExternalStrategies/ProjectDatabase/BackBurner_Short") / stamp
    stage = terminal / "MQL5/Experts" / relative
    stage.mkdir(parents=True)
    source = ROOT / "ea/TCG_BackBurner_BTC_M5_Research.mq5"
    include = ROOT / "ea/BacktestControls.mqh"
    for src in (source, include):
        shutil.copy2(src, stage / src.name)
        shutil.copy2(src, folder / src.name)
    passed, detail = compile_ea(origin / "MetaEditor64.exe", stage / source.name, folder / "compile.log")
    if not passed:
        raise RuntimeError(detail)
    shutil.copy2((stage / source.name).with_suffix(".ex5"), folder / source.with_suffix(".ex5").name)
    inputs = default_inputs(source, include)
    inputs.update(InpAllowLive="false", InpBTEnable="true", InpBTFixedLots="0.1",
                  InpBTWindowStart="2026.12.11 15:00:00", InpBTWindowEnd="2026.12.11 23:00:00",
                  InpBTCloseAtEnd="true", InpBTMaxEntries="0")
    preset_text = "; BackBurner one-session diagnostic; project-defined research rules\n" + "\n".join(f"{k}={v}" for k, v in inputs.items()) + "\n"
    preset = f"BackBurner_NY_20261211_{stamp}.set"
    installed_preset = terminal / "MQL5/Profiles/Tester" / preset
    installed_preset.parent.mkdir(parents=True, exist_ok=True)
    installed_preset.write_text(preset_text, encoding="utf-8")
    (folder / "inputs.set").write_text(preset_text, encoding="utf-8")
    expert = str(relative / source.with_suffix(".ex5").name).replace("/", "\\")
    (folder / "tester.ini").write_text(f"""[Experts]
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
Report=BackBurner_{stamp}
ReplaceReport=0
ShutdownTerminal=0
""", encoding="utf-8")
    record = dict(status="PREPARED_DIAGNOSTIC_ONLY", lifecycle_status="DRAFT",
                  backtest_executed=False, compile=detail, installed_expert=str(stage / source.with_suffix(".ex5").name),
                  expert=expert, installed_preset=str(installed_preset),
                  historical_period="2026.12.11 to 2026.12.12 broker time",
                  broker_entry_window="2026.12.11 15:00:00 to 23:00:00 exclusive",
                  ny_window_assumption="08:00-16:00 NY assuming broker UTC+2 and NY UTC-5",
                  observed_symbol_specification=None, research_admitted=False,
                  limitations=["Independent project adaptation; no performance validation",
                               "Broker calculation readiness, historical specifications and costs unresolved",
                               "Tester H1 flags and lifecycle counters explain context/setup/guard exclusions",
                               "H1 context reconstruction starts at tester start; no replay of prior context",
                               "No news-event exclusion; no short entries"])
    (folder / "manifest.json").write_text(json.dumps(record, indent=2) + "\n", encoding="utf-8")
    (folder / "README.md").write_text(f"""# BackBurner short diagnostic preparation

Fresh compilation: zero errors, zero warnings. No test launched. Database status remains DRAFT; no research run admitted. This is an independent project interpretation of the BackBurner concept, not an official trader EA. The source version is captured in the package; entry thresholds and numeric rules are unchanged by preparation.

## Run in the existing MT5 terminal
1. Refresh Navigator, open Strategy Tester (Ctrl+R), select `{expert}`.
2. Symbol BTCUSD, timeframe M5, custom dates **2026.12.11 to 2026.12.12**, Every tick based on real ticks, visual mode, USD100 deposit, leverage 1:500, no optimization. The date boundaries are broker time.
3. Load `{installed_preset}`. Confirm InpAllowLive=false, InpBTEnable=true, fixed 0.1 lot, window 15:00-23:00 broker, close at end=true. Fixed lots overrides the 0.25% risk input and can create much larger monetary exposure.
4. The intended window is 08:00-16:00 NY under the same UTC+2 broker winter assumption as the prior three tests. This EA gates entries directly by broker timestamps; it performs no NY conversion. Change both window inputs when changing dates.
5. Start manually when ready. Save the native HTML report and PNGs, full tester/agent journal and actual inputs in this folder. Record actual tester build, leverage, ticks/bars, history quality, commission, swap and fills. No execution evidence is claimed by this preparation.

The INI is for a fresh config launch only; do not assume /config reconfigures an existing terminal. Report is a relative filename in the launched terminal directory. Prepared config uses ShutdownTerminal=0. No terminal was started, stopped or reconfigured by preparation, and no EA was attached to a chart.

## Rules retained
- Long only. Closed H1 bullish breakout above prior 20 H1 highs, candle range >=1.5 H1 ATR14, EMA20 above EMA50 and rising versus three H1 bars earlier.
- Context lasts six hours, invalidated by closed H1 close <=EMA20.
- First M5 RSI14 cross below 30 arms the setup. A later bullish M5 candle must recross RSI to >=30 within three closed bars.
- Market buy after confirmation; SL below setup low by 0.1 M5 ATR14, TP 1.5R. Spread <=15% of stop distance, minimum-stop/margin/volume checks and one matching position.
- Expired or rejected episodes are consumed. No partial exits, breakeven or trailing stop. Session-end adapter closes matching exposure at the first available tick at/after 23:00 broker.

## Diagnostic checks
At least 250 H1 and 250 M5 history bars and initialized indicators are required. The terminal may download these before testing. Tester history warmup does not replay EA state: an H1 impulse completed before the first test tick is not generally reconstructed. On this selected profile the test begins at midnight, 15 hours before the entry window, exceeding the six-hour context lifetime; context eligible at session open can therefore develop during the test. A prior context can still affect first-episode state, so do not assume full equivalence to a continuously running EA.

Strict H1 impulse + RSI recovery rules can produce zero entries on one day. Do not relax rules merely to force a trade. The current source logs tester H1 condition flags, lifecycle transitions, guard exclusions and a BB_SUMMARY. Inspect those counts before attributing zero trades to entry filters or unavailable data. Broker profit/margin probe failures from the prior diagnostics remain unresolved. Raw observations have not been replaced. No trust in historical costs, profitability or live readiness follows from compilation.

Source, include, EX5, compile log, input SET, INI, manifest and SHA256SUMS.txt are saved together. The original comparison packages remain intact.
""", encoding="utf-8")
    files = sorted(f for f in folder.iterdir() if f.is_file())
    (folder / "SHA256SUMS.txt").write_text("".join(hashlib.sha256(f.read_bytes()).hexdigest() + "  " + f.name + "\n" for f in files), encoding="utf-8")
    (ROOT / "backtests/BACKBURNER_LATEST.txt").write_text(str(folder) + "\n", encoding="utf-8")
    print(json.dumps(dict(package=str(folder), **record), indent=2))


if __name__ == "__main__":
    main()
