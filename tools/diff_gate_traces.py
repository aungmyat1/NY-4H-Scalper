#!/usr/bin/env python3
"""Compare two gate-trace JSONL files in record order.

The MT5 exporter rounds floating point fields to four decimal places, so the
default absolute tolerance is half of that last printed decimal.
"""

from __future__ import annotations

import argparse
import itertools
import json
import math
import sys
from pathlib import Path
from typing import Any


FLOAT_FIELDS = ("vp_pct", "delta_z", "spread_ratio")
EXACT_FIELDS = (
    "ts_us",
    "symbol",
    "zone_id",
    "allowed",
    "reason",
    "halt_active",
    "delta_mode",
)


def compare(reference: Path, mt5: Path, tolerance: float) -> int:
    compared = 0
    mismatches: list[str] = []
    with reference.open("r", encoding="utf-8-sig") as ref_file, mt5.open(
        "r", encoding="utf-8-sig"
    ) as mt5_file:
        ref_records = ((n, json.loads(line)) for n, line in enumerate(ref_file, 1))
        mt5_records = ((n, json.loads(line)) for n, line in enumerate(mt5_file, 1))
        for ref_item, mt5_item in itertools.zip_longest(ref_records, mt5_records):
            if ref_item is None:
                mismatches.append(f"MT5 has extra record at line {mt5_item[0]}")
                continue
            if mt5_item is None:
                mismatches.append(f"MT5 is missing record for reference line {ref_item[0]}")
                continue
            ref_line, ref = ref_item
            mt5_line, got = mt5_item
            compared += 1
            for field in EXACT_FIELDS:
                if ref.get(field) != got.get(field):
                    mismatches.append(
                        f"record {compared} ({field}): reference={ref.get(field)!r}, "
                        f"mt5={got.get(field)!r} (lines {ref_line}/{mt5_line})"
                    )
                    break
            else:
                for field in FLOAT_FIELDS:
                    try:
                        a, b = float(ref[field]), float(got[field])
                    except (KeyError, TypeError, ValueError):
                        mismatches.append(
                            f"record {compared} ({field}): missing or nonnumeric field"
                        )
                        break
                    if not (math.isfinite(a) and math.isfinite(b)) or abs(a - b) > tolerance:
                        mismatches.append(
                            f"record {compared} ({field}): reference={a}, mt5={b}, "
                            f"tolerance={tolerance}"
                        )
                        break

    print(f"records_compared={compared}")
    print(f"mismatches={len(mismatches)}")
    for mismatch in mismatches[:50]:
        print(mismatch)
    if len(mismatches) > 50:
        print(f"additional_mismatches={len(mismatches) - 50}")
    return 1 if mismatches else 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("reference", type=Path, help="Python reference JSONL")
    parser.add_argument("mt5", type=Path, help="MT5 exported JSONL")
    parser.add_argument(
        "--tolerance",
        type=float,
        default=0.00005,
        help="absolute tolerance for exported float fields (default: 0.00005)",
    )
    args = parser.parse_args()
    try:
        return compare(args.reference, args.mt5, args.tolerance)
    except (OSError, json.JSONDecodeError) as exc:
        print(f"trace comparison failed: {exc}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
