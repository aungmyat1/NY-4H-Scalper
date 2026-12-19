#!/usr/bin/env python3
"""Ingest an MT5 Strategy Tester report into strategy_db/strategies.db.

Records one row per (run_tag, arm_name, report_sha256) so re-ingesting the same
report is idempotent. Metrics come from the exported .htm report; the
[AB_TESTER] line in the agent log, when present, overrides them and is also
cross-checked against the --arm argument.
"""

from __future__ import annotations

import argparse
import hashlib
import re
import sqlite3
import sys
from datetime import datetime, timezone
from html.parser import HTMLParser
from pathlib import Path

ARMS = ("BASELINE", "VAR_A_NO_TRAIL", "VAR_B_TRAIL")


class _ReportTableParser(HTMLParser):
    def __init__(self) -> None:
        super().__init__()
        self._in_cell = False
        self._buf: list[str] = []
        self.cells: list[str] = []

    def handle_starttag(self, tag: str, attrs) -> None:
        if tag.lower() in ("td", "th"):
            self._in_cell = True
            self._buf = []

    def handle_endtag(self, tag: str) -> None:
        if tag.lower() in ("td", "th") and self._in_cell:
            self.cells.append(" ".join("".join(self._buf).split()).strip())
            self._in_cell = False

    def handle_data(self, data: str) -> None:
        if self._in_cell:
            self._buf.append(data)


def decode_text(raw: bytes) -> str:
    """MT5 writes reports and logs as UTF-16LE with a BOM; fall back to UTF-8."""
    if raw[:2] in (b"\xff\xfe", b"\xfe\xff"):
        return raw.decode("utf-16", errors="ignore")
    return raw.decode("utf-8-sig", errors="ignore")


def _to_float(val: str | None) -> float | None:
    """First numeric token in a cell.

    Cells can carry a secondary parenthesised value, e.g. '97.58 (0.97%)'.
    Stripping every non-numeric character would fuse them into '97.580.97',
    so take the leading number instead.
    """
    if not val:
        return None
    m = re.search(r"-?\d+(?:\.\d+)?", val.replace(" ", ""))
    if not m:
        return None
    try:
        return float(m.group(0))
    except ValueError:
        return None


def parse_report_metrics(report_path: Path) -> dict[str, float | int | None]:
    text = decode_text(report_path.read_bytes())
    parser = _ReportTableParser()
    parser.feed(text)
    cells = parser.cells

    metrics: dict[str, float | int | None] = {
        "net_profit": None,
        "gross_profit": None,
        "gross_loss": None,
        "profit_factor": None,
        "expected_payoff": None,
        "equity_dd_abs": None,
        "equity_dd_pct": None,
        "total_trades": None,
    }

    label_map = {
        "total net profit": ("net_profit", float),
        "gross profit": ("gross_profit", float),
        "gross loss": ("gross_loss", float),
        "profit factor": ("profit_factor", float),
        "expected payoff": ("expected_payoff", float),
        "total trades": ("total_trades", int),
    }

    for i, cell in enumerate(cells):
        key = cell.lower().rstrip(":")
        nxt = cells[i + 1] if i + 1 < len(cells) else ""

        if key in label_map:
            field, typ = label_map[key]
            parsed = _to_float(nxt)
            if parsed is not None:
                metrics[field] = int(round(parsed)) if typ is int else parsed
            continue

        if "equity drawdown" not in key:
            continue

        # 'Maximal' is the figure Recovery Factor should use. 'Absolute' has no
        # percentage, and 'Relative' puts the percentage outside parentheses.
        if "maximal" in key:
            metrics["equity_dd_abs"] = _to_float(nxt)
            m_pct = re.search(r"(\d+(?:\.\d+)?)\s*%", nxt)
            if m_pct:
                metrics["equity_dd_pct"] = float(m_pct.group(1))
        elif "absolute" in key and metrics["equity_dd_abs"] is None:
            metrics["equity_dd_abs"] = _to_float(nxt)
        elif "relative" in key and metrics["equity_dd_pct"] is None:
            m_pct = re.search(r"(\d+(?:\.\d+)?)\s*%", nxt)
            if m_pct:
                metrics["equity_dd_pct"] = float(m_pct.group(1))

    return metrics


def parse_log_override(log_path: Path | None) -> dict[str, float | int | str | None]:
    if not log_path or not log_path.exists():
        return {}
    content = decode_text(log_path.read_bytes())
    matches = re.findall(
        r"\[AB_TESTER\]\s+arm=(\S+)\s+ladder=(\d+)\s+atr_trail=(\d+)\s+"
        r"net=([-\d.]+)\s+max_dd=([-\d.]+)\s+pf=([-\d.]+)\s+trades=(\d+)\s+score=([-\d.]+)",
        content,
    )
    if not matches:
        return {}
    arm, ladder, trail, net, dd, pf, trades, score = matches[-1]
    return {
        "arm_name": arm,
        "use_external_ladder": int(ladder),
        "enable_atr_trail": int(trail),
        "net_profit": float(net),
        "equity_dd_abs": float(dd),
        "profit_factor": float(pf),
        "total_trades": int(trades),
        "tester_score": float(score),
    }


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--db", default=r"E:\4NY Sclap\strategy_db\strategies.db")
    ap.add_argument("--report", required=True, type=Path)
    ap.add_argument("--log", type=Path, default=None)
    ap.add_argument("--run-tag", required=True)
    ap.add_argument("--arm", required=True, choices=list(ARMS))
    ap.add_argument("--symbol-filter", default="")
    ap.add_argument("--risk-pct", type=float, default=0.50)
    ap.add_argument("--max-spread-pts", type=int, default=0)
    ap.add_argument("--use-external-ladder", type=int, required=True, choices=[0, 1])
    ap.add_argument("--enable-atr-trail", type=int, required=True, choices=[0, 1])
    args = ap.parse_args()

    report_sha256 = hashlib.sha256(args.report.read_bytes()).hexdigest()
    metrics = parse_report_metrics(args.report)
    log_ovr = parse_log_override(args.log)

    # The log is authoritative for arm identity. A mismatch means the report and
    # the run that produced it disagree, so refuse rather than record a wrong arm.
    if log_ovr.get("arm_name") and log_ovr["arm_name"] != args.arm:
        sys.exit(f"--arm {args.arm} disagrees with log arm={log_ovr['arm_name']}")
    if log_ovr.get("use_external_ladder") is not None and log_ovr["use_external_ladder"] != args.use_external_ladder:
        sys.exit(f"--use-external-ladder {args.use_external_ladder} disagrees with log ladder={log_ovr['use_external_ladder']}")
    if log_ovr.get("enable_atr_trail") is not None and log_ovr["enable_atr_trail"] != args.enable_atr_trail:
        sys.exit(f"--enable-atr-trail {args.enable_atr_trail} disagrees with log atr_trail={log_ovr['enable_atr_trail']}")

    def pick(field: str):
        v = log_ovr.get(field)
        return v if v is not None else metrics[field]

    net_profit = pick("net_profit")
    max_dd = pick("equity_dd_abs")
    pf = pick("profit_factor")
    trades = pick("total_trades")

    recovery_factor = None
    if net_profit is not None and max_dd and max_dd > 0:
        recovery_factor = float(net_profit) / float(max_dd)

    score = log_ovr.get("tester_score")
    if score is None and recovery_factor is not None and pf is not None:
        pf_clamped = min(float(pf), 5.0)
        score = (recovery_factor * (0.70 + 0.30 * (pf_clamped / 2.0))
                 if float(net_profit) >= 0.0 else recovery_factor)

    db_path = Path(args.db)
    db_path.parent.mkdir(parents=True, exist_ok=True)

    conn = sqlite3.connect(str(db_path))
    try:
        conn.execute(
            """
            CREATE TABLE IF NOT EXISTS ab_runs (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                ingested_at_utc TEXT NOT NULL,
                run_tag TEXT NOT NULL,
                arm_name TEXT NOT NULL,
                symbol_filter TEXT NOT NULL,
                risk_pct REAL NOT NULL,
                max_spread_pts INTEGER NOT NULL,
                use_external_ladder INTEGER NOT NULL,
                enable_atr_trail INTEGER NOT NULL,
                net_profit REAL,
                gross_profit REAL,
                gross_loss REAL,
                profit_factor REAL,
                expected_payoff REAL,
                equity_dd_abs REAL,
                equity_dd_pct REAL,
                recovery_factor REAL,
                total_trades INTEGER,
                tester_score REAL,
                report_path TEXT NOT NULL,
                report_sha256 TEXT NOT NULL,
                UNIQUE(run_tag, arm_name, report_sha256)
            )
            """
        )
        conn.execute(
            """
            INSERT OR IGNORE INTO ab_runs (
                ingested_at_utc, run_tag, arm_name, symbol_filter, risk_pct, max_spread_pts,
                use_external_ladder, enable_atr_trail, net_profit, gross_profit, gross_loss,
                profit_factor, expected_payoff, equity_dd_abs, equity_dd_pct, recovery_factor,
                total_trades, tester_score, report_path, report_sha256
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """,
            (
                datetime.now(timezone.utc).isoformat(),
                args.run_tag,
                args.arm,
                args.symbol_filter,
                args.risk_pct,
                args.max_spread_pts,
                args.use_external_ladder,
                args.enable_atr_trail,
                net_profit,
                metrics["gross_profit"],
                metrics["gross_loss"],
                pf,
                metrics["expected_payoff"],
                max_dd,
                metrics["equity_dd_pct"],
                recovery_factor,
                trades,
                score,
                str(args.report),
                report_sha256,
            ),
        )
        conn.commit()
    finally:
        conn.close()

    print(f"Ingested {args.arm} ({args.run_tag}) sha256={report_sha256[:12]}... into {db_path}")


if __name__ == "__main__":
    main()
