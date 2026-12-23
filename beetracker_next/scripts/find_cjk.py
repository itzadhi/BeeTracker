#!/usr/bin/env python3
"""Scan beetracker_next for any CJK text, escapes, filenames, or git metadata."""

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

CJK_RE = re.compile(
    r'[\u3000-\u303F\u3040-\u30FF\u3100-\u312F\u3400-\u4DBF'
    r'\u4E00-\u9FFF\uAC00-\uD7AF\uF900-\uFAFF\uFF00-\uFFEF]'
)
UNICODE_ESC_RE = re.compile(r'\\u\{?([0-9a-fA-F]{4,5})\}?')
HTML_HEX_RE = re.compile(r'&#x([0-9a-fA-F]{4,5});')
HTML_DEC_RE = re.compile(r'&#([0-9]{4,6});')
URL_PCT_RE = re.compile(r'(?:%[0-9a-fA-F]{2}){2,}')


def is_cjk_codepoint(cp: int) -> bool:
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
    m = CJK_RE.search(text)
    if m:
        return m.group(0)
    for m in UNICODE_ESC_RE.finditer(text):
        if is_cjk_codepoint(int(m.group(1), 16)):
            return m.group(0)
    for m in HTML_HEX_RE.finditer(text):
        if is_cjk_codepoint(int(m.group(1), 16)):
            return m.group(0)
    for m in HTML_DEC_RE.finditer(text):
        if is_cjk_codepoint(int(m.group(1), 10)):
            return m.group(0)
    for m in URL_PCT_RE.finditer(text):
        decoded = urllib.parse.unquote(m.group(0))
        if CJK_RE.search(decoded):
            return m.group(0)
    return None


def main() -> int:
    hits: list[str] = []
    scanned_files = 0

    for dirpath, dirnames, filenames in os.walk(ROOT):
        dirnames[:] = [d for d in dirnames if d not in EXCLUDED_DIRS]
        rel_dir = Path(dirpath).relative_to(ROOT)
        for d in dirnames:
            if CJK_RE.search(d):
                hits.append(f'{rel_dir / d}:0:CJK folder name')

        for fname in filenames:
            fpath = Path(dirpath) / fname
            rel = fpath.relative_to(ROOT)
            if CJK_RE.search(fname):
                hits.append(f'{rel}:0:CJK file name')
            if fpath.suffix.lower() not in TEXT_EXTS and not fname.startswith('.'):
                continue
            if rel.as_posix() == 'scripts/find_cjk.py':
                continue
            scanned_files += 1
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
        if CJK_RE.search(branch):
            hits.append(f'git-branch:0:{branch}')
    except Exception:
        pass

    print(f'Scanned {scanned_files} files in {ROOT}. Hits: {len(hits)}')
    for h in hits[:50]:
        print(h)
    return 1 if hits else 0


if __name__ == '__main__':
    sys.exit(main())
