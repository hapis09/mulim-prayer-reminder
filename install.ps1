# Memasang Muslim Prayer Reminder agar otomatis jalan (tanpa hak admin):
#  - Task Scheduler: jalan saat login, lalu dicek ulang tiap 30 menit
#    (kalau aplikasi mati/tertutup, otomatis hidup lagi; kalau sudah jalan, instance baru langsung keluar).
#  - conhost --headless dipakai agar tidak ada jendela console yang berkedip.
$AppDir   = Split-Path -Parent $MyInvocation.MyCommand.Path
$Script   = Join-Path $AppDir 'PrayerReminder.ps1'
$TaskName = 'Muslim Prayer Reminder'
$PsExe    = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
$PsArgs   = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$Script`" -Quiet"

# Hapus shortcut Startup lama (versi sebelumnya) agar tidak dobel
$OldLnk = Join-Path ([Environment]::GetFolderPath('Startup')) 'Muslim Prayer Reminder.lnk'
if (Test-Path $OldLnk) { Remove-Item $OldLnk -Force }

$action  = New-ScheduledTaskAction -Execute "$env:SystemRoot\System32\conhost.exe" -Argument "--headless `"$PsExe`" $PsArgs" -WorkingDirectory $AppDir
$logon   = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"
$repeat  = New-ScheduledTaskTrigger -Once -At (Get-Date).Date -RepetitionInterval (New-TimeSpan -Minutes 30)
$settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
    -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew -StartWhenAvailable
$principal = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" -LogonType Interactive -RunLevel Limited

Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger @($logon, $repeat) -Settings $settings `
    -Principal $principal -Description 'Pengingat sholat 5 waktu' -Force | Out-Null
Write-Host "Scheduled task '$TaskName' terpasang (saat login + cek tiap 30 menit)."

Start-ScheduledTask -TaskName $TaskName
Write-Host 'Aplikasi dijalankan. Lihat ikon bulan sabit di system tray.'
