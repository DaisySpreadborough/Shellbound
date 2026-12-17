"""Builds the roadside set dressing and exports it to game/art/world/site_props.glb: the
bipedal work robots that mill about the region (two silhouettes, boxy and rounded, each
in jointed parts the game animates) and the industrial equipment their work sites are
made of.

Run it like world_props.py (whose helpers and material slots it shares):
    python art/blender/site_props.py            # with `pip install bpy==5.2.*`
    python art/blender/site_props.py --no-bake  # skip ambient occlusion (fast)

The game picks meshes out by name (PropLibrary: prefixes "Walker" and "Site").

Walkers. Each robot is eight parts, every one with its origin on the joint it turns
about, +Z forward, +Y up, standing at full size (the game scales them). The joint
layout the game relies on is in systems/region/walker.gd (Walker.RIGS); keep the two in
step:
- Walker<Kind>Hips (origin at the hip axis), Walker<Kind>Torso (origin at the waist),
  Walker<Kind>Head (origin at the neck), Walker<Kind>Eyes (same origin as the head; the
  game lights it), Walker<Kind>Thigh (origin at the hip joint, hangs down -Y),
  Walker<Kind>Shin (origin at the knee), Walker<Kind>Foot (origin at the ankle),
  Walker<Kind>UpperArm (origin at the shoulder), Walker<Kind>Forearm (origin at the
  elbow). Kind is Box or Round.
- Paint is the w_bot slot, which the game tints per robot.

Equipment, every piece standing on y 0, centred on x/z, front at +Z:
- SiteForklift (1.3 x 2.3 x 3.4), SiteReel (cable drum on its rim, axis along X, 2.4
  across), SiteDrums (pallet of four drums), SiteGenerator (genset skid, 5.2 x 2.6 x 2.2),
  SiteLightMast (towable mast, lamps 9 m up facing +Z), SitePipes (stacked pipes 12 m
  along X), SiteCabin (site office, 9 x 3 x 3.2), SiteBarrier (4 m jersey barrier along
  X), SiteScaffold (2.6 x 8 x 2.6 tower), SiteCrates (wrapped pallets, two high),
  SiteTransformer (on a plinth), SiteSkip (scrap skip, 4.2 along X), SiteGasCage (gas
  bottle cage), SiteCharger (the robots' charging stall, 3.4 wide, 6.2 high, open at +Z).
- Painted bodies use w_paint, tinted per instance by the game.
"""

import math
import os
import random
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import bpy  # noqa: E402,I001
import bmesh  # noqa: E402
from mathutils import Matrix  # noqa: E402

import rover_cabin as rc  # noqa: E402
from rover_cabin import V, rot_x, rot_y, rot_z  # noqa: E402
import world_props as wp  # noqa: E402  (sets the w_ material slots)
from world_props import Part, box, cyl, tube  # noqa: E402

OUT = os.path.normpath(os.path.join(HERE, "..", "..", "game", "art", "world", "site_props.glb"))
BAKE_AO = "--no-bake" not in sys.argv

# The walkers' paint gets its own slot, so the game can tint it per robot without
# touching the steel and rubber beside it.
rc.MATERIALS["w_bot"] = (0.8, 0.55, 0.2, 0.5, 0.3)
rc.MAT_INDEX = {name: i for i, name in enumerate(rc.MATERIALS)}

XB = rot_z(90).to_3x3()   # a cylinder lying along X
ZB = rot_x(90).to_3x3()   # a cylinder lying along Z


def ball(part, r, pos, mat, scale=(1.0, 1.0, 1.0), segs=16, rings=10, basis=None):
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=segs, v_segments=rings, radius=r)
    bmesh.ops.scale(bm, vec=scale, verts=bm.verts)
    part.add(bm, rc.xform(V(*pos), basis), mat)


def capsule(part, r, length, top, mat, segs=14):
    """A rounded limb hanging from `top` down -Y, `length` between its end centres."""
    x, y, z = top
    cyl(part, r, length, (x, y - length / 2, z), mat, segs=segs)
    ball(part, r, (x, y, z), mat, segs=segs, rings=8)
    ball(part, r, (x, y - length, z), mat, segs=segs, rings=8)


# --- walkers ------------------------------------------------------------------
# Joint layout (keep in step with Walker.RIGS in systems/region/walker.gd):
#                    Box     Round
#   hip_x            0.62    0.50   hips' joints either side of the hips origin
#   thigh            1.10    1.00   hip joint to knee
#   shin             1.15    1.05   knee to ankle
#   ankle            0.31    0.27   ankle above the sole
#   waist_y          0.30    0.28   torso origin above the hips origin
#   shoulder (x, y)  1.05,1.30  0.92,1.25   on the torso
#   neck_y           1.62    1.86   head origin on the torso
#   upper_arm        0.95    0.90   shoulder to elbow
#   forearm          0.85    0.80

def box_hips(p):
    box(p, (1.3, 0.55, 0.8), (0, 0.02, 0), "w_steel", bevel=0.06)
    box(p, (1.0, 0.2, 0.7), (0, 0.38, 0), "w_metal", bevel=0.03)  # waist bearing
    for sx in (-1, 1):
        cyl(p, 0.24, 0.3, (sx * 0.62, 0, 0), "w_bot", basis=XB, segs=16, bevel=0.03)
        cyl(p, 0.12, 0.34, (sx * 0.62, 0, 0), "w_metal", basis=XB, segs=10)
    box(p, (1.32, 0.14, 0.2), (0, -0.2, 0.36), "w_hazard")


def box_torso(p):
    # Chest: a big chamfered block, a darker belly plate, a pack on the back.
    box(p, (1.8, 1.35, 1.1), (0, 0.85, 0), "w_bot", bevel=0.09, segs=2)
    box(p, (1.2, 0.5, 0.12), (0, 0.45, 0.56), "w_steel", bevel=0.03)
    for k in range(4):
        box(p, (0.9, 0.05, 0.04), (0, 0.32 + k * 0.09, 0.63), "w_metal")
    box(p, (1.4, 1.1, 0.5), (0, 0.95, -0.72), "w_steel", bevel=0.06)
    for sx in (-1, 1):
        cyl(p, 0.09, 1.0, (sx * 0.45, 1.0, -1.0), "w_metal", segs=8)  # cooling pipes
    box(p, (0.6, 0.2, 0.08), (0.45, 1.2, 0.56), "w_hazard")
    box(p, (0.18, 0.1, 0.06), (-0.55, 1.28, 0.57), "w_lamp")
    # Shoulder housings and the neck collar.
    for sx in (-1, 1):
        box(p, (0.42, 0.62, 0.72), (sx * 0.98, 1.3, 0), "w_steel", bevel=0.06)
        cyl(p, 0.22, 0.18, (sx * 1.12, 1.3, 0), "w_metal", basis=XB, segs=14)
    cyl(p, 0.3, 0.12, (0, 1.58, 0.05), "w_steel", segs=16)


def box_head(p):
    cyl(p, 0.16, 0.3, (0, 0.1, 0), "w_metal", segs=12)
    box(p, (0.98, 0.58, 0.82), (0, 0.48, 0.04), "w_bot", bevel=0.07, segs=2)
    # A dark visor slot across the face; the eyes sit in it.
    box(p, (0.8, 0.22, 0.1), (0, 0.48, 0.43), "w_glass", bevel=0.02)
    box(p, (0.86, 0.06, 0.14), (0, 0.62, 0.45), "w_steel")  # brow
    box(p, (0.1, 0.32, 0.5), (0.53, 0.46, 0.0), "w_steel", bevel=0.02)  # ear pods
    box(p, (0.1, 0.32, 0.5), (-0.53, 0.46, 0.0), "w_steel", bevel=0.02)
    cyl(p, 0.025, 0.5, (0.32, 0.98, -0.2), "w_metal", segs=6)  # aerial
    ball(p, 0.045, (0.32, 1.24, -0.2), "w_lamp", segs=8, rings=6)


def box_eyes(p):
    for sx in (-1, 1):
        cyl(p, 0.085, 0.05, (sx * 0.2, 0.48, 0.48), "w_lamp", basis=ZB, segs=16)


def box_thigh(p):
    box(p, (0.42, 0.92, 0.52), (0, -0.55, 0), "w_bot", bevel=0.05)
    tube(p, [(0, -0.15, 0.34), (0, -0.95, 0.3)], 0.06, "w_metal", segs=8)  # ram
    cyl(p, 0.22, 0.46, (0, -1.1, 0), "w_steel", basis=XB, segs=16, bevel=0.02)


def box_shin(p):
    box(p, (0.38, 1.0, 0.48), (0, -0.56, 0), "w_bot", bevel=0.05)
    box(p, (0.42, 0.3, 0.52), (0, -0.2, 0.02), "w_steel", bevel=0.04)  # knee guard
    box(p, (0.3, 0.12, 0.04), (0, -0.62, 0.25), "w_hazard")
    cyl(p, 0.17, 0.42, (0, -1.15, 0), "w_metal", basis=XB, segs=14)


def box_foot(p):
    box(p, (0.62, 0.22, 1.05), (0, -0.2, 0.12), "w_steel", bevel=0.05)
    box(p, (0.66, 0.08, 1.1), (0, -0.28, 0.12), "w_rubber", bevel=0.02)
    box(p, (0.3, 0.18, 0.3), (0, 0.0, 0), "w_bot", bevel=0.03)


def box_upper_arm(p):
    box(p, (0.34, 0.78, 0.4), (0, -0.45, 0), "w_bot", bevel=0.04)
    cyl(p, 0.17, 0.44, (0, -0.95, 0), "w_steel", basis=XB, segs=14)


def box_forearm(p):
    box(p, (0.3, 0.7, 0.36), (0, -0.4, 0), "w_steel", bevel=0.04)
    box(p, (0.34, 0.16, 0.4), (0, -0.8, 0), "w_bot", bevel=0.03)
    # A two-finger gripper.
    for sz in (-1, 1):
        box(p, (0.1, 0.36, 0.08), (0, -1.02, sz * 0.12), "w_metal", basis=rot_x(sz * 12).to_3x3())


def round_hips(p):
    ball(p, 0.55, (0, 0.05, 0), "w_steel", scale=(1.0, 0.55, 0.8))
    for sx in (-1, 1):
        ball(p, 0.22, (sx * 0.5, 0, 0), "w_bot", segs=14, rings=8)
    cyl(p, 0.36, 0.2, (0, 0.3, 0), "w_metal", segs=18)


def round_torso(p):
    # An egg: wider at the shoulders, with a darker belly band and a round back pack.
    ball(p, 0.82, (0, 0.95, 0), "w_bot", scale=(1.0, 1.12, 0.82), segs=24, rings=14)
    tube(p, [(math.cos(a) * 0.83, 0.55, math.sin(a) * 0.68) for a in
             [k * math.tau / 24 for k in range(25)]], 0.07, "w_steel", segs=8)
    ball(p, 0.48, (0, 1.05, -0.52), "w_steel", scale=(1.0, 1.15, 0.6), segs=16, rings=10)
    box(p, (0.22, 0.06, 0.05), (0.36, 1.3, 0.66), "w_lamp", basis=rot_y(18).to_3x3())
    box(p, (0.5, 0.08, 0.04), (-0.3, 1.32, 0.65), "w_hazard", basis=rot_y(-20).to_3x3())
    for sx in (-1, 1):
        ball(p, 0.26, (sx * 0.92, 1.25, 0), "w_steel", segs=14, rings=8)
    cyl(p, 0.2, 0.22, (0, 1.8, 0), "w_metal", segs=14)


def round_head(p):
    cyl(p, 0.14, 0.24, (0, 0.06, 0), "w_metal", segs=12)
    ball(p, 0.46, (0, 0.38, 0.02), "w_bot", scale=(1.0, 0.82, 0.95), segs=22, rings=12)
    # A dark face disc the two eyes look out of.
    ball(p, 0.36, (0, 0.38, 0.3), "w_glass", scale=(1.0, 0.62, 0.55), segs=20, rings=10)
    tube(p, [(math.cos(a) * 0.47, 0.36, math.sin(a) * 0.45 + 0.02) for a in
             [k * math.tau / 24 for k in range(25)]], 0.035, "w_steel", segs=6)


def round_eyes(p):
    for sx in (-1, 1):
        ball(p, 0.075, (sx * 0.15, 0.4, 0.5), "w_lamp", scale=(1.0, 1.0, 0.5), segs=12, rings=8)


def round_thigh(p):
    capsule(p, 0.2, 1.0, (0, 0, 0), "w_bot")
    ball(p, 0.23, (0, -1.0, 0), "w_steel", segs=14, rings=8)


def round_shin(p):
    capsule(p, 0.17, 1.05, (0, 0, 0), "w_steel")
    ball(p, 0.24, (0, -0.45, 0.04), "w_bot", scale=(1.0, 1.6, 1.0), segs=14, rings=8)  # calf shell


def round_foot(p):
    ball(p, 0.34, (0, -0.12, 0.14), "w_bot", scale=(0.9, 0.42, 1.45), segs=16, rings=8)
    box(p, (0.5, 0.06, 0.9), (0, -0.24, 0.14), "w_rubber", bevel=0.02)
    ball(p, 0.13, (0, 0, 0), "w_metal", segs=10, rings=6)


def round_upper_arm(p):
    capsule(p, 0.15, 0.9, (0, 0, 0), "w_bot")


def round_forearm(p):
    capsule(p, 0.13, 0.7, (0, 0, 0), "w_steel")
    ball(p, 0.17, (0, -0.8, 0), "w_bot", scale=(1.0, 0.8, 1.0), segs=12, rings=8)  # hand
    for sz in (-1, 1):
        cyl(p, 0.04, 0.26, (0, -0.95, sz * 0.08), "w_metal", segs=6)


# --- equipment -----------------------------------------------------------------

def wheel(p, x, y, z, r, w, rim=None):
    cyl(p, r, w, (x, y, z), "w_rubber", basis=XB, segs=16, bevel=min(0.05, r * 0.15))
    cyl(p, rim or r * 0.55, w + 0.02, (x, y, z), "w_metal", basis=XB, segs=10)


def build_forklift(p):
    for z, r in ((0.95, 0.38), (-0.85, 0.3)):
        for sx in (-1, 1):
            wheel(p, sx * 0.55, r, z, r, 0.28)
    box(p, (1.1, 0.7, 2.6), (0, 0.65, 0.0), "w_paint", bevel=0.06)
    box(p, (1.2, 0.8, 0.6), (0, 0.85, -1.25), "w_steel", bevel=0.08)  # counterweight
    box(p, (0.9, 0.5, 0.5), (0, 1.2, -0.2), "w_rubber", bevel=0.06)   # seat
    # Overhead guard.
    for sx in (-1, 1):
        for z in (0.55, -0.85):
            box(p, (0.07, 1.25, 0.07), (sx * 0.5, 1.6, z), "w_steel")
    box(p, (1.1, 0.06, 1.5), (0, 2.22, -0.15), "w_steel")
    # Mast and forks.
    for sx in (-1, 1):
        box(p, (0.1, 2.3, 0.12), (sx * 0.38, 1.2, 1.32), "w_steel")
    box(p, (0.85, 0.5, 0.06), (0, 0.55, 1.42), "w_metal")
    for sx in (-1, 1):
        box(p, (0.12, 0.05, 1.1), (sx * 0.25, 0.18, 1.95), "w_metal")
    box(p, (0.2, 0.08, 0.08), (0, 2.28, 0.4), "w_lamp")


def build_reel(p):
    r = 1.2
    for sx in (-1, 1):
        cyl(p, r, 0.08, (sx * 0.66, r, 0), "w_steel", basis=XB, segs=24)
        cyl(p, 0.18, 0.1, (sx * 0.72, r, 0), "w_metal", basis=XB, segs=10)
    cyl(p, 0.95, 1.24, (0, r, 0), "w_rubber", basis=XB, segs=24)
    # The loose end, dropped on the ground.
    tube(p, [(0.3, r + 0.94, 0.2), (0.35, r + 0.5, 0.95), (0.4, 0.2, 1.3), (0.6, 0.1, 2.4)], 0.07, "w_rubber")
    box(p, (1.5, 0.12, 0.25), (0, 0.06, 0.9), "w_steel")  # chocks
    box(p, (1.5, 0.12, 0.25), (0, 0.06, -0.9), "w_steel")


def pallet(p, x, z, w=1.2, d=1.2, y=0.0):
    box(p, (w, 0.04, d), (x, y + 0.13, z), "w_concrete")
    for k in (-1, 0, 1):
        box(p, (w, 0.1, 0.12), (x, y + 0.06, z + k * (d / 2 - 0.06)), "w_steel")


def build_drums(p):
    pallet(p, 0, 0)
    for sx in (-1, 1):
        for sz in (-1, 1):
            cyl(p, 0.29, 0.88, (sx * 0.3, 0.59, sz * 0.3), "w_paint", segs=16)
            for y in (0.4, 0.75):
                cyl(p, 0.3, 0.03, (sx * 0.3, y, sz * 0.3), "w_steel", segs=16)
            cyl(p, 0.05, 0.03, (sx * 0.3 + 0.12, 1.04, sz * 0.3), "w_metal", segs=6)


def build_generator(p):
    box(p, (2.4, 0.35, 5.4), (0, 0.18, 0), "w_steel", bevel=0.03)  # skid/fuel tank
    box(p, (2.2, 1.95, 5.0), (0, 1.32, 0), "w_paint", bevel=0.06)
    for sx in (-1, 1):
        for k in range(3):
            # Louvred vents down each side.
            for j in range(6):
                box(p, (0.05, 0.05, 0.9), (sx * 1.11, 0.9 + j * 0.13, -1.6 + k * 1.4), "w_steel")
        box(p, (0.04, 1.4, 1.0), (sx * 1.105, 1.2, 1.9), "w_steel", bevel=0.01)  # doors
    cyl(p, 0.14, 1.0, (0.6, 2.75, -1.9), "w_metal", segs=10)  # exhaust
    cyl(p, 0.17, 0.12, (0.6, 3.25, -1.9), "w_steel", segs=10)
    box(p, (2.24, 0.25, 0.05), (0, 0.5, 2.51), "w_hazard")
    box(p, (0.5, 0.4, 0.05), (-0.5, 1.6, 2.52), "w_steel")  # control panel
    box(p, (0.12, 0.06, 0.03), (-0.6, 1.7, 2.55), "w_lamp")
    tube(p, [(-1.0, 0.6, 2.4), (-1.1, 0.15, 3.0), (-1.3, 0.06, 4.5)], 0.05, "w_rubber")


def build_light_mast(p):
    # Trailer, drawbar and outriggers.
    box(p, (1.4, 1.0, 2.8), (0, 0.95, -0.3), "w_paint", bevel=0.06)
    for sx in (-1, 1):
        wheel(p, sx * 0.85, 0.35, -0.3, 0.35, 0.22)
        box(p, (1.6, 0.1, 0.12), (sx * 1.3, 0.55, 0.6), "w_steel", basis=rot_z(sx * 8).to_3x3())
        cyl(p, 0.16, 0.08, (sx * 2.05, 0.04, 0.6), "w_steel", segs=10)
    box(p, (0.1, 0.1, 1.4), (0, 0.55, 1.6), "w_steel")
    # Telescoping mast.
    for k, (r, y0, y1) in enumerate(((0.14, 1.4, 4.4), (0.11, 4.3, 7.2), (0.08, 7.1, 9.0))):
        cyl(p, r, y1 - y0, (0, (y0 + y1) / 2, -0.8), "w_metal", segs=10)
    # Lamp bar: four floodlights facing +Z, tipped down.
    box(p, (2.0, 0.12, 0.12), (0, 9.0, -0.8), "w_steel")
    tilt = rot_x(28).to_3x3()
    for k, x in enumerate((-0.75, -0.25, 0.25, 0.75)):
        y = 9.0 + (0.35 if k % 2 else -0.05)
        box(p, (0.42, 0.34, 0.2), (x, y, -0.68), "w_steel", basis=tilt, bevel=0.02)
        box(p, (0.36, 0.28, 0.03), (x, y - 0.05, -0.57), "w_lamp_cold", basis=tilt)
    box(p, (1.42, 0.2, 0.05), (0, 0.9, 1.16), "w_hazard")


def build_pipes(p):
    r = 0.5
    length = 12.0
    for z in (-1.9, 1.9):
        box(p, (length - 2.0, 0.2, 0.3), (0, 0.1, z), "w_steel")
    for z in (-3.5, 0.0, 3.5):
        box(p, (0.3, 0.2, 3.6), (z, 0.1, 0), "w_steel")
    rows = [(3, 0.2 + r), (2, 0.2 + r + r * 1.73)]
    for n, y in rows:
        for k in range(n):
            zc = (k - (n - 1) / 2) * 2 * r * 1.02
            cyl(p, r, length, (0, y, zc), "w_paint", basis=XB, segs=20)
            cyl(p, r - 0.06, length + 0.02, (0, y, zc), "w_rubber", basis=XB, segs=20)


def build_cabin(p):
    w, h, d = 9.0, 2.7, 3.0
    for sx in (-1, 1):
        box(p, (0.3, 0.45, d), (sx * 3.6, 0.22, 0), "w_concrete")
    box(p, (w, h, d), (0, 0.45 + h / 2, 0), "w_cladding", bevel=0.04)
    box(p, (w + 0.1, 0.15, d + 0.1), (0, 0.45 + h + 0.07, 0), "w_steel")
    for sx in (-1, 1):
        for sz in (-1, 1):
            box(p, (0.16, h + 0.2, 0.16), (sx * (w / 2), 0.45 + h / 2, sz * (d / 2)), "w_steel")
    # Door, a lit window and a dark one, steps, an air-con box.
    box(p, (1.0, 2.1, 0.06), (2.6, 0.45 + 1.05, d / 2 + 0.01), "w_steel")
    box(p, (2.2, 1.0, 0.05), (-0.6, 2.0, d / 2 + 0.01), "w_glass_lit")
    box(p, (1.6, 1.0, 0.05), (-3.3, 2.0, d / 2 + 0.01), "w_glass")
    for k in range(3):
        box(p, (1.2, 0.08, 0.35), (2.6, 0.12 + k * 0.15, d / 2 + 0.85 - k * 0.3), "w_grate")
    box(p, (1.0, 0.6, 0.5), (-2.0, 3.45, 0.4), "w_steel", bevel=0.04)
    box(p, (0.3, 0.1, 0.05), (2.6, 2.75, d / 2 + 0.05), "w_lamp")


def build_barrier(p):
    profile = [(-0.3, 0.0), (0.3, 0.0), (0.3, 0.08), (0.14, 0.3), (0.1, 0.82), (-0.1, 0.82), (-0.14, 0.3), (-0.3, 0.08)]
    wp.prism(p, profile, -2.0, 2.0, rc.xform(V(0, 0, 0), rot_y(90).to_3x3()), "w_concrete")
    box(p, (3.9, 0.15, 0.24), (0, 0.68, 0), "w_hazard")


def build_scaffold(p):
    s = 1.25
    top = 8.0
    for sx in (-1, 1):
        for sz in (-1, 1):
            cyl(p, 0.05, top, (sx * s, top / 2, sz * s), "w_metal", segs=6)
            box(p, (0.3, 0.05, 0.3), (sx * s, 0.03, sz * s), "w_steel")
    for y in (2.0, 4.0, 6.0, 8.0):
        for sz in (-1, 1):
            cyl(p, 0.04, 2 * s, (0, y, sz * s), "w_metal", basis=XB, segs=6)
            cyl(p, 0.04, 2 * s, (sz * s, y, 0), "w_metal", basis=ZB, segs=6)
        box(p, (2 * s, 0.05, 2 * s), (0, y - 0.05, 0), "w_grate")
    for k in range(4):
        y = 1.0 + k * 2.0
        b = (rot_x(45 if k % 2 else -45)).to_3x3()
        cyl(p, 0.035, 2.4, (s, y, 0), "w_metal", basis=b, segs=6)
    # A ladder up the front, and a toe board on top.
    for sx in (-1, 1):
        cyl(p, 0.03, top, (sx * 0.25, top / 2, s + 0.1), "w_metal", segs=6)
    for k in range(26):
        cyl(p, 0.02, 0.5, (0, 0.3 * (k + 1), s + 0.1), "w_metal", basis=XB, segs=4)
    for sz in (-1, 1):
        box(p, (2 * s, 0.15, 0.03), (0, top + 0.07, sz * s), "w_hazard")


def build_crates(p):
    rnd = random.Random(3)
    for sx in (-1, 1):
        for level in range(2):
            if level == 1 and sx == 1:
                continue
            y = level * 1.25
            pallet(p, sx * 0.68, 0, y=y)
            hgt = rnd.uniform(0.85, 1.05)
            box(p, (1.15, hgt, 1.15), (sx * 0.68, y + 0.15 + hgt / 2, 0), "w_cladding", bevel=0.03)
            for z in (-0.3, 0.3):
                box(p, (1.17, hgt + 0.02, 0.04), (sx * 0.68, y + 0.15 + hgt / 2, z), "w_steel")  # straps


def build_transformer(p):
    box(p, (3.4, 0.4, 2.8), (0, 0.2, 0), "w_concrete", bevel=0.03)
    box(p, (2.2, 1.9, 1.5), (0, 1.35, 0), "w_paint", bevel=0.05)
    for sz in (-1, 1):
        for k in range(9):
            box(p, (0.05, 1.6, 0.4), (-1.0 + k * 0.25, 1.3, sz * 0.95), "w_steel")
    box(p, (2.3, 0.12, 1.6), (0, 2.35, 0), "w_steel")
    for k, x in enumerate((-0.6, 0.0, 0.6)):
        for j in range(5):
            cyl(p, 0.12 - j * 0.004, 0.08, (x, 2.5 + j * 0.12, -0.3), "w_glass", segs=10)
        cyl(p, 0.03, 0.7, (x, 2.75, -0.3), "w_metal", segs=6)
    box(p, (0.8, 0.5, 0.04), (0.5, 1.5, 0.76), "w_hazard")
    cyl(p, 0.25, 0.5, (-0.6, 2.5, 0.4), "w_steel", basis=XB, segs=12)  # conservator


def build_skip(p):
    l, w, h = 4.2, 1.9, 1.6
    profile = [(-l / 2 + 0.4, 0), (l / 2 - 0.4, 0), (l / 2, h), (-l / 2, h)]
    # Walls as thin slabs leaning out, a floor, and a rim.
    box(p, (l - 0.8, 0.1, w), (0, 0.05, 0), "w_paint")
    for s in (-1, 1):
        box(p, (0.08, h * 1.07, w), (s * (l / 2 - 0.2), h / 2, 0), "w_paint", basis=rot_z(-s * 14).to_3x3())
        box(p, (l, h, 0.08), (0, h / 2, s * w / 2), "w_paint")
        box(p, (l + 0.05, 0.1, 0.12), (0, h, s * w / 2), "w_steel")
        for k in (-1, 0, 1):
            box(p, (0.1, h, 0.08), (k * 1.2, h / 2, s * (w / 2 + 0.05)), "w_steel")
    del profile
    # Scrap inside.
    rnd = random.Random(9)
    for k in range(10):
        b = (rot_y(rnd.uniform(0, 180)) @ rot_x(rnd.uniform(-40, 40))).to_3x3()
        box(p, (rnd.uniform(0.4, 1.6), rnd.uniform(0.05, 0.3), rnd.uniform(0.2, 0.8)),
            (rnd.uniform(-1.4, 1.4), rnd.uniform(0.9, 1.55), rnd.uniform(-0.6, 0.6)),
            "w_steel" if k % 3 else "w_cladding", basis=b)
    for k in range(3):
        tube(p, [(rnd.uniform(-1.5, 1.5), 1.5, -0.5), (rnd.uniform(-1, 1), 2.0, 0.0), (rnd.uniform(-1.5, 1.5), 1.6, 0.5)],
             0.04, "w_metal", segs=6)


def build_gas_cage(p):
    w, d, h = 2.0, 1.0, 2.0
    box(p, (w, 0.08, d), (0, 0.04, 0), "w_grate")
    for sx in (-1, 1):
        for sz in (-1, 1):
            box(p, (0.06, h, 0.06), (sx * w / 2, h / 2, sz * d / 2), "w_steel")
    for y in (0.6, 1.3, h):
        for sz in (-1, 1):
            box(p, (w, 0.05, 0.05), (0, y, sz * d / 2), "w_steel")
        for sx in (-1, 1):
            box(p, (0.05, 0.05, d), (sx * w / 2, y, 0), "w_steel")
    box(p, (w, 0.05, d), (0, h, 0), "w_steel")
    for k in range(5):
        x = -0.75 + k * 0.38
        cyl(p, 0.14, 1.4, (x, 0.78, 0.05), "w_paint", segs=12)
        ball(p, 0.14, (x, 1.48, 0.05), "w_paint", segs=12, rings=6)
        cyl(p, 0.04, 0.16, (x, 1.66, 0.05), "w_metal", segs=6)
    box(p, (0.5, 0.25, 0.03), (0.5, 1.0, d / 2 + 0.03), "w_hazard")


def build_charger(p):
    """An open stall a walker backs into: posts, a roof with a lamp, a cable reel and a
    socket arm."""
    w, h, d = 3.4, 6.2, 2.4
    box(p, (w + 0.4, 0.2, d + 0.4), (0, 0.1, 0), "w_concrete", bevel=0.03)
    box(p, (w, 0.03, d), (0, 0.21, 0.1), "w_line")
    for sx in (-1, 1):
        box(p, (0.25, h, 0.25), (sx * w / 2, h / 2, -d / 2), "w_steel")
        box(p, (0.2, h * 0.92, 0.2), (sx * w / 2, h * 0.46, d / 2), "w_steel")
        box(p, (0.05, h * 0.7, d), (sx * w / 2, h * 0.4, 0), "w_cladding")
    box(p, (w + 0.5, 0.3, d + 0.6), (0, h, 0.1), "w_paint", bevel=0.04)
    box(p, (w, 0.08, 0.25), (0, h - 0.2, d / 2 + 0.3), "w_hazard")
    box(p, (1.2, 0.06, 0.3), (0, h - 0.2, 0.0), "w_lamp_cold")
    box(p, (w, 3.0, 0.2), (0, 2.2, -d / 2), "w_steel", bevel=0.02)  # back plate
    box(p, (0.8, 1.0, 0.3), (0, 3.4, -d / 2 + 0.2), "w_paint", bevel=0.04)  # power box
    for k in range(3):
        box(p, (0.14, 0.1, 0.04), (-0.2 + k * 0.2, 3.7, -d / 2 + 0.37), "w_lamp" if k else "w_lamp_cold")
    tube(p, [(0.0, 3.0, -d / 2 + 0.35), (0.2, 3.5, -0.2), (0.0, 4.3, 0.2), (0.0, 4.6, 0.1)], 0.07, "w_rubber")


# --- export -----------------------------------------------------------------

WALKERS = {
    "Box": (box_hips, box_torso, box_head, box_eyes, box_thigh, box_shin, box_foot, box_upper_arm, box_forearm),
    "Round": (round_hips, round_torso, round_head, round_eyes, round_thigh, round_shin, round_foot,
              round_upper_arm, round_forearm),
}
PART_NAMES = ("Hips", "Torso", "Head", "Eyes", "Thigh", "Shin", "Foot", "UpperArm", "Forearm")


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    mats = rc.ensure_materials()
    builders = []
    for kind, fns in WALKERS.items():
        for part_name, fn in zip(PART_NAMES, fns):
            builders.append(("Walker" + kind + part_name, fn, 0.0 if part_name == "Eyes" else 0.4))
    builders += [
        ("SiteForklift", build_forklift, 0.6),
        ("SiteReel", build_reel, 0.5),
        ("SiteDrums", build_drums, 0.4),
        ("SiteGenerator", build_generator, 0.8),
        ("SiteLightMast", build_light_mast, 0.6),
        ("SitePipes", build_pipes, 0.8),
        ("SiteCabin", build_cabin, 0.8),
        ("SiteBarrier", build_barrier, 0.0),
        ("SiteScaffold", build_scaffold, 0.0),
        ("SiteCrates", build_crates, 0.5),
        ("SiteTransformer", build_transformer, 0.6),
        ("SiteSkip", build_skip, 0.6),
        ("SiteGasCage", build_gas_cage, 0.4),
        ("SiteCharger", build_charger, 1.0),
    ]
    objs = []
    for name, build, reach in builders:
        part = Part(name)
        build(part)
        bmesh.ops.remove_doubles(part.bm, verts=part.bm.verts, dist=1e-5)
        ao = rc.bake_occlusion([part], rays=16, reach=reach)[name] if BAKE_AO and reach > 0 else None
        obj = rc.make_object(part, mats)
        rc.write_masks(obj, ao)
        tris = sum(len(poly.vertices) - 2 for poly in obj.data.polygons)
        print(f"{name}: {tris} triangles")
        objs.append(obj)
    for o in bpy.context.selected_objects:
        o.select_set(False)
    for o in objs:
        o.select_set(True)
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", export_yup=True, use_selection=True,
                              export_apply=True, export_vertex_color="ACTIVE", export_all_vertex_colors=False,
                              export_materials="EXPORT", export_texcoords=False, export_normals=True)
    print("wrote", OUT)


if __name__ == "__main__":
    main()
