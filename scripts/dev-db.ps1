<#
  Local PostgreSQL for Nimbu, kept inside the repo folder (.devdb, git-ignored) on port 5433,
  so it never touches a PostgreSQL you already run on 5432.

    .\scripts\dev-db.ps1            # create (first time) and start
    .\scripts\dev-db.ps1 -Stop      # stop it
    .\scripts\dev-db.ps1 -Reset     # stop, delete all data, create fresh (the API re-seeds on start)

  Needs PostgreSQL 15+ installed (only the binaries are used). Set $env:PG_BIN if it is not in the default place.
#>
param([switch]$Stop, [switch]$Reset, [int]$Port = 5433)
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$data = Join-Path $root '.devdb'
$bin = $env:PG_BIN
if (-not $bin) {
    $bin = Get-ChildItem 'C:\Program Files\PostgreSQL\*\bin' -Directory -ErrorAction SilentlyContinue |
        Sort-Object { [int]($_.Parent.Name -replace '\D', '') } -Descending | Select-Object -First 1 -ExpandProperty FullName
}
if (-not $bin -or -not (Test-Path (Join-Path $bin 'pg_ctl.exe'))) {
    throw 'PostgreSQL binaries not found. Install PostgreSQL (https://www.postgresql.org/download/windows/) or set $env:PG_BIN.'
}
$pgCtl = Join-Path $bin 'pg_ctl.exe'

function Test-Running { & $pgCtl -D $data status *> $null; return $LASTEXITCODE -eq 0 }
function Test-Ready { & (Join-Path $bin 'pg_isready.exe') -h localhost -p $Port -q; return $LASTEXITCODE -eq 0 }

if ($Stop -or $Reset) {
    if ((Test-Path $data) -and (Test-Running)) { & $pgCtl -D $data stop -m fast | Out-Null; Write-Host 'Stopped.' }
    if ($Stop) { return }
}
if ($Reset -and (Test-Path $data)) { Remove-Item -Recurse -Force $data; Write-Host 'Deleted old data.' }

if (-not (Test-Path (Join-Path $data 'PG_VERSION'))) {
    Write-Host "Creating a local cluster in $data ..."
    # Trust auth on localhost only: fine for a dev box, never for a server.
    & (Join-Path $bin 'initdb.exe') -D $data -U postgres --auth=trust -E UTF8 | Out-Null
}
if (-not (Test-Running)) {
    # Start-Process, not "& pg_ctl": the server inherits the console's output handles and would keep
    # this script waiting forever. Its own output goes to .devdb\server.log.
    Start-Process $pgCtl -NoNewWindow -RedirectStandardOutput (Join-Path $data 'pg_ctl.out') `
        -ArgumentList '-D', "`"$data`"", '-o', "`"-p $Port`"", '-l', "`"$(Join-Path $data 'server.log')`"", 'start'
    $deadline = (Get-Date).AddSeconds(30)
    while (-not (Test-Ready)) {
        if ((Get-Date) -gt $deadline) { throw "PostgreSQL did not start. See $data\server.log" }
        Start-Sleep -Milliseconds 500
    }
}
$exists = & (Join-Path $bin 'psql.exe') -h localhost -p $Port -U postgres -tAc "select 1 from pg_database where datname = 'nimbu'"
if ($exists -ne '1') { & (Join-Path $bin 'createdb.exe') -h localhost -p $Port -U postgres nimbu }
Write-Host "PostgreSQL is running on localhost:$Port (database 'nimbu', user 'postgres', no password)."
