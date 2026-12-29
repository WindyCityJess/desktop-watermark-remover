# Desktop Watermark Remover

Removes the Windows Insider Preview desktop watermark ("Evaluation copy. Build ...") and keeps it
removed across Explorer restarts, sign-ins, and Windows updates, for every user, on battery or AC.

Maintained by WindyCityJess. This project was developed with the assistance of AI.

## How it works

- `uwd3.exe` (and `uwd2.exe` as a fallback) disable the watermark paint function
  (`CDesktopWatermark::s_DesktopBuildPaint` in `shell32.dll`) inside the running `explorer.exe`.
  No system files are modified, so the patch is lost whenever Explorer restarts.
- `Watch-ShellWatermark.ps1` is a hidden watcher that runs the tools at sign-in, then sleeps until
  the Explorer shell process exits and patches the new shell a few seconds after it starts.
  It does not poll while the shell is running.
- The scheduled task `DesktopWatermarkRemover` starts the watcher at logon of any user
  (not elevated, no battery restrictions).

## Requirements

- Windows 11 Insider Preview on an x64 PC (the tools do not support ARM).
  Tested on Beta channel build 26320 (26H2).
- [PowerShell 7](https://github.com/PowerShell/PowerShell) installed in `C:\Program Files\PowerShell\7`.
- Internet access the first time, and possibly after a Windows update (to fetch Microsoft's symbols).

## Files

| File | Purpose |
|---|---|
| `Install-DesktopWatermarkRemover.ps1` | Installs or reinstalls everything (run as administrator) |
| `Watch-ShellWatermark.ps1` | The watcher |
| `DesktopWatermarkRemover.xml` | Scheduled task definition |
| `uwd3.exe` | uwd3 0.9, tried first; can find the function without Microsoft's symbols |
| `uwd2.exe` | uwd2 1.0.0, fallback; needs Microsoft's symbols |
| `System_Hardening_Watchdog.xml` | Task definition for a separate hardening watchdog (SYSTEM, at boot and daily 3:00 AM). Not used by this tool; its script `C:\ProgramData\Hardening\Kill_Absolute.ps1` is not in this repo |

Both `.xml` files are generic: they contain no computer name, user name, or user SID, and can be
imported on any PC with `Register-ScheduledTask -Xml (Get-Content <file> -Raw) -TaskName <name>`.

Installed copy: `C:\Program Files\DesktopWatermarkRemover` (readable by all users).
Log: `%LOCALAPPDATA%\DesktopWatermarkRemover\watcher.log` (per user).

## Install or reinstall

Run in PowerShell 7 as administrator, from this folder:

```powershell
.\Install-DesktopWatermarkRemover.ps1
```

The task is created in the root of Task Scheduler. To put it in a folder instead:

```powershell
.\Install-DesktopWatermarkRemover.ps1 -TaskPath '\MyTasks\'
```

The installer stops a running watcher first, so it is also how you apply an edited watcher or a
replaced exe.

## If the watermark comes back

Read the log first. Typical causes:

- **After a Windows update:** the tools need new data for the new `shell32.dll`. `uwd3` normally
  handles this offline; `uwd2` needs internet and Microsoft's published symbols, which can lag a
  new build by days. The watcher retries every 10 minutes on its own.
- **"NOT PATCHED: uwd3.exe and uwd2.exe are both missing":** antivirus removed them. Restore the
  files and run the installer again.
- **No recent log entries:** the watcher is not running. Check the task in Task Scheduler.

## Uninstall

Run as administrator:

```powershell
Get-ScheduledTask -TaskName DesktopWatermarkRemover | Stop-ScheduledTask
Get-ScheduledTask -TaskName DesktopWatermarkRemover | Unregister-ScheduledTask -Confirm:$false
Remove-Item 'C:\Program Files\DesktopWatermarkRemover' -Recurse
```

The watermark returns at the next Explorer restart or sign-in.

## Third-party tools and attribution

The two executables are unmodified release binaries from other projects, included for convenience.
All credit for the watermark patch itself goes to their authors.

| Binary | Project | Version | License | SHA-256 |
|---|---|---|---|---|
| `uwd3.exe` | [jcnnik/uwd3](https://github.com/jcnnik/uwd3) | 0.9 | MIT | `70c8fbcca4bedcf5f95c9c62ed83fa2e54cb752ac77751a293dbbdc0eff6c9d4` |
| `uwd2.exe` | [machineonamission/uwd2](https://github.com/machineonamission/uwd2) | 1.0.0 | AGPL-3.0 | `9d8701e7111f1546ea1068ae98abe8f5b08272e67ee20c763de1b67d73c4dffe` |

Source code for both is available at the links above. Both descend from the original
[Universal Watermark Disabler](https://github.com/pr701/universal-watermark-disabler) by Painter701.

Removing the watermark may be against the Windows Insider Program terms; use at your own discretion.
