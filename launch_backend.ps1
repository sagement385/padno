$backend = Join-Path $PSScriptRoot "backend"
Set-Location $backend
Write-Host "Starting SkyNote PyMuPDF + SymPy Deep-Tech Backend on http://0.0.0.0:8000 ..." -ForegroundColor Cyan
Write-Host "(Android Emulator accesses this automatically at http://10.0.2.2:8000)" -ForegroundColor Gray
& "$backend\.venv\Scripts\python.exe" -m uvicorn server:app --host 0.0.0.0 --port 8000
