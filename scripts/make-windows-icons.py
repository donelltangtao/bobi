#!/usr/bin/env python3
"""Bobi's Windows icons, made from the Mac app icon (scripts/make-icons.swift draws it).

    python3 scripts/make-windows-icons.py    # writes windows/src-tauri/icons/{32x32,128x128,128x128@2x,icon}.png, icon.ico

Needs macOS (sips). The .ico holds PNG images at 16, 24, 32, 48, 64, 128 and 256 px.
"""
import struct, subprocess, tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "Bobi/Assets.xcassets/AppIcon.appiconset/icon_512x512@2x.png"
OUT = ROOT / "windows/src-tauri/icons"

def png(size: int, dest: Path):
    subprocess.run(["sips", "-z", str(size), str(size), str(SRC), "--out", str(dest)], check=True, capture_output=True)

OUT.mkdir(parents=True, exist_ok=True)
for name, size in [("32x32.png", 32), ("128x128.png", 128), ("128x128@2x.png", 256), ("icon.png", 512)]:
    png(size, OUT / name)

with tempfile.TemporaryDirectory() as tmp:
    images = []
    for s in [16, 24, 32, 48, 64, 128, 256]:
        p = Path(tmp) / f"{s}.png"; png(s, p); images.append((s, p.read_bytes()))
    header = struct.pack("<HHH", 0, 1, len(images))
    offset = 6 + 16 * len(images)
    entries, blobs = b"", b""
    for s, data in images:
        entries += struct.pack("<BBBBHHII", s % 256, s % 256, 0, 0, 1, 32, len(data), offset)
        offset += len(data); blobs += data
    (OUT / "icon.ico").write_bytes(header + entries + blobs)
print("windows icons written")
