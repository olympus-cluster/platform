# Schedules a daily backup of the hera database at 21:00. If the PC is off then, it runs when the PC is next on.
# Run again to change the settings. Remove with:  Unregister-ScheduledTask olympus-backup-hera
#
# Usage:  powershell -ExecutionPolicy Bypass -File scripts\register-backup.ps1 [-Destination <folder>]

param([string]$Destination = 'D:\backups\olympus')

$ErrorActionPreference = 'Stop'
$script = Join-Path $PSScriptRoot 'backup-db.ps1'
$action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument (
    "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$script`" -Database hera -Destination `"$Destination`" -WaitMinutes 10")
$trigger = New-ScheduledTaskTrigger -Daily -At '21:00'
$settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 30)
Register-ScheduledTask -TaskName 'olympus-backup-hera' -Description 'Nightly backup of the wedding app database' `
    -Action $action -Trigger $trigger -Settings $settings -Force | Out-Null
Write-Host "Scheduled: daily at 21:00, into $Destination\hera"
