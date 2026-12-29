#Requires -RunAsAdministrator
# Installs the watermark remover for every user:
#   - stops a running watcher, if any
#   - copies uwd3.exe, uwd2.exe and the watcher to C:\Program Files\DesktopWatermarkRemover (readable by all users)
#   - (re)registers the scheduled task DesktopWatermarkRemover from the XML in this folder
#   - starts the watcher for the current session
#
# -TaskPath: Task Scheduler folder for the task, e.g. '\' (default) or '\MyTasks\'.

param(
    [string]$TaskPath = '\'
)

$ErrorActionPreference = 'Stop'
$taskName = 'DesktopWatermarkRemover'
$dest     = 'C:\Program Files\DesktopWatermarkRemover'

# Stop the old watcher so the new copy is the one that runs.
Get-ScheduledTask -TaskName $taskName -ErrorAction Ignore | Stop-ScheduledTask
Get-CimInstance Win32_Process -Filter "Name='pwsh.exe'" |
    Where-Object CommandLine -match 'Watch-ShellWatermark' |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction Ignore }
Get-Process uwd3, uwd2 -ErrorAction Ignore |
    Where-Object Path -like "$dest\*" |
    ForEach-Object { $_ | Stop-Process -Force -ErrorAction Ignore; $_.WaitForExit(5000) | Out-Null }

New-Item -ItemType Directory -Force $dest | Out-Null
Copy-Item (Join-Path $PSScriptRoot 'uwd3.exe')                 $dest -Force
Copy-Item (Join-Path $PSScriptRoot 'uwd2.exe')                 $dest -Force
Copy-Item (Join-Path $PSScriptRoot 'Watch-ShellWatermark.ps1') $dest -Force

$xml = Get-Content (Join-Path $PSScriptRoot 'DesktopWatermarkRemover.xml') -Raw
Register-ScheduledTask -TaskName $taskName -TaskPath $TaskPath -Xml $xml -Force | Out-Null

Start-ScheduledTask -TaskName $taskName -TaskPath $TaskPath
'Installed and started.'
