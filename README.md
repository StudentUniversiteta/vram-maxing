# vram-maxing

A Windows script that switches to your primary display and closes apps to free up memory before gaming. Run it again to restore your display layout and reopen eligible apps.

**Save your work first.** The script can stop background jobs, sync clients, VPNs and game launchers. It cannot recover unsaved data. Memory savings vary by setup.

## Usage

1. On Windows 10 or 11 with Windows PowerShell 5.1, double-click `vram-maxing.bat` as a regular user. For multiple displays, start in Extend mode.
2. If Discord or Fluxer is detected, press Enter to keep it running or type `y` to include it.
3. Review the process names if prompted. Press Enter to cancel or type `y` to proceed. If there are no targets, the display switch proceeds automatically.
4. Start your game. When you finish, run the same file again.

## What gets closed?

The script checks processes in your Windows session owned by your account. It skips the Windows directory, selected system and security components, and zapret. It does not measure each app's VRAM use.

It asks visible windows to close, waits five seconds, then may forcibly stop remaining targeted processes if their group has no visible window. Some apps may restart themselves.

On the second run, the script tries to reopen eligible executables by path. It does not restore command-line arguments, individual windows or document contents. Chrome gets a request to restore its last session.

## Memory reporting

When available, NVIDIA's bundled `nvidia-smi` reports GPU 0 memory usage before and after the switch in MiB. The script can run without this reading.

## Recovery

If the first run is interrupted, run the script again. The app list may be incomplete. If needed, press **Win + P** and choose **Extend** to re-enable additional displays.

The active snapshot lives in `%LOCALAPPDATA%\MonitorAppToggle\session.json`. Keep this folder private. It can contain executable paths, process names and display settings.
