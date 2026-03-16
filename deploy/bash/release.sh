#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

WITH_SYNC=0
SYNC_DRY_RUN=0
DRY_RUN=0
NO_CHECK=0
CREATE_MISSING=0
NO_BACKUP=0

usage() {
	cat <<'EOF'
Run preflight checks and deploy in one command.

Usage:
	deploy/bash/release.sh [options]

Options:
	--with-sync       Run sync-from-production before deploy.
	--sync-dry-run    Preview sync changes before deploy.
	--dry-run         Dry-run deploy (and sync, when enabled).
	--no-check        Skip check-env preflight step.
	--create-missing  Pass --create-missing to check-env.
	--no-backup       Pass --no-backup to deploy-scripts.
	--help            Show this help.

Examples:
	./deploy/bash/release.sh --dry-run
	./deploy/bash/release.sh --sync-dry-run --dry-run
	./deploy/bash/release.sh --with-sync
EOF
}

while (($# > 0)); do
	case "$1" in
	--with-sync)
		WITH_SYNC=1
		;;
	--sync-dry-run)
		SYNC_DRY_RUN=1
		;;
	--dry-run)
		DRY_RUN=1
		;;
	--no-check)
		NO_CHECK=1
		;;
	--create-missing)
		CREATE_MISSING=1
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

run_step() {
	local label="$1"
	shift
	printf '\n==> %s\n' "$label"
	"$@"
}

if ((NO_CHECK == 0)); then
	check_args=()
	if ((CREATE_MISSING == 1)); then
		check_args+=(--create-missing)
	fi
	run_step 'Preflight validation' "$SCRIPT_DIR/check-env.sh" "${check_args[@]}"
fi

if ((SYNC_DRY_RUN == 1)); then
	run_step 'Sync preview' "$SCRIPT_DIR/sync-from-production.sh" --dry-run
fi

if ((WITH_SYNC == 1)); then
	if ((DRY_RUN == 1)); then
		run_step 'Sync preview (dry-run mode)' "$SCRIPT_DIR/sync-from-production.sh" --dry-run
	else
		run_step 'Sync from production' "$SCRIPT_DIR/sync-from-production.sh"
	fi
fi

deploy_args=()
if ((DRY_RUN == 1)); then
	deploy_args+=(--dry-run)
fi
if ((NO_BACKUP == 1)); then
	deploy_args+=(--no-backup)
fi

run_step 'Deploy scripts' "$SCRIPT_DIR/deploy-scripts.sh" "${deploy_args[@]}"

printf '\nRelease workflow complete.\n'
