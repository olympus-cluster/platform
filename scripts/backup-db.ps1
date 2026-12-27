# Saves one PostgreSQL database to a file outside the cluster, checks the file, and removes old ones.
# Exits with 1 if anything goes wrong. Results are added to <Destination>\backup.log.
#
# Usage:  powershell -ExecutionPolicy Bypass -File scripts\backup-db.ps1 -Database hera
#         -Destination  folder for the backups; use a synced folder to survive losing this PC
#         -Keep         how many backups to keep
#         -WaitMinutes  how long to wait for the cluster to start (used by the scheduled task)

param(
    [Parameter(Mandatory)][ValidatePattern('^[a-z][a-z0-9_]*$')][string]$Database,
    [string]$Destination = 'D:\backups\olympus',
    [ValidateRange(1, 1000)][int]$Keep = 30,
    [int]$WaitMinutes = 0
)

$ErrorActionPreference = 'Stop'
$kube = '--context', 'kind-olympus', '-n', 'data'
$folder = Join-Path $Destination $Database
$file = Join-Path $folder ('{0}-{1:yyyyMMdd-HHmmss}.dump' -f $Database, (Get-Date))
$partial = "$file.partial"
$errors = [IO.Path]::GetTempFileName()
$listing = [IO.Path]::GetTempFileName()

# PowerShell 5.1's own ">" would turn the binary dump into text, so files are connected directly.
function Invoke-Kubectl([string[]]$Arguments, [string]$OutFile, [string]$InFile) {
    $options = @{ FilePath = 'kubectl'; ArgumentList = $Arguments; RedirectStandardOutput = $OutFile
        RedirectStandardError = $errors; NoNewWindow = $true; Wait = $true; PassThru = $true }
    if ($InFile) { $options.RedirectStandardInput = $InFile }
    if ((Start-Process @options).ExitCode -ne 0) { throw ((Get-Content $errors -Raw) -replace '\s+', ' ') }
}

New-Item -ItemType Directory -Force $folder | Out-Null
try {
    $giveUp = (Get-Date).AddMinutes($WaitMinutes)
    while ($true) {
        try { Invoke-Kubectl ($kube + 'wait', '--for=condition=Ready', 'cluster/pg', '--timeout=10s') $listing; break }
        catch { if ((Get-Date) -ge $giveUp) { throw }; Start-Sleep 15 }
    }
    Invoke-Kubectl ($kube + 'get', 'cluster', 'pg', '-o', 'jsonpath={.status.currentPrimary}') $listing
    $pod = (Get-Content $listing -Raw).Trim()

    Invoke-Kubectl ($kube + 'exec', $pod, '-c', 'postgres', '--', 'pg_dump', '-Fc', '-d', $Database) $partial
    Invoke-Kubectl ($kube + 'exec', '-i', $pod, '-c', 'postgres', '--', 'pg_restore', '--list') $listing $partial
    if (-not (Select-String -Path $listing -Pattern 'TABLE DATA' -Quiet)) { throw 'the backup contains no tables' }
    Move-Item $partial $file

    Get-ChildItem $folder -Filter "$Database-*.dump" | Sort-Object Name -Descending | Select-Object -Skip $Keep | Remove-Item
    $result = "OK      $file ($((Get-Item $file).Length) bytes)"
    $code = 0
} catch {
    $result = "FAILED  ${Database}: $($_.Exception.Message)"
    $code = 1
} finally {
    Remove-Item $partial, $errors, $listing -ErrorAction SilentlyContinue
}
Add-Content -Path (Join-Path $Destination 'backup.log') -Value ('{0:yyyy-MM-dd HH:mm:ss}  {1}' -f (Get-Date), $result)
Write-Host $result
exit $code
