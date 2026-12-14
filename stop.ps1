<#
.SYNOPSIS
Stops the Flask and Vite processes started by .\start.ps1.
#>
$ErrorActionPreference = 'Stop'
$PidFile = Join-Path $PSScriptRoot 'results\dev_servers.json'

if (-not (Test-Path $PidFile)) {
    Write-Warning 'No results\dev_servers.json found; nothing to stop.'
    return
}

$records = Get-Content $PidFile -Raw | ConvertFrom-Json
foreach ($item in $records) {
    $process = Get-Process -Id $item.pid -ErrorAction SilentlyContinue
    if ($process) {
        Stop-Process -Id $item.pid -Force
        Write-Host "Stopped $($item.name) (PID $($item.pid))." -ForegroundColor Yellow
    } else {
        Write-Host "$($item.name) (PID $($item.pid)) was already stopped." -ForegroundColor DarkGray
    }
}
Remove-Item $PidFile -Force
