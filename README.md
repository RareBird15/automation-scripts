# Automation Scripts

Personal automation scripts for Windows + WSL workflows.

Right now this repo is backup-focused. Over time, it can also hold other
automation tasks (maintenance, provisioning, exports, and scheduled jobs).

## Repository Layout

```text
scripts/
  backup/
    export-apps.sh
    backup-rsync-home.sh
    .backup-excludes
  tools/
    check-env.sh
    pre-commit-check.sh
    paths.env
  justfile
```

## What Each Script Does

### backup/export-apps.sh

Exports installed app and package lists from both WSL and Windows into
Windows-accessible storage.

- Uses a lock file to prevent concurrent runs
- Writes logs to: `$BACKUP_ROOT_WINDOWS_MNT/logs/export-apps.log`

**Linux/WSL exports** (each skipped with a log message if the tool is not found):

- Pacman explicit packages: `pacman -Qqe`
- Pacman foreign/AUR packages: `pacman -Qqm`
- Pipx packages: `pipx list --short`
- Global npm packages: `npm list -g --depth=0 --json`
- Cargo installs: `cargo install --list`

Outputs written to: `$BACKUP_ROOT_WINDOWS_MNT/package-lists/`

**Windows exports** (via WSL interop; each skipped if the tool is not found):

- WinGet packages: `winget.exe export` → `$WIN_PROD_DIR/winget-apps.json`
- Installed programs from registry: `powershell.exe` → `$WIN_PROD_DIR/installed-programs.csv`

### backup/backup-rsync-home.sh

Backs up the WSL home directory to Windows using `rsync`.

- Source: `$HOME/`
- Destination: `$BACKUP_ROOT_WINDOWS_MNT/home/`
- Excludes file (optional): `$HOME/.backup-excludes`
- Log: `$BACKUP_ROOT_WINDOWS_MNT/logs/home-backup.log`
- Uses a lock file to prevent overlapping runs

If `~/.backup-excludes` exists, it is applied via `--exclude-from`.

### tools/check-env.sh

Validates required source files and backup output directories.

- Reads path config from `tools/paths.env`
- Checks that `export-apps.sh`, `backup-rsync-home.sh`, and `.backup-excludes`
  exist in the repo
- Checks configured backup output directories exist and are writable
- Optional `--create-missing` creates missing directories where possible

### tools/pre-commit-check.sh

One-command helper to run before committing.

1. Runs `check-env.sh` to validate config and paths
2. Checks Bash syntax for all scripts (`bash -n`)
3. Shows `git status`

## Requirements

### Linux/WSL side

- Bash
- `flock` (from `util-linux`)
- `rsync` (for `backup-rsync-home.sh`)
- `just` (for `justfile` commands)
- Optional tools for `export-apps.sh`:
  - `pacman`
  - `pipx`
  - `npm`
  - `cargo`

### Windows interop (used by export-apps.sh via WSL)

- `winget.exe`
- `powershell.exe`
- `wslpath` (standard in WSL)

## Path Configuration

Shared path defaults live in `tools/paths.env`. Update this file when your
backup root paths change. Values can also be overridden per-run by setting
environment variables before the command.

Variables:

- `WIN_PROD_DIR` — where `export-apps.sh` writes WinGet and installed programs exports
  (default: `/mnt/c/Users/Windows11/Documents/pc-backups`)
- `BACKUP_ROOT_WINDOWS_MNT` — root used by backup scripts for `home/`, `logs/`, and
  `package-lists/` (default: `/mnt/c/Users/Windows11/Documents/wsl-backups`)

## Usage

All commands are run from the repo root. Use `just` for the common ones.

### List available commands

```bash
just
```

### Export app and package lists

```bash
just export-apps
```

### Back up home directory

```bash
just backup-home
```

### Validate environment

```bash
just check
```

To also create any missing output directories:

```bash
just check-create
```

### Commit checklist

```bash
bash ./deploy/bash/pre-commit-check.sh
```

Or step by step:

```bash
# 1) Validate config and paths
just check

# 2) Validate Bash syntax
for f in ./backup/*.sh ./tools/*.sh; do bash -n "$f"; done
```

## Notes

- This repo is the single source of truth. Scripts are run directly from here —
  there are no separate production copies to keep in sync.
- Scripts log and continue where practical rather than failing the whole run for
  non-critical issues.
- Arch/rolling mirror issues can cause temporary package download failures. If this
  happens, refresh mirrors and run a full upgrade (`pacman -Syyu`) before retrying.
- Update `tools/paths.env` if your Windows username or backup location changes.

## Future Additions

As this repo grows beyond backups, consider adding:

- One folder per domain (`backup/`, `maintenance/`, `setup/`, `reporting/`)
- A small config file per script (paths, retention, toggles)
- A changelog section in this README for behavior changes
