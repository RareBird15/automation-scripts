param(
    [string]$BackupDir = (Join-Path $env:USERPROFILE 'Documents\PC-Backups'),
    [int]$WslDelaySeconds = 0,
    [string]$WslDistribution,
    [string]$WslScriptPath = '/home/lanie/backup-packages.sh'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$backupDir = $BackupDir
$logFile = Join-Path $backupDir "export-apps.log"
$wingetFile = Join-Path $backupDir "winget-apps.json"
$installedFile = Join-Path $backupDir "installed-programs.csv"
$scriptStart = Get-Date

# Make sure backup folder exists
New-Item -ItemType Directory -Path $backupDir -Force | Out-Null

function Write-Log {
    param([string]$Message)
    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    "$timestamp  $Message" | Out-File -FilePath $logFile -Append -Encoding utf8
}

function Format-ExitCodeHex {
    param([int]$ExitCode)
    return ('0x{0:X8}' -f ([int64]$ExitCode -band 0xFFFFFFFFL))
}

function Assert-CommandAvailable {
    param([Parameter(Mandatory)][string]$CommandName)

    if (-not (Get-Command $CommandName -ErrorAction SilentlyContinue)) {
        throw "Required command '$CommandName' was not found on PATH."
    }
}

function Invoke-NativeCommand {
    param(
        [Parameter(Mandatory)][string]$Description,
        [Parameter(Mandatory)][scriptblock]$Command
    )

    $commandStart = Get-Date
    Write-Log "START: $Description"

    & $Command
    $exitCode = $LASTEXITCODE

    if ($null -eq $exitCode) {
        $exitCode = 0
    }

    $elapsed = New-TimeSpan -Start $commandStart -End (Get-Date)

    return [pscustomobject]@{
        Description = $Description
        ExitCode    = [int]$exitCode
        ExitCodeHex = Format-ExitCodeHex -ExitCode ([int]$exitCode)
        Elapsed     = $elapsed
        Succeeded   = ([int]$exitCode -eq 0)
    }
}

function Invoke-WslBashCommand {
    param([Parameter(Mandatory)][string]$CommandText)

    $wslArguments = @()

    if (-not [string]::IsNullOrWhiteSpace($WslDistribution)) {
        $wslArguments += @('-d', $WslDistribution)
    }

    $wslArguments += @('--', 'bash', '-lc', $CommandText)
    wsl.exe @wslArguments
}

$oldLogFile = Join-Path $backupDir "export-apps.old.log"
$maxLogSizeBytes = 1MB

if ((Test-Path $logFile) -and ((Get-Item $logFile).Length -ge $maxLogSizeBytes)) {
    if (Test-Path $oldLogFile) {
        Remove-Item $oldLogFile -Force
    }

    Move-Item $logFile $oldLogFile
}

Write-Log "--- Run started ---"
Write-Log ("ScriptPath={0}" -f $PSCommandPath)
Write-Log ("User={0}" -f [Environment]::UserName)
Write-Log ("UserProfile={0}" -f $env:USERPROFILE)
Write-Log ("BackupDir={0}" -f $backupDir)
Write-Log ("PSEdition={0} Version={1}" -f $PSVersionTable.PSEdition, $PSVersionTable.PSVersion)
Write-Log ("PID={0}" -f $PID)

# Export WinGet packages
try {
    Write-Log "Exporting WinGet packages..."
    Assert-CommandAvailable -CommandName 'winget'

    if (Test-Path $wingetFile) {
        Remove-Item $wingetFile -Force
    }

    $wingetStdOut = Join-Path $backupDir "winget-export.stdout.log"
    $wingetStdErr = Join-Path $backupDir "winget-export.stderr.log"

    if (Test-Path $wingetStdOut) {
        Remove-Item $wingetStdOut -Force
    }
    if (Test-Path $wingetStdErr) {
        Remove-Item $wingetStdErr -Force
    }

    $commandStart = Get-Date
    Write-Log 'START: WinGet export'

    $wingetArgs = @(
        'export'
        '-o', $wingetFile
        '--source', 'winget'
        '--disable-interactivity'
        '--accept-source-agreements'
    )

    $proc = Start-Process -FilePath 'winget.exe' `
        -ArgumentList $wingetArgs `
        -NoNewWindow `
        -Wait `
        -PassThru `
        -RedirectStandardOutput $wingetStdOut `
        -RedirectStandardError $wingetStdErr

    $wingetExit = $proc.ExitCode
    $wingetExitHex = Format-ExitCodeHex -ExitCode $wingetExit
    $elapsed = New-TimeSpan -Start $commandStart -End (Get-Date)

    if ($wingetExit -ne 0) {
        $stderrText = ''
        if (Test-Path $wingetStdErr) {
            $stderrText = (Get-Content $wingetStdErr -Raw).Trim()
        }

        if ((Test-Path $wingetFile) -and ((Get-Item $wingetFile).Length -gt 0)) {
            Write-Log ("WARNING: WinGet export exited with code $wingetExit ($wingetExitHex) but output file exists; treating as success. (elapsed {0:hh\:mm\:ss})" -f $elapsed)
            if (-not [string]::IsNullOrWhiteSpace($stderrText)) {
                Write-Log "WinGet stderr: $stderrText"
            }
        }
        else {
            if (-not [string]::IsNullOrWhiteSpace($stderrText)) {
                throw "WinGet export failed with exit code $wingetExit ($wingetExitHex). stderr: $stderrText"
            }
            else {
                throw "WinGet export failed with exit code $wingetExit ($wingetExitHex) and the output file was missing or empty."
            }
        }
    }
    else {
        Write-Log ("DONE: WinGet export (elapsed {0:hh\:mm\:ss})" -f $elapsed)
    }

    Write-Log "WinGet export completed."
}
catch {
    Write-Log "ERROR during WinGet export: $($_.Exception.Message)"
}

# Export installed programs from common registry locations
try {
    Write-Log "Exporting installed programs..."

    $installedPrograms = @(
        Get-ItemProperty "HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*" -ErrorAction SilentlyContinue
        Get-ItemProperty "HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*" -ErrorAction SilentlyContinue
        Get-ItemProperty "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*" -ErrorAction SilentlyContinue
    ) |
    Where-Object { $_.PSObject.Properties['DisplayName'] -and -not [string]::IsNullOrWhiteSpace($_.DisplayName) } |
    Select-Object DisplayName, DisplayVersion, Publisher, InstallDate |
    Sort-Object DisplayName -Unique

    $installedPrograms | Export-Csv -Path $installedFile -NoTypeInformation -Encoding utf8
    Write-Log "Installed programs export completed."
}
catch {
    Write-Log "ERROR during installed programs export: $($_.Exception.Message)"
}

try {
    Write-Log "Entering WSL package export block..."
    Assert-CommandAvailable -CommandName 'wsl.exe'

    Write-Log 'WSL package export only is enabled (no full home-directory backup in this script).'

    if ([string]::IsNullOrWhiteSpace($WslDistribution)) {
        Write-Log 'Using default WSL distribution.'
    }
    else {
        Write-Log "Using WSL distribution '$WslDistribution'."
    }

    if ($WslDelaySeconds -gt 0) {
        Write-Log "Waiting $WslDelaySeconds seconds before starting WSL package export..."
        Start-Sleep -Seconds $WslDelaySeconds
    }

    $wslCheckCmd = "test -f `"$WslScriptPath`""
    $wslRunCmd = "DEBIAN_FRONTEND=noninteractive bash `"$WslScriptPath`" </dev/null"
    Write-Log "Checking WSL package export script at $WslScriptPath..."
    $checkResult = Invoke-NativeCommand -Description 'WSL package export script check' -Command {
        Invoke-WslBashCommand -CommandText $wslCheckCmd
    }

    if (-not $checkResult.Succeeded) {
        Write-Log ("ERROR during WSL package export: {0} failed with exit code {1} ({2}). Script path may not exist in WSL." -f $checkResult.Description, $checkResult.ExitCode, $checkResult.ExitCodeHex)
    }
    else {
        Write-Log ("DONE: {0} (elapsed {1:hh\:mm\:ss})" -f $checkResult.Description, $checkResult.Elapsed)

        Write-Log "Starting WSL package export script..."
        $runResult = Invoke-NativeCommand -Description 'WSL package export script' -Command {
            Invoke-WslBashCommand -CommandText $wslRunCmd
        }

        if (-not $runResult.Succeeded) {
            Write-Log ("ERROR during WSL package export: {0} failed with exit code {1} ({2})." -f $runResult.Description, $runResult.ExitCode, $runResult.ExitCodeHex)
        }
        else {
            Write-Log ("DONE: {0} (elapsed {1:hh\:mm\:ss})" -f $runResult.Description, $runResult.Elapsed)
            Write-Log "WSL package export completed."
        }
    }
}
catch {
    Write-Log ("ERROR during WSL package export: Type={0}; Message={1}" -f $_.Exception.GetType().FullName, $_.Exception.Message)
}

$runElapsed = New-TimeSpan -Start $scriptStart -End (Get-Date)
Write-Log ("--- Run finished --- (elapsed {0:hh\\:mm\\:ss}, pid {1})" -f $runElapsed, $PID)
"" | Out-File -FilePath $logFile -Append -Encoding utf8
