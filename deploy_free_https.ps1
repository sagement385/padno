# Padno — 0원 무료 HTTPS 배포 스크립트 (Vercel)
# 실행 방법: PowerShell에서 `.\deploy_free_https.ps1` 실행 (최초 1회 브라우저 로그인만 필요)

$ErrorActionPreference = "Stop"
$ProjectRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$DeployDir = Join-Path $ProjectRoot "padno_pwa_deploy"

if (-not (Test-Path (Join-Path $DeployDir "index.html"))) {
    Write-Host "ERROR: padno_pwa_deploy 폴더가 없습니다. 먼저 flutter build web을 실행하세요." -ForegroundColor Red
    exit 1
}

Write-Host ""
Write-Host "=== Padno 무료 HTTPS PWA 배포 (Vercel) ===" -ForegroundColor Cyan
Write-Host "배포 폴더: $DeployDir" -ForegroundColor Gray
Write-Host "브라우저 창이 열리면 GitHub 또는 Google 계정으로 1회 로그인해 주세요." -ForegroundColor Yellow
Write-Host ""

Set-Location $DeployDir
npx --yes vercel --prod --yes
