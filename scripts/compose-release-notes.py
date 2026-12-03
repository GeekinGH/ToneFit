#!/usr/bin/env python3
"""Compose the GitHub Release body from RELEASE_NOTES.md.

The release body used to live inside the workflow file. It was written for one
version, then silently reused by the next tag: v2.1.2 would have shipped v2.1.1
notes, including a claim that had since been proven wrong. The prose now lives
in RELEASE_NOTES.md, and this script refuses to publish if that file was not
brought forward with the tag.

The first line must be exactly `## v<version>`. The trailing
`<!-- build-info -->` placeholder is replaced with the commit, build time and
artifact hash, which are only known at build time.

Usage (CI):
    TAG=v2.1.2 GITHUB_SHA=... BUILT=... SIZE=... SHA256=... \
        python3 scripts/compose-release-notes.py

Usage (local pre-check, no tag needed):
    python3 scripts/compose-release-notes.py --check v2.1.2
"""

from __future__ import annotations

import os
import pathlib
import sys

NOTES = pathlib.Path("RELEASE_NOTES.md")
PLACEHOLDER = "<!-- build-info -->"


def first_line(text: str) -> str:
    for line in text.splitlines():
        if line.strip():
            return line.rstrip()
    return ""


def check(tag: str, text: str) -> str | None:
    """Return an error message, or None when the notes match the tag."""
    expected = f"## {tag}"
    actual = first_line(text)
    if actual == expected:
        return None
    return (
        f"RELEASE_NOTES.md starts with {actual!r}, expected {expected!r}.\n"
        "Update RELEASE_NOTES.md for this release before tagging: the first line "
        "must name the version being published."
    )


def main() -> int:
    text = NOTES.read_text(encoding="utf-8")

    if len(sys.argv) == 3 and sys.argv[1] == "--check":
        error = check(sys.argv[2], text)
        if error:
            print(error, file=sys.stderr)
            return 1
        print(f"release notes match {sys.argv[2]}")
        return 0

    tag = os.environ.get("TAG", "")
    if not tag:
        print("TAG is not set", file=sys.stderr)
        return 1

    error = check(tag, text)
    if error:
        print(error, file=sys.stderr)
        return 1

    missing = [k for k in ("GITHUB_SHA", "BUILT", "SIZE", "SHA256") if not os.environ.get(k)]
    if missing:
        print(f"missing build info: {', '.join(missing)}", file=sys.stderr)
        return 1

    info = (
        "**Build info — use this to verify you have the latest file:**\n\n"
        f"- Commit: `{os.environ['GITHUB_SHA']}`\n"
        f"- Built (UTC): {os.environ['BUILT']}\n"
        f"- ToneZero: {os.environ['SIZE']} bytes, SHA-256 `{os.environ['SHA256']}`"
    )
    if PLACEHOLDER not in text:
        print(f"{PLACEHOLDER} is missing from RELEASE_NOTES.md", file=sys.stderr)
        return 1

    body = text.replace(PLACEHOLDER, info).rstrip() + "\n"
    out = pathlib.Path(os.environ["RUNNER_TEMP"]) / "release-notes.md"
    out.write_text(body, encoding="utf-8")
    print(f"wrote {out} for {tag}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
