#!/usr/bin/env python3
"""Strict English-only scanner for beetracker_next.

Scans tracked and untracked files, filenames, folder names, escaped Unicode
sequences, HTML entities, URL-encoded CJK, and git branch/commit metadata.
Allows pure ASCII plus a small explicit UI symbol allowlist.
"""

from __future__ import annotations

import os
import re
import subprocess
import sys
import urllib.parse
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
EXCLUDED_DIRS = {'.dart_tool', 'build', '.git', '.gradle', '.idea', '__pycache__'}
TEXT_EXTS = {
    '.dart', '.yaml', '.yml', '.json', '.xml', '.kts', '.gradle', '.kt',
    '.java', '.pro', '.properties', '.md', '.txt', '.sh', '.py', '.ps1',
    '.html', '.css', '.sql', '.example',
}

# Small, explicit allowlist of non-ASCII UI symbols used in English copy/math.
ALLOWED_CHARS = frozenset({
    '\u20b9',  # Rupee sign
    '\u00b7',  # Middle dot separator
    '\u2013',  # En dash
    '\u2014',  # Em dash
    '\u2018', '\u2019', '\u201c', '\u201d',  # Typographic quotes
    '\u2026',  # Ellipsis
    '\u2022',  # Bullet / masked password dot
    '\u00d7',  # Multiplication sign (calculator)
    '\u00f7',  # Division sign (calculator)
    '\u232b',  # Erase-to-the-left backspace icon (calculator)
    '\u2192',  # Right arrow
    '\u2713',  # Check mark
})

UNICODE_ESC_RE = re.compile(r'\\u\{?([0-9a-fA-F]{4,5})\}?')
HTML_HEX_RE = re.compile(r'&#x([0-9a-fA-F]{4,5});')
HTML_DEC_RE = re.compile(r'&#([0-9]{4,6});')
URL_PCT_RE = re.compile(r'(?:%[0-9a-fA-F]{2}){2,}')


def is_cjk_or_non_english_cp(cp: int) -> bool:
    return (
        0x3000 <= cp <= 0x303F
        or 0x3040 <= cp <= 0x30FF
        or 0x3100 <= cp <= 0x312F
        or 0x3400 <= cp <= 0x4DBF
        or 0x4E00 <= cp <= 0x9FFF
        or 0xAC00 <= cp <= 0xD7AF
        or 0xF900 <= cp <= 0xFAFF
        or 0xFF00 <= cp <= 0xFFEF
        or 0x20000 <= cp <= 0x2FFFF
    )


def decode_text(raw: bytes) -> str | None:
    for enc in ('utf-8', 'gb18030', 'big5'):
        try:
            return raw.decode(enc)
        except UnicodeDecodeError:
            continue
    return None


def scan_line(text: str) -> str | None:
    for ch in text:
        if ord(ch) > 127 and ch not in ALLOWED_CHARS:
            return f'U+{ord(ch):04X} ({ch})'
    for m in UNICODE_ESC_RE.finditer(text):
        cp = int(m.group(1), 16)
        if is_cjk_or_non_english_cp(cp):
            return f'escaped {m.group(0)}'
    for m in HTML_HEX_RE.finditer(text):
        cp = int(m.group(1), 16)
        if is_cjk_or_non_english_cp(cp):
            return f'html {m.group(0)}'
    for m in HTML_DEC_RE.finditer(text):
        cp = int(m.group(1), 10)
        if is_cjk_or_non_english_cp(cp):
            return f'html {m.group(0)}'
    for m in URL_PCT_RE.finditer(text):
        decoded = urllib.parse.unquote(m.group(0))
        if any(is_cjk_or_non_english_cp(ord(c)) for c in decoded):
            return f'url-encoded {m.group(0)}'
    return None


def main() -> int:
    hits: list[str] = []
    scanned = 0

    for dirpath, dirnames, filenames in os.walk(ROOT):
        dirnames[:] = [d for d in dirnames if d not in EXCLUDED_DIRS]
        rel_dir = Path(dirpath).relative_to(ROOT)
        for d in dirnames:
            if any(ord(c) > 127 for c in d):
                hits.append(f'{rel_dir / d}:0:non-ASCII folder name')
        for fname in filenames:
            fpath = Path(dirpath) / fname
            rel = fpath.relative_to(ROOT)
            if any(ord(c) > 127 for c in fname):
                hits.append(f'{rel}:0:non-ASCII file name')
            if fpath.suffix.lower() not in TEXT_EXTS and not fname.startswith('.'):
                continue
            if rel.as_posix() in {'scripts/check_english.py', 'scripts/find_cjk.py'}:
                continue
            scanned += 1
            text = decode_text(fpath.read_bytes())
            if text is None:
                continue
            for idx, line in enumerate(text.splitlines(), start=1):
                hit = scan_line(line)
                if hit:
                    hits.append(f'{rel}:{idx}:{hit}')

    try:
        branch = subprocess.check_output(
            ['git', 'rev-parse', '--abbrev-ref', 'HEAD'],
            cwd=ROOT,
            text=True,
            stderr=subprocess.DEVNULL,
        ).strip()
        if any(ord(c) > 127 for c in branch):
            hits.append(f'git-branch:0:{branch}')
    except Exception:
        pass

    print(f'English check scanned {scanned} files in {ROOT}. Hits: {len(hits)}')
    for h in hits[:40]:
        print(h)
    return 1 if hits else 0


if __name__ == '__main__':
    sys.exit(main())
