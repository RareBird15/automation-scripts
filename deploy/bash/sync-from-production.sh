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

DRY_RUN=0

usage() {
	cat <<'EOF'
Sync scripts from production paths back into this repo.

Usage:
	deploy/bash/sync-from-production.sh [--dry-run] [--help]

Environment overrides:
  WSL_PROD_DIR   Default: $HOME
  WIN_PROD_DIR   Default: /mnt/c/Users/windows11/Documents/pc-backups

Examples:
	./deploy/bash/sync-from-production.sh
	./deploy/bash/sync-from-production.sh --dry-run
EOF
}

while (($# > 0)); do
	case "$1" in
	--dry-run)
		DRY_RUN=1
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

copy_back() {
	local src_abs="$1"
	local dst_rel="$2"
	local dst_abs="$REPO_ROOT/$dst_rel"

	if [[ ! -f "$src_abs" ]]; then
		printf 'Missing production file: %s\n' "$src_abs" >&2
		exit 1
	fi

	if ((DRY_RUN == 1)); then
		printf '[dry-run] %s -> %s\n' "$src_abs" "$dst_abs"
		return 0
	fi

	cp -- "$src_abs" "$dst_abs"
	printf 'Synced %s -> %s\n' "$src_abs" "$dst_rel"
}

copy_back "$WSL_PROD_DIR/backup-packages.sh" "backup/bash/backup-packages.sh"
copy_back "$WSL_PROD_DIR/backup-rsync-home.sh" "backup/bash/backup-rsync-home.sh"
copy_back "$WSL_PROD_DIR/.backup-excludes" "backup/bash/.backup-excludes"
copy_back "$WIN_PROD_DIR/export-apps.ps1" "backup/powershell/export-apps.ps1"

if ((DRY_RUN == 0)); then
	printf 'Sync complete.\n'
fi
