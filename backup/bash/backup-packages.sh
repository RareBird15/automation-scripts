#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"
PATHS_ENV="$REPO_ROOT/deploy/bash/paths.env"

if [[ -f "$PATHS_ENV" ]]; then
	# shellcheck source=/dev/null
	source "$PATHS_ENV"
fi

BACKUP_ROOT_WINDOWS_MNT="${BACKUP_ROOT_WINDOWS_MNT:-/mnt/c/Users/Windows11/Documents/wsl-backups}"

PKGDEST="$BACKUP_ROOT_WINDOWS_MNT/package-lists"
LOG_DIR="$BACKUP_ROOT_WINDOWS_MNT/logs"
LOG_FILE="$LOG_DIR/package-backup.log"
LOCK_FILE="$LOG_DIR/package-backup.lock"

package_failures=0
final_status=0

mkdir -p "$PKGDEST" "$LOG_DIR"

log() {
	printf '%s  %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$1" >>"$LOG_FILE"
}

finish() {
	final_status=$?

	if ((final_status == 0)); then
		log "--- Run finished successfully ---"
	else
		log "--- Run finished with errors (exit $final_status) ---"
	fi

	printf '\n' >>"$LOG_FILE"
}

trap finish EXIT
trap 'log "ERROR: command failed (exit $?) at line $LINENO: $BASH_COMMAND"' ERR

run_export() {
	local label="$1"
	local output_file="$2"
	shift 2

	if "$@" >"$output_file" 2>>"$LOG_FILE"; then
		log "Exported $label."
	else
		log "Failed: $label"
		package_failures=$((package_failures + 1))
	fi
}

exec 9>"$LOCK_FILE"
if ! flock -n 9; then
	log "Skipped run: another package export is already in progress."
	exit 0
fi

log "--- Run started ---"
log "Exporting package lists..."

if command -v pacman >/dev/null 2>&1; then
	run_export "pacman explicit package list" "$PKGDEST/pacman-explicit.txt" pacman -Qqe
	run_export "AUR/foreign package list" "$PKGDEST/aur-foreign.txt" pacman -Qqm
else
	log "Skipped pacman exports: pacman not found"
fi

if command -v pipx >/dev/null 2>&1; then
	run_export "pipx package list" "$PKGDEST/pipx.txt" pipx list --short
else
	log "Skipped pipx export: pipx not found"
fi

if command -v npm >/dev/null 2>&1; then
	run_export "npm global package list" "$PKGDEST/npm-global.json" npm list -g --depth=0 --json
else
	log "Skipped npm export: npm not found"
fi

if command -v cargo >/dev/null 2>&1; then
	run_export "cargo install list" "$PKGDEST/cargo-install.txt" cargo install --list
else
	log "Skipped cargo export: cargo not found"
fi

if ((package_failures == 0)); then
	log "Package list export completed without errors."
else
	log "Package list export completed with $package_failures failure(s)."
fi
