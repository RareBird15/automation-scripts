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
WIN_PROD_DIR="${WIN_PROD_DIR:-/mnt/c/Users/Windows11/Documents/pc-backups}"
EXPORT_HOSTNAME="${EXPORT_HOSTNAME:-}"

PKGDEST="$BACKUP_ROOT_WINDOWS_MNT/package-lists"
WIN_BACKUP_DIR="$WIN_PROD_DIR"
LOG_DIR="$BACKUP_ROOT_WINDOWS_MNT/logs"
LOG_FILE="$LOG_DIR/export-apps.log"
LOCK_FILE="${LOCK_FILE:-/tmp/export-apps.lock}"

failures=0
final_status=0
exported_files=()
temp_files=()

mkdir -p "$PKGDEST" "$WIN_BACKUP_DIR" "$LOG_DIR"

log() {
	printf '%s  %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$1" >>"$LOG_FILE"
}

register_temp_file() {
	temp_files+=("$1")
}

cleanup_temp_files() {
	local removed=0
	local temp_file

	for temp_file in "${temp_files[@]}"; do
		if [[ -n "$temp_file" && -e "$temp_file" ]]; then
			rm -f "$temp_file" 2>/dev/null || true
			removed=$((removed + 1))
		fi
	done

	if ((removed > 0)); then
		log "Cleaned up $removed leftover temp file(s)."
	fi
}

finish() {
	final_status=$?
	cleanup_temp_files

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
	local temp_file
	shift 2

	temp_file="$(mktemp "${output_file}.tmp.XXXXXX")"
	register_temp_file "$temp_file"

	if "$@" >"$temp_file" 2>>"$LOG_FILE"; then
		if mv -f "$temp_file" "$output_file"; then
			exported_files+=("$output_file")
			log "Exported $label."
		else
			rm -f "$temp_file"
			log "Failed: $label (mv failed)"
			failures=$((failures + 1))
		fi
	else
		rm -f "$temp_file"
		log "Failed: $label"
		failures=$((failures + 1))
	fi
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
	run_export "pacman foreign packages" "$PKGDEST/pacman-foreign.txt" pacman -Qqm
else
	log "Skipped pacman exports: pacman not found"
fi

if command -v pipx >/dev/null 2>&1; then
	run_export "pipx packages" "$PKGDEST/pipx-packages.txt" pipx list --short
else
	log "Skipped pipx export: pipx not found"
fi

if command -v npm >/dev/null 2>&1; then
	run_export "npm global packages" "$PKGDEST/npm-global.json" npm list -g --depth=0 --json
else
	log "Skipped npm export: npm not found"
fi

if command -v pnpm >/dev/null 2>&1; then
	run_export "pnpm global packages" "$PKGDEST/pnpm-global.json" pnpm list -g --json
else
	log "Skipped pnpm export: pnpm not found"
fi

if command -v cargo >/dev/null 2>&1; then
	run_export "cargo installed crates" "$PKGDEST/cargo-installed.txt" cargo install --list
else
	log "Skipped cargo export: cargo not found"
fi

if command -v code >/dev/null 2>&1; then
	run_export "VS Code extensions" "$PKGDEST/vscode-extensions.txt" code --list-extensions --show-versions
fi

if command -v code-insiders >/dev/null 2>&1; then
	run_export "VS Code Insiders extensions" "$PKGDEST/vscode-insiders-extensions.txt" code-insiders --list-extensions --show-versions
fi

if ! command -v code >/dev/null 2>&1 && ! command -v code-insiders >/dev/null 2>&1; then
	log "Skipped VS Code extension export: code/code-insiders not found"
fi

# ---- Windows package lists (via WSL interop) ----
# winget.exe and powershell.exe are called through the Windows interop layer.
# wslpath -w converts a /mnt/c/... path to C:\... format for Windows tools.

log "Exporting Windows package lists..."

if command -v winget.exe >/dev/null 2>&1; then
	WINGET_FILE="$WIN_BACKUP_DIR/winget-apps.json"
	WINGET_TEMP_FILE="$(mktemp "${WIN_BACKUP_DIR}/winget-apps.json.tmp.XXXXXX")"
	register_temp_file "$WINGET_TEMP_FILE"
	log "START: WinGet export"

	# winget sometimes exits non-zero even when the export succeeds (e.g. source warnings),
	# so check for a non-empty output file before treating it as a real failure.
	if winget.exe export \
		-o "$(wslpath -w "$WINGET_TEMP_FILE")" \
		--source winget \
		--disable-interactivity \
		--accept-source-agreements \
		>>"$LOG_FILE" 2>&1; then
		if mv -f "$WINGET_TEMP_FILE" "$WINGET_FILE"; then
			exported_files+=("$WINGET_FILE")
			log "Exported WinGet package list."
		else
			rm -f "$WINGET_TEMP_FILE"
			log "Failed: WinGet export (mv failed)"
			failures=$((failures + 1))
		fi
	elif [[ -s "$WINGET_TEMP_FILE" ]]; then
		if mv -f "$WINGET_TEMP_FILE" "$WINGET_FILE"; then
			exported_files+=("$WINGET_FILE")
			log "WARNING: WinGet exited non-zero but output file exists; treating as success."
		else
			rm -f "$WINGET_TEMP_FILE"
			log "Failed: WinGet export (mv failed)"
			failures=$((failures + 1))
		fi
	else
		rm -f "$WINGET_TEMP_FILE"
		log "Failed: WinGet export"
		failures=$((failures + 1))
	fi
else
	log "Skipped WinGet export: winget.exe not found"
fi

if command -v powershell.exe >/dev/null 2>&1; then
	INSTALLED_FILE="$WIN_BACKUP_DIR/installed-programs.csv"
	INSTALLED_TEMP_FILE="$(mktemp "${WIN_BACKUP_DIR}/installed-programs.csv.tmp.XXXXXX")"
	register_temp_file "$INSTALLED_TEMP_FILE"
	log "START: Windows installed programs export"

	# ConvertTo-Csv writes to stdout so bash can redirect it to the output file directly,
	# avoiding the need to pass a Windows-format path into the PowerShell command.
	# $_ is inside single quotes so bash does not expand it.
	# shellcheck disable=SC2016
	ps_cmd='@(
		Get-ItemProperty "HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*" -ErrorAction SilentlyContinue
		Get-ItemProperty "HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*" -ErrorAction SilentlyContinue
		Get-ItemProperty "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*" -ErrorAction SilentlyContinue
	) | Where-Object { $_.PSObject.Properties["DisplayName"] -and -not [string]::IsNullOrWhiteSpace($_.DisplayName) } |
	Select-Object DisplayName, DisplayVersion, Publisher, InstallDate |
	Sort-Object DisplayName -Unique |
	ConvertTo-Csv -NoTypeInformation'

	if powershell.exe -NonInteractive -Command "$ps_cmd" >"$INSTALLED_TEMP_FILE" 2>>"$LOG_FILE"; then
		if mv -f "$INSTALLED_TEMP_FILE" "$INSTALLED_FILE"; then
			exported_files+=("$INSTALLED_FILE")
			log "Exported Windows installed programs."
		else
			rm -f "$INSTALLED_TEMP_FILE"
			log "Failed: Windows installed programs export (mv failed)"
			failures=$((failures + 1))
		fi
	else
		rm -f "$INSTALLED_TEMP_FILE"
		log "Failed: Windows installed programs export"
		failures=$((failures + 1))
	fi
else
	log "Skipped Windows installed programs export: powershell.exe not found"
fi

TOOL_VERSIONS_FILE="$PKGDEST/tool-versions.txt"
TOOL_VERSIONS_TEMP="$(mktemp "${TOOL_VERSIONS_FILE}.tmp.XXXXXX")"
register_temp_file "$TOOL_VERSIONS_TEMP"
{
	printf 'timestamp=%s\n' "$(date -Iseconds)"

	for tool in python node npm pnpm pipx cargo rustc pacman code code-insiders; do
		if command -v "$tool" >/dev/null 2>&1; then
			version="$("$tool" --version 2>/dev/null | sed -n '1p' || true)"
			if [[ -n "$version" ]]; then
				printf '%s=%s\n' "$tool" "$version"
			else
				printf '%s=unknown\n' "$tool"
			fi
		else
			printf '%s=missing\n' "$tool"
		fi
	done
} >"$TOOL_VERSIONS_TEMP"
if mv -f "$TOOL_VERSIONS_TEMP" "$TOOL_VERSIONS_FILE"; then
	exported_files+=("$TOOL_VERSIONS_FILE")
	log "Exported tool versions snapshot."
else
	rm -f "$TOOL_VERSIONS_TEMP"
	log "Failed: tool versions export (mv failed)"
	failures=$((failures + 1))
fi

MANIFEST_FILE="$PKGDEST/export-manifest.txt"
MANIFEST_TEMP="$(mktemp "${MANIFEST_FILE}.tmp.XXXXXX")"
register_temp_file "$MANIFEST_TEMP"
{
	printf 'timestamp=%s\n' "$(date -Iseconds)"
	printf 'hostname=%s\n' "$(resolve_hostname)"
	printf 'failures=%d\n' "$failures"
	printf 'files_created:\n'

	if ((${#exported_files[@]} > 0)); then
		for file in "${exported_files[@]}"; do
			if [[ "$file" == "$PKGDEST"/* ]]; then
				printf '%s\n' "package-lists/${file#"$PKGDEST/"}"
			elif [[ "$file" == "$WIN_BACKUP_DIR"/* ]]; then
				printf '%s\n' "pc-backups/${file#"$WIN_BACKUP_DIR/"}"
			else
				printf '%s\n' "$file"
			fi
		done
	else
		printf '(none)\n'
	fi
} >"$MANIFEST_TEMP"
if mv -f "$MANIFEST_TEMP" "$MANIFEST_FILE"; then
	log "Exported manifest file."
else
	rm -f "$MANIFEST_TEMP"
	log "Failed: manifest export (mv failed)"
	failures=$((failures + 1))
fi

if ((failures == 0)); then
	log "All exports completed without errors."
else
	log "Exports completed with $failures failure(s)."
fi
