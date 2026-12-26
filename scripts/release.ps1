param(
  [Parameter(Position = 0)]
  [string]$Bump = "patch",
  [switch]$DryRun,
  [switch]$SkipInstall
)

$ErrorActionPreference = "Stop"

function Fail([string]$Message) {
  Write-Host "ERROR: $Message" -ForegroundColor Red
  exit 1
}

Write-Host "=== Wave Tracker Local Release ($Bump, DryRun=$DryRun) ===" -ForegroundColor Cyan

# 1. Verify clean git tree & required tools
$dirty = git status --porcelain --untracked-files=no
if ($dirty -and -not $DryRun) {
  Fail "Working tree has uncommitted tracked changes. Commit or stash them first."
}
if (-not (Test-Path ".env")) {
  Fail "Missing .env file in repo root."
}
if (-not (Get-Command gh -ErrorAction SilentlyContinue) -and -not $DryRun) {
  Fail "GitHub CLI (gh) is not installed or not in PATH."
}

# 2. Run checks (analyze, brand guard, key unit tests)
Write-Host "[1/6] Running brand guard and unit tests..."
python scripts/check_brand.py
if ($LASTEXITCODE -ne 0) { Fail "check_brand.py failed." }

flutter test --no-pub test/sync_mode_snapshot_test.dart test/statement_of_accounts_test.dart test/annual_report_pdf_test.dart test/sync_bisect_and_tombstone_test.dart
if ($LASTEXITCODE -ne 0) { Fail "Unit tests failed." }

# 3. Compute next version
$pubspecPath = "pubspec.yaml"
$pubspec = Get-Content $pubspecPath -Raw
if ($pubspec -notmatch '(?m)^version:\s*(\d+)\.(\d+)\.(\d+)\+(\d+)\s*$') {
  Fail "Could not parse version in pubspec.yaml."
}
$maj = [int]$Matches[1]
$min = [int]$Matches[2]
$pat = [int]$Matches[3]
$code = [int]$Matches[4] + 1

switch -Regex ($Bump) {
  '^patch$' { $pat++ }
  '^minor$' { $min++; $pat = 0 }
  '^major$' { $maj++; $min = 0; $pat = 0 }
  '^(\d+)\.(\d+)\.(\d+)$' {
    $parts = $Bump.Split('.')
    $maj = [int]$parts[0]; $min = [int]$parts[1]; $pat = [int]$parts[2]
  }
  default { Fail "Invalid bump argument '$Bump'. Use patch, minor, major, or x.y.z." }
}

$newVer = "$maj.$min.$pat"
$newFull = "$newVer+$code"
Write-Host "[2/6] Next version: $newFull"

if (-not $DryRun) {
  $updated = [regex]::Replace($pubspec, '(?m)^version:\s*[^\r\n]+', "version: $newFull")
  Set-Content -Path $pubspecPath -Value $updated -NoNewline
}

# 4. Build signed release APK locally using .env defines
Write-Host "[3/6] Building signed arm64-v8a release APK..."
$envMap = @{}
Get-Content .env | ForEach-Object {
  $line = $_.Trim()
  if ($line -and -not $line.StartsWith('#') -and $line -match '^([A-Z_]+)=(.*)$') {
    $envMap[$Matches[1]] = $Matches[2].Trim()
  }
}
$env:BEETRACKER_APK_ABI = "arm64-v8a"
flutter build apk --release --flavor prod --obfuscate --split-debug-info=build/debug-info `
  --dart-define=APP_ENV=production `
  --dart-define="API_BASE_URL=$($envMap['API_BASE_URL'])" `
  --dart-define="SUPABASE_URL=$($envMap['SUPABASE_URL'])" `
  --dart-define="SUPABASE_ANON_KEY=$($envMap['SUPABASE_ANON_KEY'])" `
  --dart-define="SUPABASE_STORAGE_BUCKET=$($envMap['SUPABASE_STORAGE_BUCKET'])" `
  --dart-define="DEFAULT_CURRENCY=$($envMap['DEFAULT_CURRENCY'])"
if ($LASTEXITCODE -ne 0) { Fail "flutter build apk failed." }

$apkSrc = "build/app/outputs/flutter-apk/app-prod-release.apk"
if (-not (Test-Path $apkSrc)) { Fail "Expected APK not found: $apkSrc" }
$apkNamed = "build/WaveTracker-$newVer.apk"
Copy-Item -Force $apkSrc $apkNamed

# 4b. Verify APK is signed with the permanent Wave Tracker certificate (never ci-debug.keystore)
$expectedCertSha256 = "a78889ba3b862df0df12a574cadd2dc805639ebe86cce9817ff07b5a479ff659"
$bt = Get-ChildItem "$env:LOCALAPPDATA\Android\Sdk\build-tools" -ErrorAction SilentlyContinue | Sort-Object Name -Descending | Select-Object -First 1
if (-not $bt) { Fail "Android build-tools not found; cannot verify APK signing certificate." }
$apksigner = Join-Path $bt.FullName "apksigner.bat"
$certOut = & $apksigner verify --print-certs $apkNamed 2>&1 | Out-String
if ($certOut -notmatch "SHA-256 digest:\s*([a-fA-F0-9]{64})") {
  Fail "Could not read APK signing certificate SHA-256."
}
$actualCertSha256 = $Matches[1].ToLower()
if ($actualCertSha256 -ne $expectedCertSha256) {
  Fail "APK signing certificate mismatch! Got $actualCertSha256, expected $expectedCertSha256. Configure android/key.properties with the permanent Wave Tracker keystore."
}
Write-Host "Verified APK signing certificate SHA-256: $actualCertSha256" -ForegroundColor Green

# 5. Compute SHA-256 & write update.json
Write-Host "[4/6] Computing SHA-256 and writing build/update.json..."
$sha256 = (Get-FileHash -Algorithm SHA256 $apkNamed).Hash.ToLower()
$apkSize = (Get-Item $apkNamed).Length
$manifest = @{
  version = $newVer
  version_code = $code
  min_supported_version_code = 0
  mandatory = $false
  release_notes = "Bug fixes and performance improvements."
  sha256 = $sha256
} | ConvertTo-Json -Depth 3
[System.IO.File]::WriteAllText(
  (Join-Path (Get-Location) "build/update.json"),
  $manifest,
  (New-Object System.Text.UTF8Encoding($false))
)
Write-Host "APK: $apkNamed ($apkSize bytes) sha256=$sha256"

# Optional adb smoke install
$adb = "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe"
if (-not $SkipInstall -and (Test-Path $adb)) {
  $devices = & $adb devices | Select-String "device$"
  if ($devices) {
    Write-Host "[5/6] Installing smoke build on connected ADB device..."
    & $adb install -r $apkNamed
    if ($LASTEXITCODE -eq 0) {
      & $adb shell am start -W -n com.beetracker.app/.MainActivity
    } else {
      Write-Host "WARNING: ADB install skipped/failed (device ABI may differ from arm64-v8a)." -ForegroundColor Yellow
    }
  }
}

if ($DryRun) {
  Write-Host "DryRun complete — skipped git commit, tag, push, and GitHub release publish." -ForegroundColor Yellow
  exit 0
}

# 6. Commit, tag, push, and publish GitHub release with gh CLI
Write-Host "[6/6] Committing, tagging v$newVer, pushing, and publishing release..."
git add pubspec.yaml
git commit -m "chore(release): Wave Tracker v$newVer ($code)"
git tag "v$newVer"
git push origin HEAD
git push origin "v$newVer"

gh release create "v$newVer" $apkNamed $apkSrc "build/update.json" `
  --title "Wave Tracker v$newVer" `
  --notes "Release v$newVer (build $code). Built and verified locally."
if ($LASTEXITCODE -ne 0) { Fail "gh release create failed." }

Write-Host "Release v$newVer published successfully!" -ForegroundColor Green
