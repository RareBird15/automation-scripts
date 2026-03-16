# Automation Scripts

Personal automation scripts for Windows + WSL workflows.

Right now this repo is backup-focused. Over time, it can also hold other
automation tasks (maintenance, provisioning, exports, and scheduled jobs).

## Repository Layout

```text
scripts/
  backup/
    bash/
      backup-packages.sh
      backup-rsync-home.sh
    powershell/
      export-apps.ps1
  deploy/
    bash/
      check-env.sh
      deploy-scripts.sh
      release.sh
      sync-from-production.sh
      paths.env
```

## What Each Script Does

### backup/bash/backup-packages.sh

Exports package/tool lists from WSL into Windows-accessible storage.

- Writes outputs to: `/mnt/c/Users/Windows11/Documents/wsl-backups/package-lists`
- Writes logs to: `/mnt/c/Users/Windows11/Documents/wsl-backups/logs/package-backup.log`
- Uses a lock file to prevent concurrent runs
- Exports (when available):
  - Pacman explicit packages: `pacman -Qqe`
  - Pacman foreign/AUR packages: `pacman -Qqm`
  - Pipx packages: `pipx list --short`
  - Global npm packages: `npm list -g --depth=0 --json`
  - Cargo installs: `cargo install --list`

If a command is missing, the script logs that export as skipped.

### backup/bash/backup-rsync-home.sh

Backs up your WSL home directory to Windows using `rsync`.

- Source: `$HOME/`
- Destination: `/mnt/c/Users/Windows11/Documents/wsl-backups/home`
- Excludes file (optional): `$HOME/.backup-excludes`
- Log: `/mnt/c/Users/Windows11/Documents/wsl-backups/logs/home-backup.log`
- Uses a lock file to prevent overlapping runs

If `~/.backup-excludes` exists, it is applied via `--exclude-from`.

### deploy/bash/deploy-scripts.sh

Copies tracked scripts from this repo to production paths used by schedulers.

- Default WSL target directory: `~/`
- Default Windows target directory: `/mnt/c/Users/windows11/Documents/pc-backups`
- Also deploys: `backup/bash/.backup-excludes` -> `~/.backup-excludes`
- Creates timestamped `.bak` files before overwrite (disable with `--no-backup`)
- Supports `--dry-run` preview mode

### deploy/bash/check-env.sh

Validates required source files and target directories before deploy/sync.

- Reads the same shared path config from `deploy/bash/paths.env`
- Checks canonical script files and `.backup-excludes` exist in the repo
- Checks configured production/backup directories exist and are writable
- Optional `--create-missing` can create missing directories where possible

### deploy/bash/release.sh

Runs preflight checks and deploy in one command.

- By default: runs `check-env.sh`, then `deploy-scripts.sh`
- Optional sync controls:
  - `--sync-dry-run` previews sync changes
  - `--with-sync` runs sync before deploy
- Supports `--dry-run`, `--create-missing`, `--no-check`, and `--no-backup`

### deploy/bash/sync-from-production.sh

Copies production scripts back into this repo, useful if you hotfixed live files.

- Pulls from the same default WSL and Windows production paths
- Updates:
  - `backup/bash/backup-packages.sh`
  - `backup/bash/backup-rsync-home.sh`
  - `backup/bash/.backup-excludes`
  - `backup/powershell/export-apps.ps1`
- Supports `--dry-run` preview mode

### backup/powershell/export-apps.ps1

Exports installed app metadata from Windows, and optionally triggers package export
inside WSL.

- Creates backup directory if missing
- Rotates log when it reaches 1 MB
- Exports WinGet packages to JSON
- Exports installed programs from registry to CSV
- Runs a WSL script (default: `/home/lanie/backup-packages.sh`)

Default output directory:

- `$env:USERPROFILE\Documents\PC-Backups`

Default generated files:

- `export-apps.log`
- `export-apps.old.log` (log rotation)
- `winget-apps.json`
- `installed-programs.csv`
- `winget-export.stdout.log`
- `winget-export.stderr.log`

## Requirements

### Linux/WSL side

- Bash
- `flock` (from `util-linux`)
- `rsync` (for `backup-rsync-home.sh`)
- Optional tools for `backup-packages.sh` exports:
  - `pacman`
  - `pipx`
  - `npm`
  - `cargo`

### Windows side

- PowerShell 5.1+ or PowerShell 7+
- `winget`
- `wsl.exe` (if running the WSL export step)

## Path Configuration

Shared path defaults for all Bash scripts live in:

- `deploy/bash/paths.env`

Update this file when your production or backup root paths change. You can still
override values per-run by passing environment variables.

Primary variables:

- `WSL_PROD_DIR` (default target for deployed WSL scripts)
- `WIN_PROD_DIR` (default target for deployed PowerShell script)
- `BACKUP_ROOT_WINDOWS_MNT` (default root used by WSL backup scripts for `home/`,
  `logs/`, and `package-lists/`)

## Usage

### Daily flow (5 commands)

From repo root:

```bash
# 1) Preflight path/source validation
bash ./deploy/bash/check-env.sh

# 2) Preview emergency edits made directly in production (optional)
bash ./deploy/bash/sync-from-production.sh --dry-run

# 3) If needed, perform the actual sync
bash ./deploy/bash/sync-from-production.sh

# 4) Inspect and commit your repo changes
git status

# 5) Push canonical repo scripts to production paths
bash ./deploy/bash/deploy-scripts.sh
```

### One-command release flow

```bash
# Dry-run release (safe preview)
bash ./deploy/bash/release.sh --sync-dry-run --dry-run

# Real release with sync + deploy
bash ./deploy/bash/release.sh --with-sync
```

### Commit checklist

One-command helper:

```bash
bash ./deploy/bash/pre-commit-check.sh
```

Before each commit, run:

```bash
# 1) Validate config and required paths
bash ./deploy/bash/check-env.sh

# 2) Validate shell script syntax
for f in ./backup/bash/*.sh ./deploy/bash/*.sh; do bash -n "$f"; done

# 3) Preview release workflow
bash ./deploy/bash/release.sh --sync-dry-run --dry-run

# 4) Review staged/unstaged changes
git status
```

### Run package export in WSL

```bash
bash ./backup/bash/backup-packages.sh
```

### Deploy repo scripts to production paths

```bash
bash ./deploy/bash/deploy-scripts.sh
```

Dry run:

```bash
bash ./deploy/bash/deploy-scripts.sh --dry-run
```

### Sync production scripts back into this repo

```bash
bash ./deploy/bash/sync-from-production.sh
```

Dry run:

```bash
bash ./deploy/bash/sync-from-production.sh --dry-run
```

### Run home backup in WSL

```bash
bash ./backup/bash/backup-rsync-home.sh
```

### Run Windows app export from PowerShell

```powershell
powershell -ExecutionPolicy Bypass -File .\backup\powershell\export-apps.ps1
```

With parameters:

```powershell
powershell -ExecutionPolicy Bypass -File .\backup\powershell\export-apps.ps1 `
	-BackupDir "C:\Users\<you>\Documents\PC-Backups" `
	-WslDistribution "Arch" `
	-WslScriptPath "/home/lanie/backup-packages.sh" `
	-WslDelaySeconds 10
```

## Notes

- Production scripts currently live outside this repo:
  - WSL/Linux: `~/`
  - Windows: `C:\Users\windows11\Documents\pc-backups`
- This repository is the version-controlled source for developing and tracking
  script changes before/alongside deployment to those production paths.
- Current workflow: edit production scripts, then manually copy updated versions
  into this repo for version control.
- These scripts are designed to log and continue where practical, rather than fail
  the whole run for every non-critical issue.
- Arch/rolling mirror issues can cause temporary package download failures. If this
  happens, refresh mirrors and run a full upgrade (`pacman -Syyu`) before retrying.
- Update hardcoded destination paths if your Windows username or backup location
  changes.

## Suggested Deployment Workflow

If you want to reduce manual copying while keeping scheduled tasks stable:

1. Treat this repo as the single source of truth.
2. Keep scheduled tasks pointing at fixed production paths.
3. Add a small deploy step that copies repo files to production paths.

Example model:

- Repo edits:
  - `backup/bash/backup-packages.sh`
  - `backup/bash/backup-rsync-home.sh`
  - `backup/powershell/export-apps.ps1`
- Deploy copies to:
  - `~/backup-packages.sh`
  - `~/backup-rsync-home.sh`
  - `C:\Users\windows11\Documents\pc-backups\export-apps.ps1`

This gives you a cleaner flow: edit and commit in one place, then deploy, while
scheduled tasks continue using unchanged paths.

Recommended loop:

1. Edit scripts in this repo.
2. Run `bash ./deploy/bash/deploy-scripts.sh`.
3. Run your scheduled tasks normally from production paths.
4. If you made emergency changes directly in production, run
   `bash ./deploy/bash/sync-from-production.sh` before committing.

## Future Additions

As this repo grows beyond backups, consider adding:

- One folder per domain (`backup/`, `maintenance/`, `setup/`, `reporting/`)
- A small config file per script (paths, retention, toggles)
- A changelog section in this README for behavior changes
