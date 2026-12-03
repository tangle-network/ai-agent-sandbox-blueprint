#!/usr/bin/env python3
"""Remove tar@8-incompatible `gzip:` options from extract/create call sites.

tar 8 auto-detects gzip from magic bytes for file-based archives; the `gzip`
option was removed. Walk a source/runtime tree and drop those properties.
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

# Match gzip property lines inside object literals, including trailing commas.
PROP = re.compile(
    r"^[ \t]*gzip\s*:\s*(?:true|false|params\.tarGzip)\s*,?[ \t]*\n",
    re.MULTILINE,
)


def main(roots: list[str]) -> None:
    changed = 0
    for root in roots:
        base = Path(root)
        if not base.exists():
            continue
        for path in base.rglob("*"):
            if not path.is_file():
                continue
            if path.suffix not in {".js", ".mjs", ".cjs", ".ts"}:
                continue
            text = path.read_text(encoding="utf-8", errors="replace")
            new, n = PROP.subn("", text)
            if n:
                path.write_text(new, encoding="utf-8")
                changed += n
                print(f"stripped {n} gzip option(s) from {path}")
    print(f"STRIP_DONE changes={changed}")


if __name__ == "__main__":
    main(sys.argv[1:] or ["."])
