#!/usr/bin/env python3
"""Makes every icon file from assets/logo-1024.png (1024 x 1024, transparent outside the tile).

    pip install Pillow
    python3 scripts/make-icons.py

To change the logo, edit assets/logo.svg, export it to assets/logo-1024.png
(any browser, Inkscape or rsvg-convert will do), then run this script.
"""
import os
from PIL import Image

root = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
src = Image.open(os.path.join(root, "assets", "logo-1024.png")).convert("RGBA")
assert src.size == (1024, 1024), "assets/logo-1024.png must be 1024 x 1024"

# Mac: build.sh turns this into an .icns (keeps the transparent margin).
src.save(os.path.join(root, "mac", "Resources", "icon.png"))
src.save(os.path.join(root, "mac", "Resources", "AppIcon.icns"))

# Windows: the tile only, no margin.
tile = src.crop((100, 100, 924, 924))
assets = os.path.join(root, "windows", "Pixmark", "Assets")
tile.resize((512, 512), Image.LANCZOS).save(os.path.join(assets, "icon.png"))
tile.save(os.path.join(assets, "pixmark.ico"),
          sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)])
print("Icons written.")
