# Prepared BTCUSD diagnostic comparison

No backtest has run. No terminal was started, stopped or reconfigured.
NY session: 2026-12-11 08:00-16:00 America/New_York
Broker entry window: 2026.12.11 15:00:00 to 2026.12.11 23:00:00
Deposit100 USD; leverage500; fixed0.1lot; real-tick model.
Shared tester-only cutoff closes remaining exposure and cancels pending orders.
This can override the original hold duration; it is an explicit comparison variant.

## btc-scalp-bias-v300
PREPARED_FOR_DIAGNOSTIC
- Neutral HTF bias permits both directions; daily loss gate is not latched; inspect broker retcodes and partial-close behavior.

## ny-4h-range-5m-reentry
PREPARED_FOR_DIAGNOSTIC
- Trustworthy performance not validated: incomplete-range and order-confirmation issues remain. Tester window overrides original cutoff; signal rules unchanged.

## pivot-ema-rsi-scalper-v148
PREPARED_FOR_DIAGNOSTIC
- Default 500-point BE buffer retained. Verify pending/partial/filling behavior in tester; no independent daily-loss halt.

## tcg-backburner-btc-m5-research
PREPARED_FOR_DIAGNOSTIC
- Independent BackBurner-inspired research adaptation, not official trader EA; numeric filters/exits proposed and no news filter implemented. Runtime/edge unvalidated.

## Run manually in the existing MT5 terminal
Ctrl+R, select staged EA, BTCUSD/M5, dates2026.12.11-2026.12.12, deposit100, leverage1:500.
Load the matching installed ProjectDB preset and verify window/volume inputs.
Select Every tick based on real ticks; run one EA at a time.
Save report and journal into its prepared folder.
Confirm actual symbol-specific margin and resulting lot size; requested leverage is not a guarantee.
The terminal is currently in use. Do not assume /config is applied to an already-running instance.
INI files have ShutdownTerminal=0 and are not launched by this script.
Manifest drafts require actual build, account mode, data coverage and cost/fill settings before research.py admission.
Partial results, absent trades and rejected orders are valid observations; do not invent fills.
