# Schedules a daily backup of the hera database. Windows tries every hour and stops once that day's backup exists,
# so it works whenever Docker happens to be running. After two days without a backup, a message appears on screen.
# Run again to change the settings. Remove with:  Unregister-ScheduledTask olympus-backup-hera
#
# Usage:  powershell -ExecutionPolicy Bypass -File scripts\register-backup.ps1 [-Destination <folder>]

param([string]$Destination = 'D:\backups\olympus')

$ErrorActionPreference = 'Stop'
$script = Join-Path $PSScriptRoot 'backup-db.ps1'
# conhost --headless keeps a console window from flashing up every hour.
$action = New-ScheduledTaskAction -Execute 'conhost.exe' -Argument (
    "--headless powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$script`" -Database hera -Destination `"$Destination`" -SkipIfNewerThanHours 20 -WarnAfterHours 48")
$trigger = New-ScheduledTaskTrigger -Once -At (Get-Date).Date -RepetitionInterval (New-TimeSpan -Hours 1)
$settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 30)
Register-ScheduledTask -TaskName 'olympus-backup-hera' -Description 'Daily backup of the wedding app database' `
    -Action $action -Trigger $trigger -Settings $settings -Force | Out-Null
Write-Host "Scheduled: once a day, tried every hour, into $Destination\hera"
