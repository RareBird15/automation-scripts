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
NO_BACKUP=0

usage() {
	cat <<'EOF'
Deploy scripts from this repo to production paths.

Usage:
	deploy/bash/deploy-scripts.sh [--dry-run] [--no-backup] [--help]

Environment overrides:
  WSL_PROD_DIR   Default: $HOME
  WIN_PROD_DIR   Default: /mnt/c/Users/windows11/Documents/pc-backups

Examples:
	./deploy/bash/deploy-scripts.sh
	WSL_PROD_DIR=/home/lanie WIN_PROD_DIR=/mnt/c/Users/windows11/Documents/pc-backups ./deploy/bash/deploy-scripts.sh
	./deploy/bash/deploy-scripts.sh --dry-run
EOF
}

while (($# > 0)); do
	case "$1" in
	--dry-run)
		DRY_RUN=1
		;;
	--no-backup)
		NO_BACKUP=1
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

timestamp() {
	date '+%Y%m%d-%H%M%S'
}

copy_one() {
	local src_rel="$1"
	local dst_abs="$2"
	local mode="$3"
	local src_abs="$REPO_ROOT/$src_rel"

	if [[ ! -f "$src_abs" ]]; then
		printf 'Missing source file: %s\n' "$src_abs" >&2
		exit 1
	fi

	if ((DRY_RUN == 1)); then
		printf '[dry-run] %s -> %s (mode %s)\n' "$src_abs" "$dst_abs" "$mode"
		return 0
	fi

	mkdir -p "$(dirname -- "$dst_abs")"

	if [[ -f "$dst_abs" && $NO_BACKUP -eq 0 ]]; then
		cp -a -- "$dst_abs" "$dst_abs.bak.$(timestamp)"
	fi

	install -m "$mode" -- "$src_abs" "$dst_abs"
	printf 'Deployed %s -> %s\n' "$src_rel" "$dst_abs"
}

copy_one "backup/bash/backup-packages.sh" "$WSL_PROD_DIR/backup-packages.sh" 755
copy_one "backup/bash/backup-rsync-home.sh" "$WSL_PROD_DIR/backup-rsync-home.sh" 755
copy_one "backup/bash/.backup-excludes" "$WSL_PROD_DIR/.backup-excludes" 644
copy_one "backup/powershell/export-apps.ps1" "$WIN_PROD_DIR/export-apps.ps1" 644

if ((DRY_RUN == 0)); then
	printf 'Deployment complete.\n'
fi
