#!/usr/bin/env python3
"""Reset the scalper's signal watermark so an A/B arm sees the same entry stream.

Scalp_AutoEntry_100USD_EA reads NY-dated scanner CSVs and advances a persisted
watermark (Scalp_AutoEntry_State.csv) so each signal row is acted on once. Three
sequential A/B runs would otherwise consume three different windows of the same
file, comparing different trade sets instead of different management policies.

This tool snapshots the watermark and signal files before a batch, and restores
them before each arm, so every arm starts from an identical state.

Usage:
    python tools/ab_reset_signals.py snapshot --tag 20261220_vt_demo
    python tools/ab_reset_signals.py restore  --tag 20261220_vt_demo
    python tools/ab_reset_signals.py status   --tag 20261220_vt_demo
"""

from __future__ import annotations

import argparse
import shutil
import sys
from pathlib import Path

LIVE = Path.home() / "AppData/Roaming/MetaQuotes/Terminal/9BB124B7D418C7FB69DF2865535BA9BF"
FILES = LIVE / "MQL5/Files"
COMMON = Path.home() / "AppData/Roaming/MetaQuotes/Terminal/Common/Files"
STATE_NAME = "Scalp_AutoEntry_State.csv"
SNAPSHOT_ROOT = Path(__file__).resolve().parents[1] / "backtests/ab-snapshots"


def folder_for(which: str) -> Path:
    """The live EA reads MQL5\\Files; a Strategy Tester agent can only read the
    terminal-shared Common\\Files. Resetting the wrong one silently does nothing."""
    return COMMON if which == "common" else FILES


def signal_files(root: Path) -> list[Path]:
    """Scanner CSVs, matching the EA's CsvPattern() of '<base>_*.csv'."""
    if not root.exists():
        return []
    return sorted(root.glob("Scalp_Scanner_Signals_*.csv"))


def state_file(root: Path) -> Path | None:
    candidate = root / STATE_NAME
    return candidate if candidate.exists() else None


def snapshot(tag: str, which: str) -> int:
    root = folder_for(which)
    dest = SNAPSHOT_ROOT / tag / which
    if dest.exists():
        sys.exit(f"snapshot already exists: {dest} (delete it or use a new --tag)")
    dest.mkdir(parents=True)

    state = state_file(root)
    if state is None:
        sys.exit(f"no {STATE_NAME} in {root}; run the EA once so it writes its watermark")
    shutil.copy2(state, dest / STATE_NAME)

    files = signal_files(root)
    if not files:
        sys.exit(f"no Scalp_Scanner_Signals_*.csv in {root}")
    for f in files:
        shutil.copy2(f, dest / f.name)

    print(f"snapshot {tag} [{which}]: watermark={state.read_text(encoding='utf-8-sig').strip()!r} "
          f"signals={len(files)} -> {dest}")
    return 0


def restore(tag: str, which: str) -> int:
    root = folder_for(which)
    src = SNAPSHOT_ROOT / tag / which
    if not src.exists():
        sys.exit(f"no snapshot for tag {tag} folder {which} at {src}")

    state = state_file(root)
    if state is None:
        sys.exit(f"no {STATE_NAME} in {root} to restore into")
    shutil.copy2(src / STATE_NAME, state)

    # Remove signal files the previous arm may have added, then restore the snapshot.
    for f in signal_files(root):
        f.unlink()
    restored = 0
    for f in sorted(src.glob("Scalp_Scanner_Signals_*.csv")):
        shutil.copy2(f, root / f.name)
        restored += 1

    print(f"restore {tag} [{which}]: watermark={state.read_text(encoding='utf-8-sig').strip()!r} "
          f"signals={restored}")
    return 0


def status(tag: str, which: str) -> int:
    root = folder_for(which)
    state = state_file(root)
    current = state.read_text(encoding="utf-8-sig").strip() if state else "<none>"
    print(f"current watermark [{which}]: {current!r}")

    src = SNAPSHOT_ROOT / tag / which
    if src.exists():
        snap = (src / STATE_NAME).read_text(encoding="utf-8-sig").strip()
        print(f"snapshot {tag}:{' ' * max(0, 12 - len(tag))} {snap!r}")
        print("MATCH" if snap == current else "DIFFER - restore before the next arm")
    else:
        print(f"no snapshot for tag {tag} folder {which}")
    return 0


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("action", choices=["snapshot", "restore", "status"])
    ap.add_argument("--tag", required=True)
    ap.add_argument("--folder", choices=["common", "terminal"], default="common",
                    help="common = Strategy Tester shared folder (default); terminal = live MQL5\\Files")
    args = ap.parse_args()
    sys.exit({"snapshot": snapshot, "restore": restore, "status": status}[args.action](args.tag, args.folder))


if __name__ == "__main__":
    main()
