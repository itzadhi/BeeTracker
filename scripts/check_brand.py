#!/usr/bin/env python3
"""Brand regression guard for Wave Tracker.

Fails if banned old brand strings appear in user-facing surfaces outside the
documented allowlist (`docs/brand-allowlist.md`).
"""
import pathlib
import re
import sys

BANNED = re.compile(
    r"(BeeTracker|BeeCount|BEECOUNT|Bee Tracker|Zylker|Zoho Books)",
)

CHECK_PATHS = [
    pathlib.Path("android/app/src/main/res/values/strings.xml"),
    pathlib.Path("lib/services/statement/statement_pdf_generator.dart"),
    pathlib.Path("lib/services/statement/statement_builder.dart"),
    pathlib.Path("lib/pages/report/statement_of_accounts_page.dart"),
    pathlib.Path("lib/pages/shared/sharing/bindings/app_promo_poster.dart"),
    pathlib.Path("lib/pages/shared/sharing/bindings/poster_projection.dart"),
    pathlib.Path("packages/beecount_business_ui/lib/src/sharing/share_poster_components.dart"),
    pathlib.Path("packages/beecount_business_ui/lib/src/sharing/share_poster_layouts.dart"),
    pathlib.Path(".github/workflows/release.yml"),
]

# Allowed internal identifiers/URLs inside checked files.
ALLOWED_SUBSTRINGS = (
    "https://beetracker-api.vercel.app",
    "com.beetracker.app",
    "beetracker-backups",
    "beetracker://",
)


def main() -> int:
    failures: list[str] = []
    for path in CHECK_PATHS:
        if not path.exists():
            continue
        for lineno, line in enumerate(path.read_text(encoding="utf-8", errors="ignore").splitlines(), 1):
            if any(a in line for a in ALLOWED_SUBSTRINGS):
                continue
            m = BANNED.search(line)
            if m:
                failures.append(f"{path}:{lineno}: matched '{m.group(0)}' -> {line.strip()[:100]}")

    if failures:
        print(f"check_brand.py FAILED ({len(failures)} hit(s)):")
        for f in failures:
            print("  " + f)
        return 1

    print(f"check_brand.py PASSED ({len(CHECK_PATHS)} user-facing files clean)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
