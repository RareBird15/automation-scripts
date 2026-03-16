#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"
PATHS_ENV="$SCRIPT_DIR/paths.env"

if [[ -f "$PATHS_ENV" ]]; then
	# shellcheck source=/dev/null
	source "$PATHS_ENV"
fi

WSL_PROD_DIR="${WSL_PROD_DIR:-$HOME}"
WIN_PROD_DIR="${WIN_PROD_DIR:-/mnt/c/Users/windows11/Documents/pc-backups}"
BACKUP_ROOT_WINDOWS_MNT="${BACKUP_ROOT_WINDOWS_MNT:-/mnt/c/Users/Windows11/Documents/wsl-backups}"

CREATE_MISSING=0

usage() {
	cat <<'EOF'
Validate environment and paths used by deploy/sync and backup scripts.

Usage:
	deploy/bash/check-env.sh [--create-missing] [--help]

Options:
	--create-missing   Create missing target directories when possible.
	--help             Show this help.
EOF
}

while (($# > 0)); do
	case "$1" in
	--create-missing)
		CREATE_MISSING=1
		;;
	-h | --help)
		usage
		exit 0
		;;
	*)
		printf 'Unknown argument: %s\n\n' "$1" >&2
		usage >&2
		exit 2
		;;
	esac
	shift
done

errors=0

pass() {
	printf '[ok] %s\n' "$1"
}

warn() {
	printf '[warn] %s\n' "$1"
}

fail() {
	printf '[fail] %s\n' "$1" >&2
	errors=$((errors + 1))
}

check_file() {
	local path="$1"
	local label="$2"
	if [[ -f "$path" ]]; then
		pass "$label exists: $path"
	else
		fail "$label missing: $path"
	fi
}

check_dir() {
	local dir="$1"
	local label="$2"

	if [[ -d "$dir" ]]; then
		pass "$label exists: $dir"
	elif ((CREATE_MISSING == 1)); then
		if mkdir -p "$dir" 2>/dev/null; then
			pass "$label created: $dir"
		else
			fail "$label missing and could not be created: $dir"
		fi
	else
		fail "$label missing: $dir"
	fi

	if [[ -d "$dir" && ! -w "$dir" ]]; then
		warn "$label is not writable by current user: $dir"
	fi
}

printf 'Using configuration:\n'
printf '  WSL_PROD_DIR=%s\n' "$WSL_PROD_DIR"
printf '  WIN_PROD_DIR=%s\n' "$WIN_PROD_DIR"
printf '  BACKUP_ROOT_WINDOWS_MNT=%s\n' "$BACKUP_ROOT_WINDOWS_MNT"

check_file "$REPO_ROOT/backup/bash/backup-packages.sh" 'Repo source script'
check_file "$REPO_ROOT/backup/bash/backup-rsync-home.sh" 'Repo source script'
check_file "$REPO_ROOT/backup/bash/.backup-excludes" 'Repo excludes file'
check_file "$REPO_ROOT/backup/powershell/export-apps.ps1" 'Repo source script'

check_dir "$WSL_PROD_DIR" 'WSL production directory'
check_dir "$WIN_PROD_DIR" 'Windows production directory mount'
check_dir "$BACKUP_ROOT_WINDOWS_MNT" 'WSL backup root directory'

if ((errors > 0)); then
	printf '\nValidation failed with %d error(s).\n' "$errors" >&2
	exit 1
fi

printf '\nValidation passed. Environment is ready.\n'
