$ErrorActionPreference = "Stop"

Write-Host ""
Write-Host "=== [1/2] Padno Native iPadOS (ios-native) Push -> GitHub Actions .ipa 자동 빌드 ===" -ForegroundColor Cyan
Set-Location "C:\Users\home\.gemini\antigravity\scratch\skynote"
git push -u origin ios-native --force

Write-Host ""
Write-Host "=== [2/2] Padno Web PWA (main) Push -> GitHub Pages 최신 반영 ===" -ForegroundColor Cyan
Set-Location "C:\Users\home\.gemini\antigravity\scratch\skynote\gh_pages_deploy"
git push -u origin main --force

Write-Host ""
Write-Host "모든 푸시가 완료되었습니다!" -ForegroundColor Green
Write-Host "1) 아이패드 네이티브 .ipa 빌드 진행: https://github.com/sagement385/padno/actions" -ForegroundColor Yellow
Write-Host "2) 약 5~7분 뒤 .ipa 1클릭 다운로드: https://github.com/sagement385/padno/releases/tag/ipad-latest" -ForegroundColor Cyan
Write-Host "3) 웹 PWA 주소: https://sagement385.github.io/padno/" -ForegroundColor Cyan
