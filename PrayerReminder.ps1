<#
  Muslim Prayer Reminder - pengingat sholat 5 waktu di system tray Windows.

  - Berjalan di background (ikon di system tray / pojok kanan bawah).
  - Menghitung jadwal sholat secara offline (metode astronomis, default Kemenag RI:
    Subuh 20 derajat, Isya 18 derajat, Ashar Syafi'i, ihtiyat 2 menit).
  - Lokasi otomatis: Windows Location -> perkiraan lokasi dari IP -> cache terakhir.
  - Notifikasi 15 & 5 menit sebelum waktu sholat, dan saat masuk waktu sholat.

  Mode uji (tanpa UI):
    powershell -ExecutionPolicy Bypass -File PrayerReminder.ps1 -PrintTimes
    powershell -ExecutionPolicy Bypass -File PrayerReminder.ps1 -PrintTimes -Lat -6.2088 -Lon 106.8456 -Date 2026-11-24
#>
param(
    [switch]$PrintTimes,
    [Nullable[double]]$Lat,
    [Nullable[double]]$Lon,
    [string]$Date,
    [switch]$Quiet,                 # instance kedua keluar diam-diam (dipakai Task Scheduler)
    [double]$ClockOffsetMinutes = 0 # hanya untuk pengujian: geser jam aplikasi
)

$ErrorActionPreference = 'Stop'
$AppName    = 'Muslim Prayer Reminder'
$AppDir     = Split-Path -Parent $MyInvocation.MyCommand.Path
$ConfigPath = Join-Path $AppDir 'config.json'
$CachePath  = Join-Path $AppDir 'location-cache.json'
$LogPath    = Join-Path $AppDir 'reminder.log'
$MessagesPath = Join-Path $AppDir 'pesan-setelah-adzan.txt'

# ---------------------------------------------------------------- utilities
function Write-Log([string]$Message) {
    try { Add-Content -Path $LogPath -Value ('{0:yyyy-MM-dd HH:mm:ss}  {1}' -f (Get-Date), $Message) } catch {}
}
function Get-Now { (Get-Date).AddMinutes($ClockOffsetMinutes) }

$DefaultConfig = [ordered]@{
    autoDetectLocation    = $true    # false = selalu pakai latitude/longitude di bawah
    latitude              = $null
    longitude             = $null
    locationName          = ''
    fajrAngle             = 20.0     # Kemenag RI: 20
    ishaAngle             = 18.0     # Kemenag RI: 18
    asrFactor             = 1        # 1 = Syafi'i/Maliki/Hanbali, 2 = Hanafi
    ihtiyatMinutes        = 2        # kehati-hatian (Kemenag: 2 menit)
    reminderMinutes       = @(15, 5)
    afterAdhanMinutes     = @(60)    # pengingat setelah adzan (hanya jika laptop menyala & tidak terkunci)
    notifyPrayers        = @('Subuh', 'Dzuhur', 'Ashar', 'Maghrib', 'Isya')
    showPopupAtPrayerTime = $true    # jendela kecil "Waktu X telah tiba"
    playSound             = $true
    adhanSoundFile        = ''       # path file .wav (opsional) diputar saat masuk waktu
}

function Get-Config {
    $cfg = [pscustomobject]$DefaultConfig
    if (Test-Path $ConfigPath) {
        try {
            $json = Get-Content -Path $ConfigPath -Raw | ConvertFrom-Json
            foreach ($p in $json.PSObject.Properties) {
                $cfg | Add-Member -NotePropertyName $p.Name -NotePropertyValue $p.Value -Force
            }
        } catch { Write-Log "Config tidak valid, pakai default: $_" }
        # Tambahkan kunci baru (versi lebih baru) ke config.json milik user
        $missing = $DefaultConfig.Keys | Where-Object { $json -and -not $json.PSObject.Properties[$_] }
        if ($missing) { try { $cfg | ConvertTo-Json | Set-Content -Path $ConfigPath -Encoding UTF8 } catch {} }
    } else {
        $cfg | ConvertTo-Json | Set-Content -Path $ConfigPath -Encoding UTF8
    }
    return $cfg
}

# ---------------------------------------------------------------- astronomy
# Diadaptasi dari algoritma PrayTimes.org (Hamid Zarrabi-Zadeh).
$D2R = [Math]::PI / 180
function DSin([double]$d)   { [Math]::Sin($d * $D2R) }
function DCos([double]$d)   { [Math]::Cos($d * $D2R) }
function DTan([double]$d)   { [Math]::Tan($d * $D2R) }
function DAsin([double]$x)  { [Math]::Asin($x) / $D2R }
function DAcos([double]$x)  { [Math]::Acos($x) / $D2R }
function DAcot([double]$x)  { [Math]::Atan(1 / $x) / $D2R }
function DAtan2([double]$y, [double]$x) { [Math]::Atan2($y, $x) / $D2R }
function Fix-Angle([double]$a) { $a - 360 * [Math]::Floor($a / 360) }
function Fix-Hour([double]$a)  { $a - 24 * [Math]::Floor($a / 24) }

function Get-JulianDate([int]$y, [int]$m, [int]$d) {
    if ($m -le 2) { $y -= 1; $m += 12 }
    $A = [Math]::Floor($y / 100)
    $B = 2 - $A + [Math]::Floor($A / 4)
    [Math]::Floor(365.25 * ($y + 4716)) + [Math]::Floor(30.6001 * ($m + 1)) + $d + $B - 1524.5
}

function Get-SunPosition([double]$jd) {
    $D = $jd - 2451545.0
    $g = Fix-Angle (357.529 + 0.98560028 * $D)
    $q = Fix-Angle (280.459 + 0.98564736 * $D)
    $L = Fix-Angle ($q + 1.915 * (DSin $g) + 0.020 * (DSin (2 * $g)))
    $e = 23.439 - 0.00000036 * $D
    $RA = (DAtan2 ((DCos $e) * (DSin $L)) (DCos $L)) / 15
    @{ Eqt = $q / 15 - (Fix-Hour $RA); Decl = DAsin ((DSin $e) * (DSin $L)) }
}

function Get-MidDay([double]$jd, [double]$t) {
    Fix-Hour (12 - (Get-SunPosition ($jd + $t)).Eqt)
}

function Get-SunAngleTime([double]$jd, [double]$lat, [double]$angle, [double]$t, [bool]$ccw) {
    $decl = (Get-SunPosition ($jd + $t)).Decl
    $noon = Get-MidDay $jd $t
    $x = (-(DSin $angle) - (DSin $decl) * (DSin $lat)) / ((DCos $decl) * (DCos $lat))
    if ([Math]::Abs($x) -gt 1) { return [double]::NaN }
    $dt = (DAcos $x) / 15
    if ($ccw) { $noon - $dt } else { $noon + $dt }
}

function Get-AsrTime([double]$jd, [double]$lat, [double]$factor, [double]$t) {
    $decl = (Get-SunPosition ($jd + $t)).Decl
    $angle = -(DAcot ($factor + (DTan ([Math]::Abs($lat - $decl)))))
    Get-SunAngleTime $jd $lat $angle $t $false
}

function ConvertTo-Clock([datetime]$Day, [double]$Hours, [int]$OffsetMin, [switch]$RoundDown) {
    if ([double]::IsNaN($Hours)) { return $null }
    $min = $Hours * 60 + $OffsetMin
    $min = if ($RoundDown) { [Math]::Floor($min) } else { [Math]::Ceiling($min) }
    $Day.Date.AddMinutes($min)
}

function Get-PrayerSchedule([datetime]$Day, [double]$Latitude, [double]$Longitude, $Cfg) {
    [TimeZoneInfo]::ClearCachedData()
    $tz  = [TimeZoneInfo]::Local.GetUtcOffset($Day.Date.AddHours(12)).TotalHours
    $jd  = (Get-JulianDate $Day.Year $Day.Month $Day.Day) - $Longitude / (15 * 24)
    $adj = $tz - $Longitude / 15
    $iht = [int]$Cfg.ihtiyatMinutes

    $fajr    = (Get-SunAngleTime $jd $Latitude ([double]$Cfg.fajrAngle) (5 / 24) $true) + $adj
    $sunrise = (Get-SunAngleTime $jd $Latitude 0.833 (6 / 24) $true) + $adj
    $dhuhr   = (Get-MidDay $jd (12 / 24)) + $adj
    $asr     = (Get-AsrTime $jd $Latitude ([double]$Cfg.asrFactor) (13 / 24)) + $adj
    $sunset  = (Get-SunAngleTime $jd $Latitude 0.833 (18 / 24) $false) + $adj
    $isha    = (Get-SunAngleTime $jd $Latitude ([double]$Cfg.ishaAngle) (18 / 24) $false) + $adj

    $subuh = ConvertTo-Clock $Day $fajr $iht
    $dzuhurName = if ($Day.DayOfWeek -eq 'Friday') { 'Jumat' } else { 'Dzuhur' }
    $notify = @($Cfg.notifyPrayers)

    $rows = @(
        @('Imsak',   'Imsak',     $(if ($subuh) { $subuh.AddMinutes(-10) } else { $null })),
        @('Subuh',   'Subuh',     $subuh),
        @('Terbit',  'Terbit',    (ConvertTo-Clock $Day $sunrise (-$iht) -RoundDown)),
        @('Dzuhur',  $dzuhurName, (ConvertTo-Clock $Day $dhuhr $iht)),
        @('Ashar',   'Ashar',     (ConvertTo-Clock $Day $asr $iht)),
        @('Maghrib', 'Maghrib',   (ConvertTo-Clock $Day $sunset $iht)),
        @('Isya',    'Isya',      (ConvertTo-Clock $Day $isha $iht))
    )
    foreach ($r in $rows) {
        if ($null -eq $r[2]) { continue }
        [pscustomobject]@{ Key = $r[0]; Name = $r[1]; Time = $r[2]; Notify = ($notify -contains $r[0]) }
    }
}

# ---------------------------------------------------------------- location
function Get-WindowsLocation([int]$TimeoutSec = 12) {
    try {
        Add-Type -AssemblyName System.Device
        $w = New-Object System.Device.Location.GeoCoordinateWatcher([System.Device.Location.GeoPositionAccuracy]::Default)
        $null = $w.TryStart($true, [TimeSpan]::FromSeconds(2))
        $sw = [Diagnostics.Stopwatch]::StartNew()
        while ($sw.Elapsed.TotalSeconds -lt $TimeoutSec) {
            if ($w.Permission -eq 'Denied' -or $w.Status -eq 'Disabled') { break }
            if (-not $w.Position.Location.IsUnknown) { break }
            try { [System.Windows.Forms.Application]::DoEvents() } catch {}
            Start-Sleep -Milliseconds 250
        }
        $loc = $w.Position.Location
        $status = "$($w.Status)/$($w.Permission)"
        $w.Stop(); $w.Dispose()
        if (-not $loc.IsUnknown) {
            return @{ Lat = $loc.Latitude; Lon = $loc.Longitude; Name = ''; Source = 'Windows Location' }
        }
        Write-Log "Windows Location tidak tersedia ($status)"
    } catch { Write-Log "Windows Location error: $_" }
    return $null
}

function Get-IpLocation {
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $r = Invoke-RestMethod -Uri 'https://ipwho.is/' -TimeoutSec 8
        if ($r.success) {
            return @{ Lat = [double]$r.latitude; Lon = [double]$r.longitude; Name = "$($r.city), $($r.country)"; Source = 'IP' }
        }
    } catch { Write-Log "IP location error: $_" }
    return $null
}

function Resolve-UserLocation($Cfg) {
    if (-not $Cfg.autoDetectLocation -and $null -ne $Cfg.latitude -and $null -ne $Cfg.longitude) {
        return @{ Lat = [double]$Cfg.latitude; Lon = [double]$Cfg.longitude; Name = $Cfg.locationName; Source = 'Manual (config)' }
    }
    $loc = Get-WindowsLocation
    $ip  = Get-IpLocation
    if ($loc -and $ip) {
        # Pakai nama kota dari IP hanya bila koordinatnya berdekatan (< ~50 km)
        if ([Math]::Abs($loc.Lat - $ip.Lat) -lt 0.5 -and [Math]::Abs($loc.Lon - $ip.Lon) -lt 0.5) { $loc.Name = $ip.Name }
    }
    if (-not $loc) { $loc = $ip }
    if ($loc) {
        try { $loc | ConvertTo-Json | Set-Content -Path $CachePath -Encoding UTF8 } catch {}
        return $loc
    }
    if ($null -ne $Cfg.latitude -and $null -ne $Cfg.longitude) {
        return @{ Lat = [double]$Cfg.latitude; Lon = [double]$Cfg.longitude; Name = $Cfg.locationName; Source = 'Manual (config)' }
    }
    if (Test-Path $CachePath) {
        try {
            $c = Get-Content $CachePath -Raw | ConvertFrom-Json
            return @{ Lat = [double]$c.Lat; Lon = [double]$c.Lon; Name = $c.Name; Source = 'Cache terakhir' }
        } catch {}
    }
    return @{ Lat = -6.2088; Lon = 106.8456; Name = 'Jakarta (default)'; Source = 'Default' }
}

function Format-Location($Loc) {
    $coord = '{0:N4}, {1:N4}' -f $Loc.Lat, $Loc.Lon
    if ($Loc.Name) { "$($Loc.Name) ($coord)" } else { $coord }
}

# ---------------------------------------------------------------- CLI test mode
if ($PrintTimes) {
    $cfg = Get-Config
    $day = if ($Date) { [datetime]::Parse($Date) } else { Get-Date }
    if ($null -ne $Lat -and $null -ne $Lon) { $loc = @{ Lat = $Lat; Lon = $Lon; Name = ''; Source = 'Parameter' } }
    else { $loc = Resolve-UserLocation $cfg }
    "Lokasi : $(Format-Location $loc)  [$($loc.Source)]"
    "Tanggal: {0:dddd, dd MMM yyyy}" -f $day
    Get-PrayerSchedule $day $loc.Lat $loc.Lon $cfg |
        Format-Table Name, @{ n = 'Waktu'; e = { $_.Time.ToString('HH:mm') } }, Notify -AutoSize | Out-String
    return
}

# ================================================================ tray app
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

# Satu instance saja
$createdNew = $false
$script:Mutex = New-Object System.Threading.Mutex($true, 'Local\MuslimPrayerReminder', [ref]$createdNew)
if (-not $createdNew) {
    if ($Quiet) { return }
    [System.Windows.Forms.MessageBox]::Show("$AppName sudah berjalan (lihat ikon di system tray).", $AppName) | Out-Null
    return
}

# Sembunyikan jendela console bila ada
try {
    Add-Type -Name ConsoleWin -Namespace PrayerReminder -MemberDefinition @'
[DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow();
[DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
'@
    $h = [PrayerReminder.ConsoleWin]::GetConsoleWindow()
    if ($h -ne [IntPtr]::Zero) { [void][PrayerReminder.ConsoleWin]::ShowWindow($h, 0) }
} catch {}

# Deteksi layar terkunci (input desktop bukan "Default" = layar lock / UAC / login)
try {
    Add-Type -Name Session -Namespace PrayerReminder -MemberDefinition @'
[DllImport("user32.dll", SetLastError = true)] static extern IntPtr OpenInputDesktop(uint dwFlags, bool fInherit, uint dwDesiredAccess);
[DllImport("user32.dll")] static extern bool CloseDesktop(IntPtr hDesktop);
[DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern bool GetUserObjectInformation(IntPtr hObj, int nIndex, System.Text.StringBuilder pvInfo, int nLength, out int lpnLengthNeeded);
public static bool IsLocked() {
    IntPtr d = OpenInputDesktop(0, false, 0x0100);
    if (d == IntPtr.Zero) return true;
    var sb = new System.Text.StringBuilder(256);
    int needed;
    bool ok = GetUserObjectInformation(d, 2, sb, sb.Capacity * 2, out needed);
    CloseDesktop(d);
    return ok && !sb.ToString().Equals("Default", StringComparison.OrdinalIgnoreCase);
}
'@
} catch { Write-Log "Lock detection tidak tersedia: $_" }

function Test-SessionLocked {
    try { return [PrayerReminder.Session]::IsLocked() } catch { return $false }
}

$DefaultAfterAdhanMessages = @(
    '# Pesan pengingat setelah adzan. Satu pesan per baris; dipilih acak.',
    '# Baris yang diawali # diabaikan. {sholat} akan diganti nama sholat (mis. Dzuhur).',
    '1 jam sudah berlalu semenjak adzan berkumandang, Sholatlah segera sebelum di sholatkan',
    '1 jam sudah berlalu semenjak adzan berkumandang, Sholatlah, rezeki bukan datang karena kamu bekerja, melainkan karena Allah yang memberinya'
)

function Get-AfterAdhanMessage([string]$PrayerName) {
    if (-not (Test-Path $MessagesPath)) {
        $DefaultAfterAdhanMessages | Set-Content -Path $MessagesPath -Encoding UTF8
    }
    $msgs = @(Get-Content -Path $MessagesPath -Encoding UTF8 |
        ForEach-Object { $_.Trim() } | Where-Object { $_ -and -not $_.StartsWith('#') })
    if ($msgs.Count -eq 0) { $msgs = @('Sudahkah kamu sholat {sholat}?') }
    # Acak, tapi hindari pesan yang sama dua kali berturut-turut
    $pool = if ($msgs.Count -gt 1) { @($msgs | Where-Object { $_ -ne $script:LastMessage }) } else { $msgs }
    $msg = $pool | Get-Random
    $script:LastMessage = $msg
    return $msg.Replace('{sholat}', $PrayerName)
}

[System.Windows.Forms.Application]::EnableVisualStyles()

function New-TrayIcon {
    $bmp = New-Object System.Drawing.Bitmap 32, 32
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = 'AntiAlias'
    $g.Clear([System.Drawing.Color]::Transparent)
    $green = [System.Drawing.Color]::FromArgb(255, 16, 122, 87)
    $g.FillEllipse((New-Object System.Drawing.SolidBrush $green), 0, 0, 31, 31)
    $g.FillEllipse([System.Drawing.Brushes]::White, 5, 5, 21, 21)          # bulan
    $g.FillEllipse((New-Object System.Drawing.SolidBrush $green), 10, 3, 19, 19) # potong -> sabit
    $g.FillEllipse([System.Drawing.Brushes]::Gold, 21, 19, 5, 5)            # bintang kecil
    $g.Dispose()
    [System.Drawing.Icon]::FromHandle($bmp.GetHicon())
}

$script:Cfg = Get-Config
$script:Loc = $null
$script:Schedule = @()
$script:Events = @()
$script:ScheduleDate = [datetime]::MinValue

function Update-Schedule([switch]$RefreshLocation) {
    $today = (Get-Now).Date
    if ($RefreshLocation -or -not $script:Loc) {
        $script:Loc = Resolve-UserLocation $script:Cfg
        Write-Log "Lokasi: $(Format-Location $script:Loc) [$($script:Loc.Source)]"
    }
    $script:Schedule = @(Get-PrayerSchedule $today $script:Loc.Lat $script:Loc.Lon $script:Cfg)
    $script:ScheduleDate = $today
    $events = New-Object System.Collections.ArrayList
    foreach ($p in ($script:Schedule | Where-Object Notify)) {
        foreach ($m in @($script:Cfg.reminderMinutes)) {
            [void]$events.Add([pscustomobject]@{ Time = $p.Time.AddMinutes(-[int]$m); Prayer = $p; Minutes = [int]$m; Fired = $false })
        }
        [void]$events.Add([pscustomobject]@{ Time = $p.Time; Prayer = $p; Minutes = 0; Fired = $false })
        foreach ($m in @($script:Cfg.afterAdhanMinutes)) {
            if ([int]$m -le 0) { continue }
            # Minutes negatif = pengingat SETELAH adzan
            [void]$events.Add([pscustomobject]@{ Time = $p.Time.AddMinutes([int]$m); Prayer = $p; Minutes = -[int]$m; Fired = $false })
        }
    }
    # Event yang sudah lewat > 3 menit saat jadwal dibuat tidak perlu diproses lagi
    $now = Get-Now
    foreach ($ev in $events) {
        if (($now - $ev.Time).TotalMinutes -gt 3) { $ev.Fired = $true }
    }
    $script:Events = $events
    Write-Log ('Jadwal {0:yyyy-MM-dd}: {1}' -f $today, (($script:Schedule | ForEach-Object { "$($_.Name) $($_.Time.ToString('HH:mm'))" }) -join ', '))
}

function Get-NextPrayer {
    $now = Get-Now
    $next = $script:Schedule | Where-Object { $_.Notify -and $_.Time -gt $now } | Select-Object -First 1
    if (-not $next) {
        $next = Get-PrayerSchedule $now.Date.AddDays(1) $script:Loc.Lat $script:Loc.Lon $script:Cfg |
            Where-Object Notify | Select-Object -First 1
    }
    return $next
}

function Format-Remaining([timespan]$ts) {
    if ($ts.TotalHours -ge 1) { '{0}j {1}m' -f [int][Math]::Floor($ts.TotalHours), $ts.Minutes } else { '{0}m' -f [int][Math]::Ceiling($ts.TotalMinutes) }
}

function Update-Tooltip {
    $next = Get-NextPrayer
    if ($next) {
        $text = 'Berikutnya: {0} {1:HH:mm} ({2} lagi)' -f $next.Name, $next.Time, (Format-Remaining ($next.Time - (Get-Now)))
    } else { $text = $AppName }
    if ($text.Length -gt 63) { $text = $text.Substring(0, 63) }
    $script:Tray.Text = $text
}

function Play-Alert([bool]$IsAdhan) {
    if (-not $script:Cfg.playSound) { return }
    try {
        $file = [string]$script:Cfg.adhanSoundFile
        if ($IsAdhan -and $file -and (Test-Path $file)) {
            $script:Player = New-Object System.Media.SoundPlayer $file
            $script:Player.Play()
        } elseif ($IsAdhan) {
            [System.Media.SystemSounds]::Exclamation.Play()
        }
    } catch { Write-Log "Sound error: $_" }
}

function Show-PrayerPopup([string]$Title, [string]$Body) {
    $f = New-Object System.Windows.Forms.Form
    $f.Text = $AppName
    $f.TopMost = $true
    $f.FormBorderStyle = 'FixedToolWindow'
    $f.StartPosition = 'Manual'
    $f.ClientSize = New-Object System.Drawing.Size 380, 190
    $f.BackColor = [System.Drawing.Color]::FromArgb(255, 16, 122, 87)
    $wa = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    $f.Location = New-Object System.Drawing.Point ($wa.Right - $f.Width - 16), ($wa.Bottom - $f.Height - 16)

    $l1 = New-Object System.Windows.Forms.Label
    $l1.Text = $Title; $l1.ForeColor = 'White'; $l1.AutoSize = $false
    $l1.Font = New-Object System.Drawing.Font('Segoe UI Semibold', 16)
    $l1.SetBounds(16, 14, 350, 36)
    $l2 = New-Object System.Windows.Forms.Label
    $l2.Text = $Body; $l2.ForeColor = 'White'; $l2.AutoSize = $false
    $l2.Font = New-Object System.Drawing.Font('Segoe UI', 10)
    $l2.SetBounds(16, 54, 350, 84)
    $b = New-Object System.Windows.Forms.Button
    $b.Text = 'Tutup'; $b.SetBounds(274, 146, 90, 30)
    $b.BackColor = 'White'; $b.FlatStyle = 'Flat'
    $b.Add_Click({ param($s, $e) $s.FindForm().Close() })
    $f.Controls.AddRange(@($l1, $l2, $b))
    $f.AcceptButton = $b
    $f.Show()
    $f.Activate()
}

function Invoke-Event($ev) {
    $p = $ev.Prayer
    if ($ev.Minutes -lt 0) {
        # Pengingat setelah adzan: hanya bila laptop menyala dan tidak terkunci
        if (Test-SessionLocked) {
            Write-Log ('Dilewati (layar terkunci): {0} menit setelah adzan {1}' -f (-$ev.Minutes), $p.Name)
            return
        }
        $title = 'Sudah sholat {0}?' -f $p.Name
        $body  = Get-AfterAdhanMessage $p.Name
        $tip   = if ($body.Length -gt 250) { $body.Substring(0, 250) } else { $body }
        $script:Tray.ShowBalloonTip(15000, $title, $tip, [System.Windows.Forms.ToolTipIcon]::Info)
        if ($script:Cfg.playSound) { try { [System.Media.SystemSounds]::Exclamation.Play() } catch {} }
        if ($script:Cfg.showPopupAtPrayerTime) { Show-PrayerPopup $title $body }
        Write-Log "Notifikasi: $title - $body"
        return
    }
    if ($ev.Minutes -gt 0) {
        $title = '{0} menit lagi masuk waktu {1}' -f $ev.Minutes, $p.Name
        $body  = 'Waktu {0} pukul {1:HH:mm}. Bersiaplah untuk sholat.' -f $p.Name, $p.Time
        $script:Tray.ShowBalloonTip(10000, $title, $body, [System.Windows.Forms.ToolTipIcon]::Info)
    } else {
        $title = 'Waktu {0} telah tiba' -f $p.Name
        $body  = 'Sudah masuk waktu {0} ({1:HH:mm}). Mari tunaikan sholat.' -f $p.Name, $p.Time
        $script:Tray.ShowBalloonTip(15000, $title, $body, [System.Windows.Forms.ToolTipIcon]::Info)
        Play-Alert $true
        if ($script:Cfg.showPopupAtPrayerTime) { Show-PrayerPopup $title $body }
    }
    Write-Log "Notifikasi: $title"
}

function Show-ScheduleDialog {
    $lines = @("Lokasi : $(Format-Location $script:Loc)", "Sumber : $($script:Loc.Source)", ('Tanggal: {0:dddd, dd MMMM yyyy}' -f $script:ScheduleDate), '')
    foreach ($p in $script:Schedule) { $lines += ('{0,-10}{1:HH:mm}' -f $p.Name, $p.Time) }
    $next = Get-NextPrayer
    if ($next) { $lines += ''; $lines += ('Berikutnya: {0} {1:HH:mm} ({2} lagi)' -f $next.Name, $next.Time, (Format-Remaining ($next.Time - (Get-Now)))) }
    [System.Windows.Forms.MessageBox]::Show(($lines -join "`r`n"), "$AppName - Jadwal Hari Ini") | Out-Null
}

function Build-Menu {
    $menu = $script:Menu
    $menu.Items.Clear()
    $hdr = $menu.Items.Add($AppName); $hdr.Enabled = $false
    $hdr.Font = New-Object System.Drawing.Font($hdr.Font, [System.Drawing.FontStyle]::Bold)
    $locItem = $menu.Items.Add("Lokasi: $(Format-Location $script:Loc)"); $locItem.Enabled = $false
    [void]$menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
    $next = Get-NextPrayer
    foreach ($p in $script:Schedule) {
        $label = '{0}   {1:HH:mm}' -f $p.Name, $p.Time
        if ($next -and $p.Time -eq $next.Time) { $label += '   <- berikutnya' }
        $it = $menu.Items.Add($label)
        $it.Enabled = ($next -and $p.Time -eq $next.Time)
        if (-not $p.Notify) { $it.ForeColor = [System.Drawing.Color]::Gray }
    }
    [void]$menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
    $menu.Items.Add('Lihat jadwal lengkap', $null, { Show-ScheduleDialog }) | Out-Null
    $menu.Items.Add('Tes notifikasi', $null, {
        $p = Get-NextPrayer
        Invoke-Event ([pscustomobject]@{ Prayer = $p; Minutes = 15 })
    }) | Out-Null
    $menu.Items.Add('Perbarui lokasi', $null, {
        $script:Tray.Text = 'Mendeteksi lokasi...'
        Update-Schedule -RefreshLocation; Update-Tooltip
        $script:Tray.ShowBalloonTip(5000, 'Lokasi diperbarui', "$(Format-Location $script:Loc) [$($script:Loc.Source)]", [System.Windows.Forms.ToolTipIcon]::Info)
    }) | Out-Null
    $menu.Items.Add('Buka pengaturan (config.json)', $null, { Start-Process notepad.exe -ArgumentList "`"$ConfigPath`"" }) | Out-Null
    $menu.Items.Add('Muat ulang pengaturan', $null, {
        $script:Cfg = Get-Config; Update-Schedule -RefreshLocation; Update-Tooltip
    }) | Out-Null
    [void]$menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
    $menu.Items.Add('Keluar', $null, {
        $script:Timer.Stop()
        $script:Tray.Visible = $false
        $script:Tray.Dispose()
        [System.Windows.Forms.Application]::Exit()
    }) | Out-Null
}

# --- setup tray
$script:Tray = New-Object System.Windows.Forms.NotifyIcon
$script:Tray.Icon = New-TrayIcon
$script:Tray.Text = 'Mendeteksi lokasi...'
$script:Tray.Visible = $true
$script:Menu = New-Object System.Windows.Forms.ContextMenuStrip
$script:Menu.Add_Opening({ try { Build-Menu } catch { Write-Log "Menu error: $_" } })
$script:Tray.ContextMenuStrip = $script:Menu
$script:Tray.Add_MouseDoubleClick({ Show-ScheduleDialog })

Write-Log 'Aplikasi dimulai'
Update-Schedule
Update-Tooltip
Build-Menu

$next = Get-NextPrayer
$script:Tray.ShowBalloonTip(6000, "$AppName aktif",
    ('Lokasi: {0}. Berikutnya: {1} {2:HH:mm}' -f (Format-Location $script:Loc), $next.Name, $next.Time),
    [System.Windows.Forms.ToolTipIcon]::Info)

# --- timer: cek tiap 15 detik
$script:Timer = New-Object System.Windows.Forms.Timer
$script:Timer.Interval = 15000
$script:InTick = $false
$script:Timer.Add_Tick({
    # Cegah tick ganda (deteksi lokasi memanggil DoEvents yang bisa memicu tick lagi)
    if ($script:InTick) { return }
    $script:InTick = $true
    try {
        $now = Get-Now
        if ($now.Date -ne $script:ScheduleDate) { Update-Schedule -RefreshLocation; $now = Get-Now }
        foreach ($ev in $script:Events) {
            if (-not $ev.Fired -and $now -ge $ev.Time) {
                $ev.Fired = $true
                # Abaikan event yang sudah lewat jauh (mis. laptop baru bangun dari sleep)
                if (($now - $ev.Time).TotalMinutes -le 3) { Invoke-Event $ev }
                else { Write-Log ('Terlewat (laptop sleep?): {0} menit sebelum {1} ({2:HH:mm})' -f $ev.Minutes, $ev.Prayer.Name, $ev.Time) }
            }
        }
        Update-Tooltip
    } catch { Write-Log "Timer error: $_" }
    finally { $script:InTick = $false }
})
$script:Timer.Start()

[System.Windows.Forms.Application]::Run()

$script:Mutex.ReleaseMutex()
Write-Log 'Aplikasi ditutup'
