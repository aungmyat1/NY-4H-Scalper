# Scalp_AutoEntry_100USD_EA — Strategy Tester workflow

Owner-verified 2026-12-17. Two backtest classes, kept strictly separate.

## 1. Tester file sandbox (why Common\Files is mandatory)

Strategy Tester agents run isolated: each agent has its own `MQL5\Files`
(`%APPDATA%\MetaQuotes\Tester\<instance>\Agent-*\MQL5\Files`). An EA in the tester
**cannot** read the live terminal's `MQL5\Files`. Only `FILE_COMMON`
(`Terminal\Common\Files`) is shared between the terminal and the agents.

Consequences for this CSV-driven EA:

- `InpCsvCommonFolder=true` is **required** for backtesting. `false` yields 0 signals
  regardless of tick count (observed: 0 trades over 801,729 real ticks).
- Fixed 2026-12-17: `PollScannerCsv()` built `commonFlag` but never passed it to the
  scanner `FileOpen`, so `true` found the CSV via `FileFindFirst` then silently failed
  to open it. See `ea/Scalp_AutoEntry_100USD/Scalp_AutoEntry_100USD_EA.mq5`.
- Backtest state/funnel writes land in the **agent** folder, not the live terminal
  folder — live watermark and funnel are not clobbered. The one real hazard is the
  `FILE_COMMON` state file, so runs here use dedicated base names (`ScalpBT_*`) and no
  live-name collision occurs.

## 2. Feed rules (Recommendation: match symbol, price, timestamp)

- **Symbol must match the tester chart symbol.** Testing `XAUUSD-VIP`? Rows must be
  `XAUUSD-VIP`. Mismatched symbols are either blocked by `MAX_PER_SYMBOL` or
  mis-sized against the wrong instrument.
- **Prices must come from the tester's own bars.** Copying scanner prices from
  another symbol/date compresses the stop to the broker minimum and inflates size by
  an order of magnitude.
- **`server_time` must sit inside the run window** in tester `TimeCurrent()` terms.
  In the tester, `TimeCurrent()` starts at 00:00 UTC; the 15:05 row here evaluated at
  `01:00:06`. `InpWatermarkFutureTolSec=60` governs how far ahead a row may be.

## 3. Verified lifecycle evidence (EURUSD-VIP, 2026-12-11, real ticks)

```text
15:04  ENTRY EURUSD-VIP SELL lot=0.01 entry=1.08241 sl=1.08321 risk=0.80
15:16  PARTIAL_1R_SKIP ... vol=0.01 too small for 50% split; BE only
15:16  BE_1R EURUSD-VIP #2 SL moved to 1.08236
15:55…16:10  TRAIL_1R_SELL ... SL 1.08129 -> 1.08083 (ATR ~0.00040)
```

Profit factor 0 (single trade), so this establishes lifecycle correctness, **not** edge.

## 4. Binding constraint: XAUUSD at $100 (1:100 vs 1:125)

Margin via the broker's own `OrderCalcMargin` (XAUUSD = price x lots x contract 100 / leverage):

| Symbol | Leverage | 0.01 lot margin | % of $100 | vs `InpMaxMarginPct=30` |
|---|---|---|---|---|
| XAUUSD-VIP | 1:100 | **$37.19** | 37.2% | ✗ rejected |
| XAUUSD-VIP | 1:125 | **$29.75** | 29.8% | ✓ passes |
| EURUSD-VIP | either | **$10.82** | 10.8% | ✓ passes |

### 1:100 — margin blocks XAUUSD
```text
SKIP XAUUSD-VIP: margin 37.19 > allowed 30.00 (free 100.00)
```

### 1:125 — margin passes, but min-lot RISK becomes the binding limit
XAUUSD then enters and the constraint moves to per-trade risk:
```text
15:04  ENTRY XAUUSD-VIP BUY lot=0.01 entry=3719.27 sl=3715.13 risk=4.14
15:05  stop loss triggered  -> -4.16
15:09  NY4H_RECL SELL -> GUARD:DAILY_LOSS_HALT_EA(-4.16)
```

- The 400-point XAUUSD stop means the 0.01-lot minimum risks **$4.14 = 4.14% of $100**,
  far above the 0.5% risk target (`InpRiskPercent=0.50`). At 0.01 lots the risk target
  cannot be met; the broker minimum dominates.
- That single loss ($4.16) exceeds `InpMaxDailyLossUsd=3.00`, so the EA halts for the
  rest of the day after one XAUUSD trade.
- It passed `InpMaxMinLotRiskPct=5.0` only narrowly (4.14% < 5%). Tightening that cap
  below ~4.2% would reject XAUUSD at the sizing gate instead of via the daily halt.

**Conclusion:** at 1:125 XAUUSD is *executable* but still not *viable* on a $100
account — a single minimum-lot stop-out is a 4.16% hit and shuts the EA down for the
day. FX (EURUSD/GBPUSD) fits: 0.01 lot margin ~$10.82, and the 100-point stop risks
~$1.00 at 0.01 lot.

`InpStrictMaxRiskUsd` (0 = off) is a separate hard min-lot risk cap, not the margin
guard; it is off here and is not the limiter.

## 5. Routines

Harness: `tools/Run_ScalpBT_Helper.ps1` (Prepare / Replay / Summarize / Restore).
Pre-flight: `tools/Check_ScalpBT_Agent.ps1` — run before starting a new tester job.
Cohort check: `tools/Get_ScalpBT_Cohort.ps1` — Phase 1 data readiness, run before
choosing a replay window.

```powershell
.\tools\Get_ScalpBT_Cohort.ps1          # Phase 1: what real signal history exists?
.\tools\Check_ScalpBT_Agent.ps1         # is the tester agent idle?
.\tools\Run_ScalpBT_Helper.ps1 -Mode Replay -TestDate "2026-12-09" -EndDate "2026-12-17" -Symbol "XAUUSD-VIP"
# run the Strategy Tester (InpCsvCommonFolder=true, real ticks)
.\tools\Run_ScalpBT_Helper.ps1 -Mode Summarize
.\tools\Run_ScalpBT_Helper.ps1 -Mode Restore -TestDate "2026-12-09" -EndDate "2026-12-17"
```

### Phase 1 readiness (2026-12-17) — SPARSE, expectancy study not yet possible

```text
ny_date range : 2026-12-17 .. 2026-12-17 (1 distinct day(s))
real rows     : 23  |  archive rows: 2
  GBPUSD-VIP   1 row(s)
  XAUUSD-VIP   24 row(s)
SPARSE - fewer than 3 distinct days; not enough for an expectancy study.
```

- **Only one day of real history** (2026-12-17). 12-16 is header-only.
- **Zero EURUSD-VIP and zero BTCUSD rows** — the three-symbol Replay study cannot
  run for those symbols yet; only XAUUSD-VIP has real signal data.
- Signal mix is narrow: 17 `NY4H_RECL` + 7 `TREND_PB`, all XAUUSD-VIP, 22 PRIME /
  2 GOOD. No WATCH rows in real data.
- The live scanner is still accumulating (the 12-17 file grew from 14 to 25 rows
  during this session), so re-run the cohort check before each study.

**Do not judge a symbol on a handful of trades.** Separate guard friction
(`SIZE_REJECTED`, `FILTER:*`, margin blocks) from signal expectancy (net P&L, profit
factor, max drawdown, `BE_1R` / `TRAIL_1R_*` outcomes on executed trades) — a symbol
can fail because 0.01-lot risk is too large for $100 rather than because the setup
has no edge.

**An MCP timeout does not mean the tester failed.** The agent often finishes right
after the call times out. Check the agent log's `LastWriteTime` and the funnel CSV
before re-running, and do not kill `metatester64` unless the agent is truly stalled
mid-run — killing it desyncs the MCP job state
(`requested run_id does not match the active tester job`). A resident `metatester64`
stays alive between runs, so process presence alone does not mean a run is active;
compare the last `started with inputs` against the last `thread finished`.

```powershell
.\tools\Run_ScalpBT_Helper.ps1 -Mode Prepare -TestDate "2026-12-11" -Symbol "EURUSD-VIP"
# run the Strategy Tester (InpCsvCommonFolder=true, real ticks)
.\tools\Run_ScalpBT_Helper.ps1 -Mode Summarize
.\tools\Run_ScalpBT_Helper.ps1 -Mode Restore -TestDate "2026-12-11"
```

- **Prepare** backs up live State/Funnel, clears stale `Common\Files\Scalp_Scanner_Signals_*.csv`
  and the agent funnel, then writes the test CSV. The live scanner writes to the
  *terminal* folder (no `FILE_COMMON`), so any `Scalp_Scanner_Signals_*.csv` in Common
  is a test artifact and must be cleared or the EA picks up a previous run's rows.
- **Restore** deletes the test CSV + agent artifacts and puts live State/Funnel back,
  but **skips any live file newer than its backup** — the live EA may be attached and
  writing, and overwriting it would drop rows or rewind the watermark.

### Three gotchas that make rows silently fail

1. **The EA sizes from the LIVE ask/bid, not the signal's `entry`.** `sl`/`tp` must be
   valid relative to the tester's price at evaluation time, not the row's `entry`.
   A stop on the wrong side of the live price gives `ORDER_FAILED:10016 (invalid stops)`.
2. **`InpWatermarkFutureTolSec` sets how early a row evaluates.** With `3600` the row
   evaluates a full hour early; with `60` it evaluates ~1 min early. Anchor prices to
   the evaluation time, not the row's `server_time`.
3. **Row order matters.** `MAX_PER_SYMBOL` is checked before sizing, so a wide-SL
   `SIZE_REJECTED` test must run while no position is open, or the guard fires first.
4. **The EA reads only the 2 newest CSVs** (`CollectCsvFiles(files, 2)`). A multi-day
   range must be combined into ONE file or older days are silently ignored — observed:
   a 3-file range evaluated only 2 days (6 of 9 rows). The helper now combines the
   range into the newest date's file.

### Multi-day runs

```powershell
.\tools\Run_ScalpBT_Helper.ps1 -Mode Prepare -TestDate "2026-12-09" -EndDate "2026-12-11" -Symbol "EURUSD-VIP"
```

`-PriceMap` supplies real per-day prices (fetch them with `get_chart_history`); without
it the per-symbol fallback prices are used, which is a plumbing test only.

### Replay mode (real historical scanner rows)

```powershell
.\tools\Run_ScalpBT_Helper.ps1 -Mode Replay -TestDate "2026-12-09" -EndDate "2026-12-17" -Symbol "XAUUSD-VIP"
```

Filters real `*Scalp_Scanner_Signals_*.csv` rows (terminal + Common) by symbol, date
range, and optional `-SourceTag` / `-Strategy`, dedupes, and writes ONE combined file
named for the newest date so `CollectCsvFiles(files, 2)` cannot drop earlier days.
15-column archive rows have no `source_tag`, so they are tagged `REPLAY`.

**Replay cannot include today.** The tester's clock only reaches the last completed
day, so rows stamped today are rejected as future:
`Skipped row with implausible timestamp 2026.12.17 15:25:39`. Replay a date range
that ends at least one day in the past.

### Model choice: screen fast, verify on real ticks

| Model | EURUSD 3-day ticks | Wall clock | Use for |
|---|---|---|---|
| `1 minute OHLC` | 16,923 | **34 s** | fast screening of signal/risk logic |
| `real ticks` | 532,914 | ~2-10 min | `BE_1R` / `TRAIL_1R_*` lifecycle accuracy |

`1 minute OHLC` is **31x fewer ticks** and ~10x faster. Screening run reproduced the
same outcome mix (1 `EXECUTED`, 5 `SIZE_REJECTED`, 3 `FILTER:status(WATCH)`) but a
different P&L (-0.48 vs -0.16) — intrabar path differs, so use it to screen, then
confirm on real ticks.

### Multi-symbol trade-management validation (real ticks, $100 @ 1:125)

Each symbol run separately on real ticks with stops anchored to the tester's actual
bid/ask. All three reached `ENTRY` and the 1:1 lifecycle:

| Symbol | Entry | Risk | Lifecycle observed | Net |
|---|---|---|---|---|
| EURUSD-VIP | 1.08181 BUY | $0.48 | `PARTIAL_1R_SKIP` -> `BE_1R` -> `TRAIL_1R_SELL` -> SL | +1.57 |
| XAUUSD-VIP | 3718.99 SELL | $0.50 | `PARTIAL_1R_SKIP` -> `BE_1R` SL->3718.94 | +0.50 |
| BTCUSD | 46633.59 SELL | $0.66 | SL (no 1:1 reached) | -0.67 |

- **`PARTIAL_1R_SKIP` never blocks `BE_1R`** — confirmed on both EURUSD and XAUUSD:
  the 0.01-lot floor skips the split, then `BE_1R` still moves the stop.
- **No `ret=10016`** on any `BE_1R` / `TRAIL_1R_*` modification across all three symbols.
- **`InpBreakevenBufferPts=5` is symbol-relative.** On XAUUSD (point 0.01) 5 pts =
  $0.05, so `BE_1R` moved the stop only 0.05 past entry (3718.99 -> 3718.94). On
  EURUSD (point 0.00001) 5 pts = 0.5 pip. The buffer is far tighter on gold in
  price terms than on FX.
- **Stop distance must be anchored to the tester's live bid/ask, not the row's
  `entry`.** XAUUSD rows anchored at 3719.13 were rejected (`risks 2.14 / 1.52`)
  because the tester's ask was ~3720.15; re-anchoring to the actual bid/ask
  (3718.99 / 3720.15) produced `risk=0.50` and clean entries.

### LIVE preset screening (EURUSD-VIP, 2026-12-09..11, m1 ohlc)

`Scalp_AutoEntry_100USD_EA_LIVE.set` values (`InpStrictMaxRiskUsd=1.00`,
`InpMaxMinLotRiskPct=0.75`, `InpMaxDailyLossUsd=1.00`, `InpMaxDailyTrades=2`):

| Outcome | Count |
|---|---|
| `SIZE_REJECTED` | 8 |
| `EXECUTED` | 1 |
| `FILTER:status(WATCH)` | 1 |

Only **1 of 9** rows executed; the rest were rejected by
`min-lot 0.01 risks 1.51-4.23 USD > strict cap 1.00 USD`. The LIVE preset is
deliberately strict — on a $100 account it will trade very rarely.

### Multi-symbol executor comparison (2026-12-16, $100 @ 1:125, real ticks)

**`MultiPairScalperEA` bid/ask bug — FIXED 2026-12-17.** `CSymbolInfo::Refresh()`
leaves bid/ask at 0.0 in the Strategy Tester, so `sl = bid + 20 pips` became
`0.00200` and `tp = bid - 35 pips` became `-0.00350` (326 `invalid stops`, 0 trades).
Added a `GetValidQuotes()` helper reading `SymbolInfoTick()` and rejecting
`bid<=0 || ask<=0 || ask<=bid`; the spread gate now also rejects a 0.0 spread.
Source: `MQL5\Experts\Advisors\MultiPairScalperEA.mq5`. Recompiled 0 errors.

| EA | Symbol | Trades | Wins | Losses | Net | PF |
|---|---|---|---|---|---|---|
| `MultiPairScalperEA` (fixed) | EURUSD-VIP | 5 | 4 | 1 | **+8.04** | 35.96 |
| `MultiPairScalperEA` (fixed) | XAUUSD-VIP | 0 | - | - | 0 | - |
| `Scalp_AutoEntry_100USD_EA` (cap $3) | XAUUSD-VIP | 1 | 1 | 0 | **+1.59** | - |

- **EURUSD-VIP now trades correctly:** 5 valid entries with real prices
  (`sl: 1.06863 tp: 1.06313`), 4 TP hits, 1 SL, max equity DD 2.10 (1.98%).
- **XAUUSD-VIP still 0 trades — but for a legitimate reason.** The fix removed the
  invalid stops; the spread gate now correctly rejects: XAUUSD spread 27 points /
  pip 0.10 = **2.7 pips > `InpMaxSpreadPips=2.0`**. Raise that input to trade gold.
- **`Scalp_AutoEntry_100USD_EA` with `InpStrictMaxRiskUsd=3.00`** (tester-only set)
  produced a full lifecycle on XAUUSD: `ENTRY risk=1.45` -> `PARTIAL_1R_SKIP` ->
  `BE_1R` SL->3654.01 -> **TP hit** -> +1.59. The wide-stop row (10.29) was still
  rejected. Keep the live preset at $1.00; use a tester-only set for lifecycle work.

### Per-symbol presets (validated 2026-12-16, $100 @ 1:125, real ticks)

`InpBreakevenBufferPts` and `InpTrailStepPoints` are raw `_Point`, so they must be
scaled per instrument class. Presets in `profiles/ScalpBT_Sym_*.set`:

| Setting | EURUSD-VIP | XAUUSD-VIP | BTCUSD |
|---|---|---|---|
| `InpMaxSpreadPoints` | 20 | 40 | **2500** |
| `InpStrictMaxRiskUsd` | 1.00 | 3.00 | 3.00 |
| `InpBreakevenBufferPts` | 8 | 20 | 100 |
| `InpTrailAtrMult` | 1.35 | 1.75 | 2.00 |
| `InpTrailStepPoints` | 8 | 20 | 100 |

| Symbol | Trades | Wins | Losses | Net | Lifecycle |
|---|---|---|---|---|---|
| EURUSD-VIP | 1 | 1 | 0 | **+0.08** | `BE_1R` -> 1.07056 (entry+8 pts) -> SL at BE |
| XAUUSD-VIP | 1 | 1 | 0 | **+1.59** | `BE_1R` -> 3653.86 (entry+20 pts) -> **TP** |
| BTCUSD | 1 | 1 | 0 | **+1.90** | `BE_1R` -> 44059.97 (entry+100 pts) -> **TP** |

**Buffer scaling confirmed empirically:** the same `BE_1R` logic moved the stop
$0.05 past entry at 5 pts (XAUUSD) and $0.20 at 20 pts — the buffer is raw points,
so 5 pts is far tighter on gold than on FX.

**BTCUSD spread is ~1,694-1,711 points.** A 150-point cap rejected every entry
(`GUARD:SPREAD_CAP(1711.0pts)`); 2500 is required. Do not reuse FX spread caps on
crypto.

**No `ret=10016`** on any `BE_1R` / `TRAIL_1R_*` modification across all three.

## 6. 100% trailing exit model (2026-12-18)

The exit path is a three-phase model. Entry, the `InpStrictMaxRiskUsd` cap, the
spread cap and the stops-distance guards are unchanged.

| Phase | Trigger | Behaviour |
|---|---|---|
| 1. Initial protection | below +1R | Scanner SL untouched; no trailing on the first tick |
| 2. Arming gate | +1R reached | Optional partial, SL to entry + symbol buffer, `trailArmed` latched in GV state |
| 3. Runner | after +1R, closed M5 bar | ATR(14) trail on the full remaining position |

### New inputs

| Input | Default | Purpose |
|---|---|---|
| `InpUsePartialAt1R` | `false` | `false` keeps 100% of the position riding; `true` restores the 50% partial without recompiling |
| `InpClearTpOnTrailArm` | `false` | `false` keeps the scanner TP; `true` clears it for an uncapped runner |
| `InpTrailMinDeltaAtr` | `0.25` | Minimum SL improvement as an ATR fraction |
| `InpTrailMinDeltaTicks` | `5` | Minimum SL improvement in tick sizes |

`InpEnablePartial1R` must also be `true` for a partial to occur; with
`InpUsePartialAt1R=false` the partial block is skipped entirely, which is what
already happened automatically on 0.01-lot trades that cannot be split.

### ATR multiplier bands

`RunnerAtrMultForSymbol` floors the preset value per symbol class, so a
hand-edited preset cannot trail tighter than the band minimum:

| Class | Floor | Preset |
|---|---|---|
| Major FX (EURUSD/GBPUSD/USDJPY/USDCHF-VIP) | 1.25 x M5 ATR(14) | 1.35 |
| Gold (XAUUSD-VIP) | 1.50 x M5 ATR(14) | 1.60 |
| Crypto (BTCUSD, ETHUSD) | 1.60 x M5 ATR(14) | 1.75 |

### MQL5 hardening guards

- **One-way ratchet + minimum step** — `MinTrailDelta` requires the larger of
  `InpTrailMinDeltaAtr x ATR`, `InpTrailMinDeltaTicks x tickSize` and the
  per-symbol `EffTrailStepPoints`, so a modify is only sent on a real
  improvement (avoids `10025 NO_CHANGES` journal spam).
- **Tick-size rounding** — `NormalizeToTick` rounds every candidate price to
  `SYMBOL_TRADE_TICK_SIZE`, not just `_Digits`.
- **Stops & freeze level** — the candidate is clamped against
  `SYMBOL_TRADE_STOPS_LEVEL + spread` (avoids `10016 INVALID_STOPS`), and a
  candidate inside `SYMBOL_TRADE_FREEZE_LEVEL` is skipped for that tick with a
  `TRAIL_SKIP_FROZEN` log line instead of retrying into `10029 FROZEN`.
- **Durable state** — `entryPrice`, `initialRisk`, `partialDone`, `beDone`,
  `trailArmed` and `lastTrailBar` are persisted via `GlobalVariableSet` keyed by
  `ACCOUNT_LOGIN`, `1144985` and `POSITION_IDENTIFIER`; `PruneClosedGvStates()`
  runs in `OnInit()`.

### Rollout sequence

1. Both toggles default to the reversible setting, so the 50% partial can be
   restored from the Inputs tab without recompiling.
2. Compile and sync both the build subfolder and the root
   `Experts\Scalp_AutoEntry_100USD_EA.ex5`; verify identical SHA-256 hashes.
3. Run `-Mode Replay` with **Every tick based on real ticks** — trailing stops
   depend on intrabar price paths, so generated ticks are not sufficient.
4. Keep `InpAllowAutoTrading=false` on all 7 symbols until the 100%-trailing
   replay meets the expectancy, MFE-giveback and $3.00 daily-halt targets.

### Verified 100%-trailing replay (XAUUSD-VIP, 2026-12-17, $100 @ 1:125, real ticks)

Profile: `profiles/ScalpBT_Trail100_XAU_1217_L125.ini` +
`profiles/ScalpBT_Trail100_XAU.set` (live XAUUSD preset with only
`InpCsvCommonFolder=true`, `InpAllowAutoTrading=true` and the retry/watermark
tester overrides applied).

`2026.12.17 00:00:00   EXIT MODE | partial=OFF(50%) be=ON trail=ON clearTpOnArm=NO minDelta=0.25ATR/5ticks`

| Time (server) | Event |
|---|---|
| 12:20:03 | `ENTRY XAUUSD-VIP SELL lot=0.01 entry=3686.61 sl=3688.55 tp=3653.31 risk=1.94` |
| 12:21:32 | `BE_1R XAUUSD-VIP #2 SL moved to 3686.41` |
| 12:30:00 | `TRAIL_1R_SELL #2 SL -> 3683.06 (ATR=3.71357 mult=1.60 tp=3653.31)` |
| 13:15:00 | `TRAIL_1R_SELL #2 SL -> 3679.88 (ATR=3.64786 mult=1.60 tp=3653.31)` |
| 13:46:13 | `deal #3 buy 0.01 XAUUSD-VIP at 3679.89` — SL exit |

- **No partial close:** `deal #2` (0.01) is matched by a single 0.01 exit deal
  (`#3`), and no `PARTIAL_1R` line appears. Under the previous build the same
  setup logged `PARTIAL_1R_SKIP ... too small for 50% split`.
- **Position ran to the trail, not the TP:** the TP was 3653.31 and price only
  reached 3679.88, so the exit is the trailed stop. `clearTpOnArm=NO` kept the
  TP intact as intended.
- **Both trail steps exceeded the ratchet:** 3686.41 -> 3683.06 -> 3679.88.
- **Zero server errors:** no `10016 INVALID_STOPS`, `10025 NO_CHANGES` or
  `10029 FROZEN` in any `BE_1R` / `TRAIL_1R_*` modification.
- Tester `final balance 106.24 USD` from 100.00.

Caveat: the replay window is one day and only 2 of 32 replayed rows were
executable (28 were `SIZE_REJECTED` by the $2.00 min-lot cap, 1 hit the daily
trade cap). This confirms the exit engine, not the expectancy. Keep
`InpAllowAutoTrading=false`.

## 7. Live-ready per-symbol presets (DISARMED)

`ea/Scalp_AutoEntry_100USD/Scalp_AutoEntry_LIVE_{EURUSD,XAUUSD,BTCUSD}.set` — one
instance per symbol chart, all with `InpAllowAutoTrading=false`.

| Setting | EURUSD-VIP | XAUUSD-VIP | BTCUSD |
|---|---|---|---|
| `InpSymbolFilter` | EURUSD-VIP | XAUUSD-VIP | BTCUSD |
| `InpCsvCommonFolder` | false | false | false |
| `InpStrictMaxRiskUsd` | 1.00 | 1.00 | 1.00 |
| `InpMaxDailyLossUsd` | 3.00 | 3.00 | 3.00 |
| `InpMaxDailyTrades` | 3 | 3 | 3 |
| `InpMaxOpenPositions` | 1 | 1 | 1 |
| `InpMaxSpreadPoints` | 20 | 40 | 2500 |
| `InpBreakevenBufferPts` | 8 | 20 | 100 |
| `InpTrailAtrMult` | 1.35 | 1.75 | 2.00 |
| `InpTrailStepPoints` | 8 | 20 | 100 |

Differences from the tester presets (`profiles/ScalpBT_Sym_*.set`), which are for
lifecycle research only:

- `InpStrictMaxRiskUsd` **1.00** (not 3.00) — a single 0.01-lot gold/crypto stop-out
  at $2-3 would be 2-3% of a $100 account.
- `InpMaxOpenPositions` **1** (not 2) — two simultaneous positions on gold/crypto
  can breach the daily loss limit quickly.
- `InpMaxDailyTrades` **3** (not 4).
- `InpCsvCommonFolder` **false** — the live scanner writes to the terminal
  `MQL5\Files`; `true` is only for Strategy Tester runs.

At a $1.00 cap most 0.01-lot XAUUSD/BTCUSD stops will be `SIZE_REJECTED`. That is
intended capital preservation on a small account, not a fault.

### Arming sequence

1. Attach the matching preset to each symbol chart with `InpAllowAutoTrading=false`.
2. Verify the live scanner writes `Scalp_Scanner_Signals_<NY-date>.csv`, the
   watermark advances, and the funnel logs expected decisions.
3. Arm only after multi-day `-Mode Replay` passes your gates (PF >= 1.25-1.30,
   max DD <= 10-15%, adequate sample, zero stop/guard anomalies).

### Per-symbol constraints at $100 (verified)

| Symbol | 0.01-lot margin | Binding limit | Observed |
|---|---|---|---|
| EURUSD-VIP | $10.82 | none at 1:125 | `EXECUTED` + full lifecycle |
| XAUUSD-VIP | $29.75 @ 1:125 ($37.19 @ 1:100) | margin at 1:100; min-lot risk at 1:125 | `SIZE_REJECTED` / `DAILY_LOSS_HALT_EA` |
| BTCUSD | **$0.91** | min-lot risk only | `SKIP BTCUSD: min-lot 0.01 risks 2.16 USD > strict cap 1.00 USD` |

BTCUSD margin is negligible; a 150-point stop on 0.01 lot risks ~$1.50-2.16, so
`InpStrictMaxRiskUsd` is the gate, not `InpMaxMarginPct`.

### Verified harness run (EURUSD-VIP, 2026-12-11, $100 @ 1:125, real ticks)

`InpStrictMaxRiskUsd=1.00`, `InpWatermarkFutureTolSec=60`, 174,028 real ticks:

| Row | Intent | Observed |
|---|---|---|
| SELL 200-pt stop | wide-SL rejection | `SKIP ... min-lot 0.01 risks 1.53 USD > strict cap 1.00 USD` |
| BUY 40-pt stop | eligible entry | `ENTRY ... lot=0.01 risk=0.42` -> SL -> -0.42 |
| WATCH score 58 | filter rejection | `FILTER:status(WATCH)` |

Funnel summary: 1 `EXECUTED`, 1 `SIZE_REJECTED`, 1 `FILTER:status(WATCH)`.

### Verified multi-day run (EURUSD-VIP, 2026-12-09..11, $100 @ 1:125, real ticks)

532,914 real ticks, 864 bars, 9 rows (3/day), 3 trades:

| Outcome | Count |
|---|---|
| `EXECUTED` | 3 |
| `SIZE_REJECTED` | 3 |
| `FILTER:status(WATCH)` | 3 |

Net **-0.16 USD**, profit factor 0.84, max equity drawdown 1.26 USD (1.25%).
This is a guard/lifecycle harness, not an edge measurement — the rows are synthetic.

- **Before a run:** back up live `MQL5\Files\Scalp_AutoEntry_State.csv` and
  `Scalp_AutoEntry_Funnel.csv` (see `live_state_backup/`).
- **During:** nothing in the terminal is touched by the tester; verify the agent
  folder for `Scalp_AutoEntry_*` output.
- **After:** restore/verify live state and confirm the attached chart EA is as
  intended. As of 2026-12-17 the live chart `BTCUSD,M15` carries the EA with
  `InpAllowAutoTrading=true`, `InpRiskPercent=2.0`, `InpMaxDailyLossUsd=15.0`. The
  EA is `armed=YES` on a live/demo chart — confirm this is intended before
  continuing, and disarm when no live capture is running.

## 8. Artifacts

- `signals/` symbol-matched, date-matched CSV rows used above.
- `profiles/` `.set` (inputs) and `.ini` (tester config) per run.
- `results/` Strategy Tester reports (xlsx) per run.
- `live_state_backup/` live terminal state captured before testing.

## 9. Still open

- `TimeCurrent()` maps to UTC in the tester; validate session windows against actual
  bars (the winter "UTC+2" assumption was one hour off in the observed run).
- The daily reset uses UTC day-start, not NY midnight, so `InpDailyLossEaOnly` /
  `InpMaxDailyLossUsd` bucket differently from live.
- Edge evaluation needs historical scanner logs or walk-forward windows, not a few
  hand-crafted rows.
# Signal Bus v2 native transport probe

The isolated mechanical probe at [bus-native-probe-20261220T150734727763Z](bus-native-probe-20261220T150734727763Z/RESULT.json)
passes 15 native MT5 checks covering exclusive file handles/reopen, preview mode, actual CSV emission/parser compatibility,
disarmed funnel attribution, magic/risk context and durable deduplication. It is not a strategy backtest or two-chart/crash test.
Earlier probe directories preserve unsuccessful fixture-logger and cold-start runs. The production BTC registry remains disabled.
Reproduce through `python tools/ab_reset_signals.py native-probe`; see the [bus guide](../../ea/Scalp_AutoEntry_100USD/SIGNAL_BUS.md).
