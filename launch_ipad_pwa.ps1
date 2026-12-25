# SkyNote iPad Safari PWA + PyMuPDF/SymPy Unified Wi-Fi Launcher
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$py = Join-Path $root "backend\.venv\Scripts\python.exe"

# Detect local Wi-Fi / LAN IPv4 address for iPad Safari access
$lanIp = (Get-NetIPAddress -AddressFamily IPv4 |
    Where-Object {
        $_.IPAddress -notlike "127.*" -and
        $_.IPAddress -notlike "169.254.*" -and
        $_.PrefixOrigin -ne "WellKnown"
    } |
    Sort-Object InterfaceMetric |
    Select-Object -First 1 -ExpandProperty IPAddress)

Write-Host ""
Write-Host "=========================================================" -ForegroundColor Cyan
Write-Host "  SkyNote iPad Safari PWA + PyMuPDF/SymPy Server" -ForegroundColor Cyan
Write-Host "=========================================================" -ForegroundColor Cyan
Write-Host "  PC 로컬 주소  : http://127.0.0.1:8000" -ForegroundColor White
if ($lanIp) {
    Write-Host "  아이패드 접속 : http://$($lanIp):8000  (같은 Wi-Fi에서 Safari로 열기)" -ForegroundColor Green
}
Write-Host ""
Write-Host "  [아이패드 설치 방법]" -ForegroundColor Yellow
Write-Host "  1. 아이패드 Safari에서 위 주소로 접속"
Write-Host "  2. 상단 공유 버튼(네모+위화살표) -> '홈 화면에 추가'"
Write-Host "  3. 홈 화면의 SkyNote 아이콘으로 전체화면 앱처럼 실행 (7일 만료 없음!)"
Write-Host "=========================================================" -ForegroundColor Cyan
Write-Host ""

Set-Location (Join-Path $root "backend")
& $py -m uvicorn server:app --host 0.0.0.0 --port 8000
