#!/usr/bin/env python3
"""Puts the pictures of How it works into the app: guide-pictures.py <folder with name-day.png and name-night.png>
Take them first with Tools/sim-pictures.sh. Each is cut to the part that matters (shares of the screen: left, top,
right, bottom) and made small. The numbered circles sit in GuideView.swift (`GuidePicture.marks`)."""
import json, os, sys
from PIL import Image
CUT = {   # guide part: (picture, left, top, right, bottom)
    "home": ("home", 0, 0.13, 1, 0.91),
    "film": ("film", 0, 0.07, 1, 0.96),
    "clip": ("clip", 0, 0.13, 1, 0.97),
    "marks": ("lines", 0, 0.13, 1, 0.97),
    "figure": ("figure", 0, 0.13, 1, 0.97),
    "beside": ("beside", 0, 0.13, 1, 0.97),
    "together": ("togetheron", 0, 0.13, 1, 0.56),
    "opinion": ("opinion", 0, 0.07, 1, 0.32),
    "data": ("offered", 0, 0.13, 1, 0.578),
}
src = sys.argv[1]
assets = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "App", "Resources", "Assets.xcassets")
for part, (name, l, t, r, b) in CUT.items():
    if not os.path.exists(os.path.join(src, f"{name}-day.png")): print("missing:", name); continue
    to = os.path.join(assets, f"guide-{part}.imageset"); os.makedirs(to, exist_ok=True)
    for look in ("day", "night"):
        im = Image.open(os.path.join(src, f"{name}-{look}.png")).convert("RGB")
        w, h = im.size
        im = im.crop((int(l * w), int(t * h), int(r * w), int(b * h)))
        im = im.resize((720, round(720 * im.height / im.width)), Image.LANCZOS)
        im.save(os.path.join(to, look + ".jpg"), quality=82, optimize=True)
    json.dump({"images": [{"idiom": "universal", "filename": "day.jpg"},
                          {"idiom": "universal", "filename": "night.jpg", "appearances": [{"appearance": "luminosity", "value": "dark"}]}],
               "info": {"author": "xcode", "version": 1}}, open(os.path.join(to, "Contents.json"), "w"), indent=2)
    print(part, im.size)
