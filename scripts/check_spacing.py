#!/usr/bin/env python3
"""Report hardcoded SizedBox/EdgeInsets spacing literals in lib/pages/."""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TARGETS = ROOT / "lib" / "pages"
RAW_GAP_RE = re.compile(
    r"(?:SizedBox\(\s*(?:height|width)\s*:\s*\d+(?:\.\d+)?|EdgeInsets\.(?:all|symmetric|fromLTRB)\([^)]*\d+)"
)


def main() -> int:
    total = 0
    files_with_hits = 0
    for path in sorted(TARGETS.rglob("*.dart")):
        text = path.read_text(encoding="utf-8", errors="ignore")
        hits = RAW_GAP_RE.findall(text)
        if hits:
            files_with_hits += 1
            total += len(hits)
    print(f"Spacing audit: {total} raw spacing literal(s) across {files_with_hits} file(s) in lib/pages/.")
    print("Use BeeSpacing / BeeGap tokens from lib/styles/spacing.dart for new/refactored widgets.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
