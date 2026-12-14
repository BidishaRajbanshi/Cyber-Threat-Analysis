<#
.SYNOPSIS
Starts the Flask API and the Vite dev server in separate windows.

.DESCRIPTION
Run .\setup.ps1 once before using this script. The PIDs are written to
results/dev_servers.json so .\stop.ps1 can stop both processes.
#>
[CmdletBinding()]
param(
    [switch]$BackendOnly,
    [switch]$FrontendOnly
)

$ErrorActionPreference = 'Stop'
$Root = $PSScriptRoot
$Python = Join-Path $Root '.venv\Scripts\python.exe'
$Frontend = Join-Path $Root 'frontend'
$PidFile = Join-Path $Root 'results\dev_servers.json'

if (-not (Test-Path $Python)) { throw "Missing $Python. Run .\setup.ps1 first." }
if (-not $BackendOnly -and -not (Test-Path (Join-Path $Frontend 'node_modules'))) {
    throw 'Frontend dependencies are missing. Run .\setup.ps1 first.'
}

$processes = @()
if (-not $FrontendOnly) {
    $backend = Start-Process -FilePath $Python -ArgumentList 'run.py' -WorkingDirectory $Root -PassThru
    $processes += [pscustomobject]@{ name = 'flask-api'; pid = $backend.Id; url = 'http://localhost:5000/api/health' }
    Write-Host "Started Flask API  (PID $($backend.Id)) -> http://localhost:5000/api/health" -ForegroundColor Cyan
}
if (-not $BackendOnly) {
    $frontend = Start-Process -FilePath 'npm.cmd' -ArgumentList 'run','dev' -WorkingDirectory $Frontend -PassThru
    $processes += [pscustomobject]@{ name = 'vite-dev'; pid = $frontend.Id; url = 'http://localhost:5173' }
    Write-Host "Started Vite dev   (PID $($frontend.Id)) -> http://localhost:5173" -ForegroundColor Cyan
}

$processes | ConvertTo-Json -Depth 3 | Set-Content -Path $PidFile -Encoding UTF8
Write-Host "`nOpen http://localhost:5173 in your browser. Use .\stop.ps1 to stop both servers." -ForegroundColor Green
