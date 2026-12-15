"""Downloads the CC0 textures the rover cabin uses and packs them for the game.

    python art/textures/fetch_cabin_textures.py

Sources are all CC0 from ambientCG (https://ambientcg.com). Results go to
game/art/rover/textures/ at 1024 px (512 for the small-detail ones), and
game/art/rover/textures/CREDITS.md lists every source.

Packed maps:
- worn_paint_mask.png: R where paint has worn through (from PaintedMetal004's
  metalness), G roughness, B a grey paint-variation layer. The game tints it, so
  one map serves the gunmetal cabin, the white hull and the purple cab.
- glass_grime.png: R smears, G fine scratches, for the windows and screens.
"""

import io
import os
import sys
import urllib.request
import zipfile

from PIL import Image, ImageOps

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.normpath(os.path.join(HERE, "..", "..", "game", "art", "rover", "textures"))
CACHE = os.path.join(os.path.expanduser("~"), ".cache", "shellbound-textures")

# asset id -> (what it is used for, maps to copy, size)
COPY = {
    "Plastic006": ("dash and trim plastic", ["Color", "Roughness", "NormalGL"], 512),
    "Rubber004": ("rubber seals, grips, glare shield", ["Color", "Roughness", "NormalGL"], 512),
    "DiamondPlate001": ("floor plate", ["Color", "Roughness", "NormalGL", "Metalness"], 1024),
    "Leather026": ("seats, wheel rim, arm rests", ["Color", "Roughness", "NormalGL"], 512),
    "Fabric030": ("headliner and seat inserts", ["Color", "NormalGL"], 512),
    "Metal032": ("bare metal: rivets, hinges, handles", ["Color", "Roughness", "NormalGL"], 512),
    "SurfaceImperfections003": ("grime overlay", ["Color"], 1024),
}
PAINT = "PaintedMetal004"
SMEAR = "Smear005"
SCRATCH = "Scratches004"


def fetch(asset):
    os.makedirs(CACHE, exist_ok=True)
    path = os.path.join(CACHE, f"{asset}_1K-JPG.zip")
    if not os.path.exists(path):
        url = f"https://ambientcg.com/get?file={asset}_1K-JPG.zip"
        print("downloading", url)
        req = urllib.request.Request(url, headers={"User-Agent": "shellbound-texture-fetch"})
        with urllib.request.urlopen(req) as r, open(path, "wb") as f:
            f.write(r.read())
    return zipfile.ZipFile(path)


def load(asset, kind):
    z = fetch(asset)
    name = next(n for n in z.namelist() if n.endswith(f"_{kind}.jpg"))
    return Image.open(io.BytesIO(z.read(name)))


def main():
    os.makedirs(OUT, exist_ok=True)
    credits = ["# Rover cabin textures", "",
               "All CC0 (public domain) from ambientCG, https://ambientcg.com.", ""]
    for asset, (use, kinds, size) in COPY.items():
        for kind in kinds:
            im = load(asset, kind)
            im = im.convert("RGB") if kind in ("Color", "NormalGL") else im.convert("L")
            im = im.resize((size, size), Image.LANCZOS)
            im.save(os.path.join(OUT, f"{asset.lower()}_{kind.lower()}.jpg"), quality=90)
        credits.append(f"- {asset}: {use}")

    wear = load(PAINT, "Metalness").convert("L").resize((1024, 1024), Image.LANCZOS)
    rough = load(PAINT, "Roughness").convert("L").resize((1024, 1024), Image.LANCZOS)
    # The source is red paint: its red channel carries the paint's own variation.
    detail = load(PAINT, "Color").convert("RGB").resize((1024, 1024), Image.LANCZOS).split()[0]
    detail = ImageOps.autocontrast(detail, cutoff=2)
    Image.merge("RGB", (wear, rough, detail)).save(os.path.join(OUT, "worn_paint_mask.png"))
    load(PAINT, "NormalGL").convert("RGB").resize((1024, 1024), Image.LANCZOS).save(
        os.path.join(OUT, "worn_paint_normal.jpg"), quality=90)
    credits.append(f"- {PAINT}: worn paint mask and normal (packed into worn_paint_mask.png)")

    smear = load(SMEAR, "Color").convert("L").resize((1024, 1024), Image.LANCZOS)
    scratch = load(SCRATCH, "Color").convert("L").resize((1024, 1024), Image.LANCZOS)
    black = Image.new("L", (1024, 1024), 0)
    Image.merge("RGB", (smear, scratch, black)).save(os.path.join(OUT, "glass_grime.png"))
    credits.append(f"- {SMEAR}, {SCRATCH}: window smears and scratches (packed into glass_grime.png)")

    with open(os.path.join(OUT, "CREDITS.md"), "w") as f:
        f.write("\n".join(credits) + "\n")
    print("wrote", OUT)


if __name__ == "__main__":
    sys.exit(main())
