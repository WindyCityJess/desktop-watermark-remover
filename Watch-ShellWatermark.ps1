# Runs uwd3.exe (fallback: uwd2.exe) every time the Explorer shell (re)starts in this user's session.
# Both patch explorer.exe in memory, so the patch is lost whenever the shell restarts.
# Started at logon for every user by the scheduled task DesktopWatermarkRemover.
#
# No polling while the shell is healthy: the watcher sleeps on the shell process handle and
# wakes the moment it exits, then patches the new shell a few seconds after it appears.

$ErrorActionPreference = 'Continue'
$logDir = Join-Path $env:LOCALAPPDATA 'DesktopWatermarkRemover'
$log    = Join-Path $logDir 'watcher.log'
New-Item -ItemType Directory -Force $logDir | Out-Null
$toolTimeoutSec = 180   # generous: the tools are slow when the CPU is saturated

function Write-Log([string]$Message) {
    if ((Test-Path $log) -and (Get-Item $log).Length -gt 512KB) {
        Move-Item $log "$log.old" -Force
    }
    Add-Content -Path $log -Value ("{0}  {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message)
}

# One watcher per logon session.
$created = $false
$mutex = [System.Threading.Mutex]::new($true, 'Local\DesktopWatermarkRemoverWatcher', [ref]$created)
if (-not $created) { exit 0 }

Add-Type -Namespace Dwr -Name Native -MemberDefinition @'
[DllImport("user32.dll")] public static extern IntPtr GetShellWindow();
[DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint processId);
'@

function Get-ShellPid {
    $hwnd = [Dwr.Native]::GetShellWindow()
    if ($hwnd -eq [IntPtr]::Zero) { return 0 }
    [uint32]$shellPid = 0
    [void][Dwr.Native]::GetWindowThreadProcessId($hwnd, [ref]$shellPid)
    return [int]$shellPid
}

# Runs the tools in order until one succeeds. Returns $true when the shell was patched.
function Invoke-Patch([int]$ShellPid) {
    $tools = 'uwd3.exe', 'uwd2.exe' | ForEach-Object { Join-Path $PSScriptRoot $_ } | Where-Object { Test-Path $_ }
    if (-not $tools) {
        Write-Log "shell pid $ShellPid -> NOT PATCHED: uwd3.exe and uwd2.exe are both missing from $PSScriptRoot (deleted or quarantined by antivirus?). Re-run Install-DesktopWatermarkRemover.ps1."
        return $false
    }
    foreach ($tool in $tools) {
        $name   = [IO.Path]::GetFileNameWithoutExtension($tool)
        $code   = -1
        $output = ''
        $outFile = Join-Path $logDir "$name.out.txt"
        $errFile = Join-Path $logDir "$name.err.txt"
        try {
            # Run with a time limit: a tool that hangs must not block the watcher forever.
            $p = Start-Process -FilePath $tool -WindowStyle Hidden -PassThru `
                    -RedirectStandardOutput $outFile -RedirectStandardError $errFile
            $null = $p.Handle                      # keep the handle so ExitCode stays readable
            if ($p.WaitForExit($toolTimeoutSec * 1000)) {
                $code = $p.ExitCode
            } else {
                $p.Kill()
                $p.WaitForExit()
                $output = "TIMED OUT after $toolTimeoutSec s and was stopped. "
            }
            $output += (Get-Content $outFile, $errFile -Raw -ErrorAction Ignore) -join "`n"
        } catch {
            $output = "could not start: $($_.Exception.Message)"
        }
        Write-Log "shell pid $ShellPid -> $name exit code $code"
        if ($output.Trim()) { Write-Log ("$name output: " + $output.Trim()) }
        if ($code -eq 0) { return $true }
    }
    return $false
}

Write-Log "watcher started (user $env:USERNAME, pid $PID)"

while ($true) {
    # 1. Wait for a shell to exist (only polls while there is no shell, e.g. mid-restart).
    $shellPid = Get-ShellPid
    if ($shellPid -eq 0) { Start-Sleep -Seconds 1; continue }

    $shell = Get-Process -Id $shellPid -ErrorAction Ignore
    if (-not $shell) { Start-Sleep -Seconds 1; continue }

    # 2. Patch it. Let the new shell finish loading shell32 first.
    Start-Sleep -Seconds 3
    $failures = 0
    while (-not $shell.HasExited -and -not (Invoke-Patch $shellPid)) {
        # Never give up: after a Windows update the tools may need new symbols, which fails
        # while offline or until Microsoft publishes them. 5 quick tries, then every 10 minutes.
        # The wait ends early if the shell exits.
        $failures++
        [void]$shell.WaitForExit($(if ($failures -le 5) { 10000 } else { 600000 }))
    }

    # 3. Sleep until this shell exits. The 10-minute timeout is only a safety net in case the
    #    shell window moved to another process without this one exiting.
    while (-not $shell.HasExited -and (Get-ShellPid) -eq $shellPid) {
        [void]$shell.WaitForExit(600000)
    }
    $shell.Dispose()
}
