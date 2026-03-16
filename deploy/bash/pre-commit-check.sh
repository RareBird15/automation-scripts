#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"

run_step() {
	local label="$1"
	shift
	printf '\n==> %s\n' "$label"
	"$@"
}

run_step 'Validate config and required paths' "$SCRIPT_DIR/check-env.sh"

printf '\n==> Validate shell script syntax\n'
for f in "$REPO_ROOT"/backup/bash/*.sh "$REPO_ROOT"/deploy/bash/*.sh; do
	bash -n "$f"
done
printf '[ok] Bash syntax check passed\n'

run_step 'Preview release workflow' "$SCRIPT_DIR/release.sh" --sync-dry-run --dry-run

if git -C "$REPO_ROOT" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
	run_step 'Review repository status' git -C "$REPO_ROOT" status
else
	printf '\n==> Review repository status\n'
	printf '[warn] %s is not a git repository yet; skipping git status\n' "$REPO_ROOT"
fi

printf '\nPre-commit checks complete.\n'
