# Project agent rules

## Check for existing artifacts before creating new ones

Before creating a new file, folder, implementation, script, preset, report, or package, check the whole project for an existing artifact that serves the same purpose.

- Search tracked, untracked, and relevant ignored files, including canonical sources, current-running folders, tools, scripts, presets, review packages, and backtest archives. Exclude dependency caches and Git internals.
- Inspect relevant matches and their references, versions, dependencies, and validation evidence. A different filename does not mean the functionality is missing.
- Reuse or update a suitable existing artifact instead of creating a duplicate. Identify the canonical source and preserve intentional differences in current-running copies.
- Preserve historical backtest evidence and frozen snapshots; reference them rather than repurposing or overwriting them.
- Create a new artifact only after confirming existing artifacts cannot suitably fulfill the task. Briefly explain what was found and why the new artifact is necessary before creating it.
- Apply the check within the existing task authorization; the check does not itself require an additional approval step.
