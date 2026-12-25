Set-Location "C:\Users\home\.gemini\antigravity\scratch\skynote\gh_pages_deploy"
Write-Host ""
Write-Host "=== Padno GitHub Pages Push (sagement385/padno) ===" -ForegroundColor Cyan
Write-Host "GitHub 로그인 팝업이 뜨면 'Sign in with your browser' -> 'Authorize'를 눌러주세요." -ForegroundColor Yellow
Write-Host ""
git push -u origin main --force
if ($LASTEXITCODE -eq 0) {
    Write-Host ""
    Write-Host "푸시 완료! 이제 https://github.com/sagement385/padno/settings/pages 에서" -ForegroundColor Green
    Write-Host "Branch: main / Folder: / (root) -> Save 를 누르면 1분 뒤 아래 주소가 열립니다:" -ForegroundColor Green
    Write-Host "https://sagement385.github.io/padno/" -ForegroundColor Cyan
}
