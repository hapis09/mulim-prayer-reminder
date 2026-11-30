# Menghapus autostart dan menghentikan Muslim Prayer Reminder.
$TaskName = 'Muslim Prayer Reminder'
if (Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue) {
    Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false
    Write-Host "Scheduled task dihapus."
}
$Lnk = Join-Path ([Environment]::GetFolderPath('Startup')) 'Muslim Prayer Reminder.lnk'
if (Test-Path $Lnk) { Remove-Item $Lnk -Force; Write-Host "Shortcut startup dihapus." }

Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" |
    Where-Object CommandLine -like '*PrayerReminder.ps1*' |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force; Write-Host "Proses $($_.ProcessId) dihentikan." }
