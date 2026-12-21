@echo off
setlocal
set "GM_FILE=%~f0"
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -STA -Command "$s=[IO.File]::ReadAllText($env:GM_FILE); & ([scriptblock]::Create(($s -split '# POWERSHELL_START',3)[2]))"
if errorlevel 1 pause
exit /b
# POWERSHELL_START
$ErrorActionPreference = 'Stop'
$dir = Join-Path $env:LOCALAPPDATA 'MonitorAppToggle'
$file = Join-Path $dir 'session.json'
$lock = $null
$zapExe = '^(winws2?|zapret.*)$'
$zapDir = '\\zapret[^\\]*\\'
function Save-State {
    $tmp = "$file.tmp"
    [IO.File]::WriteAllText($tmp, ($state | ConvertTo-Json -Depth 5))
    if ([IO.File]::Exists($file)) { [IO.File]::Replace($tmp,$file,"$file.bak") }
    else { [IO.File]::Move($tmp,$file) }
}
function Read-Memory {
    try {
        $smi = "$env:SystemRoot\System32\nvidia-smi.exe"
        if (!(Test-Path $smi)) { $smi = "$env:ProgramFiles\NVIDIA Corporation\NVSMI\nvidia-smi.exe" }
        if (Test-Path $smi) {
            $v = & $smi '--query-gpu=memory.used' '--format=csv,noheader,nounits' '-i' '0' 2>$null
            if ("$v" -match '^\s*(\d+)\s*$') { return [int]$Matches[1] }
        }
    } catch {}
}
function Get-RestartList($groups) {
    $tray = '^(chrome|msedge|firefox|brave|opera|vivaldi|steam|Discord(PTB|Canary|Development)?|Fluxer([ ._-]?(Desktop|Canary|Beta|PTB|Stable))*|Obsidian|Telegram|Spotify|wallpaper(32|64)|OneDrive|Dropbox|Slack|Signal|Zoom|soffice|Throne|Hiddify|WhatsApp|EpicGamesLauncher|Battle\.net|Viber|ShareX|PowerToys)$'
    $helper = '^(steamwebhelper|soffice\.bin|adb|jusched|AdobeCollabSync|AppVShNotify|winrtutil64|EdgeGameAssist|CrossDeviceService|MicrosoftStartFeedProvider|XboxPcAppFT|XboxService|GameInput.*|rundll32|wscript|cscript|mshta|pythonw?|node|javaw?|dotnet|.*(helper|service|updater|update|crashpad_handler|crashreporter|installer|uninstall|setup|renderer|broker|proxy|watcher))$'
    foreach ($g in $groups) {
        if ($g.Name -match $helper) { continue }
        foreach ($proc in $g.Group) {
            try {
                if ($proc.HasExited) { continue }
                $path = $proc.Path
                if ($path -notmatch '^[A-Za-z]:\\.+\.exe$' -or $path -match '\\(WindowsApps|Temp)\\') { continue }
                if ($g.Name -notmatch $tray -and $proc.MainWindowHandle -eq [IntPtr]::Zero) { continue }
                [pscustomobject]@{ name=$g.Name; path=$path }
                break
            } catch { continue }
        }
    }
}
function Test-Running($name) {
    $sessionId = [Diagnostics.Process]::GetCurrentProcess().SessionId
    foreach ($proc in [Diagnostics.Process]::GetProcessesByName($name)) {
        try { if ($proc.SessionId -eq $sessionId -and !$proc.HasExited) { return $true } } catch {}
    }
    return $false
}
function Restore-Apps($saved) {
    if (!$saved.PSObject.Properties['restart']) {
        Write-Host 'This older session has no app paths. Relaunch will be available next time.'
        return
    }
    $started = @()
    $failed = $false
    $seen = @{}
    foreach ($entry in ($saved.restart | Sort-Object @{Expression={if ($_.name -eq 'steam') {0} else {1}}})) {
        if ($null -eq $entry) { continue }
        $name = [string]$entry.name
        $path = [string]$entry.path
        if ($name -match $zapExe -or $path -match $zapDir) { continue }
        if (!$name -or $seen.ContainsKey($name) -or $saved.closed -notcontains $name) { continue }
        $seen[$name] = $true
        try {
            if (Test-Running $name) { Write-Host "Already running: $name"; continue }
            if ($path -notmatch '^[A-Za-z]:\\.+\.exe$' -or [IO.Path]::GetFileNameWithoutExtension($path) -ne $name -or ![IO.File]::Exists($path)) {
                throw 'Executable missing or path changed.'
            }
            $info = New-Object System.Diagnostics.ProcessStartInfo
            $info.FileName = $path
            $info.WorkingDirectory = [IO.Path]::GetDirectoryName($path)
            $info.UseShellExecute = $false
            if ($name -eq 'chrome') { $info.Arguments = '--restore-last-session' }
            $child = [Diagnostics.Process]::Start($info)
            $child.Dispose()
            $started += $name
        } catch {
            $failed = $true
            Write-Host "Could not start $name - $($_.Exception.Message)" -ForegroundColor Yellow
        }
    }
    if ($started.Count) { Start-Sleep 4 }
    foreach ($name in $started) {
        if (Test-Running $name) { Write-Host "Started: $name" -ForegroundColor Green }
        else { $failed = $true; Write-Host "Could not verify startup: $name" -ForegroundColor Yellow }
    }
    $other = @($saved.closed | Where-Object { !$seen.ContainsKey($_) })
    if ($other.Count) { Write-Host ('No automatic restart: ' + ($other -join ', ')) }
    if ($failed) { Write-Host 'Check the flagged apps manually.' -ForegroundColor Yellow }
}
function Get-Apps {
    $session = [Diagnostics.Process]::GetCurrentProcess().SessionId
    $sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    $skip = '^(GameInputRedistService|GameInputRawInputProxy|MCHOSE HUB Watcher|SSLUsbAudioCpl|explorer|cmd|powershell(_ise)?|pwsh|conhost|OpenConsole|WindowsTerminal|WindowsTerminalPreview|SecurityHealth.*|MsMpEng|NisSrv|MSASCuiL|smartscreen|SystemSettings|StartMenuExperienceHost|ShellExperienceHost|SearchHost|TextInputHost|RuntimeBroker|ApplicationFrameHost|LockApp|ctfmon|dwm|sihost|taskhostw|NVDisplay.Container|nvcontainer|audiodg|RtkAudUService64|bttray|bth.*|bluetooth.*|msedgewebview2|OneDriveStandaloneUpdater)$'
    foreach ($item in (Get-CimInstance Win32_Process -Filter "SessionId=$session")) {
        try {
            $p = Get-Process -Id $item.ProcessId -ErrorAction Stop
            $path = $p.Path
            if ($p.ProcessName -match $zapExe -or $path -match $zapDir) { continue }
            if (!$path -or $p.ProcessName -match $skip -or $p.Id -eq $PID) { continue }
            if ($path.StartsWith(($env:windir + '\'),[StringComparison]::OrdinalIgnoreCase)) { continue }
            if ($path -match '\\(Windows Defender[^\\]*|Microsoft Defender[^\\]*|Windows Security|Microsoft\.SecHealthUI[^\\]*|MicrosoftWindows\.Client\.[^\\]*|Microsoft\.Windows\.[^\\]*|Microsoft\.WindowsTerminal[^\\]*|Bluetooth[^\\]*|Intel Wireless Bluetooth[^\\]*|Kaspersky[^\\]*|ESET|Avast[^\\]*|Bitdefender[^\\]*|Malwarebytes[^\\]*|CrowdStrike[^\\]*|Sophos[^\\]*)\\') { continue }
            if ((Invoke-CimMethod -InputObject $item -MethodName GetOwnerSid).Sid -ne $sid) { continue }
            $null = $p.Handle
            $p
        } catch { continue }
    }
}
try {
    $who = [Security.Principal.WindowsPrincipal]::new([Security.Principal.WindowsIdentity]::GetCurrent())
    if ($who.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { throw 'Double-click the file without administrator privileges.' }
    $null = [IO.Directory]::CreateDirectory($dir)
    try { $lock = [IO.File]::Open((Join-Path $dir 'run.lock'),'OpenOrCreate','ReadWrite','None') }
    catch { Write-Host 'Already running or unable to access the state folder.'; Start-Sleep 2; return }
    Add-Type -ReferencedAssemblies System.Core -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Collections.Generic;
public static class DesktopToggle {
    // QDC_ONLY_ACTIVE_PATHS, without virtual-mode flags. Native path/mode sizes: 72/64.
    [DllImport("user32.dll")] static extern int GetDisplayConfigBufferSizes(uint f,out uint n,out uint m);
    [DllImport("user32.dll")] static extern int QueryDisplayConfig(uint f,ref uint n,[Out] byte[] p,ref uint m,[Out] byte[] v,IntPtr t);
    [DllImport("user32.dll")] static extern int SetDisplayConfig(uint n,byte[] p,uint m,byte[] v,uint f);
    public static string[] Snapshot() {
        for(int i=0;i<4;i++) {
            uint n,m;
            int e=GetDisplayConfigBufferSizes(2,out n,out m);
            if(e!=0 || n==0) throw new Exception("GetDisplayConfigBufferSizes: "+e);
            byte[] p=new byte[n*72], v=new byte[m*64];
            e=QueryDisplayConfig(2,ref n,p,ref m,v,IntPtr.Zero);
            if(e==122) continue;
            if(e!=0) throw new Exception("QueryDisplayConfig: "+e);
            return new string[]{Convert.ToBase64String(p,0,(int)n*72),Convert.ToBase64String(v,0,(int)m*64)};
        }
        throw new Exception("Unstable display configuration");
    }
    public static int Count() { return Convert.FromBase64String(Snapshot()[0]).Length/72; }
    public static void Apply(string[] data,bool single) {
        byte[] p=Convert.FromBase64String(data[0]),v=Convert.FromBase64String(data[1]);
        if(p.Length==0 || p.Length%72!=0 || v.Length%64!=0) throw new Exception("Invalid display data");
        if(single) {
            int primary=-1;
            for(int i=0;i<p.Length;i+=72) {
                int j=BitConverter.ToInt32(p,i+12);
                if(j<0 || j>=v.Length/64 || BitConverter.ToInt32(v,j*64)!=1) continue;
                // DISPLAYCONFIG_SOURCE_MODE.position (0,0) marks the primary desktop.
                if(BitConverter.ToInt64(v,j*64+28)==0) {
                    if(primary>=0) throw new Exception("Duplicate displays: use Extend first");
                    primary=i;
                }
            }
            if(primary<0) throw new Exception("Primary display not found");
            byte[] a=new byte[72], b=new byte[128];
            Buffer.BlockCopy(p,primary,a,0,72);
            int used=0;
            foreach(int offset in new int[]{12,32}) {
                int j=BitConverter.ToInt32(a,offset);
                if(j==-1) continue;
                if(j<0 || j>=v.Length/64) throw new Exception("Invalid mode index");
                Buffer.BlockCopy(v,j*64,b,used*64,64);
                Buffer.BlockCopy(BitConverter.GetBytes(used++),0,a,offset,4);
            }
            Array.Resize(ref b,used*64); p=a; v=b;
        }
        uint n=(uint)p.Length/72,m=(uint)v.Length/64;
        // USE_SUPPLIED_DISPLAY_CONFIG | VALIDATE, then APPLY. No permanent write.
        int err=SetDisplayConfig(n,p,m,v,0x60);
        if(err==0) err=SetDisplayConfig(n,p,m,v,0xA0);
        if(err!=0) throw new Exception("SetDisplayConfig: "+err);
    }
    delegate bool Callback(IntPtr h,IntPtr arg);
    [DllImport("user32.dll")] static extern bool EnumWindows(Callback cb,IntPtr arg);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h,out int id);
    [DllImport("user32.dll")] static extern bool PostMessageW(IntPtr h,uint msg,IntPtr w,IntPtr l);
    public static int[] Windows(int[] ids,bool close) {
        HashSet<int> targets=new HashSet<int>(ids), found=new HashSet<int>();
        bool ok=EnumWindows(delegate(IntPtr h,IntPtr arg) {
            int id; GetWindowThreadProcessId(h,out id);
            if(targets.Contains(id) && IsWindowVisible(h)) {
                found.Add(id);
                if(close) PostMessageW(h,0x10,IntPtr.Zero,IntPtr.Zero);
            }
            return true;
        },IntPtr.Zero);
        if(!ok) throw new Exception("EnumWindows failed");
        int[] result=new int[found.Count]; found.CopyTo(result); return result;
    }
}
'@
    if (Test-Path -LiteralPath $file) {
        $state = [IO.File]::ReadAllText($file) | ConvertFrom-Json
        Write-Host 'Closed apps and background processes:'
        if ($state.closed.Count) { $state.closed | ForEach-Object { Write-Host "  $_" } }
        else { Write-Host '  No confirmed closures.' }
        if ($state.pending) { Write-Host 'Previous run interrupted. This list may be incomplete.' }
        if ($state.count -gt 1) {
            [DesktopToggle]::Apply([string[]]$state.layout,$false)
            Start-Sleep 2
            if ([DesktopToggle]::Count() -ne $state.count) { throw 'Could not verify display restoration. Session saved for retry.' }
        }
        Write-Host 'Original display configuration restored.'
        Restore-Apps $state
        [IO.File]::Copy($file,(Join-Path $dir 'last.json'),$true)
        [IO.File]::Delete($file)
        Start-Sleep 10
        return
    }
    $voiceExe = '^(Discord(PTB|Canary|Development)?|Fluxer([ ._-]?(Desktop|Canary|Beta|PTB|Stable))*)$'
    $voiceDir = '\\(Discord(PTB|Canary|Development)?|Fluxer([ ._-]?(Desktop|Canary|Beta|PTB|Stable))*)\\'
    $sessionNow = [Diagnostics.Process]::GetCurrentProcess().SessionId
    $clients = @(Get-Process | Where-Object {
        $_.SessionId -eq $sessionNow -and $_.ProcessName -match $voiceExe
    } | ForEach-Object { $_.ProcessName } | Sort-Object -Unique)
    $approved = @()
    if ($clients.Count) {
        $names = $clients -join ' and '
        $answer = Read-Host "Close ${names}? [y to close, Enter to keep]"
        if (([string]$answer).Trim() -match '^(yes|y)$') { $approved = $clients }
    }
    $layout = [DesktopToggle]::Snapshot()
    $count = [int]([Convert]::FromBase64String($layout[0]).Length / 72)
    $before = Read-Memory
    Write-Host 'Preparing display and app snapshot...'
    $apps = @(Get-Apps | Where-Object {
        $appName = $_.ProcessName
        if ($appName -match $voiceExe) { $approved -contains $appName }
        elseif ($appName -match '^(Discord|Fluxer)' -or $_.Path -match $voiceDir) { $false }
        else { $true }
    })
    $groups = @($apps | Group-Object ProcessName)
    if ($groups.Count) {
        Write-Host 'Apps and background processes targeted for closure:' -ForegroundColor Yellow
        Write-Host (($groups.Name | Sort-Object) -join ', ')
        Write-Host 'Save your work. Background processes may be force-closed and may not restart.' -ForegroundColor Yellow
        $confirm = Read-Host 'Continue? [y to proceed, Enter to cancel]'
        if (([string]$confirm).Trim() -notmatch '^(yes|y)$') { return }
    }
    $restart = @(Get-RestartList $groups)
    $state = [ordered]@{restart=$restart; layout=$layout; count=$count; closed=@(); pending=$true; candidates=@($groups | ForEach-Object {$_.Name})}
    Save-State
    if ($count -gt 1) {
        [DesktopToggle]::Apply($layout,$true)
        Start-Sleep 2
        if ([DesktopToggle]::Count() -ne 1) { throw 'Could not verify single-display mode. Run again to restore the layout.' }
    }
    if ($apps.Count) {
        Write-Host 'Closing windows and background apps...'
        $null = [DesktopToggle]::Windows([int[]]$apps.Id,$true)
        Start-Sleep 5
        $visible = [DesktopToggle]::Windows([int[]]$apps.Id,$false)
        foreach ($g in $groups) {
            if (@($g.Group | Where-Object { $visible -contains $_.Id }).Count) { continue }
            foreach ($p in $g.Group) {
                try { if (!$p.HasExited) { $p.Kill() } } catch {}
            }
        }
        Start-Sleep 2
    }
    $currentSession = [Diagnostics.Process]::GetCurrentProcess().SessionId
    $running = @(Get-Process | Where-Object { $_.SessionId -eq $currentSession } | ForEach-Object { $_.ProcessName })
    $state.closed = @($state.candidates | Where-Object { $running -notcontains $_ })
    $state.pending = $false
    Save-State
    Write-Host "Process groups closed: $($state.closed.Count)."
    $left = @($state.candidates | Where-Object { $running -contains $_ })
    if ($left.Count) { Write-Host ('Still running: ' + ($left -join ', ')) }
    $after = Read-Memory
    if ($null -ne $before -and $null -ne $after) {
        Write-Host ("NVIDIA GPU 0 VRAM: $before -> $after MiB. Freed: {0} MiB" -f ($before-$after))
    }
    Write-Host 'Run this file again to restore displays and reopen eligible apps.'
    Start-Sleep 6
} catch {
    Write-Host $_.Exception.Message -ForegroundColor Yellow
    Write-Host 'To restore extended displays manually, press Win + P and select Extend.'
    [void](Read-Host 'Press Enter to exit')
} finally { if ($lock) { $lock.Dispose() } }
