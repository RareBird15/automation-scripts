#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/.." && pwd)"
PATHS_ENV="$REPO_ROOT/tools/paths.env"

if [[ -f "$PATHS_ENV" ]]; then
	# shellcheck source=/dev/null
	source "$PATHS_ENV"
fi

BACKUP_ROOT_WINDOWS_MNT="${BACKUP_ROOT_WINDOWS_MNT:-/mnt/c/Users/Windows11/Documents/wsl-backups}"
EXPORT_HOSTNAME="${EXPORT_HOSTNAME:-}"

DEST="$BACKUP_ROOT_WINDOWS_MNT/home"
EXCLUDES="${EXCLUDES:-$HOME/.backup-excludes}"
LOG_DIR="$BACKUP_ROOT_WINDOWS_MNT/logs"
LOG_FILE="$LOG_DIR/home-backup.log"
LOCK_FILE="${LOCK_FILE:-/tmp/home-backup.lock}"

final_status=0

mkdir -p "$DEST" "$LOG_DIR"

log() {
	printf '%s  %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$1" >>"$LOG_FILE"
}

resolve_hostname() {
	if [[ -n "$EXPORT_HOSTNAME" ]]; then
		printf '%s\n' "$EXPORT_HOSTNAME"
		return
	fi

	if command -v hostname >/dev/null 2>&1; then
		hostname
		return
	fi

	if [[ -r /proc/sys/kernel/hostname ]]; then
		head -n 1 /proc/sys/kernel/hostname
		return
	fi

	uname -n 2>/dev/null || printf 'unknown\n'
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

exec 9>"$LOCK_FILE"
if ! flock -n 9; then
	log "Skipped run: another home backup is already in progress."
	exit 0
fi

log "--- Run started ---"
log "Host: $(resolve_hostname)"
log "Backing up home directory..."

if ! command -v rsync >/dev/null 2>&1; then
	log "Failed: rsync not found"
	exit 1
fi

if [[ -f "$EXCLUDES" ]]; then
	log "Using exclude file: $EXCLUDES"
	if rsync -avh --stats --exclude-from="$EXCLUDES" "$HOME/" "$DEST" >>"$LOG_FILE" 2>&1; then
		log "Home directory backup completed."
	else
		rsync_exit=$?
		log "Failed: rsync exited with code $rsync_exit"
		exit "$rsync_exit"
	fi
else
	log "Exclude file not found; backing up without excludes"
	if rsync -avh --stats "$HOME/" "$DEST" >>"$LOG_FILE" 2>&1; then
		log "Home directory backup completed."
	else
		rsync_exit=$?
		log "Failed: rsync exited with code $rsync_exit"
		exit "$rsync_exit"
	fi
fi
