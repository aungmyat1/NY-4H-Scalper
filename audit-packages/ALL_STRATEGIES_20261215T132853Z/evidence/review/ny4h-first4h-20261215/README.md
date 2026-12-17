# NY4H first4H database correction - 2026-12-15

The owner supplied a revised NY4H record and requested its application. This
package records the data-only update; no EA/preset source or backtest changed.

## Current record
- IDny4h_fakeout, mapped to existing ny-4h-range-5m-reentry.
- Reference00:00-04:00 America/New_York; standard-time MMT11:30-15:30.
- Eligible04:00-16:00 NY; standard-time MMT15:30-03:30 next day.
- Trigger: M5 breaks and closes outside a completed reference boundary.
- Confirmation: subsequent M5 closes back inside; no extra structure-shift
  condition added to the supplied record.
- SL: tip of breakout sweep plus spread buffer, frozen after placement.
- TP: fixed2R; remaining position closed at16:00 NY cutoff.
- Optional1R partial is recorded but not enabled. Risk cap0.5%, spread/SL15%,
  allow-neutral=true, freeze-stop=true unchanged; exact buffer/expiry remain open.

The original pre-V2 EA already used00:00-04:00 and a2R target. Its historical
target was not reached before the configured session cutoff. The separately
tested V2 EA still uses its owner-selected08:00-12:00 range, structure shift and
midpoint/opposite target; this database update does not silently alter that code.

Uncensored Trader screenshot/video attribution is user-supplied. Neither the
original screenshot nor video was independently inspected in this update. Do not
promote the attribution, cutoff or performance claims to verified source evidence.

## Data and verification
The targeted importer used UPSERT rather than INSERT OR REPLACE, preserving the
profile's stable mapping and unrelated data. Both source and demo1144985 copies
have exactly one changed profile; the other3 profiles including metadata/windows
remain unchanged. Existing21 legacy tables /378 rows and all prior audit rows
are preserved; one audit event was added per database. Backups exist beside each DB.
The core registry remains5 strategies and the normalized catalogue4 profiles.
No lifecycle or research-run admission changed.29/29 Python database tests pass.

See MIGRATION_REPORT.json for backup paths and preservation measurements.
ny4h_record.json is the exact supplied field content. standardized_strategies.json
holds the four current input records; standardized_four_columns.json is the
structured view export. strategies.snapshot.db is the post-update reviewer copy.
MANIFEST.sha256 binds the files in this package, without relying on mutable source
files outside it. Existing earlier snapshots remain unchanged and historical.

Reapply only this record from project root:
python strategy_db/import_standardized_profiles.py --strategy-id ny4h_fakeout

New York is date-aware; the MMT strings above are winter examples. No year-round
fixed EST offset or runtime alignment is asserted by a text database record.
