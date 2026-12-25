param(
    [ValidateSet("web", "s9", "s9plus", "s9ultra")]
    [string]$Target = "s9"
)

$jdkDir = "C:\Users\home\AppData\Local\SkyNoteTools\jdk17\jdk-17.0.21.1+2"
$flutterBin = "C:\Users\home\AppData\Local\SkyNoteTools\flutter\bin"
$androidSdk = "$env:LOCALAPPDATA\Android\Sdk"
$env:JAVA_HOME = $jdkDir
$env:ANDROID_HOME = $androidSdk
$env:ANDROID_SDK_ROOT = $androidSdk
$env:Path = "$jdkDir\bin;$flutterBin;$androidSdk\cmdline-tools\latest\bin;$androidSdk\platform-tools;$androidSdk\emulator;$env:Path"

Set-Location $PSScriptRoot

if ($Target -eq "web") {
    Write-Host "Starting SkyNote on Chrome Web (with iPad 8.3/11/13 & Galaxy Tab Spec Previewer)..." -ForegroundColor Cyan
    & "$flutterBin\flutter.bat" run -d chrome
    exit $LASTEXITCODE
}

$avdMap = @{
    "s9"      = "Galaxy_Tab_S9_11in"
    "s9plus"  = "Galaxy_Tab_S9_Plus_12_4in"
    "s9ultra" = "Galaxy_Tab_S9_Ultra_14_6in"
}

$avd = $avdMap[$Target]
Write-Host "Launching Android Tablet Emulator: $avd ..." -ForegroundColor Cyan
Start-Process -FilePath "$androidSdk\emulator\emulator.exe" -ArgumentList "-avd", $avd, "-gpu", "auto"
Write-Host "Waiting for emulator device to boot..." -ForegroundColor Yellow
& "$androidSdk\platform-tools\adb.exe" wait-for-device
Start-Sleep -Seconds 8
Write-Host "Running SkyNote on $avd ..." -ForegroundColor Green
& "$flutterBin\flutter.bat" run -d android
