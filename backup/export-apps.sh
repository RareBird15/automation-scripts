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
WIN_PROD_DIR="${WIN_PROD_DIR:-/mnt/c/Users/windows11/Documents/pc-backups}"

PKGDEST="$BACKUP_ROOT_WINDOWS_MNT/package-lists"
WIN_BACKUP_DIR="$WIN_PROD_DIR"
LOG_DIR="$BACKUP_ROOT_WINDOWS_MNT/logs"
LOG_FILE="$LOG_DIR/export-apps.log"
LOCK_FILE="$LOG_DIR/export-apps.lock"

failures=0
final_status=0

mkdir -p "$PKGDEST" "$WIN_BACKUP_DIR" "$LOG_DIR"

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

# Run a command and redirect its stdout to a file. Logs success or failure.
run_export() {
	local label="$1"
	local output_file="$2"
	shift 2

	if "$@" >"$output_file" 2>>"$LOG_FILE"; then
		log "Exported $label."
	else
		log "Failed: $label"
		failures=$((failures + 1))
	fi
}

exec 9>"$LOCK_FILE"
if ! flock -n 9; then
	log "Skipped run: another backup is already in progress."
	exit 0
fi

log "--- Run started ---"

# ---- Linux package lists ----

log "Exporting Linux package lists..."

if command -v pacman >/dev/null 2>&1; then
	run_export "pacman explicit packages" "$PKGDEST/pacman-explicit.txt" pacman -Qqe
	run_export "AUR/foreign packages" "$PKGDEST/aur-foreign.txt" pacman -Qqm
else
	log "Skipped pacman exports: pacman not found"
fi

if command -v pipx >/dev/null 2>&1; then
	run_export "pipx packages" "$PKGDEST/pipx.txt" pipx list --short
else
	log "Skipped pipx export: pipx not found"
fi

if command -v npm >/dev/null 2>&1; then
	run_export "npm global packages" "$PKGDEST/npm-global.json" npm list -g --depth=0 --json
else
	log "Skipped npm export: npm not found"
fi

if command -v cargo >/dev/null 2>&1; then
	run_export "cargo installed crates" "$PKGDEST/cargo-install.txt" cargo install --list
else
	log "Skipped cargo export: cargo not found"
fi

# ---- Windows package lists (via WSL interop) ----
# winget.exe and powershell.exe are called through the Windows interop layer.
# wslpath -w converts a /mnt/c/... path to C:\... format for Windows tools.

log "Exporting Windows package lists..."

if command -v winget.exe >/dev/null 2>&1; then
	WINGET_FILE="$WIN_BACKUP_DIR/winget-apps.json"
	log "START: WinGet export"

	# winget sometimes exits non-zero even when the export succeeds (e.g. source warnings),
	# so check for a non-empty output file before treating it as a real failure.
	if winget.exe export \
		-o "$(wslpath -w "$WINGET_FILE")" \
		--source winget \
		--disable-interactivity \
		--accept-source-agreements \
		>>"$LOG_FILE" 2>&1; then
		log "Exported WinGet package list."
	elif [[ -s "$WINGET_FILE" ]]; then
		log "WARNING: WinGet exited non-zero but output file exists; treating as success."
	else
		log "Failed: WinGet export"
		failures=$((failures + 1))
	fi
else
	log "Skipped WinGet export: winget.exe not found"
fi

if command -v powershell.exe >/dev/null 2>&1; then
	INSTALLED_FILE="$WIN_BACKUP_DIR/installed-programs.csv"
	log "START: Windows installed programs export"

	# ConvertTo-Csv writes to stdout so bash can redirect it to the output file directly,
	# avoiding the need to pass a Windows-format path into the PowerShell command.
	# $_ is inside single quotes so bash does not expand it.
	ps_cmd='@(
		Get-ItemProperty "HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*" -ErrorAction SilentlyContinue
		Get-ItemProperty "HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*" -ErrorAction SilentlyContinue
		Get-ItemProperty "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*" -ErrorAction SilentlyContinue
	) | Where-Object { $_.PSObject.Properties["DisplayName"] -and -not [string]::IsNullOrWhiteSpace($_.DisplayName) } |
	Select-Object DisplayName, DisplayVersion, Publisher, InstallDate |
	Sort-Object DisplayName -Unique |
	ConvertTo-Csv -NoTypeInformation'

	if powershell.exe -NonInteractive -Command "$ps_cmd" >"$INSTALLED_FILE" 2>>"$LOG_FILE"; then
		log "Exported Windows installed programs."
	else
		log "Failed: Windows installed programs export"
		failures=$((failures + 1))
	fi
else
	log "Skipped Windows installed programs export: powershell.exe not found"
fi

if ((failures == 0)); then
	log "All exports completed without errors."
else
	log "Exports completed with $failures failure(s)."
fi
