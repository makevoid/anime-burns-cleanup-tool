#!/usr/bin/env python3
"""Build the app icon from a generated 1024x1024 artwork PNG.

Crops the artwork's tile, re-masks it with a clean macOS rounded-square
(824 px tile on a 1024 canvas, transparent outside), then writes
Xcode/Assets.xcassets/AppIcon.appiconset/* and Xcode/AppIcon.icns.

Usage: scripts/make-app-icon.py ARTWORK.png [--crop LEFT TOP SIZE]
Requires Pillow and macOS iconutil.
"""
import argparse, json, pathlib, shutil, subprocess, tempfile
from PIL import Image, ImageDraw

ROOT = pathlib.Path(__file__).resolve().parent.parent
APPICON = ROOT / "Xcode/Assets.xcassets/AppIcon.appiconset"
ICNS = ROOT / "Xcode/AppIcon.icns"
CANVAS, TILE, RADIUS, SS = 1024, 824, 185, 4

ap = argparse.ArgumentParser()
ap.add_argument("artwork")
ap.add_argument("--crop", nargs=3, type=int, default=[72, 72, 880], metavar=("LEFT", "TOP", "SIZE"))
a = ap.parse_args()

left, top, size = a.crop
art = Image.open(a.artwork).convert("RGBA").crop((left, top, left + size, top + size))
art = art.resize((TILE, TILE), Image.LANCZOS)

mask = Image.new("L", (TILE * SS, TILE * SS), 0)
ImageDraw.Draw(mask).rounded_rectangle((0, 0, TILE * SS - 1, TILE * SS - 1), RADIUS * SS, fill=255)
art.putalpha(mask.resize((TILE, TILE), Image.LANCZOS))

master = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))
off = (CANVAS - TILE) // 2
master.alpha_composite(art, (off, off))

images = []
with tempfile.TemporaryDirectory() as tmp:
    iconset = pathlib.Path(tmp) / "AppIcon.iconset"
    iconset.mkdir()
    for pt in (16, 32, 128, 256, 512):
        for scale in (1, 2):
            name = f"icon_{pt}x{pt}{'@2x' if scale == 2 else ''}.png"
            px = pt * scale
            img = master if px == CANVAS else master.resize((px, px), Image.LANCZOS)
            img.save(iconset / name)
            images.append({"filename": name, "idiom": "mac", "size": f"{pt}x{pt}", "scale": f"{scale}x"})
    for old in APPICON.glob("*.png"):
        old.unlink()
    for f in iconset.iterdir():
        shutil.copy(f, APPICON / f.name)
    subprocess.run(["iconutil", "-c", "icns", str(iconset), "-o", str(ICNS)], check=True)

(APPICON / "Contents.json").write_text(json.dumps(
    {"images": images, "info": {"author": "xcode", "version": 1}}, indent=2) + "\n")
print(f"Wrote {APPICON} and {ICNS}")
