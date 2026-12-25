param(
  [string]$AvdName = "bee_lite",
  [switch]$ColdBoot
)

$sdk = if ($env:ANDROID_SDK_ROOT) { $env:ANDROID_SDK_ROOT } elseif ($env:ANDROID_HOME) { $env:ANDROID_HOME } else { "$env:LOCALAPPDATA\Android\Sdk" }
$emulator = Join-Path $sdk "emulator\emulator.exe"
if (-not (Test-Path $emulator)) {
  Write-Error "Android emulator not found at $emulator. Run sdkmanager to install emulator and system image (see README.md)."
  exit 1
}

$argsList = @(
  "-avd", $AvdName,
  "-memory", "1536",
  "-cores", "4",
  "-gpu", "auto",
  "-no-audio",
  "-no-boot-anim",
  "-no-snapshot"
)
if ($ColdBoot) {
  $argsList += "-no-snapshot-load"
}

Write-Host "Starting AVD '$AvdName'..."
Start-Process -FilePath $emulator -ArgumentList $argsList -NoNewWindow
Write-Host "Wait for boot with: adb wait-for-device shell 'while [[ -z `$(getprop sys.boot_completed) ]]; do sleep 1; done'"
