#!/usr/bin/env bash
set -euo pipefail

BUMP="${1:-patch}"
DRY_RUN="${2:-}"

echo "=== Wave Tracker Local Release ($BUMP) ==="
python3 scripts/check_brand.py
flutter test --no-pub test/sync_mode_snapshot_test.dart test/statement_of_accounts_test.dart test/annual_report_pdf_test.dart test/sync_bisect_and_tombstone_test.dart

CURRENT="$(grep '^version:' pubspec.yaml | awk '{print $2}')"
VER_PART="${CURRENT%%+*}"
CODE_PART="${CURRENT##*+}"
IFS='.' read -r MAJ MIN PAT <<< "$VER_PART"
NEXT_CODE=$((CODE_PART + 1))

case "$BUMP" in
  patch) PAT=$((PAT + 1)) ;;
  minor) MIN=$((MIN + 1)); PAT=0 ;;
  major) MAJ=$((MAJ + 1)); MIN=0; PAT=0 ;;
  *) IFS='.' read -r MAJ MIN PAT <<< "$BUMP" ;;
esac

NEW_VER="${MAJ}.${MIN}.${PAT}"
NEW_FULL="${NEW_VER}+${NEXT_CODE}"
echo "Next version: $NEW_FULL"

if [[ "$DRY_RUN" != "--dry-run" ]]; then
  sed -i.bak "s/^version:.*/version: ${NEW_FULL}/" pubspec.yaml && rm -f pubspec.yaml.bak
fi

set -a
source .env
set +a

BEETRACKER_APK_ABI=arm64-v8a flutter build apk --release --flavor prod \
  --obfuscate --split-debug-info=build/debug-info \
  --dart-define=APP_ENV=production \
  --dart-define="API_BASE_URL=${API_BASE_URL}" \
  --dart-define="SUPABASE_URL=${SUPABASE_URL}" \
  --dart-define="SUPABASE_ANON_KEY=${SUPABASE_ANON_KEY}" \
  --dart-define="SUPABASE_STORAGE_BUCKET=${SUPABASE_STORAGE_BUCKET}" \
  --dart-define="DEFAULT_CURRENCY=${DEFAULT_CURRENCY}"

APK_SRC="build/app/outputs/flutter-apk/app-prod-release.apk"
APK_NAMED="build/WaveTracker-${NEW_VER}.apk"
cp -f "$APK_SRC" "$APK_NAMED"
SHA256="$(sha256sum "$APK_NAMED" | awk '{print $1}')"

cat <<EOF > build/update.json
{
  "version": "${NEW_VER}",
  "version_code": ${NEXT_CODE},
  "min_supported_version_code": 0,
  "mandatory": false,
  "release_notes": "Bug fixes and performance improvements.",
  "sha256": "${SHA256}"
}
EOF

if [[ "$DRY_RUN" == "--dry-run" ]]; then
  echo "Dry run complete — skipped commit, tag, push, and gh release create."
  exit 0
fi

git add pubspec.yaml
git commit -m "chore(release): Wave Tracker v${NEW_VER} (${NEXT_CODE})"
git tag "v${NEW_VER}"
git push origin HEAD "v${NEW_VER}"
gh release create "v${NEW_VER}" "$APK_NAMED" "$APK_SRC" build/update.json \
  --title "Wave Tracker v${NEW_VER}" \
  --notes "Release v${NEW_VER} (build ${NEXT_CODE}). Built locally."
