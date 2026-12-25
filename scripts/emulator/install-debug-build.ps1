param(
  [string]$Flavor = "dev",
  [string]$ApkPath = "build\app\outputs\flutter-apk\app-dev-debug.apk"
)
if (-not (Test-Path $ApkPath)) {
  Write-Host "Building debug APK ($Flavor)..."
  flutter build apk --debug --flavor $Flavor
  if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}
adb install -r $ApkPath
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
adb shell am start -W -n com.beetracker.app.dev/com.beetracker.app.MainActivity
