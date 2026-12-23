#!/usr/bin/env python3
"""Scan repository files and filenames for CJK characters, escapes, and entities."""

from __future__ import annotations

import argparse
import html
import os
import re
import subprocess
import sys
import urllib.parse
from collections import Counter
from pathlib import Path

EXCLUDED_DIRS = {
    "node_modules",
    "build",
    "dist",
    ".dart_tool",
    "Pods",
    ".gradle",
    ".git",
    ".cjk-report",
}

NON_TEXT_EXTS = {
    ".png", ".jpg", ".jpeg", ".gif", ".webp", ".ico", ".bmp", ".tiff",
    ".pdf", ".ttf", ".otf", ".woff", ".woff2", ".eot",
    ".mp3", ".wav", ".ogg", ".m4a", ".aac", ".mp4", ".mov",
    ".zip", ".tar", ".gz", ".7z", ".jar", ".aar", ".so", ".dll",
    ".exe", ".bin", ".db", ".sqlite", ".sqlite3", ".keystore", ".jks",
    ".class", ".dex", ".apk", ".aab",
}

# Han, CJK punct/fullwidth, Bopomofo, Kana, Hangul
CJK_RE = re.compile(
    r"[\u3000-\u303F\u3040-\u30FF\u3100-\u312F\u3400-\u4DBF"
    r"\u4E00-\u9FFF\uAC00-\uD7AF\u1100-\u11FF\uF900-\uFAFF\uFF00-\uFFEF"
    r"\U00020000-\U0002FFFF]"
)

UNICODE_ESC_RE = re.compile(r"\\u\{?([0-9a-fA-F]{4,5})\}?")
HTML_HEX_RE = re.compile(r"&#x([0-9a-fA-F]{4,5});")
HTML_DEC_RE = re.compile(r"&#(\d{4,6});")
PCT_ENC_RE = re.compile(r"(?:%[0-9a-fA-F]{2}){3,}")


def is_cjk_codepoint(cp: int) -> bool:
    return (
        0x3000 <= cp <= 0x303F
        or 0x3040 <= cp <= 0x30FF
        or 0x3100 <= cp <= 0x312F
        or 0x3400 <= cp <= 0x4DBF
        or 0x4E00 <= cp <= 0x9FFF
        or 0x1100 <= cp <= 0x11FF
        or 0xAC00 <= cp <= 0xD7AF
        or 0xF900 <= cp <= 0xFAFF
        or 0xFF00 <= cp <= 0xFFEF
        or 0x20000 <= cp <= 0x2FFFF
    )


def line_has_cjk(line: str) -> list[str]:
    matches: list[str] = []
    if CJK_RE.search(line):
        matches.extend(CJK_RE.findall(line))
    for m in UNICODE_ESC_RE.finditer(line):
        cp = int(m.group(1), 16)
        if is_cjk_codepoint(cp):
            matches.append(m.group(0))
    for m in HTML_HEX_RE.finditer(line):
        cp = int(m.group(1), 16)
        if is_cjk_codepoint(cp):
            matches.append(m.group(0))
    for m in HTML_DEC_RE.finditer(line):
        cp = int(m.group(1))
        if is_cjk_codepoint(cp):
            matches.append(m.group(0))
    for m in PCT_ENC_RE.finditer(line):
        try:
            decoded = urllib.parse.unquote(m.group(0))
            if CJK_RE.search(decoded):
                matches.append(m.group(0))
        except Exception:
            pass
    return matches


def list_repo_files(root: Path) -> tuple[list[Path], set[str]]:
    excluded_seen: set[str] = set()
    tracked = subprocess.check_output(
        ["git", "ls-files", "-z"], cwd=root
    ).split(b"\x00")
    untracked = subprocess.check_output(
        ["git", "ls-files", "--others", "--exclude-standard", "-z"], cwd=root
    ).split(b"\x00")
    raw_paths = {p.decode("utf-8", errors="surrogateescape") for p in tracked + untracked if p}
    files: list[Path] = []
    for rel in sorted(raw_paths):
        parts = Path(rel).parts
        hit_excl = [d for d in parts if d in EXCLUDED_DIRS]
        if hit_excl:
            excluded_seen.update(hit_excl)
            continue
        p = root / rel
        if p.is_file():
            files.append(Path(rel))
    return files, excluded_seen


def decode_text(raw: bytes) -> str | None:
    if b"\x00" in raw[:8192]:
        return None
    for enc in ("utf-8-sig", "utf-8", "gb18030", "big5", "utf-16"):
        try:
            return raw.decode(enc)
        except UnicodeDecodeError:
            continue
    return None


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--ci", action="store_true", help="Fail if disallowed CJK hits remain")
    parser.add_argument("--allowlist", default="scripts/cjk_allowlist.txt")
    args = parser.parse_args()

    root = Path.cwd()
    files, excluded_seen = list_repo_files(root)

    allow_patterns: list[re.Pattern[str]] = []
    allow_path = root / args.allowlist
    if args.ci and allow_path.exists():
        for raw_line in allow_path.read_text(encoding="utf-8").splitlines():
            line = raw_line.strip()
            if line and not line.startswith("#"):
                allow_patterns.append(re.compile(line))

    hits: list[tuple[str, int, str]] = []
    non_text: list[str] = []
    files_with_hits: set[str] = set()
    folder_counts: Counter[str] = Counter()

    for rel in files:
        rel_str = rel.as_posix()
        top_folder = rel.parts[0] if len(rel.parts) > 1 else "(root)"

        if CJK_RE.search(rel_str):
            if not any(p.search(rel_str) for p in allow_patterns):
                hits.append((rel_str, 0, f"[FILENAME] {rel_str}"))
                files_with_hits.add(rel_str)
                folder_counts[top_folder] += 1

        ext = rel.suffix.lower()
        if ext in NON_TEXT_EXTS:
            non_text.append(rel_str)
            continue

        raw = (root / rel).read_bytes()
        text = decode_text(raw)
        if text is None:
            non_text.append(rel_str)
            continue

        for idx, line in enumerate(text.splitlines(), start=1):
            if line_has_cjk(line):
                entry = f"{rel_str}:{idx}"
                if any(p.search(entry) or p.search(rel_str) for p in allow_patterns):
                    continue
                snippet = line.strip()[:160].replace("\t", " ")
                hits.append((rel_str, idx, snippet))
                files_with_hits.add(rel_str)
                folder_counts[top_folder] += 1

    report_dir = root / ".cjk-report"
    report_dir.mkdir(exist_ok=True)
    with (report_dir / "hits.tsv").open("w", encoding="utf-8") as f:
        for file_p, line_no, txt in hits:
            f.write(f"{file_p}\t{line_no}\t{txt}\n")
    with (report_dir / "non_text_files.txt").open("w", encoding="utf-8") as f:
        for p in non_text:
            f.write(f"{p}\n")

    print(f"Excluded folders seen: {sorted(excluded_seen)}")
    print(f"Total files listed: {len(files)} (non-text: {len(non_text)}, text: {len(files) - len(non_text)})")
    print(f"Files with hits: {len(files_with_hits)}")
    print(f"Total hits: {len(hits)}")
    print("Hits per top-level folder:")
    for folder, cnt in folder_counts.most_common():
        print(f"  {folder}: {cnt}")

    if args.ci and hits:
        print("CI FAIL: Disallowed CJK text found. See .cjk-report/hits.tsv", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
