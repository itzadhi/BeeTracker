# BeeTracker Emulator Setup & Scripts

## Detected Host Machine
- **OS:** Windows (`HP Pavilion Laptop 15-eg3xxx`)
- **CPU:** 13th Gen Intel Core i5-1340P (12 cores / 16 threads)
- **RAM:** 15.6 GB
- **Hypervisor:** `HypervisorPresent: True`
- **Free Disk:** `C:` ~34.1 GB, `W:` ~243.9 GB
- **Android SDK:** `C:\Users\Adhi\AppData\Local\Android\Sdk` (no spaces, `cmdline-tools` installed)

## Install Lightweight Emulator & AVDs (One-Time)
```powershell
$sdk = "$env:LOCALAPPDATA\Android\Sdk"
$sm = "$sdk\cmdline-tools\latest\bin\sdkmanager.bat"
$avd = "$sdk\cmdline-tools\latest\bin\avdmanager.bat"

# Install emulator + latest stable Play Store x86_64 system image (API 35)
& $sm "emulator" "platform-tools" "system-images;android-35;google_apis_playstore;x86_64"

# Primary Pixel-class AVD (2 GB RAM, 4 cores, 1080x2400)
& $avd create avd -n bee_test -k "system-images;android-35;google_apis_playstore;x86_64" -d pixel_6 --force

# Small/older-OS AVD (360x640, API 29)
& $sm "system-images;android-29;google_apis;x86_64"
& $avd create avd -n bee_small -k "system-images;android-29;google_apis;x86_64" -d "3.7in WVGA" --force
```

## Scripts
- `.\scripts\emulator\start.ps1` (add `-ColdBoot` once, then quick-boot snapshots)
- `.\scripts\emulator\install-debug-build.ps1` (builds if missing, installs, measures `am start -W`)
- `.\scripts\emulator\stop.ps1`
- `.\scripts\emulator\wipe-data.ps1`

## Real Phone via Wireless Debugging (Recommended for Final Perf Numbers)
1. Enable **Developer options -> Wireless debugging** on your Android phone.
2. Pair once: `adb pair <ip>:<pairing-port>`
3. Connect: `adb connect <ip>:<port>`
4. Verify: `adb devices -l`
5. Measure launch: `adb shell am start -W -n com.beetracker.app.dev/com.beetracker.app.MainActivity`
