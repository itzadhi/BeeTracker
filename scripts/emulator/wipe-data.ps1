param([string]$AvdName = "bee_test")
$sdk = if ($env:ANDROID_SDK_ROOT) { $env:ANDROID_SDK_ROOT } elseif ($env:ANDROID_HOME) { $env:ANDROID_HOME } else { "$env:LOCALAPPDATA\Android\Sdk" }
$emulator = Join-Path $sdk "emulator\emulator.exe"
& $emulator -avd $AvdName -wipe-data -no-snapshot-load -no-audio -no-boot-anim
