# Saves one PostgreSQL database to a file outside the cluster, checks the file, and removes old ones.
# Exits with 1 if anything goes wrong. Results are added to <Destination>\backup.log.
#
# Usage:  powershell -ExecutionPolicy Bypass -File scripts\backup-db.ps1 -Database hera
#         -Destination  folder for the backups; use a synced folder to survive losing this PC
#         -Keep         how many backups to keep
#
# For the scheduled task, which tries every hour:
#         -SkipIfNewerThanHours  do nothing when there is already a backup this recent
#         -WarnAfterHours        show a message on screen (once a day) when a backup fails and the newest is older than this

param(
    [Parameter(Mandatory)][ValidatePattern('^[a-z][a-z0-9_]*$')][string]$Database,
    [string]$Destination = 'D:\backups\olympus',
    [ValidateRange(1, 1000)][int]$Keep = 30,
    [int]$SkipIfNewerThanHours = 0,
    [int]$WarnAfterHours = 0
)

$ErrorActionPreference = 'Stop'
$kube = '--context', 'kind-olympus', '-n', 'data'
$folder = [IO.Path]::Combine($Destination, $Database)   # Join-Path fails if the drive is missing
$file = [IO.Path]::Combine($folder, ('{0}-{1:yyyyMMdd-HHmmss}.dump' -f $Database, (Get-Date)))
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

function Get-Backups { Get-ChildItem $folder -Filter "$Database-*.dump" -ErrorAction SilentlyContinue | Sort-Object Name -Descending }
function Test-Recent([string]$Path, [int]$Hours) { (Test-Path $Path) -and (Get-Item $Path).LastWriteTime -gt (Get-Date).AddHours(-$Hours) }

$newest = Get-Backups | Select-Object -First 1
if ($newest -and (Test-Recent $newest.FullName $SkipIfNewerThanHours)) { Write-Host "Already backed up: $newest"; exit 0 }

try {
    New-Item -ItemType Directory -Force $folder | Out-Null
    Invoke-Kubectl ($kube + 'get', 'cluster', 'pg', '-o', 'jsonpath={.status.currentPrimary}') $listing
    $pod = (Get-Content $listing -Raw).Trim()

    Invoke-Kubectl ($kube + 'exec', $pod, '-c', 'postgres', '--', 'pg_dump', '-Fc', '-d', $Database) $partial
    Invoke-Kubectl ($kube + 'exec', '-i', $pod, '-c', 'postgres', '--', 'pg_restore', '--list') $listing $partial
    if (-not (Select-String -Path $listing -Pattern 'TABLE DATA' -Quiet)) { throw 'the backup contains no tables' }
    # The list is only the file's first part. Reading everything also finds a file that was cut short.
    Invoke-Kubectl ($kube + 'exec', '-i', $pod, '-c', 'postgres', '--', 'pg_restore', '-f', '/dev/null') $listing $partial
    Move-Item $partial $file

    Get-Backups | Select-Object -Skip $Keep | Remove-Item
    $result = "OK      $file ($((Get-Item $file).Length) bytes)"
    $code = 0
} catch {
    $result = "FAILED  ${Database}: $($_.Exception.Message)"
    $code = 1
} finally {
    Remove-Item $partial, $errors, $listing -ErrorAction SilentlyContinue
}
Write-Host $result
Add-Content -Path ([IO.Path]::Combine($Destination, 'backup.log')) -Value ('{0:yyyy-MM-dd HH:mm:ss}  {1}' -f (Get-Date), $result) -ErrorAction Continue

if ($code -ne 0 -and $WarnAfterHours -and -not ($newest -and (Test-Recent $newest.FullName $WarnAfterHours))) {
    $warned = Join-Path $env:TEMP "olympus-backup-$Database-warned"
    if (-not (Test-Recent $warned 20)) {
        Set-Content $warned (Get-Date)
        $last = if ($newest) { 'The last one is from {0:d MMMM}.' -f $newest.LastWriteTime } else { 'There is no backup yet.' }
        & msg $env:USERNAME /time:0 "The $Database database is not being backed up. $last Start Docker Desktop, or see $Destination\backup.log."
    }
}
exit $code
