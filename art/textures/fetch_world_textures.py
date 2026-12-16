"""Downloads the CC0 textures the world's props use (containers, sheds, tanks, halls,
gantry robots, rails, shelters) and packs them for the game.

    python art/textures/fetch_world_textures.py

Sources are all CC0 from ambientCG (https://ambientcg.com). Results go to
game/art/world/textures/ at 1024 px, each with an .import file that asks Godot for
VRAM compression and mipmaps (these surfaces are seen from kilometres away), and
game/art/world/textures/CREDITS.md lists every source.

Packed maps (the shader tints them, so one map serves many colours):
- cladding.png      R grey detail, G roughness, B screw/seam mask   (CorrugatedSteel007A)
- cladding_n.png    its normal map
- paint_wear.png    R where paint has flaked to rust, G roughness, B paint variation
                    (PaintedMetal006: green paint over rust)
- paint_wear_n.png
- plates.png        RGB colour, A roughness (MetalPlates013: riveted steel)
- plates_n.png
- concrete.png      RGB colour, A roughness (Concrete047A)
- concrete_n.png
- rust.png          RGB colour, A roughness (Rust004)
- streaks.png       R rain/rust streak mask running down (Leaking003's opacity)
- hazard.png        RGB colour, A roughness (PaintedMetal016: worn hazard stripes)
- perforated.png    RGB colour, A opacity  (SheetMetal004: perforated walkway plate)
"""

import io
import os

from PIL import Image, ImageChops, ImageFilter, ImageOps

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.normpath(os.path.join(HERE, "..", "..", "game", "art", "world", "textures"))
CACHE = os.path.join(os.path.expanduser("~"), ".cache", "shellbound-textures")
SIZE = 1024

IMPORT = """[remap]

importer="texture"
type="CompressedTexture2D"

[params]

compress/mode=2
compress/high_quality=false
compress/normal_map={normal}
mipmaps/generate=true
detect_3d/compress_to=0
roughness/mode=0
process/fix_alpha_border=true
"""


def fetch(asset):
    import urllib.request
    import zipfile
    os.makedirs(CACHE, exist_ok=True)
    path = os.path.join(CACHE, f"{asset}_1K-JPG.zip")
    if not os.path.exists(path):
        url = f"https://ambientcg.com/get?file={asset}_1K-JPG.zip"
        print("downloading", url)
        req = urllib.request.Request(url, headers={"User-Agent": "shellbound-texture-fetch"})
        with urllib.request.urlopen(req) as r, open(path, "wb") as f:
            f.write(r.read())
    return zipfile.ZipFile(path)


def load(asset, kind, mode="RGB"):
    z = fetch(asset)
    name = next(n for n in z.namelist() if n.endswith(f"_{kind}.jpg"))
    return Image.open(io.BytesIO(z.read(name))).convert(mode).resize((SIZE, SIZE), Image.LANCZOS)


def save(img, name, normal=False):
    path = os.path.join(OUT, name)
    img.save(path)
    with open(path + ".import", "w") as f:
        f.write(IMPORT.format(normal=1 if normal else 0))
    print("wrote", path)


def grey(img):
    return ImageOps.autocontrast(img.convert("L"), cutoff=1)


def main():
    os.makedirs(OUT, exist_ok=True)
    credits = ["# World prop textures", "",
               "All CC0 (public domain) from ambientCG, https://ambientcg.com.", ""]

    # Cladding: trapezoid sheet with screw rows. Grey detail from the colour, screws and
    # seams from where the displacement dips.
    a = "CorrugatedSteel007A"
    col = grey(load(a, "Color"))
    rough = load(a, "Roughness", "L")
    disp = load(a, "Displacement", "L")
    seams = ImageOps.invert(ImageOps.autocontrast(disp, cutoff=2)).point(lambda v: 255 if v > 200 else 0)
    save(Image.merge("RGB", (col, rough, seams.filter(ImageFilter.MaxFilter(3)))), "cladding.png")
    save(load(a, "NormalGL"), "cladding_n.png", True)
    credits.append(f"- {a}: shed and hall cladding")

    # Paint wear: green paint over rust. Rust is where red beats green.
    a = "PaintedMetal006"
    c = load(a, "Color")
    r, g, b = c.split()
    rust = ImageChops.subtract(r, g, scale=1.0, offset=0)
    rust = ImageOps.autocontrast(rust, cutoff=1).filter(ImageFilter.GaussianBlur(1.2))
    variation = ImageOps.autocontrast(g, cutoff=2)
    save(Image.merge("RGB", (rust, load(a, "Roughness", "L"), variation)), "paint_wear.png")
    save(load(a, "NormalGL"), "paint_wear_n.png", True)
    credits.append(f"- {a}: chipped paint mask for containers, robots, tanks")

    for a, name, use in (("MetalPlates013", "plates", "riveted steel plate: robots, oven walls"),
                         ("Concrete047A", "concrete", "concrete: rail beds, plinths, shelters"),
                         ("Rust004", "rust", "rust colour under flaked paint")):
        rgba = load(a, "Color")
        rgba.putalpha(load(a, "Roughness", "L"))
        save(rgba, f"{name}.png")
        if name != "rust":
            save(load(a, "NormalGL"), f"{name}_n.png", True)
        credits.append(f"- {a}: {use}")

    a = "Leaking003"
    save(ImageOps.autocontrast(load(a, "Opacity", "L"), cutoff=1).convert("RGB"), "streaks.png")
    credits.append(f"- {a}: streaks running down walls")

    a = "PaintedMetal016"
    rgba = load(a, "Color")
    rgba.putalpha(load(a, "Roughness", "L"))
    save(rgba, "hazard.png")
    credits.append(f"- {a}: hazard stripes")

    a = "SheetMetal004"
    rgba = load(a, "Color")
    rgba.putalpha(load(a, "Opacity", "L"))
    save(rgba, "perforated.png")
    credits.append(f"- {a}: perforated walkway plate")

    credits += ["", "Packed by art/textures/fetch_world_textures.py.", ""]
    with open(os.path.join(OUT, "CREDITS.md"), "w") as f:
        f.write("\n".join(credits))


if __name__ == "__main__":
    main()
