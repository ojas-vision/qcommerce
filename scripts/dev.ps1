<#
  Starts everything for local development, each in its own window:
    database (port 5433) -> API (http://localhost:5116, docs at /docs) -> Angular console (http://localhost:4200)
  The Flutter app is started separately (see README), because you usually pick a device for it.
#>
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent

& (Join-Path $PSScriptRoot 'dev-db.ps1')

Start-Process powershell -WorkingDirectory (Join-Path $root 'backend') -ArgumentList '-NoExit', '-Command',
    'dotnet run --project src/Nimbu.Api --launch-profile http'

$web = Join-Path $root 'web'
$install = if (Test-Path (Join-Path $web 'node_modules')) { '' } else { 'npm install; ' }
Start-Process powershell -WorkingDirectory $web -ArgumentList '-NoExit', '-Command', "${install}npm start"

Write-Host ''
Write-Host 'API:     http://localhost:5116/docs   (first start migrates and seeds the database)'
Write-Host 'Console: http://localhost:4200        (log in as 9000000001 / OTP 123456)'
Write-Host 'Mobile:  cd mobile; flutter run -d chrome'
