"""Export the current DB and latest preparation evidence for private review."""
from pathlib import Path
from contextlib import closing
from datetime import datetime,timezone
import hashlib,json,shutil,sqlite3

ROOT=Path(__file__).resolve().parents[1]
OUT=ROOT/"review"
if OUT.exists():
    raise SystemExit("review export exists; preserve it and choose a new export folder")
(OUT/"database").mkdir(parents=True)
with closing(sqlite3.connect(ROOT/"strategy_db/strategies.db")) as src:
    with closing(sqlite3.connect(OUT/"database/strategies.snapshot.db")) as dst:
        src.backup(dst)
latest=Path((ROOT/"backtests/LATEST.txt").read_text().strip())
shutil.copytree(latest,OUT/"package")
meta={"exported_at_utc":datetime.now(timezone.utc).isoformat(),
      "prepared_package":latest.name,
      "database":"database/strategies.snapshot.db",
      "scope":"Current DB and latest compilation package; no historical test results",
      "privacy":"Private reviewer repository; credential configs and older DB backups excluded"}
(OUT/"EXPORT.json").write_text(json.dumps(meta,indent=2)+"\n",encoding="utf-8")
files=sorted(p for p in OUT.rglob("*") if p.is_file())
manifest="".join(hashlib.sha256(p.read_bytes()).hexdigest()+"  "+p.relative_to(OUT).as_posix()+"\n" for p in files)
(OUT/"MANIFEST.sha256").write_text(manifest,encoding="utf-8")
print("Exported",len(files),"review files.")
