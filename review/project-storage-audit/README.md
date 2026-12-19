# Project storage and structure audit — 2026-12-19

Subsequent Git repair: the unpublished commit containing the uncompressed logs
was backed up locally as `backup/before-log-compression-20261219`, amended to
include the verified gzip replacements, and pushed successfully as `92d7790`.
The earlier working-tree/commit descriptions below record the audit-time state.
The backup retains the original Git objects locally; do not push that backup
branch if the intention is to keep oversized logs off the remote.

Scope: all workspace files and folders, with .git inventoried by size separately.
This is a storage/organization audit, not a trading-logic, security, or runtime audit.
MT5 terminal files were not modified during this cleanup.

## Result

Workspace content excluding .git and audit report files fell from **1,021.17 MiB
to 92.75 MiB**: **928.42 MiB saved (90.9%)**. Git history occupies another
61.59 MiB and was retained. These are logical file sizes; FAT32 allocation
overhead and generated audit reports add some disk usage.

Three archived tester logs were replaced with lossless `.log.gz` files in the
same folder. Every archive was decompressed and its SHA-256 checked against the
original before removing the uncompressed file. Original content, filenames,
sizes, and hashes are recorded in [compression.json](compression.json).
The small fourth log was left as-is.

No source, EX5, preset, trading CSV, database, evidence package, or Git history
was deleted. No compile, backtest, or trading setting was changed.
The three original logs were tracked by Git; the working tree now shows their
deletions and replacement gzip files. No commit or history rewrite was made.

## Folder roles and dependency findings

| Folder | Role / treatment |
|---|---|
| `ea/Scalp_AutoEntry_100USD/` | Working EA source and live presets; helper scripts use this path. |
| `ea/current running EA/` | Organized snapshot of the installed EA and tester configurations. |
| `indicators/current running indicator/` | Organized installed-indicator snapshots, related presets, and the new overlay. |
| `indicators/` top-level legacy files | Retained because scripts and earlier deployments use these paths. |
| `manual_trade_manager/` | Versioned manual manager sources and presets. |
| `presets/` | Templates and manual-manager configuration assets. |
| `tools/`, `scripts/` | Automation helpers; path dependencies constrain folder moves. |
| `backtests/` | Run configurations, results, signal data, prepared snapshots, archived logs. |
| `research/` | Frozen experiments with their own source copies. |
| `strategy_db/` | Database workflow, active local database, and historical snapshots. |
| `review/`, `audit-packages/` | Review evidence, viewers, exports, manifests; preserve package completeness. |
| `.git/` | Version history; preserved. |

The organized EA source and EX5 match the working EA byte-for-byte at audit time:
[source-comparison.json](source-comparison.json). Organized folders are copies,
not synchronized working sources. Continue editing the established working EA
source and explicitly synchronize deployment copies when required.

Saved INI files in the organized EA folder still reference the original EA
path. Original tester profiles remain because Refresh_TesterConfigs.ps1 and
other helpers depend on them. This cleanup does not change tester selection.

Duplicate content totals **13.97 MiB** of potential redundant bytes. Most is
historical evidence, packaged viewer assets, or frozen source snapshots.
No automatic duplicate deletion was performed: byte identity does not establish
that two paths have the same purpose. FAT32 also cannot use NTFS compression or
hard links to retain these paths while sharing storage.

## Inventory

- [before.json](before.json): sizes by top-level folder, largest files, and SHA-256 duplicate groups.
- [files.csv](files.csv): 1,566 workspace files before cleanup, logical sizes, and tracked status.
- [folder-tree.txt](folder-tree.txt): complete pre-cleanup directory list, excluding .git.
- [compression.json](compression.json): replacement files and verified content hashes.

No references to the three archived log filenames or their archive directory
were found in the project text search. Existing tools that glob tester logs
operate on separate terminal/runtime log directories. Searching these archived
logs directly now requires decompression.

To restore one log beside its gzip archive, from the workspace root:

```powershell
@'
from pathlib import Path
import gzip, shutil
p = Path('backtests/scalp-autotentry/agent_logs_archive/20261217.log.gz')
with gzip.open(p, 'rb') as source, p.with_suffix('').open('xb') as target:
    shutil.copyfileobj(source, target)
'@ | python -
```

The command refuses to overwrite an existing log and keeps the gzip archive.
Restoring logs consumes their original space again.

## Future storage policy

Keep active source folders stable; use the named running folders as deployment
snapshots. Compress completed large tester logs before storing them in the
project. Preserve raw signals, results, manifests, and frozen evidence unless
their retention requirement is explicitly changed. Existing ignore rules already
cover Python caches, prepared backtests, and mutable database state; broad new
ignore rules would risk hiding evidence.
