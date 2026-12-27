# Restores a backup made by backup-db.ps1. The backup always goes into a new database first.
#
# Try a backup out, without touching the live data (creates <Database>_restore_test):
#   powershell -ExecutionPolicy Bypass -File scripts\restore-db.ps1 -Database hera -File <backup.dump>
#
# Replace the live data. The app stops meanwhile, and the old data stays as <Database>_before_<time>:
#   powershell -ExecutionPolicy Bypass -File scripts\restore-db.ps1 -Database hera -File <backup.dump> -Live -App hera-wedding-portal

param(
    [Parameter(Mandatory)][ValidatePattern('^[a-z][a-z0-9_]*$')][string]$Database,
    [Parameter(Mandatory)][string]$File,
    [switch]$Live,
    [string]$App
)

$ErrorActionPreference = 'Stop'
if (-not (Test-Path $File -PathType Leaf)) { Write-Host "No such file: $File" -ForegroundColor Red; exit 1 }
if ($Live -and -not $App) { Write-Host '-Live also needs -App, the Deployment to stop during the restore.' -ForegroundColor Red; exit 1 }
$File = (Resolve-Path $File).Path

$context = '--context', 'kind-olympus'
$new = if ($Live) { "${Database}_restore_new" } else { "${Database}_restore_test" }

function Invoke-Checked([string[]]$Arguments) {
    & kubectl @context @Arguments
    if ($LASTEXITCODE -ne 0) { throw "kubectl $($Arguments[0]) failed" }
}
$pod = Invoke-Checked @('-n', 'data', 'get', 'cluster', 'pg', '-o', 'jsonpath={.status.currentPrimary}')
function Invoke-Sql([string]$Sql) {
    Invoke-Checked @('-n', 'data', 'exec', $pod, '-c', 'postgres', '--', 'psql', '-qX', '-v', 'ON_ERROR_STOP=1', '-d', 'postgres', '-c', $Sql)
}

Invoke-Sql "drop database if exists $new"
Invoke-Sql "create database $new owner $Database"
$arguments = $context + '-n', 'data', 'exec', '-i', $pod, '-c', 'postgres', '--',
    'pg_restore', '--no-owner', "--role=$Database", '--exit-on-error', '--single-transaction', '-d', $new
$restore = Start-Process kubectl -ArgumentList $arguments -RedirectStandardInput $File -NoNewWindow -Wait -PassThru
if ($restore.ExitCode -ne 0) { Write-Host 'The restore failed. The live data was not touched.' -ForegroundColor Red; exit 1 }

if (-not $Live) { Write-Host "Restored into $new. The live data was not touched."; exit 0 }

$old = '{0}_before_{1:yyyyMMdd_HHmmss}' -f $Database, (Get-Date)
Invoke-Checked @('-n', 'apps', 'scale', "deploy/$App", '--replicas=0') | Out-Null
try {
    Invoke-Checked @('-n', 'apps', 'wait', '--for=delete', 'pod', '-l', "app=$App", '--timeout=60s') | Out-Null
    Invoke-Sql "select pg_terminate_backend(pid) from pg_stat_activity where datname in ('$Database', '$new')" | Out-Null
    Invoke-Sql "alter database $Database rename to $old"
    try { Invoke-Sql "alter database $new rename to $Database" }
    catch { Invoke-Sql "alter database $old rename to $Database"; throw }
} finally {
    Invoke-Checked @('-n', 'apps', 'scale', "deploy/$App", '--replicas=1') | Out-Null
}
Invoke-Checked @('-n', 'apps', 'rollout', 'status', "deploy/$App", '--timeout=120s')
Write-Host "Restored $Database. The previous data is kept in database $old."
