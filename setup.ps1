<#
.SYNOPSIS
One-command Windows setup for the Cyber Threat Analysis workspace.

.DESCRIPTION
Creates the Python virtual environment, installs Python and Node dependencies,
creates .env from .env.example, and verifies that all eight external CSVs are
discovered. It never copies, edits or deletes the external dataset files.
#>
[CmdletBinding()]
param(
    [switch]$SkipNpm,
    [switch]$SkipPython
)

$ErrorActionPreference = 'Stop'
$Root = $PSScriptRoot
Set-Location $Root

function Write-Step {
    param([string]$Message)
    Write-Host "`n==> $Message" -ForegroundColor Cyan
}

Write-Step 'Checking prerequisites'
if (-not $SkipPython) {
    if (-not (Get-Command python -ErrorAction SilentlyContinue)) {
        throw 'Python was not found on PATH. Install Python 3.10+ and retry.'
    }
    python --version
}
if (-not $SkipNpm) {
    if (-not (Get-Command npm.cmd -ErrorAction SilentlyContinue)) {
        throw 'npm.cmd was not found on PATH. Install Node.js and retry.'
    }
    npm.cmd --version
}
if (-not (Get-Command java -ErrorAction SilentlyContinue)) {
    Write-Warning 'Java was not found. Spark and GraphX need Java 8/11/17.'
} else {
    java -version
}

if (-not $SkipPython) {
    Write-Step 'Creating/refreshing the Python virtual environment'
    $VenvPython = Join-Path $Root '.venv\Scripts\python.exe'
    # A venv directory alone is not enough: the launcher can be broken when the
    # folder was copied from another machine. Verify the interpreter actually
    # executes before trusting it; recreate the venv when it does not.
    $VenvHealthy = $false
    if (Test-Path $VenvPython) {
        try {
            $null = & $VenvPython -c 'import sys' 2>&1
            if ($LASTEXITCODE -eq 0) { $VenvHealthy = $true }
        } catch {
            $VenvHealthy = $false
        }
    }
    if (-not $VenvHealthy) {
        if (Test-Path (Join-Path $Root '.venv')) {
            Write-Warning 'Existing .venv is not usable; recreating it.'
            Remove-Item (Join-Path $Root '.venv') -Recurse -Force
        }
        python -m venv .venv
    }
    & $VenvPython -m pip install --upgrade pip
    & $VenvPython -m pip install -r requirements.txt
    # Fail fast if the environment is still not importable.
    & $VenvPython -c 'import flask, pyspark, sklearn, duckdb, pyarrow, pandas, numpy, reportlab, pytest'
    if ($LASTEXITCODE -ne 0) {
        throw 'Virtual environment verification failed: required packages are not importable.'
    }
}

Write-Step 'Creating .env from the template (existing .env is preserved)'
if (-not (Test-Path (Join-Path $Root '.env'))) {
    Copy-Item (Join-Path $Root '.env.example') (Join-Path $Root '.env')
    Write-Host 'Created .env. Edit DATA_DIR there if your CSV folder moved.' -ForegroundColor Yellow
} else {
    Write-Host '.env already exists; leaving it unchanged.' -ForegroundColor Green
}

if (-not $SkipNpm) {
    Write-Step 'Installing frontend dependencies'
    Push-Location (Join-Path $Root 'frontend')
    try {
        npm.cmd install
    } finally {
        Pop-Location
    }
}

Write-Step 'Verifying external dataset discovery'
if (-not (Test-Path (Join-Path $Root '.venv\Scripts\python.exe'))) {
    throw 'Python virtual environment is missing. Re-run without -SkipPython.'
}
& (Join-Path $Root '.venv\Scripts\python.exe') -c @'
from bigdata import config
from bigdata.ingest import discover_csv_files
paths = discover_csv_files(include_uploads=False)
print("DATA_DIR =", config.DATA_DIR)
print("CSV files discovered =", len(paths))
for path in paths:
    print(" -", path.name)
if len(paths) != 8:
    raise SystemExit("Expected 8 CIC-IDS2017 CSVs; check DATA_DIR in .env")
'@

Write-Step 'Setup complete'
Write-Host @'

Next commands (PowerShell):

  # 1. Start Flask + Vite in separate windows
  .\start.ps1

  # 2. Open http://localhost:5173 and click "Run Analysis"
  #    (first run takes ~30 minutes for 8 files and GraphX)

  # Alternative: run the Spark pipeline directly first
  .\.venv\Scripts\python.exe run_pipeline.py *> results\pipeline_run.log

  # Verify everything
  .\.venv\Scripts\python.exe -m pytest -q
  .\.venv\Scripts\python.exe tools\verify_artifacts.py
  cd frontend; npm.cmd run build; cd ..
'@ -ForegroundColor Green
