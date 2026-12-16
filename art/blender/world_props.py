"""Builds the world's props in Blender and exports them to game/art/world/props.glb:
giant shipping containers, storage tanks, shed parts, crane rails, the gantry robot,
hall parts and the shelter with its sectional garage door.

Run it like the rover scripts:
    blender --background --python art/blender/world_props.py
    python art/blender/world_props.py          # with `pip install bpy==5.2.*`
    python art/blender/world_props.py --no-bake   # skip ambient occlusion (fast)

Conventions (shared with rover_cabin.py, whose helpers this uses): game space, +Y up,
metres; named material slots that the game swaps for its own (PropLibrary, in
game/systems/region/prop_library.gd); red vertex colour is ray-cast ambient occlusion.
Nothing needs a UV unwrap: the game's industrial shader tiles its textures in metres.

Every object is exported by name and the game picks meshes out by that name, so keep
the names stable. Sizes the game relies on:
- Container, ContainerFar: 60.95 x 12.95 x 12.2 (5x a 40 ft box), centred, doors at +X.
- Tank, TankFar: radius 25, height 34, centred. The game scales them per tank.
- ShedRoof: gable on a 1 x 1 footprint, eaves at y 0, ridge at y 1, ridge along X.
- Dock: loading bay on a wall, origin at the foot of the wall, facing +Z. Vent, Downpipe.
- CraneRail, RailBed: unit length along X, centred, fitting a 1 x 1 x 1 box.
- RobotFrame (gauge 81.8, legs 26 apart, 84 high; origin on the ground at its centre),
  RobotTrolley (origin where it sits on the girders), RobotSpreader (origin at the
  rope anchors), RobotRope (unit length down -Y).
- HallRib (I-beam, 1 x 1 x 1, along Y), HallTruss (one 10 m bay, along X, 8 high,
  3 deep, centred), FrozenStock (1 x 1 x 1 centred), OvenTray (1 x 1 x 1 centred).
- Shelter (inner room 14 x 6 x 18, door opening 9 x 4.5 at +Z, floor at y 0),
  DoorPanel and DoorPanelGlazed (9.4 x 0.6, origin at the panel's centre).
"""

import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import bpy  # noqa: E402,I001
import bmesh  # noqa: E402
from mathutils import Matrix, Vector  # noqa: E402

import rover_cabin as rc  # noqa: E402
from rover_cabin import V, rot_x, rot_y, rot_z, xform  # noqa: E402

OUT = os.path.normpath(os.path.join(HERE, "..", "..", "game", "art", "world", "props.glb"))
BAKE_AO = "--no-bake" not in sys.argv

# Material slots. Colours are previews only: the game replaces every one.
rc.MATERIALS = {
    "w_paint": (0.5, 0.5, 0.5, 0.6, 0.3),        # tinted chipped paint (per instance)
    "w_steel": (0.18, 0.18, 0.2, 0.6, 0.4),      # dark painted steel
    "w_robot": (0.75, 0.72, 0.66, 0.6, 0.3),     # gantry robot paint
    "w_hazard": (0.9, 0.7, 0.1, 0.6, 0.2),       # hazard stripes
    "w_concrete": (0.55, 0.55, 0.53, 0.9, 0.0),
    "w_cladding": (0.6, 0.6, 0.62, 0.5, 0.4),
    "w_metal": (0.6, 0.6, 0.62, 0.35, 1.0),      # bare steel: rails, wheels, ropes
    "w_rubber": (0.03, 0.03, 0.03, 0.9, 0.0),
    "w_glass": (0.05, 0.06, 0.07, 0.1, 0.5),     # dark windows
    "w_glass_lit": (1.0, 0.75, 0.45, 0.3, 0.0),  # warm lit windows
    "w_lamp": (1.0, 0.7, 0.35, 0.4, 0.0),        # amber lamps
    "w_lamp_cold": (0.85, 0.92, 1.0, 0.4, 0.0),  # white-blue lamps
    "w_grate": (0.3, 0.3, 0.32, 0.5, 0.8),       # perforated walkway (alpha)
    "w_frost": (0.85, 0.9, 0.95, 0.4, 0.0),      # frozen stock, frost
    "w_line": (0.95, 0.65, 0.2, 0.6, 0.0),       # painted floor lines
    "w_lining": (0.62, 0.6, 0.64, 0.6, 0.2),     # shelter inner wall panels
}
rc.MAT_INDEX = {name: i for i, name in enumerate(rc.MATERIALS)}

Part = rc.Part


# --- extra shapes -----------------------------------------------------------

def box(part, size, pos, mat, basis=None, bevel=0.0, segs=1):
    rc.box(part, size, xform(V(*pos), basis), mat, bevel=bevel, segs=segs)


def cyl(part, r, h, pos, mat, basis=None, segs=16, r2=None, bevel=0.0):
    """Cylinder along +Y (before `basis`), centred at pos."""
    rc.cyl(part, r, h, xform(V(*pos), basis), mat, segs=segs, r2=r2, bevel=bevel, bsegs=1)


def tube(part, pts, r, mat, segs=8):
    rc.tube(part, [V(*p) for p in pts], r, mat, segs=segs)


def prism(part, profile, z0, z1, matrix, mat, cap=True):
    """Extrude a closed 2D profile (local XY, counter-clockwise) from z0 to z1."""
    bm = bmesh.new()
    a = [bm.verts.new((x, y, z0)) for x, y in profile]
    b = [bm.verts.new((x, y, z1)) for x, y in profile]
    n = len(profile)
    for k in range(n):
        k2 = (k + 1) % n
        bm.faces.new((a[k], a[k2], b[k2], b[k]))
    if cap:
        bm.faces.new(list(reversed(a)))
        bm.faces.new(b)
    bm.normal_update()
    part.add(bm, matrix, mat)


def wave(length, pitch, depth, flat_out=0.38, slope=0.12):
    """A trapezoid corrugation along X from -length/2 to +length/2: (x, y) points with y
    0 (in) or `depth` (out). Fractions are of the pitch."""
    pts = []
    n = max(1, int(round(length / pitch)))
    step = length / n
    flat_in = 1.0 - flat_out - 2.0 * slope
    x = -length / 2.0
    for _ in range(n):
        xs = [0.0, flat_in * 0.5, flat_in * 0.5 + slope, flat_in * 0.5 + slope + flat_out,
              flat_in * 0.5 + 2 * slope + flat_out]
        ys = [0.0, 0.0, depth, depth, 0.0]
        for f, y in zip(xs, ys):
            pts.append((x + f * step, y))
        x += step
    pts.append((length / 2.0, 0.0))
    return pts


def sheet(part, length, height, pitch, depth, thick, matrix, mat):
    """A corrugated sheet: ribs run up local Y, it spans X, and bulges toward +Z."""
    top = wave(length, pitch, depth)
    profile = [(x, y) for x, y in top] + [(x, -thick) for x, _ in reversed(top[::5])]
    # profile is in (x, z-depth); extrude along height. Build in XZ then turn.
    bm = bmesh.new()
    lo = [bm.verts.new((x, -height / 2, z)) for x, z in profile]
    hi = [bm.verts.new((x, height / 2, z)) for x, z in profile]
    n = len(profile)
    for k in range(n):
        k2 = (k + 1) % n
        bm.faces.new((lo[k], hi[k], hi[k2], lo[k2]))
    try:
        bm.faces.new(lo)
        bm.faces.new(list(reversed(hi)))
    except ValueError:
        pass
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    part.add(bm, matrix, mat)


def ibeam(part, length, h, w, web, flange, matrix, mat):
    """An I-beam along local Z, `h` tall (Y) and `w` wide (X)."""
    hw, hh, tw = w / 2, h / 2, web / 2
    prof = [(-hw, -hh), (hw, -hh), (hw, -hh + flange), (tw, -hh + flange), (tw, hh - flange),
            (hw, hh - flange), (hw, hh), (-hw, hh), (-hw, hh - flange), (-tw, hh - flange),
            (-tw, -hh + flange), (-hw, -hh + flange)]
    prism(part, prof, -length / 2, length / 2, matrix, mat)


def railing(part, pts, height, mat, post_every=2.5, r=0.06):
    """Posts and two rails along a polyline (game space points on the walkway)."""
    for y in (height, height * 0.5):
        tube(part, [(p[0], p[1] + y, p[2]) for p in pts], r, mat, segs=6)
    for a, b in zip(pts, pts[1:]):
        a, b = V(*a), V(*b)
        n = max(1, int((b - a).length / post_every))
        for k in range(n + 1):
            p = a.lerp(b, k / n)
            cyl(part, r, height, (p.x, p.y + height / 2, p.z), mat, segs=6)


def ring_pts(r, y, n, a0=0.0, a1=2 * math.pi):
    return [(math.cos(a0 + (a1 - a0) * k / n) * r, y, math.sin(a0 + (a1 - a0) * k / n) * r) for k in range(n + 1)]


def hazard_band(part, size, pos, basis=None):
    box(part, size, pos, "w_hazard", basis)


# --- containers -------------------------------------------------------------

CL, CH, CW = 60.95, 12.95, 12.2   # 5x a 40 ft container
POST = 0.85                       # corner post width


def container_frame(p, detailed=True):
    hl, hh, hw = CL / 2, CH / 2, CW / 2
    # Corner posts and castings.
    for sx in (-1, 1):
        for sz in (-1, 1):
            box(p, (POST, CH - 1.2, POST), (sx * (hl - POST / 2), 0, sz * (hw - POST / 2)), "w_paint", bevel=0.06)
            for sy in (-1, 1):
                c = (sx * (hl - 0.5), sy * (hh - 0.6), sz * (hw - 0.5))
                box(p, (1.0, 1.2, 1.0), c, "w_steel", bevel=0.08 if detailed else 0.0)
                if detailed:
                    # The oval twistlock holes on top/bottom, end and side.
                    box(p, (0.5, 0.06, 0.3), (c[0], c[1] + sy * 0.58, c[2]), "w_rubber")
                    box(p, (0.06, 0.5, 0.3), (c[0] + sx * 0.5, c[1], c[2]), "w_rubber")
                    box(p, (0.4, 0.5, 0.06), (c[0], c[1], c[2] + sz * 0.5), "w_rubber")
    # Top and bottom side rails, end headers and sills.
    for sz in (-1, 1):
        box(p, (CL - 2.0, 0.75, 0.55), (0, hh - 0.45, sz * (hw - 0.3)), "w_paint", bevel=0.05)
        box(p, (CL - 2.0, 1.0, 0.6), (0, -hh + 0.55, sz * (hw - 0.32)), "w_paint", bevel=0.05)
    for sx in (-1, 1):
        box(p, (0.7, 1.1 if sx > 0 else 0.8, CW - 2.0), (sx * (hl - 0.4), hh - 0.6, 0), "w_paint", bevel=0.05)
        box(p, (0.8, 1.1, CW - 2.0), (sx * (hl - 0.45), -hh + 0.6, 0), "w_paint", bevel=0.05)


def build_container(p):
    hl, hh, hw = CL / 2, CH / 2, CW / 2
    container_frame(p)
    wall_h = CH - 2.1
    wall_y = (hh - 0.85 + (-hh + 1.05)) / 2
    # Long sides: deep trapezoid corrugation, about 1.4 m pitch (5x the real 278 mm).
    for sz in (-1, 1):
        m = xform(V(0, wall_y, sz * (hw - 0.55)), rot_y(0 if sz > 0 else 180))
        sheet(p, CL - 2 * POST, wall_h, 1.39, 0.32, 0.1, m, "w_paint")
    # Blind end: vertical corrugation, shallower.
    m = xform(V(-(hl - 0.45), wall_y, 0), rot_y(-90))
    sheet(p, CW - 2 * POST, wall_h, 1.6, 0.25, 0.1, m, "w_paint")
    # Roof: shallow ribs across, between the top rails.
    m = xform(V(0, hh - 0.35, 0), rot_x(-90))
    sheet(p, CL - 2.0, CW - 1.2, 2.6, 0.12, 0.08, m, "w_paint")
    # Floor underside (seen from below on stacks that overhang) and bottom cross members.
    box(p, (CL - 1.6, 0.3, CW - 1.2), (0, -hh + 0.35, 0), "w_steel")
    # Doors at +X: two leaves with pressed horizontal bands, locking bars and hinges.
    dx = hl - 0.3
    leaf_w = (CW - 2 * POST) / 2 - 0.05
    leaf_h = CH - 2.5
    for sz in (-1, 1):
        zc = sz * (leaf_w / 2 + 0.05)
        box(p, (0.18, leaf_h, leaf_w), (dx, 0.1, zc), "w_paint", bevel=0.04)
        for k in range(4):
            y = -leaf_h / 2 + 0.9 + k * (leaf_h - 1.8) / 3 + 0.1
            box(p, (0.16, (leaf_h - 3.0) / 3 - 0.6, leaf_w - 1.2), (dx + 0.12, y + (leaf_h - 1.8) / 6, zc), "w_paint", bevel=0.12, segs=2) if k < 3 else None
        # Gasket at the middle and round the edge.
        box(p, (0.12, leaf_h, 0.12), (dx + 0.05, 0.1, sz * 0.06), "w_rubber")
        # Two locking bars a leaf, with guides, cams and a handle each.
        for f in (0.28, 0.72):
            z = zc + (f - 0.5) * leaf_w * sz * -1
            cyl(p, 0.13, leaf_h + 0.6, (dx + 0.45, 0.1, z), "w_steel", segs=10)
            for y in (-leaf_h / 2 + 0.3, leaf_h / 2 - 0.1):
                box(p, (0.5, 0.45, 0.6), (dx + 0.35, y, z), "w_steel", bevel=0.05)  # cam keepers
            for y in (-leaf_h * 0.25, leaf_h * 0.25):
                box(p, (0.35, 0.25, 0.55), (dx + 0.3, y, z), "w_steel")  # guides
            # Handle: off the bar toward the leaf's middle, with a retainer.
            hz = z + sz * 0.9 * (1 if f < 0.5 else -1) * -1
            box(p, (0.16, 0.22, 1.5), (dx + 0.62, -leaf_h * 0.08, (z + hz) / 2), "w_steel", bevel=0.04)
            box(p, (0.3, 0.6, 0.3), (dx + 0.4, -leaf_h * 0.08, hz), "w_steel", bevel=0.04)
        # Hinges on the outer edge.
        ez = sz * (hw - POST - 0.05)
        for k in range(4):
            y = -leaf_h / 2 + 0.8 + k * (leaf_h - 1.6) / 3
            cyl(p, 0.16, 0.9, (dx + 0.25, y, ez), "w_steel", segs=8)
            box(p, (0.12, 0.55, 1.1), (dx + 0.2, y, ez - sz * 0.6), "w_steel")
    # A plate with the owner's code (placard), and a vent on each side near the top.
    box(p, (0.06, 1.2, 3.0), (dx + 0.22, leaf_h * 0.33, -(leaf_w / 2 + 0.05)), "w_steel")
    for sz in (-1, 1):
        for sx in (-1, 1):
            box(p, (1.2, 0.55, 0.4), (sx * (hl - 3.5), hh - 1.8, sz * (hw - 0.25)), "w_steel", bevel=0.08)


def build_container_far(p):
    # Sits just inside the detailed Container, so the game can draw both where it wants
    # detail and only this one further out: the body is inset from the corrugation, the
    # posts are a hair thinner, the door bars thinner than the detailed ones.
    hl, hh, hw = CL / 2, CH / 2, CW / 2
    box(p, (CL - 1.2, CH - 0.75, CW - 1.4), (0, -0.1, 0), "w_paint")
    for sx in (-1, 1):
        for sz in (-1, 1):
            box(p, (POST - 0.04, CH - 0.06, POST - 0.04), (sx * (hl - POST / 2), 0, sz * (hw - POST / 2)), "w_paint")
    for sz in (-1, 1):
        box(p, (CL - 2.04, 0.7, 0.5), (0, hh - 0.45, sz * (hw - 0.3)), "w_paint")
        box(p, (CL - 2.04, 0.95, 0.55), (0, -hh + 0.55, sz * (hw - 0.32)), "w_paint")
    for z in (-3.79, -1.506, 1.506, 3.79):
        box(p, (0.16, CH - 3.0, 0.16), (hl + 0.15, 0.1, z), "w_steel")


# --- tanks ------------------------------------------------------------------

TR, TH = 25.0, 34.0


def build_tank(p, far=False):
    segs = 24 if far else 56
    hh = TH / 2
    cyl(p, TR, TH, (0, 0, 0), "w_paint", segs=segs)
    # Roof: a shallow cone, with an overhang ring.
    cyl(p, TR + 0.4, 0.6, (0, hh + 0.3, 0), "w_paint", segs=segs)
    cyl(p, TR + 0.4, 3.6, (0, hh + 2.4, 0), "w_paint", segs=segs, r2=1.5)
    if far:
        cyl(p, TR + 1.5, 1.4, (0, -hh + 0.7, 0), "w_concrete", segs=segs)
        return
    # Concrete ring foundation and stiffener rings on the shell.
    cyl(p, TR + 1.8, 1.6, (0, -hh + 0.5, 0), "w_concrete", segs=segs, bevel=0.2)
    for y in (-hh + 9.0, -hh + 20.0, hh - 1.0):
        cyl(p, TR + 0.35, 0.5, (0, y, 0), "w_steel", segs=segs)
    # Roof railing and a hatch with its vent.
    railing(p, ring_pts(TR - 0.6, hh + 0.6, 48), 1.4, "w_steel", post_every=4.0, r=0.08)
    box(p, (3, 1.2, 3), (6, hh + 2.6, 4), "w_steel", bevel=0.15)
    cyl(p, 0.9, 2.5, (-8, hh + 2.8, -3), "w_steel", segs=12)
    cyl(p, 1.3, 0.6, (-8, hh + 4.2, -3), "w_steel", segs=12)
    # Spiral stair up the side: a quarter turn and a bit, with a landing at the top.
    steps = 54
    a0, a1 = math.radians(-60), math.radians(40)
    inner, outer = TR + 0.4, TR + 2.4
    for k in range(steps):
        t = k / (steps - 1)
        a = a0 + (a1 - a0) * t
        y = -hh + 1.6 + t * (TH - 1.0)
        mid = (inner + outer) / 2
        box(p, (outer - inner, 0.12, 1.1), (math.cos(a) * mid, y, math.sin(a) * mid), "w_steel",
            rot_y(-math.degrees(a)))
    for r in (inner + 0.05, outer):
        pts = []
        for k in range(25):
            t = k / 24
            a = a0 + (a1 - a0) * t
            pts.append((math.cos(a) * r, -hh + 1.4 + t * (TH - 1.0), math.sin(a) * r))
        tube(p, pts, 0.12, "w_steel", segs=6)
        if r == outer:
            tube(p, [(x, y + 1.3, z) for x, y, z in pts], 0.07, "w_steel", segs=6)
            for x, y, z in pts[::2]:
                cyl(p, 0.06, 1.3, (x, y + 0.65, z), "w_steel", segs=5)
    al = a1
    box(p, (2.4, 0.2, 3.0), (math.cos(al) * (outer - 1.0), hh - 0.2, math.sin(al) * (outer - 1.0)), "w_grate",
        rot_y(-math.degrees(al)))
    # Pipes in at the foot, with a valve and a flange.
    for a, y in ((math.radians(150), -hh + 3.0), (math.radians(200), -hh + 3.0)):
        d = V(math.cos(a), 0, math.sin(a))
        start = d * (TR - 0.2) + V(0, y, 0)
        end = d * (TR + 10.0) + V(0, y - 1.5, 0)
        tube(p, [tuple(start), tuple(d * (TR + 4) + V(0, y, 0)), tuple(end + V(0, 1.5, 0)), tuple(end)], 0.7, "w_steel", segs=12)
        cyl(p, 1.1, 0.5, tuple(d * (TR + 0.4) + V(0, y, 0)), "w_steel", basis=Matrix.Rotation(math.atan2(d.x, d.z), 3, "Y") @ rot_x(90).to_3x3(), segs=12)
        vp = d * (TR + 5.5) + V(0, y, 0)
        box(p, (1.8, 1.8, 1.8), tuple(vp), "w_paint", bevel=0.2)
        cyl(p, 0.15, 1.6, tuple(vp + V(0, 1.6, 0)), "w_steel", segs=6)
        cyl(p, 0.9, 0.12, tuple(vp + V(0, 2.4, 0)), "w_hazard", segs=12)
    # Level gauge board and a manhole.
    box(p, (0.4, TH - 6, 0.8), (math.cos(1.2) * (TR + 0.25), 0, math.sin(1.2) * (TR + 0.25)), "w_steel",
        rot_y(-math.degrees(1.2)))
    cyl(p, 1.4, 0.5, (math.cos(2.4) * (TR + 0.1), -hh + 3.5, math.sin(2.4) * (TR + 0.1)), "w_steel",
        basis=Matrix.Rotation(math.pi / 2 - 2.4, 3, "Y") @ rot_x(90).to_3x3(), segs=16)


# --- sheds (the game builds the walls; these are the pieces) ----------------

def build_shed_roof(p):
    # Gable on a 1 x 1 footprint: eaves at y 0, ridge at y 1, ridge along X, with a thin
    # fascia so the edge has thickness. Ribs come from the cladding texture.
    prof = [(-0.5, 0.0), (0.5, 0.0), (0.5, 0.06), (0.0, 1.0), (-0.5, 0.06)]
    prism(p, [(z, y) for z, y in prof], -0.5, 0.5, rot_y(90), "w_cladding")


def build_dock(p):
    # A loading bay at real size: roller door 8 x 10 m, steel frame, canopy, bumpers, lamp.
    w, h = 8.0, 10.0
    box(p, (w, h, 0.25), (0, h / 2, 0.2), "w_cladding")  # roller door curtain
    for k in range(int(h / 0.5)):
        box(p, (w, 0.06, 0.08), (0, 0.25 + k * 0.5, 0.35), "w_steel")
    for sx in (-1, 1):
        box(p, (0.7, h + 0.8, 0.6), (sx * (w / 2 + 0.35), (h + 0.8) / 2, 0.3), "w_steel", bevel=0.05)
        hazard_band(p, (0.72, 2.5, 0.62), (sx * (w / 2 + 0.35), 1.25, 0.31))
        box(p, (0.6, 0.9, 0.5), (sx * (w / 2 - 0.8), 1.4, 0.55), "w_rubber", bevel=0.08)  # bumpers
    box(p, (w + 1.4, 1.4, 1.2), (0, h + 1.2, 0.6), "w_steel", bevel=0.05)  # coil box
    # Canopy on two struts.
    box(p, (w + 4.0, 0.35, 4.5), (0, h + 3.0, 2.25), "w_cladding")
    for sx in (-1, 1):
        tube(p, [(sx * (w / 2 + 1.5), h + 1.4, 0.3), (sx * (w / 2 + 1.5), h + 2.85, 4.2)], 0.12, "w_steel", segs=6)
    box(p, (1.2, 0.35, 0.5), (0, h + 2.7, 4.0), "w_steel")
    box(p, (1.0, 0.1, 0.4), (0, h + 2.5, 4.0), "w_lamp_cold")
    # Dock leveller plate and a number board.
    box(p, (w - 0.4, 0.12, 2.5), (0, 0.06, 1.25), "w_steel")
    box(p, (2.0, 1.4, 0.1), (w / 2 + 2.2, h - 1.0, 0.05), "w_hazard")


def build_vent(p):
    box(p, (4.0, 0.5, 4.0), (0, 0.25, 0), "w_steel", bevel=0.05)
    box(p, (3.2, 2.2, 3.2), (0, 1.6, 0), "w_cladding", bevel=0.1)
    for k in range(6):
        box(p, (3.3, 0.12, 0.2), (0, 0.8 + k * 0.3, 1.62), "w_steel")
        box(p, (3.3, 0.12, 0.2), (0, 0.8 + k * 0.3, -1.62), "w_steel")
    box(p, (3.8, 0.3, 3.8), (0, 2.85, 0), "w_steel", bevel=0.05)
    cyl(p, 1.0, 1.5, (0, 3.6, 0), "w_metal", segs=16)
    cyl(p, 1.3, 0.3, (0, 4.4, 0), "w_steel", segs=16)


def build_downpipe(p):
    # Unit height (y 0..1); the game stretches it. Wall at -Z.
    cyl(p, 0.28, 1.0, (0, 0.5, 0.6), "w_steel", segs=10)
    box(p, (0.15, 1.0, 0.6), (0, 0.5, 0.3), "w_steel")


# --- rails ------------------------------------------------------------------

def build_crane_rail(p):
    # A crane rail's profile in a unit box: head, web, foot; plus the clamp bolts would
    # stretch, so the bed shader draws those.
    prof = [(-0.5, -0.5), (0.5, -0.5), (0.5, -0.35), (0.14, -0.22), (0.14, 0.12), (0.32, 0.2),
            (0.34, 0.45), (0.28, 0.5), (-0.28, 0.5), (-0.34, 0.45), (-0.32, 0.2), (-0.14, 0.12),
            (-0.14, -0.22), (-0.5, -0.35)]
    prism(p, prof, -0.5, 0.5, rot_y(90), "w_metal")


def build_rail_bed(p):
    prof = [(-0.5, -0.5), (0.5, -0.5), (0.5, 0.2), (0.38, 0.5), (0.13, 0.5), (0.13, 0.35),
            (-0.13, 0.35), (-0.13, 0.5), (-0.38, 0.5), (-0.5, 0.2)]
    prism(p, prof, -0.5, 0.5, rot_y(90), "w_concrete")


# --- the gantry robot ---------------------------------------------------------

G, SPAN, RH = 81.8, 26.0, 84.0


def build_robot_frame(p):
    hg = G / 2
    # Sill beams on each rail, with bogies and wheels.
    for sz in (-1, 1):
        z = sz * hg
        box(p, (SPAN + 12, 3.2, 4.6), (0, 4.0, z), "w_robot", bevel=0.15)
        for bx in (-1, 1):
            cx = bx * (SPAN / 2 + 1.5)
            box(p, (11, 2.2, 3.6), (cx, 2.0, z), "w_steel", bevel=0.1)  # equaliser
            for k in range(4):
                wx = cx - 4.2 + k * 2.8
                cyl(p, 0.95, 1.2, (wx, 1.0, z), "w_metal", basis=rot_x(90).to_3x3(), segs=16)
                box(p, (2.4, 1.6, 2.8), (wx, 1.6, z), "w_steel")
            box(p, (1.2, 1.4, 4.8), (bx * (SPAN / 2 + 7.4), 1.5, z), "w_rubber", bevel=0.1)  # buffers
            hazard_band(p, (0.4, 1.5, 4.7), (bx * (SPAN / 2 + 6.9), 3.2, z))
    # Legs: tapered box sections with stiffeners and hazard paint at the foot.
    for sx in (-1, 1):
        for sz in (-1, 1):
            x, z = sx * SPAN / 2, sz * hg
            base, top = 5.4, 4.2
            n = 7
            for k in range(n):
                y0 = 5.6 + (RH - 5.6) * k / n
                y1 = 5.6 + (RH - 5.6) * (k + 1) / n
                s = base + (top - base) * (k + 0.5) / n
                box(p, (s, y1 - y0 + 0.02, s), (x, (y0 + y1) / 2, z), "w_robot", bevel=0.1)
                # Stiffener ribs down each face of the leg section.
                for f in (-1, 1):
                    box(p, (0.25, y1 - y0 - 0.6, 0.5), (x + f * s / 2, (y0 + y1) / 2, z), "w_robot")
                    box(p, (0.5, y1 - y0 - 0.6, 0.25), (x, (y0 + y1) / 2, z + f * s / 2), "w_robot")
            hazard_band(p, (base + 0.05, 4.5, base + 0.05), (x, 7.9, z))
    # Braces between each rail's legs.
    for sz in (-1, 1):
        z = sz * hg
        lo, hi = 14.0, RH - 10.0
        tube(p, [(-SPAN / 2, lo, z), (SPAN / 2, hi, z)], 0.75, "w_robot", segs=10)
        tube(p, [(SPAN / 2, lo, z), (-SPAN / 2, hi, z)], 0.75, "w_robot", segs=10)
    # Portal beams over each rail and the two main girders across.
    for sz in (-1, 1):
        box(p, (SPAN + 6, 5.0, 4.2), (0, RH - 2.5, sz * hg), "w_robot", bevel=0.15)
    for sx in (-1, 1):
        x = sx * SPAN / 2
        box(p, (5.0, 7.0, G + 6), (x, RH + 3.5, 0), "w_robot", bevel=0.15)
        # Web stiffeners down both faces, and the trolley rail on top.
        for k in range(int((G + 6) / 6.0)):
            zz = -(G + 6) / 2 + 3 + k * 6
            for f in (-1, 1):
                box(p, (0.3, 6.6, 0.4), (x + f * 2.6, RH + 3.5, zz), "w_robot")
        box(p, (0.9, 0.5, G + 4), (x, RH + 7.25, 0), "w_metal")
        # Walkway on the girder's outer side, with railing.
        wx = x + sx * 3.8
        box(p, (2.4, 0.15, G + 6), (wx, RH + 0.4, 0), "w_grate")
        for k in range(int((G + 6) / 8.0) + 1):
            zz = -(G + 6) / 2 + k * 8
            box(p, (2.6, 0.4, 0.3), (wx - sx * 0.1, RH + 0.15, zz), "w_steel")
        railing(p, [(wx + sx * 1.15, RH + 0.45, -(G + 6) / 2), (wx + sx * 1.15, RH + 0.45, (G + 6) / 2)],
                1.2, "w_hazard", post_every=4.0, r=0.07)
    # Machinery house at one end, over a rail, with louvres and a door.
    mz = -hg - 1.0
    box(p, (SPAN + 2, 7.5, 10), (0, RH + 10.8, mz), "w_cladding", bevel=0.1)
    box(p, (SPAN + 3, 0.6, 11), (0, RH + 14.8, mz), "w_steel")
    for k in range(5):
        box(p, (6.0, 0.2, 0.4), (-6, RH + 8.6 + k * 0.6, mz + 5.05), "w_steel")
    box(p, (1.6, 2.6, 0.2), (8, RH + 8.4, mz + 5.05), "w_steel")
    box(p, (1.0, 0.4, 0.3), (8, RH + 10.0, mz + 5.2), "w_lamp")
    # Cable reel on the land side, and a ladder up one leg with rest platforms.
    cyl(p, 3.2, 1.6, (SPAN / 2 + 5.5, 8.5, hg), "w_steel", basis=rot_z(90).to_3x3(), segs=24)
    cyl(p, 1.0, 2.4, (SPAN / 2 + 5.5, 8.5, hg), "w_metal", basis=rot_z(90).to_3x3(), segs=12)
    box(p, (2.0, 6.5, 1.2), (SPAN / 2 + 5.5, 5.0, hg), "w_steel")
    lx, lz = -SPAN / 2 - 3.4, -hg
    for k in range(int(RH / 2.4)):
        y = 6.0 + k * 2.4
        if y > RH - 1:
            break
        tube(p, [(lx - 0.5, y, lz), (lx + 0.5, y, lz)], 0.05, "w_steel", segs=4)
    for f in (-0.55, 0.55):
        tube(p, [(lx + f, 5.6, lz), (lx + f, RH, lz)], 0.08, "w_steel", segs=6)
    for y in range(20, int(RH), 20):
        box(p, (2.6, 0.15, 2.6), (lx, y, lz), "w_grate")
        railing(p, [(lx - 1.3, y, lz - 1.3), (lx - 1.3, y, lz + 1.3)], 1.1, "w_hazard", post_every=1.3, r=0.05)
    # Floodlights under the girders.
    for sx in (-1, 1):
        for zz in (-G * 0.3, G * 0.3):
            box(p, (1.4, 0.6, 1.0), (sx * SPAN / 2, RH - 0.3, zz), "w_steel")
            box(p, (1.2, 0.1, 0.8), (sx * SPAN / 2, RH - 0.62, zz), "w_lamp_cold")


def build_robot_trolley(p):
    # Rides on the two girders' rails (x +-13), origin at the rail head.
    for sx in (-1, 1):
        box(p, (3.0, 2.2, 14), (sx * SPAN / 2, 1.6, 0), "w_robot", bevel=0.1)
        for sz in (-1, 1):
            cyl(p, 0.8, 1.0, (sx * SPAN / 2, 0.6, sz * 5.0), "w_metal", basis=rot_z(90).to_3x3(), segs=14)
    box(p, (SPAN + 2, 1.6, 4.0), (0, 2.6, -5.5), "w_robot", bevel=0.1)
    box(p, (SPAN + 2, 1.6, 4.0), (0, 2.6, 5.5), "w_robot", bevel=0.1)
    # Hoist house with two rope drums.
    box(p, (16, 6.0, 12), (0, 6.2, 0), "w_cladding", bevel=0.15)
    box(p, (16.6, 0.4, 12.6), (0, 9.3, 0), "w_steel")
    for sz in (-1, 1):
        cyl(p, 1.6, 10, (0, 1.6, sz * 3.2), "w_metal", basis=rot_z(90).to_3x3(), segs=20)
    # Operator's cab hung below one side, windows lit.
    cz = 7.5
    box(p, (5.0, 4.0, 4.0), (SPAN / 2 - 4.0, -3.0, cz), "w_robot", bevel=0.2)
    box(p, (4.4, 2.0, 0.1), (SPAN / 2 - 4.0, -2.6, cz + 2.02), "w_glass_lit")
    box(p, (4.4, 0.1, 3.0), (SPAN / 2 - 4.0, -5.02, cz + 0.2), "w_glass")
    box(p, (0.8, 3.0, 0.8), (SPAN / 2 - 4.0, 0.0, cz - 1.0), "w_steel")
    # Sheaves the ropes drop from.
    for sx in (-1, 1):
        for sz in (-1, 1):
            cyl(p, 0.9, 0.5, (sx * 10.7, 0.2, sz * 3.6), "w_steel", basis=rot_z(90).to_3x3(), segs=12)


def build_robot_spreader(p):
    # Hangs from the ropes (origin at the anchors). Grips a container's top corners.
    box(p, (14, 1.6, 6), (0, -0.8, 0), "w_robot", bevel=0.15)  # headblock
    for sx in (-1, 1):
        for sz in (-1, 1):
            cyl(p, 0.7, 0.5, (sx * 10.7, -0.3, sz * 3.6), "w_steel", basis=rot_z(90).to_3x3(), segs=10)
    box(p, (CL - 6, 1.8, 2.4), (0, -2.4, 0), "w_robot", bevel=0.12)  # main beam
    box(p, (8, 1.2, 1.6), (0, -1.6, 0), "w_steel")
    for sx in (-1, 1):
        box(p, (2.2, 1.6, CW + 0.6), (sx * (CL / 2 - 1.1), -2.4, 0), "w_robot", bevel=0.12)
        hazard_band(p, (2.25, 0.5, CW + 0.65), (sx * (CL / 2 - 1.1), -1.6, 0))
        for sz in (-1, 1):
            box(p, (1.6, 1.0, 1.6), (sx * (CL / 2 - 0.6), -3.6, sz * (CW / 2 - 0.6)), "w_steel", bevel=0.1)
            box(p, (0.8, 2.6, 0.8), (sx * (CL / 2 - 0.2), -4.4, sz * (CW / 2 - 0.2)), "w_hazard")  # flippers
        # Telescopic arms show as a step in the beam.
        box(p, (8, 1.4, 2.0), (sx * (CL / 2 - 7.5), -2.4, 0), "w_steel")
    box(p, (1.0, 0.4, 0.6), (0, -3.4, 1.3), "w_lamp")


def build_robot_rope(p):
    cyl(p, 0.18, 1.0, (0, -0.5, 0), "w_metal", segs=6)


# --- halls ----------------------------------------------------------------------

def build_hall_rib(p):
    ibeam(p, 1.0, 1.0, 0.7, 0.16, 0.12, rot_x(-90), "w_steel")


def build_hall_truss(p):
    # One 10 m bay of a roof truss along X: top and bottom chords, verticals, a diagonal.
    L, H, D = 10.0, 8.0, 3.0
    for y in (-H / 2 + 0.4, H / 2 - 0.4):
        for z in (-D / 2 + 0.3, D / 2 - 0.3):
            box(p, (L, 0.7, 0.5), (0, y, z), "w_steel")
    for z in (-D / 2 + 0.3, D / 2 - 0.3):
        box(p, (0.5, H - 1.4, 0.4), (-L / 2 + 0.25, 0, z), "w_steel")
        tube(p, [(-L / 2 + 0.5, -H / 2 + 0.8, z), (L / 2 - 0.5, H / 2 - 0.8, z)], 0.28, "w_steel", segs=6)
    for y in (-H / 2 + 0.4, H / 2 - 0.4):
        box(p, (0.4, 0.4, D), (0, y, 0), "w_steel")
    box(p, (L, 0.12, 1.2), (0, H / 2 - 0.02, 0), "w_grate")


def build_frozen_stock(p):
    # A unit block of pallets of frozen goods: wrapped stacks with straps and frost caps.
    for ix in range(3):
        for iz in range(2):
            x = -1 / 3 + ix / 3
            z = -0.25 + iz * 0.5
            box(p, (0.31, 0.9, 0.47), (x, -0.04, z), "w_frost", bevel=0.01)
            box(p, (0.32, 0.08, 0.48), (x, -0.46, z), "w_steel")  # pallet
            for sy in (-0.2, 0.2):
                box(p, (0.322, 0.03, 0.482), (x, sy, z), "w_hazard")  # straps
    box(p, (1.0, 0.02, 1.0), (0, 0.42, 0), "w_frost")


def build_oven_tray(p):
    box(p, (1.0, 0.12, 1.0), (0, 0.44, 0), "w_grate")
    for sx in (-1, 1):
        box(p, (1.0, 0.25, 0.04), (0, 0.4, sx * 0.48), "w_steel")
        box(p, (0.04, 0.25, 1.0), (sx * 0.48, 0.4, 0), "w_steel")


# --- the shelter ------------------------------------------------------------------

SW, SH, SD = 14.0, 6.0, 18.0
DOOR_W, DOOR_H = 9.0, 4.5


def build_shelter(p):
    hw, hd = SW / 2, SD / 2
    t = 0.5
    ow, od = hw + t, hd + t
    # Concrete plinth and the clad walls above it.
    for sx in (-1, 1):
        box(p, (0.7, 1.2, SD + 1.4), (sx * (ow + 0.05), 0.6, 0), "w_concrete", bevel=0.05)
        box(p, (0.3, SH + 0.3 - 1.2, SD + 1.0), (sx * (ow - 0.05), 1.2 + (SH - 0.9) / 2, 0), "w_cladding")
    box(p, (SW + 2.4, 1.2, 0.7), (0, 0.6, -(od + 0.05)), "w_concrete", bevel=0.05)
    box(p, (SW + 1.0, SH - 0.9, 0.3), (0, 1.2 + (SH - 0.9) / 2, -(od - 0.05)), "w_cladding")
    # Front: clad either side of the door and above it.
    side = (SW - DOOR_W) / 2 - 0.9
    for sx in (-1, 1):
        cx = sx * (DOOR_W / 2 + 0.9 + side / 2 + 0.25)
        box(p, (side + 0.6, 1.2, 0.7), (cx, 0.6, hd + 0.3), "w_concrete", bevel=0.05)
        box(p, (side + 0.6, SH - 0.9, 0.3), (cx, 1.2 + (SH - 0.9) / 2, hd + 0.4), "w_cladding")
    box(p, (DOOR_W + 2.0, SH - DOOR_H - 0.6, 0.3), (0, DOOR_H + 0.6 + (SH - DOOR_H - 0.3) / 2, hd + 0.4), "w_cladding")
    # Steel portal round the door: jambs with hazard paint, and the header.
    for sx in (-1, 1):
        x = sx * (DOOR_W / 2 + 0.45)
        box(p, (0.9, DOOR_H + 0.6, 1.0), (x, (DOOR_H + 0.6) / 2, hd + 0.4), "w_steel", bevel=0.06)
        for k in range(5):
            box(p, (0.92, 0.38, 1.02), (x, 0.25 + k * 0.4 * 2, hd + 0.4), "w_hazard")
        # Bollards and a wall lamp each side.
        cyl(p, 0.3, 1.4, (sx * (DOOR_W / 2 + 1.6), 0.7, hd + 1.8), "w_hazard", segs=12)
        cyl(p, 0.32, 0.2, (sx * (DOOR_W / 2 + 1.6), 1.45, hd + 1.8), "w_steel", segs=12)
        box(p, (0.8, 0.5, 0.5), (sx * (DOOR_W / 2 + 1.6), DOOR_H + 0.4, hd + 0.8), "w_steel", bevel=0.05)
        box(p, (0.7, 0.08, 0.4), (sx * (DOOR_W / 2 + 1.6), DOOR_H + 0.13, hd + 0.85), "w_lamp")
    box(p, (DOOR_W + 1.8, 0.9, 1.1), (0, DOOR_H + 0.45, hd + 0.45), "w_steel", bevel=0.06)
    box(p, (DOOR_W + 1.0, 0.15, 0.15), (0, 0.06, hd + 0.4), "w_metal")  # threshold
    # Roof: parapet, membrane, scrubber and fans (the oxygen plant), vent stacks.
    box(p, (SW + 1.6, 0.4, SD + 1.6), (0, SH + 0.3, 0), "w_steel")
    for sx in (-1, 1):
        box(p, (0.4, 0.8, SD + 1.6), (sx * (ow + 0.1), SH + 0.9, 0), "w_cladding")
    for sz in (-1, 1):
        box(p, (SW + 1.6, 0.8, 0.4), (0, SH + 0.9, sz * (od + 0.1)), "w_cladding")
    box(p, (6.0, 2.2, 4.0), (-2.0, SH + 1.6, -4.0), "w_cladding", bevel=0.08)
    for k in range(2):
        cyl(p, 1.1, 0.4, (-3.4 + k * 2.8, SH + 2.9, -4.0), "w_steel", segs=16)
        cyl(p, 0.95, 0.42, (-3.4 + k * 2.8, SH + 2.9, -4.0), "w_rubber", segs=16)
    for k in range(3):
        cyl(p, 0.5, 3.0 + k * 0.5, (4.0, SH + 1.8 + k * 0.25, -6.0 + k * 2.0), "w_steel", segs=10)
        cyl(p, 0.65, 0.3, (4.0, SH + 3.4 + k * 0.5, -6.0 + k * 2.0), "w_steel", segs=10)
    tube(p, [(-5.0, SH + 1.0, -4.0), (-5.6, SH + 1.0, -4.0), (-5.6, SH + 0.6, 2.0), (-1.0, SH + 0.6, 2.0)], 0.35, "w_steel", segs=10)
    # Downpipes at the back corners.
    for sx in (-1, 1):
        cyl(p, 0.16, SH, (sx * (ow + 0.3), SH / 2, -(od - 0.4)), "w_steel", segs=8)
    # Inside: lining panels, ceiling beams, strip lights, pipes.
    for sx in (-1, 1):
        box(p, (0.12, SH - 0.2, SD - 0.4), (sx * (hw - 0.06), SH / 2, 0), "w_lining")
    box(p, (SW - 0.4, SH - 0.2, 0.12), (0, SH / 2, -(hd - 0.06)), "w_lining")
    box(p, (SW, 0.1, SD), (0, SH - 0.05, 0), "w_lining")
    for k in range(6):
        z = -hd + 1.5 + k * 3.0
        ibeam(p, SW - 0.2, 0.5, 0.3, 0.06, 0.06, xform(V(0, SH - 0.35, z), rot_y(90)), "w_steel")
        box(p, (0.3, 0.12, 2.0), (-2.5, SH - 0.66, z + 1.5), "w_lamp_cold") if k < 5 else None
        box(p, (0.3, 0.12, 2.0), (2.5, SH - 0.66, z + 1.5), "w_lamp_cold") if k < 5 else None
    for k, (y, r) in enumerate(((SH - 0.5, 0.14), (SH - 0.85, 0.1), (SH - 1.1, 0.08))):
        tube(p, [(hw - 0.4 - k * 0.35, y, -hd + 0.3), (hw - 0.4 - k * 0.35, y, hd - 0.6)], r, "w_steel" if k else "w_hazard", segs=8)
    # Floor: bay lines and a drain.
    for sx in (-1, 1):
        box(p, (0.18, 0.01, SD - 3.0), (sx * 3.6, 0.045, -0.5), "w_line")
    box(p, (5.0, 0.01, 0.18), (0, 0.045, -hd + 2.2), "w_line")
    box(p, (1.2, 0.02, 0.4), (0, 0.045, -2.0), "w_grate")
    # Right wall: workbench, tool board, tyre rack, fuel hose reel by the door.
    bx = hw - 0.5
    box(p, (0.9, 0.08, 3.6), (bx - 0.1, 0.95, -4.5), "w_steel")
    for z in (-6.1, -2.9):
        box(p, (0.8, 0.9, 0.08), (bx - 0.1, 0.45, z), "w_steel")
    for k in range(3):
        box(p, (0.7, 0.25, 1.0), (bx - 0.1, 0.75 - k * 0.27, -5.3), "w_paint", bevel=0.02)
    box(p, (0.06, 1.4, 3.4), (hw - 0.14, 2.0, -4.5), "w_grate")
    for k in range(6):
        box(p, (0.1, 0.5, 0.08), (hw - 0.25, 2.0 + (k % 2) * 0.4, -5.8 + k * 0.5), "w_metal")
    for k in range(3):
        cyl(p, 0.5, 0.4, (hw - 0.6, 0.55, -0.6 + k * 0.5), "w_rubber", basis=rot_z(90).to_3x3(), segs=16)
    box(p, (0.6, 0.06, 2.0), (hw - 0.55, 0.1, -0.1), "w_steel")
    box(p, (0.6, 1.8, 1.0), (hw - 0.5, 0.9, 5.5), "w_paint", bevel=0.04)
    cyl(p, 0.5, 0.3, (hw - 0.85, 1.3, 5.5), "w_steel", basis=rot_z(90).to_3x3(), segs=16)
    box(p, (0.3, 0.3, 0.12), (hw - 0.82, 1.6, 6.05), "w_lamp")
    # Back wall: shelving with crates, oxygen bottles, an inner hatch.
    for k in range(3):
        box(p, (4.0, 0.06, 0.8), (-3.2, 0.5 + k * 0.9, -hd + 0.6), "w_steel")
    for sx in (-1, 1):
        box(p, (0.06, 2.4, 0.8), (-3.2 + sx * 2.0, 1.2, -hd + 0.6), "w_steel")
    for k, (x, y) in enumerate(((-4.4, 0.75), (-3.4, 0.75), (-2.3, 1.65), (-4.0, 1.65), (-2.8, 2.55))):
        box(p, (0.8, 0.45, 0.6), (x, y, -hd + 0.6), "w_paint" if k % 2 else "w_hazard", bevel=0.03)
    for k in range(4):
        cyl(p, 0.22, 1.6, (2.0 + k * 0.5, 0.8, -hd + 0.4), "w_robot", segs=12)
    box(p, (1.6, 2.4, 0.25), (4.8, 1.2, -hd + 0.2), "w_steel", bevel=0.05)
    box(p, (0.5, 0.5, 0.06), (4.8, 1.7, -hd + 0.34), "w_glass")
    # Left wall near the door: a locker and a bench (the tablet goes further back).
    box(p, (0.6, 2.0, 1.2), (-hw + 0.4, 1.0, 5.6), "w_paint", bevel=0.03)
    box(p, (0.5, 0.06, 2.0), (-hw + 0.35, 0.5, 3.4), "w_steel")
    # Door tracks: up the jambs inside, curving onto the ceiling.
    zd = hd - 0.15
    for sx in (-1, 1):
        x = sx * (DOOR_W / 2 + 0.2)
        pts = [(x, 0.0, zd), (x, DOOR_H + 0.1, zd)]
        for k in range(1, 7):
            a = k / 6 * math.pi / 2
            pts.append((x, DOOR_H + 0.1 + math.sin(a) * 0.55, zd - (1 - math.cos(a)) * 0.55))
        pts.append((x, DOOR_H + 0.65, zd - 5.4))
        tube(p, pts, 0.07, "w_metal", segs=6)
        box(p, (0.1, 0.4, 0.1), (x, DOOR_H + 0.9, zd - 5.4), "w_steel")
    # Door motor and its warning lamp housing (the game spins the light).
    box(p, (0.8, 0.6, 1.0), (DOOR_W / 2 - 0.4, DOOR_H + 1.0, zd - 1.6), "w_steel", bevel=0.04)
    tube(p, [(DOOR_W / 2 - 0.4, DOOR_H + 1.0, zd - 1.1), (DOOR_W / 2 + 0.2, DOOR_H + 1.0, zd - 0.6)], 0.05, "w_rubber", segs=4)
    # Mast with the beacon lamp at the front corner (the game hangs its light there).
    mx, mz = hw + 1.5, hd
    cyl(p, 0.25, 24.0, (mx, 12.0, mz), "w_steel", segs=10)
    cyl(p, 0.6, 0.6, (mx, 0.3, mz), "w_concrete", segs=12)
    for y in (6.0, 12.0, 18.0):
        tube(p, [(mx, y, mz), (mx - 1.0, y - 0.6, mz)], 0.06, "w_steel", segs=4)
    box(p, (1.0, 0.2, 1.0), (mx, 23.3, mz), "w_steel")


def build_door_panel(p, glazed=False):
    w, h, t = DOOR_W + 0.4, 0.6, 0.08
    # Amber painted steel sections with a pressed rib, joined by hinges at the seams.
    box(p, (w, h - 0.02, t), (0, 0, 0), "w_robot", bevel=0.015)
    box(p, (w - 0.3, 0.08, t + 0.03), (0, 0.02, 0), "w_robot", bevel=0.02)
    box(p, (w, 0.03, t + 0.03), (0, h / 2 - 0.02, 0), "w_rubber")
    for k in range(-3, 4):
        box(p, (0.16, 0.12, t + 0.06), (k * 1.4, h / 2 - 0.03, -0.02), "w_steel")
    for sx in (-1, 1):
        cyl(p, 0.07, 0.12, (sx * (w / 2 + 0.04), 0, 0), "w_metal", basis=rot_z(90).to_3x3(), segs=8)
    if glazed:
        for k in range(4):
            x = -3.0 + k * 2.0
            box(p, (1.1, 0.34, t + 0.02), (x, 0, 0), "w_glass")
            box(p, (1.25, 0.46, t + 0.01), (x, 0, 0), "w_rubber")


# --- export -----------------------------------------------------------------

def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    mats = rc.ensure_materials()
    builders = [
        ("Container", build_container, 3.0),
        ("ContainerFar", build_container_far, 0.0),
        ("Tank", build_tank, 4.0),
        ("TankFar", lambda p: build_tank(p, far=True), 0.0),
        ("ShedRoof", build_shed_roof, 0.0),
        ("Dock", build_dock, 2.0),
        ("Vent", build_vent, 1.0),
        ("Downpipe", build_downpipe, 0.0),
        ("CraneRail", build_crane_rail, 0.0),
        ("RailBed", build_rail_bed, 0.0),
        ("RobotFrame", build_robot_frame, 4.0),
        ("RobotTrolley", build_robot_trolley, 3.0),
        ("RobotSpreader", build_robot_spreader, 2.0),
        ("RobotRope", build_robot_rope, 0.0),
        ("HallRib", build_hall_rib, 0.0),
        ("HallTruss", build_hall_truss, 0.0),
        ("FrozenStock", build_frozen_stock, 0.0),
        ("OvenTray", build_oven_tray, 0.0),
        ("Shelter", build_shelter, 1.2),
        ("DoorPanel", build_door_panel, 0.0),
        ("DoorPanelGlazed", lambda p: build_door_panel(p, glazed=True), 0.0),
    ]
    objs = []
    for name, build, reach in builders:
        part = Part(name)
        build(part)
        bmesh.ops.remove_doubles(part.bm, verts=part.bm.verts, dist=1e-5)
        ao = rc.bake_occlusion([part], rays=24, reach=reach)[name] if BAKE_AO and reach > 0 else None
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
