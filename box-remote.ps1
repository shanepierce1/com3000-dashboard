# ===========================================================================
#  BOX REMOTE - a simple on-screen remote for a cable box / AEP, for locations without a COM3000.
#  Sends the box's IR codes through the USB Media Center IR unit (or an iTach), and opens VLC on the
#  USB capture card so you can watch what the box is doing. Same codes as COM3000 Channel Check.
#
#  Files (all in this folder):
#    box-remote.ps1            this program
#    box-remote-settings.ps1   this location's settings (box type, IR sender, capture card) - opened with
#                              the "Box Remote Settings" desktop icon
#    1. Set up Box Remote.bat  run once per PC (as admin): desktop icons + no-prompt admin start
#    Box Remote.bat            opens the remote (the desktop icon does the same)
# ===========================================================================
param([switch]$Setup, [switch]$NoRelaunch)
$BoxRemoteVersion = '2026-12-03e'
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$SettingsFile = Join-Path $ScriptDir 'box-remote-settings.ps1'
$TaskName = 'Box Remote (admin)'

# ---- settings (defaults; box-remote-settings.ps1 overrides them) ----
$SiteName      = 'This location'
$BoxType       = 'aep2'     # aep2, aep1, white (White cable box) or dci (DCI401)
$IrSender      = 'usb'      # usb (USB Media Center IR unit) or itach
$AepJack       = 'both'     # USB IR unit emitter jack: both, 1 or 2
$ItachIp       = ''         # iTach address (only for itach)
$ItachPort     = '1'        # iTach IR jack: 1, 2 or 3
$OpenVlc       = 'on'       # open VLC on the capture card with the remote
$CaptureDevice = ''         # capture card video name as VLC lists it ('' = found by itself)
$CaptureAudio  = ''         # capture card sound name as VLC lists it ('' = found by itself)
$CaptureSize   = '1920x1080'  # capture picture size ('' = card's default)
$Wallpaper     = 'blue'     # desktop background with the location name: blue, gray or off
$RebootTime    = '05:00'    # restart this PC every day at this time (24-hour HH:mm), or off
$AutoUpdate    = 'on'       # on = get newer versions of box-remote.ps1 from the dashboard site, off = don't
$UpdateUrl     = 'https://shanepierce1.github.io/com3000-dashboard/box-remote.ps1'

function Save-BoxSettings {
    $q = { param($v) "'" + ("$v" -replace "'", "''") + "'" }
    @(
        '# BOX REMOTE settings for this location - change the values after the = sign, keep the quotes, then save.'
        '# Reopen Box Remote after saving. (Background and daily reboot changes: run "1. Set up Box Remote.bat" again.)'
        ''
        "`$SiteName      = $(& $q $SiteName)"
        "`$BoxType       = $(& $q $BoxType)        # aep2, aep1, white (White cable box) or dci (DCI401)"
        "`$IrSender      = $(& $q $IrSender)        # usb (USB Media Center IR unit) or itach"
        "`$AepJack       = $(& $q $AepJack)        # USB IR unit emitter jack: both, 1 or 2"
        "`$ItachIp       = $(& $q $ItachIp)        # iTach address, e.g. '192.168.1.50' (only for itach)"
        "`$ItachPort     = $(& $q $ItachPort)        # iTach IR jack the box's emitter is on: 1, 2 or 3"
        "`$OpenVlc       = $(& $q $OpenVlc)        # on = open VLC on the capture card with the remote, off = don't"
        "`$CaptureDevice = $(& $q $CaptureDevice)        # capture card video name as VLC lists it ('' = found by itself)"
        "`$CaptureAudio  = $(& $q $CaptureAudio)        # capture card sound name as VLC lists it ('' = found by itself)"
        "`$CaptureSize   = $(& $q $CaptureSize)        # capture picture size, e.g. '1920x1080' or '1280x720' ('' = card's default)"
        "`$Wallpaper     = $(& $q $Wallpaper)        # desktop background with the location name: blue, gray or off"
        "`$RebootTime    = $(& $q $RebootTime)        # restart this PC every day at this time (24-hour HH:mm, e.g. '05:00'), or 'off'"
    ) | Set-Content -Path $SettingsFile -Encoding UTF8
}
if (Test-Path $SettingsFile) { try { . $SettingsFile } catch {} }
if (-not (Test-Path $SettingsFile) -or -not ((Get-Content $SettingsFile -Raw) -match '(?m)^\$RebootTime\s*=')) { try { Save-BoxSettings } catch {} }

function Test-Elevated { try { ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) } catch { $false } }
$psx = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$selfArgs = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -STA -File `"$($MyInvocation.MyCommand.Path)`" -NoRelaunch"

function Set-BoxWallpaper([string]$Site) {
    $src = Join-Path $ScriptDir $(if ("$Wallpaper" -eq 'gray') { 'com3000-wallpaper-gray.jpg' } else { 'com3000-wallpaper.jpg' })
    if (-not (Test-Path $src)) { $src = Join-Path $ScriptDir 'com3000-wallpaper.jpg' }
    if (-not (Test-Path $src)) { Write-Host "   (Desktop background skipped - com3000-wallpaper.jpg is not in this folder.)" -ForegroundColor Yellow; return }
    $out = Join-Path $ScriptDir 'box-remote-wallpaper-site.jpg'
    try {
        Add-Type -AssemblyName System.Drawing; Add-Type -AssemblyName System.Windows.Forms
        # made at this screen's shape, so nothing gets cut off at the sides
        $scr = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
        $W = [Math]::Max(1024, $scr.Width); $H = [Math]::Max(600, $scr.Height)
        if ($W -lt 1600) { $k = 1920 / $W; $W = [int]($W * $k); $H = [int]($H * $k) }      # keep it sharp
        $img = [System.Drawing.Image]::FromFile($src)
        $bmp = New-Object System.Drawing.Bitmap($W, $H); $g = [System.Drawing.Graphics]::FromImage($bmp)
        $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $sc = [Math]::Max($W / $img.Width, $H / $img.Height)      # cover the screen, crop evenly
        $dw = [int]($img.Width * $sc); $dh = [int]($img.Height * $sc)
        $g.DrawImage($img, [int](($W - $dw) / 2), [int](($H - $dh) / 2), $dw, $dh); $img.Dispose()
        $g.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::AntiAliasGridFit
        $px = [System.Drawing.GraphicsUnit]::Pixel
        $bigSize = [Math]::Round($H * 0.055); $smallSize = [Math]::Round($H * 0.024)
        $big = New-Object System.Drawing.Font('Segoe UI Semibold', [float]$bigSize, [System.Drawing.FontStyle]::Regular, $px)
        $small = New-Object System.Drawing.Font('Segoe UI', [float]$smallSize, [System.Drawing.FontStyle]::Regular, $px)
        # shrink a very long name so it always fits in the left half of the screen
        while ($g.MeasureString($Site, $big).Width -gt $W * 0.5 -and $bigSize -gt 20) { $bigSize -= 2; $big = New-Object System.Drawing.Font('Segoe UI Semibold', [float]$bigSize, [System.Drawing.FontStyle]::Regular, $px) }
        $b1 = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(150, 255, 255, 255))
        $b2 = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(110, 255, 255, 255))
        # bottom-left, clear of the taskbar and the screen edge
        $x = [int]($W * 0.06); $y = [int]($H * 0.78)
        $g.DrawString($Site, $big, $b1, $x, $y)
        $g.DrawString('TV headend PC', $small, $b2, $x + [int]($bigSize * 0.06), $y + [int]($bigSize * 1.35))
        $g.Dispose()
        $bmp.Save($out, [System.Drawing.Imaging.ImageFormat]::Jpeg); $bmp.Dispose()
    } catch { Copy-Item $src $out -Force }
    try {
        Set-ItemProperty -Path 'HKCU:\Control Panel\Desktop' -Name WallpaperStyle -Value '10'      # Fill
        Set-ItemProperty -Path 'HKCU:\Control Panel\Desktop' -Name TileWallpaper -Value '0'
        # Windows Spotlight would keep replacing it - turn Spotlight off for the desktop
        try { New-Item -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\DesktopSpotlight\Settings' -Force -ErrorAction Stop | Out-Null; Set-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\DesktopSpotlight\Settings' -Name EnabledState -Value 0 -Type DWord } catch {}
        if (-not ('ComWall' -as [type])) {
            Add-Type -TypeDefinition 'using System.Runtime.InteropServices; public static class ComWall { [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int SystemParametersInfo(int a, int b, string c, int d); }'
        }
        [void][ComWall]::SystemParametersInfo(20, 0, $out, 3)      # SPI_SETDESKWALLPAPER, save + tell Windows
        Write-Host "Desktop background set ($(if ("$Wallpaper" -eq 'gray') { 'gray' } else { 'blue' }), with '$Site')." -ForegroundColor Green
    } catch { Write-Host "   (Couldn't set the desktop background: $($_.Exception.Message))" -ForegroundColor Yellow }
}



# ---- one-time setup: desktop icons + a task that starts the remote with admin rights (no prompt) ----
if ($Setup) {
    if (-not (Test-Elevated)) { Write-Host 'Run "1. Set up Box Remote.bat" again and say Yes to the admin question.' -ForegroundColor Red; exit 1 }
    $ask = { param($question, $def) $a = Read-Host "$question [$def]"; if ("$a".Trim()) { "$a".Trim() } else { $def } }
    Write-Host ''; Write-Host 'BOX REMOTE SETUP - press Enter to keep the value in [brackets].' -ForegroundColor Cyan
    $SiteName = & $ask '1. Location name (shows on the desktop and the remote)' $SiteName
    $bt = & $ask '2. Which box? aep2, aep1, white (White cable box) or dci (DCI401)' $BoxType
    $BoxType = if ($bt -match 'w') { 'white' } elseif ($bt -match 'dci|401') { 'dci' } elseif ($bt -match '1') { 'aep1' } else { 'aep2' }
    $sa = & $ask '3. What sends the IR? usb (USB IR unit) or itach' $IrSender
    $IrSender = if ($sa -match 'i') { 'itach' } else { 'usb' }
    if ($IrSender -eq 'itach') {
        $ItachIp = & $ask '   iTach IP address' $ItachIp
        $pa = & $ask '   Which iTach IR jack is the emitter on? 1, 2 or 3' $ItachPort; $ItachPort = if ($pa -match '[123]') { $Matches[0] } else { '1' }
    }
    $wa = & $ask '4. Desktop background: blue, gray or no' $Wallpaper
    $Wallpaper = if ($wa -match '^\s*(n|no|off)\s*$') { 'off' } elseif ($wa -match 'gr') { 'gray' } else { 'blue' }
    $ra = & $ask '5. Restart this PC every day at (24-hour, e.g. 05:00), or off' $RebootTime
    $RebootTime = if ($ra -match '^\s*(n|no|off)\s*$') { 'off' } elseif ($ra -match '^\s*(\d{1,2}):(\d\d)\s*$' -and [int]$Matches[1] -lt 24 -and [int]$Matches[2] -lt 60) { '{0:00}:{1}' -f [int]$Matches[1], $Matches[2] } else { '05:00' }
    Save-BoxSettings
    Write-Host 'Settings saved.' -ForegroundColor Green
    # desktop background with the location name
    if ($Wallpaper -ne 'off') { Set-BoxWallpaper $SiteName }
    # daily PC reboot
    $rbTask = 'Box Remote Daily PC Reboot'
    try {
        if ($RebootTime -match '^\d\d:\d\d$') {
            $rbAt = [datetime]::ParseExact($RebootTime, 'HH:mm', [Globalization.CultureInfo]::InvariantCulture)
            $rbA = New-ScheduledTaskAction -Execute 'shutdown.exe' -Argument '/r /f /t 60 /c "Daily PC reboot - restarting in 1 minute."'
            $rbT = New-ScheduledTaskTrigger -Daily -At $rbAt
            $rbP = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
            $rbS = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 5)
            try { Register-ScheduledTask -TaskName $rbTask -Action $rbA -Trigger $rbT -Principal $rbP -Settings $rbS -Force -ErrorAction Stop | Out-Null }
            catch { $o2 = (& schtasks.exe /Create /TN $rbTask /SC DAILY /ST $RebootTime /RU SYSTEM /RL HIGHEST /F /TR 'shutdown.exe /r /f /t 60' 2>&1 | Out-String).Trim(); if ($LASTEXITCODE -ne 0) { throw $o2 } }
            Write-Host "Daily PC reboot at $($rbAt.ToString('h:mm tt'))." -ForegroundColor Green
            if (Get-ScheduledTask -TaskName 'COM3000 Daily PC Reboot' -ErrorAction SilentlyContinue) { Write-Host '   (This PC also has the COM3000 monitor''s daily reboot - you may only need one.)' -ForegroundColor Yellow }
        } else {
            Unregister-ScheduledTask -TaskName $rbTask -Confirm:$false -ErrorAction SilentlyContinue
            Write-Host 'Daily PC reboot: off.'
        }
    } catch { Write-Host "(Couldn't set the daily reboot: $($_.Exception.Message))" -ForegroundColor Yellow }
    $user = try { (Get-CimInstance Win32_ComputerSystem -ErrorAction Stop).UserName } catch { "$env:USERDOMAIN\$env:USERNAME" }
    if (-not $user) { $user = "$env:USERDOMAIN\$env:USERNAME" }
    try {
        $a = New-ScheduledTaskAction -Execute $psx -Argument $selfArgs -WorkingDirectory $ScriptDir
        $pr = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Highest
        $se = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances Parallel
        Register-ScheduledTask -TaskName $TaskName -Action $a -Principal $pr -Settings $se -Force -ErrorAction Stop | Out-Null
        Write-Host "Box Remote will open with admin rights for $user (needed for the USB IR unit)." -ForegroundColor Green
    } catch { Write-Host "(Couldn't set up the no-prompt start: $($_.Exception.Message) - the remote will ask for admin each time.)" -ForegroundColor Yellow }
    $desk = [Environment]::GetFolderPath('CommonDesktopDirectory'); $ws = New-Object -ComObject WScript.Shell
    $s1 = $ws.CreateShortcut((Join-Path $desk 'Box Remote.lnk'))
    $s1.TargetPath = Join-Path $ScriptDir 'Box Remote.bat'; $s1.WorkingDirectory = $ScriptDir
    $s1.IconLocation = "$env:SystemRoot\System32\imageres.dll,186"; $s1.Description = 'Remote for the cable box / AEP, with VLC on the capture card'; $s1.WindowStyle = 7; $s1.Save()
    $s2 = $ws.CreateShortcut((Join-Path $desk 'Box Remote Settings.lnk'))
    $s2.TargetPath = "$env:SystemRoot\notepad.exe"; $s2.Arguments = "`"$SettingsFile`""; $s2.WorkingDirectory = $ScriptDir
    $s2.IconLocation = "$env:SystemRoot\System32\imageres.dll,109"; $s2.Description = 'Box type, IR sender and capture card for this location'; $s2.Save()
    Write-Host "Desktop icons ready: 'Box Remote' and 'Box Remote Settings'." -ForegroundColor Green
    Write-Host "All set - open 'Box Remote'. To change the box later, use 'Box Remote Settings' (or run this setup again)."
    exit 0
}

# ---- the USB IR unit only opens for admin programs: restart with admin rights (task first = no prompt) ----
if ("$IrSender" -ne 'itach' -and -not $NoRelaunch -and -not (Test-Elevated)) {
    # a remote already open through the admin task: stop it first, or Windows ignores the new start
    $started = $false
    try {
        $svc = New-Object -ComObject Schedule.Service; $svc.Connect()
        $tk = $svc.GetFolder('\').GetTask($TaskName)
        if ($tk.State -eq 4) {                                   # 4 = running
            $tk.Stop(0)
            for ($i = 0; $i -lt 30 -and $tk.State -eq 4; $i++) { Start-Sleep -Milliseconds 100 }
        }
        [void]$tk.Run($null); $started = $true
    } catch {
        $null = & schtasks.exe /End /TN $TaskName 2>&1
        $null = & schtasks.exe /Run /TN $TaskName 2>&1
        $started = ($LASTEXITCODE -eq 0)
    }
    if ($started) { exit 0 }
    try { Start-Process -FilePath $psx -Verb RunAs -WindowStyle Hidden -ArgumentList $selfArgs -ErrorAction Stop; exit 0 } catch {}
}
# only one remote open at a time: opening it again closes the remote (and VLC) that's already open,
# then opens a fresh one
$mutex = New-Object System.Threading.Mutex($false, 'Global\BoxRemoteSingle')
$haveIt = $false; $oldGone = $false
try { $haveIt = $mutex.WaitOne(0) } catch [System.Threading.AbandonedMutexException] { $haveIt = $true; $oldGone = $true }
# the old remote was just stopped (by the admin task being restarted) - its VLC may still be open
function Stop-AllVlc {
    $p = @(Get-Process vlc -ErrorAction SilentlyContinue); if (-not $p.Count) { return }
    foreach ($x in $p) { try { $x.Kill() } catch {} }
    foreach ($x in $p) { try { [void]$x.WaitForExit(4000) } catch {} }
    Start-Sleep -Milliseconds 700      # give the capture card a moment to free up
}
if ($oldGone) { Stop-AllVlc }
if (-not $haveIt) {
    try {
        Get-CimInstance Win32_Process -Filter "Name='powershell.exe' OR Name='pwsh.exe'" -ErrorAction Stop |
            Where-Object { $_.ProcessId -ne $PID -and $_.CommandLine -match 'box-remote\.ps1' -and $_.CommandLine -notmatch '-Setup' } |
            ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
    } catch {}
    Stop-AllVlc
    try { $haveIt = $mutex.WaitOne(8000) } catch [System.Threading.AbandonedMutexException] { $haveIt = $true }
    if (-not $haveIt) { exit 0 }      # the old one couldn't be closed - leave it open rather than open two
}

# ---- self-update: quietly look for a newer box-remote.ps1 on the dashboard site (in the background, so the
#      remote opens right away). A newer, complete, error-free copy replaces this file and is used the next
#      time the remote opens (the daily restart takes care of that). Nothing is ever sent anywhere. ----
function Start-BoxUpdateCheck {
    if ("$AutoUpdate" -eq 'off' -or "$UpdateUrl" -notmatch '^https://') { return }
    try {
        $ps = [powershell]::Create()
        [void]$ps.AddScript({
            param($Url, $Cur, $Dir, $Ver)
            $log = Join-Path $Dir 'box-remote-update.log'
            $say = { param($m) try { Add-Content -LiteralPath $log -Value "$((Get-Date).ToString('yyyy-MM-dd HH:mm:ss'))  $m" } catch {} }
            try {
                [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
                $rq = [System.Net.HttpWebRequest]::Create("$($Url)?t=$([DateTime]::UtcNow.Ticks)")
                $rq.Timeout = 20000; $rq.ReadWriteTimeout = 20000; $rq.UserAgent = 'Box-Remote-update'
                $rs = $rq.GetResponse()
                try { $ms = New-Object IO.MemoryStream; $rs.GetResponseStream().CopyTo($ms); $bytes = $ms.ToArray() } finally { $rs.Close() }
                $txt = [Text.Encoding]::UTF8.GetString($bytes)
                $newVer = [regex]::Match($txt, "(?m)^\`$BoxRemoteVersion = '([^']+)'").Groups[1].Value
                if (-not $newVer -or $newVer -le $Ver) { return }
                $errs = $null; [void][System.Management.Automation.Language.Parser]::ParseInput($txt, [ref]$null, [ref]$errs)
                $ok = ($bytes.Length -gt 20000) -and ($txt -match 'BOX REMOTE - a simple on-screen remote') -and ($txt -match '(?s)# ---- END OF BOX REMOTE ----[^\r\n]*\s*$') -and -not @($errs).Count
                if (-not $ok) { & $say "Found version $newVer online but it didn't pass the checks (incomplete or has errors) - not using it."; return }
                $new = Join-Path $Dir 'box-remote.new.ps1'
                [IO.File]::WriteAllBytes($new, $bytes)
                Copy-Item -LiteralPath $Cur -Destination (Join-Path $Dir 'box-remote.previous.ps1') -Force
                Move-Item -LiteralPath $new -Destination $Cur -Force
                & $say "Updated: version $Ver -> $newVer (old copy kept as box-remote.previous.ps1). Used the next time Box Remote opens."
            } catch { & $say "Update check skipped: $($_.Exception.Message)" }
        }).AddArgument($UpdateUrl).AddArgument($PSCommandPath).AddArgument($ScriptDir).AddArgument($BoxRemoteVersion)
        $script:UpdHandle = $ps.BeginInvoke(); $script:UpdPs = $ps
    } catch {}
}

Add-Type -AssemblyName System.Windows.Forms, System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

# AEP2: DIRECTV format (device 12). AEP1: NEC format, address 16 20 (from that site's iRCommand2 file, 2026-11-18).
$AepCodeSets = @{
    aep2 = [ordered]@{ Guide = 0x28; Menu = 0x20; Info = 0x2e; Exit = 0x27; Up = 0x21; Down = 0x22; Left = 0x23; Right = 0x24; OK = 0x25
        'CH+' = 0x0d; 'CH-' = 0x0e; '1' = 0x01; '2' = 0x02; '3' = 0x03; '4' = 0x04; '5' = 0x05; '6' = 0x06; '7' = 0x07; '8' = 0x08; '9' = 0x09; '0' = 0x11; Admin = 0xaa }
    aep1 = [ordered]@{ Guide = 0xc0; Menu = 0x47; Info = 0xa6; Exit = 0x48; Up = 0x15; Down = 0x16; Left = 0x17; Right = 0x18; OK = 0x19
        'CH+' = 0x33; 'CH-' = 0x34; '1' = 0x01; '2' = 0x02; '3' = 0x03; '4' = 0x04; '5' = 0x05; '6' = 0x06; '7' = 0x07; '8' = 0x08; '9' = 0x09; '0' = 0x0a; Admin = 0x72 }
    # White cable box ("W/ Converter"): NEC format, address 01 fd. Power dc found by testing 2026-11-18 (off = color bars). No admin code.
    white = [ordered]@{ Power = 0xdc; Guide = 0xd6; Menu = 0x95; Info = 0x8c; Exit = 0xc5; Up = 0xca; Down = 0xd2; Left = 0x99; Right = 0xc1; OK = 0xce
        'CH+' = 0x80; 'CH-' = 0x81; '1' = 0x92; '2' = 0x93; '3' = 0xcc; '4' = 0x8e; '5' = 0x8f; '6' = 0xc8; '7' = 0x8a; '8' = 0x8b; '9' = 0xc4; '0' = 0x87 }
    # Motorola/Arris DCI401: "GI cable" format (Motorola's standard codes). No Info or admin code in its remote.
    dci = [ordered]@{ Power = 10; Guide = 48; Menu = 25; Exit = 18; Up = 52; Down = 53; Left = 54; Right = 55; OK = 17
        'CH+' = 11; 'CH-' = 12; '1' = 1; '2' = 2; '3' = 3; '4' = 4; '5' = 5; '6' = 6; '7' = 7; '8' = 8; '9' = 9; '0' = 0 }
}
# the box's name on Channel Check's buttons and messages

function Add-MceIr {
    if ('MceIr' -as [type]) { return }
    $src = @'
using System; using System.Runtime.InteropServices;
public static class MceIr {
  [StructLayout(LayoutKind.Sequential)] struct SP_DEVICE_INTERFACE_DATA { public int cbSize; public Guid g; public int Flags; public IntPtr Reserved; }
  [DllImport("setupapi.dll", SetLastError=true)] static extern IntPtr SetupDiGetClassDevs(ref Guid g, IntPtr e, IntPtr h, int flags);
  [DllImport("setupapi.dll", SetLastError=true)] static extern bool SetupDiEnumDeviceInterfaces(IntPtr s, IntPtr d, ref Guid g, int i, ref SP_DEVICE_INTERFACE_DATA did);
  [DllImport("setupapi.dll", SetLastError=true, CharSet=CharSet.Unicode)] static extern bool SetupDiGetDeviceInterfaceDetail(IntPtr s, ref SP_DEVICE_INTERFACE_DATA did, IntPtr detail, int size, out int req, IntPtr dev);
  [DllImport("setupapi.dll")] static extern bool SetupDiDestroyDeviceInfoList(IntPtr s);
  [DllImport("kernel32.dll", SetLastError=true, CharSet=CharSet.Unicode)] static extern IntPtr CreateFile(string n, uint acc, uint share, IntPtr sa, uint disp, uint flags, IntPtr t);
  [DllImport("kernel32.dll", SetLastError=true)] static extern bool DeviceIoControl(IntPtr h, uint code, byte[] inB, int inS, byte[] outB, int outS, out int ret, IntPtr ov);
  [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
  static readonly Guid IRPORT = new Guid("7951772d-cd50-49b7-b103-2baac494fc57");
  static string FindPath() {
    Guid g = IRPORT; IntPtr s = SetupDiGetClassDevs(ref g, IntPtr.Zero, IntPtr.Zero, 0x12);
    if (s == new IntPtr(-1)) return null;
    try {
      var did = new SP_DEVICE_INTERFACE_DATA(); did.cbSize = Marshal.SizeOf(did);
      if (!SetupDiEnumDeviceInterfaces(s, IntPtr.Zero, ref g, 0, ref did)) return null;
      int req; SetupDiGetDeviceInterfaceDetail(s, ref did, IntPtr.Zero, 0, out req, IntPtr.Zero);
      IntPtr buf = Marshal.AllocHGlobal(req);
      try {
        Marshal.WriteInt32(buf, IntPtr.Size == 8 ? 8 : 6);
        if (!SetupDiGetDeviceInterfaceDetail(s, ref did, buf, req, out req, IntPtr.Zero)) return null;
        return Marshal.PtrToStringUni(new IntPtr(buf.ToInt64() + 4));
      } finally { Marshal.FreeHGlobal(buf); }
    } finally { SetupDiDestroyDeviceInfoList(s); }
  }
  public static string Send(int[] rlc, int carrierHz, int portMask) {
    string path = FindPath(); if (path == null) return "No USB IR unit found";
    IntPtr h = CreateFile(path, 0xC0000000, 3, IntPtr.Zero, 3, 0, IntPtr.Zero);
    if (h == new IntPtr(-1)) { int e = Marshal.GetLastWin32Error(); return e == 5 ? "IR unit refused (needs admin, or iRCommand2 is using it)" : "Can't open the IR unit (error " + e + ")"; }
    try {
      int p = IntPtr.Size; byte[] prm = new byte[p * 4];
      Put(prm, 0, portMask, p); Put(prm, p, 1000000 / carrierHz, p);
      int dataBytes = rlc.Length * 4; int padded = (dataBytes + p - 1) / p * p;
      byte[] chunk = new byte[p * 3 + padded];
      Put(chunk, p, 1, p); Put(chunk, 2 * p, dataBytes, p);
      for (int i = 0; i < rlc.Length; i++) BitConverter.GetBytes(rlc[i]).CopyTo(chunk, p * 3 + i * 4);
      int ret;
      if (!DeviceIoControl(h, 0x0F608015, prm, prm.Length, chunk, chunk.Length, out ret, IntPtr.Zero)) return "IR send failed (error " + Marshal.GetLastWin32Error() + ")";
      return "OK";
    } finally { CloseHandle(h); }
  }
  static void Put(byte[] b, int at, long v, int size) { Array.Copy(BitConverter.GetBytes(v), 0, b, at, size); }
}
'@
    # compiled once into a small file next to this program (named by its content, so a change makes a new one)
    try {
        $h = -join ([Security.Cryptography.MD5]::Create().ComputeHash([Text.Encoding]::UTF8.GetBytes($src)) | Select-Object -First 6 | ForEach-Object { $_.ToString('x2') })
        $dll = Join-Path $ScriptDir "mceir-$h.dll"
        if (-not (Test-Path $dll)) {
            Get-ChildItem -Path $ScriptDir -Filter 'mceir-*.dll' -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
            Add-Type -TypeDefinition $src -OutputAssembly $dll -OutputType Library -ErrorAction Stop
        }
        if (-not ('MceIr' -as [type])) { Add-Type -Path $dll -ErrorAction Stop }
    } catch {}
    if (-not ('MceIr' -as [type])) { Add-Type -TypeDefinition $src }
}
# one DIRECTV frame: {38k,600,msb} 10,-2, 8 two-bit symbols (device 12, function, check), 1,-50
function Get-DtvRlc([int]$Code, [int]$Dev = 12) {
    $sym = @(@(1, -1), @(1, -2), @(2, -1), @(2, -2))
    $chk = (7 * (($Code -shr 6) -band 3) + 5 * (($Code -shr 4) -band 3) + 3 * (($Code -shr 2) -band 3) + ($Code -band 3)) -band 15
    $v = ($Dev -shl 12) -bor ($Code -shl 4) -bor $chk
    $o = New-Object System.Collections.Generic.List[int]
    $o.Add(6000); $o.Add(-1200)
    for ($i = 14; $i -ge 0; $i -= 2) { $x = $sym[($v -shr $i) -band 3]; $o.Add($x[0] * 600); $o.Add($x[1] * 600) }
    $o.Add(600); $o.Add(-30000)
    , $o.ToArray()
}
# one NEC frame (AEP1): 9000,-4500, 32 bits LSB first (address lo, address hi, command, ~command) as 560/-560 or 560/-1690, 560, gap
function Get-NecRlc([int]$Code, [int]$A1 = 0x16, [int]$A2 = 0x20) {
    $o = New-Object System.Collections.Generic.List[int]
    $o.Add(9000); $o.Add(-4500)
    foreach ($by in @($A1, $A2, ($Code -band 255), ((-bnot $Code) -band 255))) {
        for ($i = 0; $i -lt 8; $i++) { $o.Add(560); $o.Add($(if (($by -shr $i) -band 1) { -1690 } else { -560 })) }
    }
    $o.Add(560); $o.Add(-40000)
    , $o.ToArray()
}
# one GI cable frame (Motorola DCI401): {38.7k,490} 18,-9, F:8 D:4 C:4 (LSB first) as 1,-4.5 or 1,-9, then 1, gap
function Get-GiRlc([int]$Code, [int]$Dev = 0) {
    $chk = (-(($Code -band 15) + (($Code -shr 4) -band 15) + $Dev)) -band 15
    $v = ($Code -band 255) -bor (($Dev -band 15) -shl 8) -bor ($chk -shl 12)
    $o = New-Object System.Collections.Generic.List[int]
    $o.Add(8820); $o.Add(-4410)
    for ($i = 0; $i -lt 16; $i++) { $o.Add(490); $o.Add($(if (($v -shr $i) -band 1) { -4410 } else { -2205 })) }
    $o.Add(490); $o.Add(-30000)
    , $o.ToArray()
}
# iTach: the same signal as Global Cache's "sendir" command, over the network (TCP 4998), times in carrier cycles
function Send-ItachIr([int[]]$Rlc, [int]$Hz) {
    $ip = "$ItachIp".Trim(); if (-not $ip) { return 'No iTach address in COM3000 Settings ($ItachIp)' }
    $port = if ("$ItachPort" -in '1', '2', '3') { "$ItachPort" } else { '1' }
    $cyc = @($Rlc | ForEach-Object { [Math]::Max(1, [Math]::Min(65535, [int][Math]::Round([Math]::Abs($_) * $Hz / 1000000.0))) })
    $cmd = "sendir,1:$port,1,$Hz,1,1," + ($cyc -join ',') + "`r"
    $c = New-Object System.Net.Sockets.TcpClient
    try {
        $ar = $c.BeginConnect($ip, 4998, $null, $null)
        if (-not $ar.AsyncWaitHandle.WaitOne(1500) -or -not $c.Connected) { return "iTach $ip isn't answering" }
        $c.EndConnect($ar); $ns = $c.GetStream(); $ns.ReadTimeout = 1500
        $b = [Text.Encoding]::ASCII.GetBytes($cmd); $ns.Write($b, 0, $b.Length)
        $buf = New-Object byte[] 256; $n = $ns.Read($buf, 0, 256); $reply = [Text.Encoding]::ASCII.GetString($buf, 0, $n).Trim()
        if ($reply -like 'completeir*') { 'OK' } else { "iTach said: $reply" }
    } catch { "iTach error: $($_.Exception.Message)" } finally { $c.Close() }
}
function Send-BoxKey([int]$Code) {
    $mask = switch ("$AepJack") { '1' { 1 } '2' { 2 } default { 3 } }
    $rlc = switch ("$BoxType") { 'aep1' { Get-NecRlc $Code 0x16 0x20 } 'white' { Get-NecRlc $Code 0x01 0xfd } 'dci' { Get-GiRlc $Code } default { Get-DtvRlc $Code } }
    $khz = if ("$BoxType" -eq 'dci') { 38700 } else { 38000 }
    if ("$IrSender" -eq 'itach') { return (Send-ItachIr $rlc $khz) }
    try { Add-MceIr; [MceIr]::Send($rlc, $khz, $mask) } catch { "IR error: $($_.Exception.Message)" }
}
function Find-Vlc {
    foreach ($p in @("$env:ProgramFiles\VideoLAN\VLC\vlc.exe", "${env:ProgramFiles(x86)}\VideoLAN\VLC\vlc.exe")) { if ($p -and (Test-Path $p)) { return $p } }
    $c = Get-Command vlc.exe -ErrorAction SilentlyContinue
    if ($c) { return $c.Source }
    return $null
}
# Video capture devices Windows has (DirectShow), and the one to use: the setting if filled in, otherwise the first
# real capture card - skipping virtual cameras like "OBS Virtual Camera" (VLC can't capture from those)
function Get-CaptureDevices {
    $out = @()
    foreach ($root in 'Registry::HKEY_CLASSES_ROOT\CLSID\{860BB310-5D01-11d0-BD3B-00A0C911CE86}\Instance', 'Registry::HKEY_CLASSES_ROOT\WOW6432Node\CLSID\{860BB310-5D01-11d0-BD3B-00A0C911CE86}\Instance') {
        try { foreach ($k in @(Get-ChildItem $root -ErrorAction Stop)) { $n = (Get-ItemProperty $k.PSPath -ErrorAction SilentlyContinue).FriendlyName; if ($n) { $out += "$n" } } } catch {}
    }
    @($out | Select-Object -Unique)
}
# audio capture devices (DirectShow); the capture card's own sound is picked by name, never a microphone or the PC's line in
function Get-CaptureAudio {
    if ("$CaptureAudio".Trim()) { return "$CaptureAudio".Trim() }
    $out = @()
    foreach ($root in 'Registry::HKEY_CLASSES_ROOT\CLSID\{33D9A762-90C8-11d0-BD43-00A0C911CE86}\Instance', 'Registry::HKEY_CLASSES_ROOT\WOW6432Node\CLSID\{33D9A762-90C8-11d0-BD43-00A0C911CE86}\Instance') {
        try { foreach ($k in @(Get-ChildItem $root -ErrorAction Stop)) { $n = (Get-ItemProperty $k.PSPath -ErrorAction SilentlyContinue).FriendlyName; if ($n) { $out += "$n" } } } catch {}
    }
    $out = @($out | Select-Object -Unique | Where-Object { $_ -notmatch 'OBS|virtual|Stereo Mix|Wave Out|CABLE|VoiceMeeter' })
    $pick = @($out | Where-Object { $_ -match 'USB2|Digital Audio Interface|USB Digital Audio|HDMI|capture|Cam Link|Elgato|AVerMedia|Magewell|Hauppauge|MS2109|MS2130|UVC' } | Select-Object -First 1)
    if ($pick) { return $pick[0] }
    return ''
}
function Get-CaptureDevice {
    if ("$CaptureDevice".Trim()) { return "$CaptureDevice".Trim() }
    $real = @(Get-CaptureDevices | Where-Object { $_ -notmatch 'OBS|virtual|XSplit|ManyCam|Snap Camera|NVIDIA Broadcast|Streamlabs|vMix|Screen Capture' })
    $pick = @($real | Where-Object { $_ -match 'USB|capture|HDMI|video|Cam Link|Elgato|AVerMedia|Magewell|Hauppauge|WinTV|grabber|UVC' } | Select-Object -First 1)
    if ($pick) { return $pick[0] }
    if ($real) { return $real[0] }
    return ''
}


$BoxLabel = switch ("$BoxType") { 'aep1' { 'AEP1' } 'white' { 'White box' } 'dci' { 'DCI401' } default { 'AEP2' } }
$Codes = if ("$BoxType" -in 'aep1', 'white', 'dci') { $AepCodeSets["$BoxType"] } else { $AepCodeSets.aep2 }

# Turn off VLC's "check for updates" (and its first-run privacy question) in this user's VLC settings, so VLC stays
# quiet even when it's opened from its own icon. Only writes when a change is needed.
function Disable-VlcUpdateCheck {
    try {
        $dir = Join-Path $env:APPDATA 'vlc'; $rc = Join-Path $dir 'vlcrc'
        $want = [ordered]@{ 'qt-updates-notif' = '0'; 'qt-privacy-ask' = '0' }
        if (-not (Test-Path $rc)) {
            New-Item -ItemType Directory -Path $dir -Force | Out-Null
            Set-Content -Path $rc -Value (@('[qt] # Qt interface') + @($want.Keys | ForEach-Object { "$_=$($want[$_])" })) -Encoding UTF8
            return
        }
        $t = [IO.File]::ReadAllText($rc); $orig = $t
        foreach ($k in $want.Keys) {
            $rx = [regex]('(?m)^#?' + [regex]::Escape($k) + '=.*$')
            if ($rx.IsMatch($t)) { $t = $rx.Replace($t, "$k=$($want[$k])") }
            elseif ($t -match '(?m)^\[qt\].*$') { $t = ([regex]'(?m)^\[qt\].*$').Replace($t, { param($m) $m.Value + "`n$k=$($want[$k])" }, 1) }
            else { $t = $t.TrimEnd() + "`n[qt]`n$k=$($want[$k])`n" }
        }
        if ($t -ne $orig) { [IO.File]::WriteAllText($rc, $t, (New-Object Text.UTF8Encoding($true))) }
    } catch {}
}

# ---- VLC on the capture card ----
$script:VlcProc = $null
function Start-CaptureVlc {
    $vlc = Find-Vlc; if (-not $vlc) { return 'VLC is not installed' }
    Disable-VlcUpdateCheck
    Stop-AllVlc
    $a = @('dshow://', ':live-caching=300')
    $dev = Get-CaptureDevice; if ($dev) { $a += "`":dshow-vdev=$dev`"" }
    $adev = Get-CaptureAudio; if ($adev) { $a += "`":dshow-adev=$adev`"" }
    if ("$CaptureSize".Trim() -match '^\d+x\d+$') { $a += ":dshow-size=$("$CaptureSize".Trim())"; $a += ':dshow-aspect-ratio=16:9' }
    $a += @('--no-qt-video-autoresize', '--no-video-title-show', '--no-qt-updates-notif', '--no-qt-privacy-ask', '--no-one-instance')      # no update or privacy pop-ups; always its own window
    try { $script:VlcProc = Start-Process -FilePath $vlc -ArgumentList $a -PassThru; $script:VlcAt = Get-Date; "VLC: $(if ($dev) { $dev } else { 'default capture device' })" } catch { "VLC didn't start: $($_.Exception.Message)" }
}
$script:VlcAt = $null; $script:VlcRetried = $false

# ---- the remote window ("DIRECTV blue", laid out like the iRCommand2 remote) ----
$rgb = { param($h) [System.Drawing.ColorTranslator]::FromHtml($h) }
$f = New-Object System.Windows.Forms.Form
$f.Text = "Box Remote - $SiteName ($BoxLabel)"
$f.ClientSize = New-Object System.Drawing.Size(400, 330); $f.FormBorderStyle = 'FixedSingle'; $f.MaximizeBox = $false
$f.BackColor = & $rgb '#0b2e59'; $f.StartPosition = 'Manual'; $f.TopMost = $true; $f.KeyPreview = $true
$wa = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea; $f.Left = $wa.Right - $f.Width - 10; $f.Top = $wa.Top + 40

$queue = New-Object System.Collections.Queue
$st = @{ NextAt = [datetime]::MinValue }
$status = New-Object System.Windows.Forms.Label; $status.Left = 10; $status.Top = 304; $status.Width = 300; $status.Height = 20; $status.AutoEllipsis = $true
$status.ForeColor = & $rgb '#cfe3ff'; $status.Text = "Ready - $BoxLabel through $(if ("$IrSender" -eq 'itach') { "iTach $ItachIp jack $ItachPort" } else { 'the USB IR unit' })"
$say = { param($t, $ok) $status.Text = $t; $status.ForeColor = if ($ok) { & $rgb '#9cf0b0' } else { & $rgb '#ffb3b3' } }

$mk = { param($key, $text, $x, $y, $w, $h, $back, $fore = '#ffffff', $size = 10, $bold = $false)
    $b = New-Object System.Windows.Forms.Button; $b.Text = $text; $b.Tag = $key; $b.Left = $x; $b.Top = $y; $b.Width = $w; $b.Height = $h
    $b.FlatStyle = 'Flat'; $b.FlatAppearance.BorderColor = & $rgb '#0a2548'; $b.BackColor = & $rgb $back; $b.ForeColor = & $rgb $fore
    $b.Font = New-Object System.Drawing.Font('Segoe UI', $size, $(if ($bold) { [System.Drawing.FontStyle]::Bold } else { [System.Drawing.FontStyle]::Regular }))
    $b.Add_Click({
        if ($this.Tag -eq 'AdminMenu') { foreach ($k in 'Admin', '7', '5', '3', '0', '9') { $queue.Enqueue("slow:$k") } }
        elseif ($this.Tag) { $queue.Enqueue("$($this.Tag)") }
    })
    $f.Controls.Add($b); $b }
$panels = New-Object System.Collections.ArrayList
$box = { param($x, $y, $w, $h, $title)
    $p = New-Object System.Windows.Forms.Panel; $p.Left = $x; $p.Top = $y; $p.Width = $w; $p.Height = $h; $p.BackColor = & $rgb '#06203f'
    $f.Controls.Add($p); [void]$panels.Add($p)
    if ($title) { $l = New-Object System.Windows.Forms.Label; $l.Text = $title; $l.ForeColor = & $rgb '#9cc8ff'; $l.Left = $x; $l.Top = $y - 17; $l.Width = $w; $l.TextAlign = 'MiddleCenter'
                  $l.Font = New-Object System.Drawing.Font('Segoe UI', 8.5, [System.Drawing.FontStyle]::Bold); $f.Controls.Add($l) } }
$kB = '#1f5fa8'; $mB = '#173f73'; $mF = '#cfe3ff'
$up = [string][char]0x25B2; $dn = [string][char]0x25BC; $lf = [string][char]0x25C0; $rt = [string][char]0x25B6

# top: Power (White box, DCI401) or Admin menu (AEP), plus VLC and On top
if ($Codes.Contains('Power')) { $null = & $mk 'Power' 'Power' 150 12 100 34 '#d93a3a' '#ffffff' 10 $true }
else { $null = & $mk 'AdminMenu' 'Admin menu' 150 12 100 34 '#ff9f1a' '#000000' 10 $true }
$vlcB = & $mk '' 'VLC' 10 12 60 30 '#2a3f5f' '#ffffff' 9
$vlcB.Add_Click({ $r = Start-CaptureVlc; & $say $r ($r -like 'VLC:*') })
$onTop = New-Object System.Windows.Forms.CheckBox; $onTop.Text = 'On top'; $onTop.Checked = $true; $onTop.ForeColor = & $rgb '#cfe3ff'; $onTop.Left = 318; $onTop.Top = 18; $onTop.AutoSize = $true
$onTop.Add_CheckedChanged({ $f.TopMost = $onTop.Checked }); $f.Controls.Add($onTop)

# left: number pad
& $box 10 74 136 182 'Channel'
$n = 0
foreach ($d in '1', '2', '3', '4', '5', '6', '7', '8', '9') { $null = & $mk $d $d (16 + ($n % 3) * 43) (80 + [Math]::Floor($n / 3) * 43) 40 40 '#2a3f5f' '#ffffff' 12 $true; $n++ }
$null = & $mk '0' '0' 59 209 40 40 '#2a3f5f' '#ffffff' 12 $true
# middle: Guide/arrows/OK/Info, Home/Back
& $box 154 74 160 182 ''
$null = & $mk 'Guide' 'Guide' 160 80 48 52 $mB $mF 9; $null = & $mk 'Up' $up 210 80 48 52 $kB; $null = & $mk 'Info' 'Info' 260 80 48 52 $mB $mF 9
$null = & $mk 'Left' $lf 160 139 48 52 $kB; $null = & $mk 'OK' 'OK' 210 139 48 52 '#4fa3ff' '#ffffff' 11 $true; $null = & $mk 'Right' $rt 260 139 48 52 $kB
$null = & $mk 'Menu' 'Home' 160 198 48 52 $mB $mF 9; $null = & $mk 'Down' $dn 210 198 48 52 $kB; $null = & $mk 'Exit' 'Back' 260 198 48 52 $mB $mF 9
# right: channel up / down
& $box 322 74 68 182 'Channel'
$null = & $mk 'CH+' $up 330 82 52 80 '#2a7de1' '#ffffff' 14 $true; $null = & $mk 'CH-' $dn 330 170 52 80 '#2a7de1' '#ffffff' 14 $true

# bottom: go to a channel number
$gl = New-Object System.Windows.Forms.Label; $gl.Text = 'Go to channel:'; $gl.ForeColor = & $rgb '#cfe3ff'; $gl.Left = 10; $gl.Top = 272; $gl.AutoSize = $true; $f.Controls.Add($gl)
$gt = New-Object System.Windows.Forms.TextBox; $gt.Left = 104; $gt.Top = 268; $gt.Width = 80; $f.Controls.Add($gt)
$gb = & $mk '' 'Go' 190 266 50 26 '#4fa3ff' '#ffffff' 9 $true
$goTo = { $num = ("$($gt.Text)" -split '-')[0] -replace '\D', ''; if ($num) { foreach ($ch in $num.ToCharArray()) { $queue.Enqueue("$ch") }; $gt.SelectAll() } }
$gb.Add_Click($goTo)
$gt.Add_KeyDown({ param($s, $e) if ($e.KeyCode -eq 'Enter') { & $goTo; $e.SuppressKeyPress = $true } })
$f.Controls.Add($status)
# version, bottom right (the title bar is too narrow to show it)
$verL = New-Object System.Windows.Forms.Label; $verL.Left = 300; $verL.Top = 304; $verL.Width = 92; $verL.Height = 20
$verL.TextAlign = 'TopRight'; $verL.ForeColor = & $rgb '#8fa8c8'; $verL.Text = "v$BoxRemoteVersion"
$f.Controls.Add($verL)
# the dark background boxes go behind everything, once all the buttons are on the window
foreach ($p in $panels) { $p.SendToBack() }

# keyboard: arrows, Enter = OK, digits, PageUp/PageDown = channel, Esc/Backspace = Back, G = Guide
$f.Add_KeyDown({ param($s, $e)
    if ($gt.Focused) { return }
    $k = switch ($e.KeyCode) { 'Up' { 'Up' } 'Down' { 'Down' } 'Left' { 'Left' } 'Right' { 'Right' } 'Return' { 'OK' } 'PageUp' { 'CH+' } 'PageDown' { 'CH-' }
        'Escape' { 'Exit' } 'Back' { 'Exit' } 'G' { 'Guide' } 'I' { 'Info' } 'H' { 'Menu' } default { $null } }
    if (-not $k -and "$($e.KeyCode)" -match '^(D|NumPad)(\d)$') { $k = $Matches[2] }
    if ($k) { $queue.Enqueue($k); $e.Handled = $true; $e.SuppressKeyPress = $true }
})

# send one key at a time (Admin menu code: slower)
$timer = New-Object System.Windows.Forms.Timer; $timer.Interval = 300
$timer.Add_Tick({
    if (-not $queue.Count -or (Get-Date) -lt $st.NextAt) { return }
    $k = "$($queue.Dequeue())"
    if ($k -like 'slow:*') { $k = $k.Substring(5); $st.NextAt = (Get-Date).AddMilliseconds(800) }
    if (-not $Codes.Contains($k)) { $queue.Clear(); & $say "$BoxLabel has no '$k' button" $false; return }
    $r = Send-BoxKey $Codes[$k]
    if ($r -eq 'OK') { & $say "$($BoxLabel): $k" $true } else { $queue.Clear(); & $say "$($BoxLabel): $r" $false }
})
$timer.Start()
$updTimer = New-Object System.Windows.Forms.Timer; $updTimer.Interval = 6 * 3600 * 1000
$updTimer.Add_Tick({ if (-not $script:UpdHandle -or $script:UpdHandle.IsCompleted) { Start-BoxUpdateCheck } })
$updTimer.Start()

$f.Add_Shown({
    if ("$IrSender" -ne 'itach' -and -not (Test-Elevated)) { & $say 'Needs admin rights for the USB IR unit - run "1. Set up Box Remote.bat"' $false }
    if ("$OpenVlc" -ne 'off') { $r = Start-CaptureVlc; if ($r -notlike 'VLC:*') { & $say $r $false } }
    $f.Activate()
    $warm.Start()
})
# a few seconds after opening: if VLC quit on its own right away (capture card still busy), try once more;
# then get the IR sender ready so the first button press is quick; the update check waits a bit longer
$script:WarmTicks = 0
$warm = New-Object System.Windows.Forms.Timer; $warm.Interval = 1000
$warm.Add_Tick({
    $script:WarmTicks++
    if ($script:WarmTicks -eq 2 -and "$IrSender" -ne 'itach') { try { Add-MceIr } catch {} }
    if ($script:WarmTicks -eq 8 -and "$OpenVlc" -ne 'off' -and -not $script:VlcRetried -and $script:VlcProc) {
        $gone = $true; try { $gone = $script:VlcProc.HasExited } catch {}
        if ($gone) { $script:VlcRetried = $true; & $say 'VLC closed right away - opening it again' $false; $r = Start-CaptureVlc; & $say $r ($r -like 'VLC:*') }
    }
    if ($script:WarmTicks -ge 20) { $warm.Stop(); Start-BoxUpdateCheck }
})
$f.Add_FormClosing({ $timer.Stop(); $updTimer.Stop(); $warm.Stop(); try { if ($script:VlcProc -and -not $script:VlcProc.HasExited) { $script:VlcProc.Kill() } } catch {} })
[void]$f.ShowDialog()
$f.Dispose()
try { $mutex.ReleaseMutex() } catch {}
# ---- END OF BOX REMOTE ----
