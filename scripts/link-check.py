#!/usr/bin/env python3
"""link-check.py — validate relative links in Markdown.

Scans `*.md` under the repo (skipping build/VCS/vendor dirs), ignores fenced
code and inline code, and fails when a relative target does not exist.

Usage:
  link-check.sh [--path DIR] [--json] [--warn] [--exclude GLOB ...]
"""
from __future__ import annotations

import argparse
import fnmatch
import json
import re
import sys
from pathlib import Path
from urllib.parse import unquote

SKIP_DIRS = {".git", "node_modules", "build", ".gradle", ".gradle-home",
             "dist", "target", "__pycache__", ".sdlc", ".idea", ".vscode"}
SCHEMES = ("http://", "https://", "mailto:", "tel:", "data:", "javascript:", "//")
LINK_RE = re.compile(r"!?\[[^\]]*\]\(\s*([^)\s]+)(?:\s+\"[^\"]*\")?\s*\)")
HREF_RE = re.compile(r"""href\s*=\s*["']([^"']+)["']""", re.I)


def strip_code(text: str) -> str:
    text = re.sub(r"```.*?```", "", text, flags=re.S)
    text = re.sub(r"~~~.*?~~~", "", text, flags=re.S)
    return re.sub(r"`[^`]*`", "", text)


def skipped(target: str) -> bool:
    t = target.strip()
    if not t or t.startswith("#"):
        return True
    if t.startswith(SCHEMES):
        return True
    if t.startswith("<") or t.startswith("{"):
        return True
    return any(ch in t for ch in ("{{", "}}"))


def resolve(md: Path, root: Path, target: str) -> Path:
    t = unquote(target.split("#", 1)[0].split("?", 1)[0])
    return (root / t.lstrip("/")) if t.startswith("/") else (md.parent / t)


def check_file(md: Path, root: Path) -> list[dict]:
    text = strip_code(md.read_text(errors="replace"))
    broken = []
    for pattern in (LINK_RE, HREF_RE):
        for m in pattern.finditer(text):
            target = m.group(1).strip()
            if skipped(target):
                continue
            path = resolve(md, root, target)
            try:
                ok = path.exists()
            except OSError:
                ok = False
            if not ok:
                line = text.count("\n", 0, m.start()) + 1
                broken.append({"file": str(md.relative_to(root)), "line": line, "target": target})
    return broken


def collect(root: Path, start: Path, excludes: list[str]) -> list[Path]:
    files = []
    for p in start.rglob("*.md"):
        if any(part in SKIP_DIRS for part in p.parts):
            continue
        rel = str(p.relative_to(root))
        if any(fnmatch.fnmatch(rel, pat) for pat in excludes):
            continue
        files.append(p)
    return sorted(files)


def main() -> int:
    ap = argparse.ArgumentParser(description="Validate relative Markdown links")
    ap.add_argument("--path", default=".")
    ap.add_argument("--json", action="store_true")
    ap.add_argument("--warn", action="store_true", help="report but exit 0")
    ap.add_argument("--exclude", action="append", default=[])
    args = ap.parse_args()

    root = Path.cwd().resolve()
    start = (root / args.path).resolve()
    if not start.exists():
        print(f"link-check: path not found: {args.path}", file=sys.stderr)
        return 2

    files = collect(root, start, args.exclude)
    broken: list[dict] = []
    for md in files:
        broken.extend(check_file(md, root))

    ok = not broken
    if args.json:
        print(json.dumps({"schema": "sdlc/link-check/v1", "root": str(root),
                          "files": len(files), "broken": broken, "ok": ok},
                         indent=2, ensure_ascii=False))
    else:
        for b in broken:
            print(f"{b['file']}:{b['line']}: broken link -> {b['target']}")
        print(f"link-check: {len(files)} files, {len(broken)} broken links")
    if broken and not args.warn:
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
