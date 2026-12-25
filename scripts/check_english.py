#!/usr/bin/env python3
"""Check BeeTracker repository for non-English (CJK) text and branch names.

Usage:
  python scripts/check_english.py              # Report summary
  python scripts/check_english.py --strict     # Fail if any hit exists
  python scripts/check_english.py --max-hits N # Fail if total hits exceed N
"""

from __future__ import annotations

import argparse
import re
import subprocess
import sys
from pathlib import Path

from find_cjk import CJK_RE, EXCLUDED_DIRS, NON_TEXT_EXTS, is_cjk_codepoint

ROOT = Path(__file__).resolve().parent.parent
UNICODE_ESC_RE = re.compile(r"\\u\{?([0-9a-fA-F]{4,5})\}?")


def check_branch_name() -> list[str]:
    try:
        out = subprocess.check_output(
            ["git", "rev-parse", "--abbrev-ref", "HEAD"],
            cwd=ROOT,
            text=True,
            stderr=subprocess.DEVNULL,
        ).strip()
        if CJK_RE.search(out):
            return [f"branch:{out}"]
    except Exception:
        pass
    return []


def iter_tracked_files() -> list[Path]:
    out = subprocess.check_output(
        ["git", "ls-files"],
        cwd=ROOT,
        text=True,
        encoding="utf-8",
        errors="replace",
    )
    files: list[Path] = []
    for raw in out.splitlines():
        if not raw.strip():
            continue
        p = Path(raw)
        if any(part in EXCLUDED_DIRS for part in p.parts):
            continue
        files.append(p)
    return files


def scan() -> tuple[int, list[str]]:
    findings: list[str] = []
    findings.extend(check_branch_name())
    files = iter_tracked_files()
    total_hits = 0

    for rel in files:
        if CJK_RE.search(str(rel)):
            total_hits += 1
            findings.append(f"path:{rel}")
        if rel.suffix.lower() in NON_TEXT_EXTS:
            continue
        full = ROOT / rel
        if not full.is_file():
            continue
        try:
            text = full.read_text(encoding="utf-8", errors="ignore")
        except OSError:
            continue
        for idx, line in enumerate(text.splitlines(), start=1):
            if CJK_RE.search(line):
                total_hits += 1
                if len(findings) < 50:
                    findings.append(f"{rel}:{idx}")
                continue
            for m in UNICODE_ESC_RE.finditer(line):
                if is_cjk_codepoint(int(m.group(1), 16)):
                    total_hits += 1
                    if len(findings) < 50:
                        findings.append(f"{rel}:{idx} (unicode escape)")
                    break

    return total_hits, findings


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--strict", action="store_true")
    parser.add_argument("--max-hits", type=int, default=None)
    args = parser.parse_args()

    total_hits, sample = scan()
    print(f"English check: {total_hits} non-English/CJK hit(s) found.")
    for item in sample[:20]:
        print(f"  - {item}")

    if args.strict and total_hits > 0:
        return 1
    if args.max_hits is not None and total_hits > args.max_hits:
        print(f"FAIL: hits ({total_hits}) exceeded budget ({args.max_hits}).")
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
