#!/usr/bin/env python3
"""Fail a claims-enabled build when the Chinese PDF font is missing or damaged."""

from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]
FONT = ROOT / "assets" / "fonts" / "NotoSansSC-Regular.ttf"
LICENSE = ROOT / "assets" / "fonts" / "OFL.txt"
PUBSPEC = ROOT / "pubspec.yaml"


def main() -> int:
    errors: list[str] = []
    font_dir = FONT.parent
    names = {p.name for p in font_dir.iterdir()} if font_dir.is_dir() else set()
    if FONT.name not in names:
        errors.append(f"missing {FONT.relative_to(ROOT)}")
    elif not FONT.is_file():
        errors.append(f"missing {FONT.relative_to(ROOT)}")
    else:
        size = FONT.stat().st_size
        if size < 100_000:
            errors.append(f"{FONT.name} is too small ({size} bytes)")
        header = FONT.read_bytes()[:4]
        if header not in (b"\x00\x01\x00\x00", b"OTTO", b"true"):
            errors.append(f"{FONT.name} is not a usable TTF/OTF")
    if not LICENSE.is_file():
        errors.append("missing assets/fonts/OFL.txt")
    text = PUBSPEC.read_text(encoding="utf-8")
    if "assets/fonts/" not in text or "NotoSansSC-Regular.ttf" not in text:
        errors.append("pubspec.yaml does not declare the claims PDF font")
    if errors:
        print("理赔字体预检失败：")
        for item in errors:
            print(f"- {item}")
        return 1
    print(f"理赔字体预检通过：{FONT.name} {FONT.stat().st_size} bytes")
    return 0


if __name__ == "__main__":
    sys.exit(main())
