"""Builds the rover cabin (V1) in Blender and exports it to game/art/rover/cabin.glb.

Run with Blender 5.2 LTS (or the matching `bpy` module from PyPI):
    blender --background --python art/blender/rover_cabin.py
    python art/blender/rover_cabin.py          # with `pip install bpy==5.2.*`

Everything is written in the game's rover space, the same numbers as the approved
grey-box mockup (game/tools/mockups/cabin_mockup.gd): +Y up, +Z forward, +X the
driver's (left) side, metres. Blender is Z-up, so each mesh is turned into
Blender's axes just before it becomes an object; the glTF exporter turns it back.

Materials are named slots only. The game swaps them for its own worn-metal,
plastic, rubber and glass materials (game/art/rover/materials/), which tile from
free CC0 textures in object space, so nothing here needs a UV unwrap except the
screens and the glass, which get plain 0..1 quads.

Each object carries a COLOR_0 attribute: red is ambient occlusion, ray-cast here
against the whole cabin (grime gathers in the corners). Bevels are smooth-shaded so
the game's shader can find the worn edges from how fast the normal turns.
"""

import math
import os
import sys

import bpy  # noqa: I001  (bpy first: it makes bmesh importable)
import bmesh
from mathutils import Matrix, Vector

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.normpath(os.path.join(HERE, "..", "..", "game", "art", "rover", "cabin.glb"))
BAKE_AO = "--no-bake" not in sys.argv

# Same anchors as the mockup.
EYE = Vector((0.45, 1.72, 0.35))
WS_BOTTOM = Vector((0.0, 1.40, 1.15))
WS_TOP = Vector((0.0, 2.0, 0.75))
WS_WIDTH = 1.84
# Wiper park angles, degrees from straight up toward the passenger side. RoverCabin
# (game/systems/cabin/rover_cabin.gd) sweeps them back toward the driver from here.
WIPER_REST = (80.0, 78.0)

# Rover space -> Blender space (a quarter turn about X), and back.
TO_BL = Matrix.Rotation(math.radians(90.0), 4, "X")
TO_GD = TO_BL.inverted()

# Material slots, in the order they are indexed. Colours are only for previews:
# the game replaces every one of them.
MATERIALS = {
    "paint": (0.20, 0.20, 0.21, 0.6, 0.35),      # worn gunmetal structure
    "plastic": (0.06, 0.06, 0.07, 0.8, 0.0),     # dash, trims
    "rubber": (0.03, 0.03, 0.035, 0.9, 0.0),     # seals, grips, glare shield
    "metal": (0.55, 0.55, 0.57, 0.35, 1.0),      # rivets, hinges, handles
    "floor": (0.35, 0.36, 0.37, 0.5, 1.0),       # diamond plate
    "leather": (0.05, 0.045, 0.05, 0.6, 0.0),    # seats, wheel rim
    "fabric": (0.12, 0.11, 0.13, 0.95, 0.0),     # headliner, seat inserts
    "hull": (0.85, 0.83, 0.87, 0.55, 0.1),       # the rover's white paint
    "stripe": (0.42, 0.25, 0.63, 0.45, 0.1),     # the purple stripe
    "cab": (0.42, 0.25, 0.63, 0.5, 0.1),         # purple cab skin
    "lamp_amber": (0.96, 0.64, 0.35, 0.4, 0.0),  # glowing caps and lenses
    "lamp_cyan": (0.5, 0.85, 0.94, 0.4, 0.0),
    "lamp_lavender": (0.73, 0.55, 1.0, 0.4, 0.0),
    "lamp_red": (1.0, 0.35, 0.3, 0.4, 0.0),
    "lamp_dark": (0.1, 0.1, 0.12, 0.4, 0.0),     # unlit caps
    "hazard": (0.9, 0.62, 0.2, 0.6, 0.2),        # amber and black hazard stripes
    "screen": (0.02, 0.02, 0.03, 0.2, 0.0),      # live dash screens (UV 0..1)
    "glass": (0.6, 0.6, 0.65, 0.05, 0.0),        # windows (UV 0..1)
    "mirror": (0.7, 0.7, 0.75, 0.05, 1.0),
    # Used by the body, wheels and arm (art/blender/rover_body.py).
    "chassis": (0.1, 0.1, 0.11, 0.7, 0.3),       # dark frame, flares, bumpers
    "tire": (0.04, 0.04, 0.045, 0.9, 0.0),       # tyre rubber
    "lamp_white": (0.95, 0.93, 0.85, 0.3, 0.0),  # headlamps
}
MAT_INDEX = {name: i for i, name in enumerate(MATERIALS)}


# --- small maths ----------------------------------------------------------

def V(x, y, z):
    return Vector((x, y, z))


def rot_x(deg):
    return Matrix.Rotation(math.radians(deg), 4, "X")


def rot_y(deg):
    return Matrix.Rotation(math.radians(deg), 4, "Y")


def rot_z(deg):
    return Matrix.Rotation(math.radians(deg), 4, "Z")


def xform(pos, basis=None):
    m = Matrix.Translation(pos)
    if basis is not None:
        m = m @ (basis.to_4x4() if len(basis) == 3 else basis)
    return m


def basis_from(x, y, z):
    m = Matrix((x, y, z)).transposed()
    return m.to_4x4()


def facing_basis(pos, extra_pitch=0.0):
    """+Z toward the driver's eye (pitch only), like the mockup's _facing()."""
    to_eye = EYE - pos
    to_eye.x = 0.0
    z = to_eye.normalized()
    x = V(0, 1, 0).cross(z).normalized()
    y = z.cross(x)
    return basis_from(x, y, z) @ rot_x(extra_pitch)


def ws_basis():
    up = (WS_TOP - WS_BOTTOM).normalized()
    x = V(1, 0, 0)
    z = x.cross(up).normalized()
    return basis_from(x, up, z)


def along(a, b):
    """A basis whose +Y runs from a to b, with +X kept level (toward the rover's +X)."""
    y = (b - a).normalized()
    x = V(1, 0, 0) - y * y.x
    if x.length < 1e-4:
        x = V(0, 0, 1) - y * y.z
    x.normalize()
    z = x.cross(y)
    return basis_from(x, y, z)


# --- mesh builder ---------------------------------------------------------

class Part:
    """One exported object: a bmesh in rover space with per-face material slots."""

    def __init__(self, name, origin=None):
        self.name = name
        self.bm = bmesh.new()
        self.origin = origin if origin is not None else Matrix.Identity(4)
        self.uv = self.bm.loops.layers.uv.new("UVMap")

    def add(self, bm_src, matrix, mat):
        """Append a temporary bmesh, transformed into this part's local space."""
        bm_src.transform(self.origin.inverted() @ matrix)
        idx = MAT_INDEX[mat]
        src_uv = bm_src.loops.layers.uv.active
        vmap = {v: self.bm.verts.new(v.co) for v in bm_src.verts}
        for f in bm_src.faces:
            try:
                nf = self.bm.faces.new([vmap[v] for v in f.verts])
            except ValueError:
                continue  # an exact duplicate face
            nf.material_index = idx
            if src_uv is not None:
                for a, b in zip(f.loops, nf.loops):
                    b[self.uv].uv = a[src_uv].uv
        bm_src.free()


def _bevel_all(bm, width, segs):
    if width <= 0.0:
        return
    bmesh.ops.bevel(bm, geom=list(bm.edges), offset=width, offset_type="OFFSET",
                    segments=segs, profile=0.5, affect="EDGES", clamp_overlap=True)


def box(part, size, matrix, mat, bevel=0.004, segs=2):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=Vector(size), verts=bm.verts)
    _bevel_all(bm, min(bevel, min(size) * 0.45), segs)
    part.add(bm, matrix, mat)


def cyl(part, r, h, matrix, mat, segs=16, r2=None, bevel=0.0, bsegs=1):
    """Cylinder (or cone) along local +Y, centred, like Godot's CylinderMesh."""
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=segs,
                          radius1=r, radius2=r if r2 is None else r2, depth=h)
    bmesh.ops.transform(bm, matrix=rot_x(-90.0), verts=bm.verts)
    if bevel > 0.0:
        rims = [e for e in bm.edges if len(e.link_faces) == 2
                and abs(e.link_faces[0].normal.dot(e.link_faces[1].normal)) < 0.5]
        bmesh.ops.bevel(bm, geom=rims, offset=bevel, segments=bsegs, profile=0.5,
                        affect="EDGES", clamp_overlap=True)
    part.add(bm, matrix, mat)


def dome(part, r, matrix, mat, segs=8, squash=0.55):
    """A rivet head: a squashed half sphere on local +Z."""
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=segs, v_segments=4, radius=r)
    for v in bm.verts:
        v.co.z = max(v.co.z, -0.2 * r) * squash
    part.add(bm, matrix, mat)


def torus(part, R, r, matrix, mat, segs=48, rsegs=12, bumps=0, bump_h=0.0):
    """A ring in the local XY plane around +Z. Optional finger bumps on the inside."""
    bm = bmesh.new()
    rings = []
    for i in range(segs):
        u = 2 * math.pi * i / segs
        bump = 0.0
        if bumps:
            bump = bump_h * max(0.0, math.cos(u * bumps)) ** 6
        ring = []
        for j in range(rsegs):
            v = 2 * math.pi * j / rsegs
            rr = r + bump * max(0.0, -math.cos(v))
            w = R + rr * math.cos(v)
            ring.append(bm.verts.new((w * math.cos(u), w * math.sin(u), rr * math.sin(v) * 1.15)))
        rings.append(ring)
    for i in range(segs):
        a, b = rings[i], rings[(i + 1) % segs]
        for j in range(rsegs):
            bm.faces.new((a[j], b[j], b[(j + 1) % rsegs], a[(j + 1) % rsegs]))
    part.add(bm, matrix, mat)


def tube(part, points, r, mat, segs=8):
    """A cable or pipe through a list of points (rover space)."""
    bm = bmesh.new()
    rings = []
    for k, p in enumerate(points):
        a = points[max(k - 1, 0)]
        b = points[min(k + 1, len(points) - 1)]
        t = (b - a).normalized()
        helper = V(0, 1, 0) if abs(t.y) < 0.9 else V(1, 0, 0)
        n1 = t.cross(helper).normalized()
        n2 = t.cross(n1).normalized()
        ring = [bm.verts.new(p + (n1 * math.cos(2 * math.pi * j / segs) + n2 * math.sin(2 * math.pi * j / segs)) * r)
                for j in range(segs)]
        rings.append(ring)
    for k in range(len(rings) - 1):
        a, b = rings[k], rings[k + 1]
        for j in range(segs):
            bm.faces.new((a[j], a[(j + 1) % segs], b[(j + 1) % segs], b[j]))
    bm.faces.new(list(reversed(rings[0])))
    bm.faces.new(rings[-1])
    part.add(bm, Matrix.Identity(4), mat)


def rounded_rect(w, h, r, n):
    pts = []
    cx, cy = w / 2 - r, h / 2 - r
    centers = [(cx, cy), (-cx, cy), (-cx, -cy), (cx, -cy)]
    for c in range(4):
        for i in range(n + 1):
            a = (c + i / n) * math.pi / 2
            pts.append((centers[c][0] + math.cos(a) * r, centers[c][1] + math.sin(a) * r))
    return pts


def frame(part, outer, inner, r_out, r_in, depth, matrix, mat, back_depth=None, bevel=0.008):
    """A flat frame between two rounded rectangles (local XY), with a lip toward -Z."""
    bm = bmesh.new()
    n = 6
    o = rounded_rect(outer[0], outer[1], r_out, n)
    i = rounded_rect(inner[0], inner[1], r_in, n)
    bd = depth if back_depth is None else back_depth
    lo = [bm.verts.new((x, y, 0.0)) for x, y in o]
    li = [bm.verts.new((x, y, 0.0)) for x, y in i]
    li2 = [bm.verts.new((x, y, -depth)) for x, y in i]
    lo2 = [bm.verts.new((x, y, -bd)) for x, y in o]
    c = len(o)
    for k in range(c):
        k2 = (k + 1) % c
        bm.faces.new((lo[k], lo[k2], li[k2], li[k]))
        bm.faces.new((li[k], li[k2], li2[k2], li2[k]))
        bm.faces.new((li2[k], li2[k2], lo2[k2], lo2[k]))
        bm.faces.new((lo2[k], lo2[k2], lo[k2], lo[k]))
    bm.normal_update()
    front = [e for e in bm.edges if all(abs(v.co.z) < 1e-6 for v in e.verts)
             and len(e.link_faces) == 2 and e.link_faces[0].normal.dot(e.link_faces[1].normal) < 0.5]
    if bevel > 0:
        bmesh.ops.bevel(bm, geom=front, offset=bevel, segments=2, profile=0.5,
                        affect="EDGES", clamp_overlap=True)
    part.add(bm, matrix, mat)


def quad(part, size, matrix, mat):
    """A UV-mapped 0..1 quad in local XY facing +Z (screens, glass)."""
    bm = bmesh.new()
    w, h = size[0] / 2, size[1] / 2
    vs = [bm.verts.new(p) for p in ((-w, -h, 0), (w, -h, 0), (w, h, 0), (-w, h, 0))]
    f = bm.faces.new(vs)
    uv = bm.loops.layers.uv.new("UVMap")
    # Blender's V runs up the image; the glTF exporter flips it for the game.
    for loop, (u, v) in zip(f.loops, ((0, 0), (1, 0), (1, 1), (0, 1))):
        loop[uv].uv = (u, v)
    part.add(bm, matrix, mat)


def rect_perimeter(w, h, t):
    per = 2 * (w + h)
    d = t * per
    if d < w:
        return (-w / 2 + d, h / 2)
    d -= w
    if d < h:
        return (w / 2, h / 2 - d)
    d -= h
    if d < w:
        return (w / 2 - d, -h / 2)
    d -= w
    return (-w / 2, -h / 2 + d)


def rivet_row(part, matrix, a, b, count, r=0.009):
    """Rivets from local point a to b on a surface facing local +Z."""
    for k in range(count):
        t = (k + 0.5) / count
        p = a.lerp(b, t)
        dome(part, r, matrix @ Matrix.Translation(p), "metal")


def screw(part, matrix, r=0.006):
    """A slotted screw head facing local +Z."""
    cyl(part, r, 0.004, matrix @ rot_x(90.0), "metal", segs=10)
    box(part, (r * 1.6, r * 0.3, 0.002), matrix @ Matrix.Translation((0, 0, 0.002)), "rubber", bevel=0)


# --- the cabin ------------------------------------------------------------

def build_structure(p):
    # Roof skin, three ribs across it, and padded headliner panels between.
    box(p, (2.02, 0.05, 2.0), xform(V(0, 2.085, -0.2)), "paint", bevel=0.01)
    for z in (0.52, -0.08, -0.68):
        box(p, (2.0, 0.07, 0.09), xform(V(0, 2.03, z)), "paint", bevel=0.012, segs=3)
        for x in (-0.85, -0.45, 0.0, 0.45, 0.85):
            dome(p, 0.008, xform(V(x, 1.994, z)) @ rot_x(90.0), "metal")
    for z0, z1 in ((0.52, -0.08), (-0.08, -0.68)):
        zc = (z0 + z1) / 2
        for x in (0.48, -0.48):
            box(p, (0.86, 0.035, 0.48), xform(V(x, 2.045, zc)), "fabric", bevel=0.015, segs=3)
    # Brow over the windscreen header, with a rubber seal and two sun visors.
    box(p, (2.08, 0.1, 0.3), xform(V(0, 2.1, 0.66)), "paint", bevel=0.015, segs=3)
    box(p, (1.9, 0.025, 0.03), xform(V(0, 2.045, 0.78)), "rubber", bevel=0.006)
    for x, flip in ((0.48, 0.0), (-0.48, 0.0)):
        vb = rot_x(-8.0)
        box(p, (0.62, 0.022, 0.2), xform(V(x, 2.02, 0.6)) @ vb, "fabric", bevel=0.009, segs=2)
        cyl(p, 0.008, 0.6, xform(V(x, 2.035, 0.7)) @ rot_z(90.0), "metal", segs=8)
        box(p, (0.04, 0.03, 0.03), xform(V(x + 0.32, 2.04, 0.7)), "plastic", bevel=0.005)
    # Floor: diamond plate on a stepped base, with a raised footrest.
    box(p, (2.0, 0.06, 2.4), xform(V(0, 1.13, 0.1)), "floor", bevel=0.006)
    box(p, (0.5, 0.05, 0.3), xform(V(0.78, 1.18, 0.88)) @ rot_x(-25.0), "floor", bevel=0.006)
    # Pedals under the wheel: brake pad and a hinged accelerator.
    box(p, (0.1, 0.14, 0.02), xform(V(0.52, 1.27, 0.95)) @ rot_x(-30.0), "rubber", bevel=0.006)
    box(p, (0.02, 0.2, 0.02), xform(V(0.52, 1.34, 1.0)) @ rot_x(-30.0), "metal", bevel=0.003)
    box(p, (0.07, 0.2, 0.015), xform(V(0.36, 1.22, 0.98)) @ rot_x(-55.0), "rubber", bevel=0.005)
    # Back wall: a bulkhead around the airlock hatch to the arm bay.
    build_bulkhead(p)
    # Door panels below the side windows, with stamped ribs, arm rests and pulls.
    for s in (1.0, -1.0):
        box(p, (0.1, 0.5, 2.3), xform(V(s * 0.99, 1.17, 0.15)), "paint", bevel=0.01)
        for z in (-0.6, -0.1, 0.4, 0.85):
            box(p, (0.03, 0.34, 0.06), xform(V(s * 0.935, 1.17, z)), "paint", bevel=0.012, segs=3)
        box(p, (0.09, 0.05, 0.9), xform(V(s * 0.92, 1.42, 0.25)), "plastic", bevel=0.012, segs=3)
        box(p, (0.07, 0.025, 0.82), xform(V(s * 0.915, 1.455, 0.25)), "leather", bevel=0.01, segs=3)
        box(p, (0.05, 0.08, 0.36), xform(V(s * 0.86, 1.36, 0.45)), "rubber", bevel=0.012, segs=3)
        # Map pocket and a lever-style door handle.
        box(p, (0.06, 0.16, 0.5), xform(V(s * 0.9, 1.0, 0.55)), "plastic", bevel=0.01)
        box(p, (0.03, 0.03, 0.14), xform(V(s * 0.92, 1.33, -0.05)), "metal", bevel=0.008, segs=2)
        cyl(p, 0.022, 0.02, xform(V(s * 0.935, 1.33, 0.02)) @ rot_z(90.0), "metal", segs=12)
        # B-pillar behind the window, with a seat-belt loop.
        box(p, (0.12, 1.2, 0.14), xform(V(s * 0.96, 1.5, -0.62)), "paint", bevel=0.015, segs=3)
        box(p, (0.03, 0.06, 0.07), xform(V(s * 0.89, 1.86, -0.58)), "plastic", bevel=0.008)
        box(p, (0.01, 0.65, 0.05), xform(V(s * 0.88, 1.52, -0.5)) @ rot_x(8.0), "fabric", bevel=0)
    # Fire extinguisher strapped to the passenger B-pillar.
    fx = V(-0.84, 1.42, -0.5)
    cyl(p, 0.055, 0.34, xform(fx), "lamp_red", segs=20, bevel=0.02, bsegs=3)
    cyl(p, 0.025, 0.06, xform(fx + V(0, 0.2, 0)), "metal", segs=12)
    box(p, (0.1, 0.02, 0.03), xform(fx + V(0, 0.24, 0.02)), "metal", bevel=0.004)
    tube(p, [fx + V(0.02, 0.23, 0.04), fx + V(0.06, 0.15, 0.07), fx + V(0.065, -0.05, 0.06)], 0.008, "rubber")
    for y in (-0.08, 0.1):
        torus(p, 0.058, 0.006, xform(fx + V(0, y, 0)) @ rot_x(90.0), "metal", segs=24, rsegs=6)


def build_bulkhead(p):
    z = -1.05
    box(p, (2.0, 1.2, 0.08), xform(V(0, 1.5, z)), "paint", bevel=0.01)
    hb = Matrix.Translation(V(0, 1.55, z + 0.045))
    frame(p, (0.82, 0.92), (0.62, 0.74), 0.1, 0.12, 0.04, hb, "paint", bevel=0.01)
    for k in range(20):
        x, y = rect_perimeter(0.72, 0.83, k / 20)
        dome(p, 0.008, hb @ Matrix.Translation((x, y, 0.0)), "metal")
    # The hatch: a recessed door with a locking wheel and a warning stripe.
    box(p, (0.62, 0.74, 0.04), hb @ Matrix.Translation((0, 0, -0.02)), "paint", bevel=0.02, segs=3)
    torus(p, 0.11, 0.012, hb @ Matrix.Translation((0, 0.02, 0.03)), "metal", segs=32, rsegs=8)
    cyl(p, 0.03, 0.05, hb @ Matrix.Translation((0, 0.02, 0.01)) @ rot_x(90.0), "metal", segs=16, bevel=0.006)
    for a in (0, 120, 240):
        box(p, (0.012, 0.11, 0.012), hb @ Matrix.Translation((0, 0.02, 0.03)) @ rot_z(a) @ Matrix.Translation((0, 0.055, 0)), "metal", bevel=0.003)
    for k in range(6):
        box(p, (0.07, 0.06, 0.004), hb @ Matrix.Translation((-0.21 + k * 0.084, -0.3, 0.002)) @ rot_z(35.0),
            "hazard" if k % 2 == 0 else "rubber", bevel=0)
    # Hinges on the right, a status lamp above.
    for y in (0.22, -0.22):
        cyl(p, 0.02, 0.1, hb @ Matrix.Translation((-0.33, y, 0.02)), "metal", segs=12, bevel=0.004)
    box(p, (0.1, 0.04, 0.03), hb @ Matrix.Translation((0, 0.51, 0.0)), "plastic", bevel=0.006)
    box(p, (0.07, 0.022, 0.01), hb @ Matrix.Translation((0, 0.51, 0.016)), "lamp_amber", bevel=0.003)
    # Conduits running up the bulkhead into the roof.
    for x in (0.62, 0.7):
        tube(p, [V(x, 0.95, z + 0.06), V(x, 1.8, z + 0.06), V(x, 1.95, z + 0.12), V(x, 2.0, z + 0.3)], 0.014, "rubber")
    for y in (1.1, 1.4, 1.7):
        box(p, (0.2, 0.03, 0.03), xform(V(0.66, y, z + 0.07)), "metal", bevel=0.005)


def build_windscreen(p, glasses):
    b = ws_basis()
    center = (WS_BOTTOM + WS_TOP) / 2
    height = (WS_TOP - WS_BOTTOM).length
    m = xform(center, b)
    frame(p, (2.06, height + 0.34), (WS_WIDTH - 0.06, height - 0.04), 0.03, 0.1, 0.07, m, "paint", bevel=0.012)
    # A rubber seal around the glass and a second, raised inner frame.
    frame(p, (WS_WIDTH + 0.02, height + 0.04), (WS_WIDTH - 0.08, height - 0.06), 0.11, 0.09, 0.01,
          m @ Matrix.Translation((0, 0, 0.004)), "rubber", bevel=0.003)
    frame(p, (WS_WIDTH + 0.08, height + 0.12), (WS_WIDTH + 0.0, height + 0.03), 0.12, 0.11, 0.02,
          m @ Matrix.Translation((0, 0, 0.018)), "paint", bevel=0.006)
    glass = Part("Windscreen", m @ Matrix.Translation((0, 0, 0.012)))
    quad(glass, (WS_WIDTH, height + 0.02), glass.origin, "glass")
    glasses.append(glass)
    # Rivets in two rows round the frame, the "built to survive" read.
    for row, (pad, count, r) in enumerate(((0.1, 34, 0.0095), (0.24, 40, 0.008))):
        for k in range(count):
            x, y = rect_perimeter(WS_WIDTH - 0.06 + pad, height - 0.04 + pad, k / count)
            dome(p, r, m @ Matrix.Translation((x, y, 0.004 + row * 0.0)), "metal")
    # Corner gussets bolted across the frame corners.
    for sx in (1.0, -1.0):
        for sy in (1.0, -1.0):
            c = Vector((sx * (WS_WIDTH / 2 + 0.02), sy * (height / 2 + 0.03), 0.012))
            g = m @ Matrix.Translation(c) @ rot_z(45.0 * sx * sy)
            box(p, (0.16, 0.05, 0.014), g, "paint", bevel=0.006)
            for t in (-0.05, 0.05):
                screw(p, g @ Matrix.Translation((t, 0, 0.007)), 0.007)
    # A-pillars: a heavy outer post and an inner trim, with a grab handle.
    pitch = -math.degrees((WS_TOP - WS_BOTTOM).angle(V(0, 1, 0)))
    pb = rot_x(pitch)
    for s in (1.0, -1.0):
        bottom = V(s * 0.98, 1.36, 1.10)
        top = V(s * 0.98, 2.04, 0.70)
        mid = (bottom + top) / 2
        L = (top - bottom).length
        box(p, (0.16, L + 0.05, 0.14), xform(mid + V(-s * 0.02, 0, -0.06), pb), "paint", bevel=0.02, segs=3)
        box(p, (0.06, L - 0.1, 0.05), xform(mid + V(-s * 0.11, 0, -0.12), pb), "plastic", bevel=0.015, segs=3)
        for t in (-0.25, 0.0, 0.25):
            screw(p, xform(mid + V(-s * 0.11, 0, -0.12), pb) @ Matrix.Translation((0, t * L, -0.026)) @ rot_x(180.0), 0.006)
        # Speaker grille low on the pillar foot.
        cyl(p, 0.045, 0.012, xform(V(s * 0.86, 1.36, 1.0)) @ rot_x(60.0), "metal", segs=20, bevel=0.004)
        cyl(p, 0.05, 0.008, xform(V(s * 0.86, 1.355, 0.997)) @ rot_x(60.0), "plastic", segs=20, bevel=0.003)
    gmid = V(0.84, 1.74, 0.80)
    box(p, (0.035, 0.34, 0.035), xform(gmid + V(0, 0, -0.07), pb), "rubber", bevel=0.014, segs=3)
    for s in (-1.0, 1.0):
        box(p, (0.03, 0.03, 0.08), xform(gmid + pb.to_3x3() @ V(0, s * 0.15, 0) + V(0, 0, -0.03), pb), "metal", bevel=0.006)
    return b


def build_wipers(b):
    """Two wipers on pivots under the glass, each its own object to sweep in game."""
    parts = []
    for name, x, rest in (("WiperDriver", 0.48, WIPER_REST[0]), ("WiperPassenger", -0.35, WIPER_REST[1])):
        piv = WS_BOTTOM + V(x, 0.04, 0) + b.to_3x3() @ V(0, 0, 0.03)
        origin = xform(piv, b)
        w = Part(name, origin)
        sweep = origin @ rot_z(rest)
        cyl(w, 0.02, 0.03, origin @ rot_x(90.0), "metal", segs=14, bevel=0.004)
        # Arm: a tapered channel from the pivot, then the spring and the blade holder.
        box(w, (0.014, 0.6, 0.01), sweep @ Matrix.Translation((0, 0.3, 0.014)), "paint", bevel=0.003)
        cyl(w, 0.004, 0.12, sweep @ Matrix.Translation((0.0, 0.1, 0.02)), "metal", segs=8)
        box(w, (0.01, 0.54, 0.01), sweep @ Matrix.Translation((0, 0.34, 0.004)), "metal", bevel=0.002)
        box(w, (0.006, 0.54, 0.008), sweep @ Matrix.Translation((0, 0.34, -0.004)), "rubber", bevel=0.002)
        parts.append(w)
    return parts


def build_side_windows(p, glasses):
    for s, name in ((1.0, "SideWindowDriver"), (-1.0, "SideWindowPassenger")):
        b = rot_y(s * 90.0)
        center = V(s * 1.0, 1.72, 0.32)
        m = xform(center, b)
        frame(p, (1.9, 0.74), (1.3, 0.54), 0.02, 0.08, 0.06, m, "paint", bevel=0.01)
        frame(p, (1.34, 0.58), (1.28, 0.52), 0.09, 0.07, 0.01, m @ Matrix.Translation((0, 0, 0.004)), "rubber", bevel=0.002)
        glass = Part(name, m @ Matrix.Translation((0, 0, 0.01)))
        quad(glass, (1.36, 0.58), glass.origin, "glass")
        glasses.append(glass)
        for k in range(22):
            x, y = rect_perimeter(1.42, 0.64, k / 22)
            dome(p, 0.008, m @ Matrix.Translation((x, y, 0.0)), "metal")


def facing(pos, extra_pitch=0.0):
    return xform(pos, facing_basis(pos, extra_pitch))


def build_dash(p):
    # Main dash body, its rounded top, and a stitched glare shield.
    box(p, (1.96, 0.42, 0.42), xform(V(0, 1.07, 1.06)), "plastic", bevel=0.03, segs=3)
    box(p, (1.96, 0.05, 0.3), xform(V(0, 1.35, 1.1)) @ rot_x(-12.0), "rubber", bevel=0.02, segs=3)
    box(p, (1.98, 0.03, 0.06), xform(V(0, 1.32, 0.95)) @ rot_x(-30.0), "rubber", bevel=0.012, segs=3)
    # Knee panel with seams and screws, and a centre tunnel.
    box(p, (1.9, 0.3, 0.1), xform(V(0, 0.98, 0.8)), "paint", bevel=0.015, segs=3)
    for x in (0.95 / 2, -0.95 / 2):
        box(p, (0.006, 0.28, 0.01), xform(V(x, 0.98, 0.751)), "rubber", bevel=0)
    for x in (-0.88, -0.3, 0.3, 0.88):
        for y in (0.86, 1.1):
            screw(p, xform(V(x, y, 0.75)) @ rot_y(180.0), 0.006)
    build_console(p)
    # Vents at both ends: a bezel, louvres and a thumb wheel.
    for x in (0.83, -0.86):
        v = facing(V(x, 1.32, 0.86))
        box(p, (0.17, 0.15, 0.05), v @ Matrix.Translation((0, 0, -0.03)), "plastic", bevel=0.012, segs=3)
        box(p, (0.14, 0.12, 0.04), v @ Matrix.Translation((0, 0, -0.02)), "rubber", bevel=0.004)
        for k in range(6):
            box(p, (0.13, 0.006, 0.035), v @ Matrix.Translation((0, -0.05 + k * 0.02, 0.0)) @ rot_x(-25.0), "metal", bevel=0.002)
        cyl(p, 0.015, 0.012, v @ Matrix.Translation((0.06, -0.07, 0.01)) @ rot_x(90.0), "metal", segs=12)
    # Glovebox: door with a seam, a recessed latch.
    box(p, (0.5, 0.2, 0.02), xform(V(-0.58, 1.02, 0.845)) @ rot_x(-8.0), "plastic", bevel=0.01, segs=3)
    box(p, (0.32, 0.03, 0.04), xform(V(-0.58, 1.08, 0.83)), "metal", bevel=0.01, segs=2)
    box(p, (0.06, 0.02, 0.01), xform(V(-0.58, 1.06, 0.835)), "lamp_dark", bevel=0.003)
    # Cable bundles hanging under the dash on the passenger side.
    for k, col in enumerate(("rubber", "lamp_red", "rubber", "lamp_amber")):
        off = k * 0.018
        tube(p, [V(-0.2 - off, 0.86, 0.86), V(-0.3 - off, 0.8, 0.83 - off * 0.3), V(-0.5, 0.79 + off * 0.5, 0.82),
                 V(-0.7 + off, 0.84, 0.84), V(-0.8 + off, 0.9, 0.86)], 0.007, col)
    for x in (-0.35, -0.6):
        box(p, (0.03, 0.04, 0.03), xform(V(x, 0.8, 0.83)), "plastic", bevel=0.005)


def build_console(p):
    # Centre tunnel between the seats.
    box(p, (0.32, 0.14, 0.9), xform(V(-0.05, 1.2, 0.3)), "plastic", bevel=0.025, segs=3)
    box(p, (0.28, 0.02, 0.5), xform(V(-0.05, 1.275, 0.15)), "rubber", bevel=0.006)
    # Drive selector: a gated plate and a T-handle.
    g = xform(V(0.0, 1.29, 0.52))
    box(p, (0.12, 0.012, 0.18), g, "metal", bevel=0.004)
    box(p, (0.016, 0.014, 0.14), g @ Matrix.Translation((0, 0.002, 0)), "rubber", bevel=0)
    cyl(p, 0.008, 0.13, g @ Matrix.Translation((0, 0.06, 0.03)) @ rot_x(-10.0), "metal", segs=10)
    cyl(p, 0.016, 0.09, g @ Matrix.Translation((0, 0.125, 0.04)) @ rot_z(90.0), "rubber", segs=12, bevel=0.006)
    box(p, (0.03, 0.012, 0.01), g @ Matrix.Translation((0.03, 0.002, 0.07)), "lamp_amber", bevel=0)
    # Handbrake lever.
    h = xform(V(-0.13, 1.3, 0.2)) @ rot_x(-20.0)
    box(p, (0.04, 0.03, 0.3), h @ Matrix.Translation((0, 0.02, 0)), "metal", bevel=0.008)
    box(p, (0.045, 0.04, 0.12), h @ Matrix.Translation((0, 0.03, 0.12)), "rubber", bevel=0.015, segs=3)
    # The arm's joystick on the passenger side of the console.
    j = xform(V(-0.15, 1.29, 0.48))
    box(p, (0.1, 0.02, 0.1), j, "plastic", bevel=0.01, segs=2)
    cyl(p, 0.035, 0.02, j @ Matrix.Translation((0, 0.02, 0)), "rubber", segs=16, r2=0.02, bevel=0.004)
    cyl(p, 0.008, 0.06, j @ Matrix.Translation((0, 0.05, 0)), "metal", segs=8)
    cyl(p, 0.016, 0.06, j @ Matrix.Translation((0, 0.1, 0.0)), "rubber", segs=12, bevel=0.007, bsegs=2)
    box(p, (0.012, 0.01, 0.012), j @ Matrix.Translation((0, 0.13, 0.008)), "lamp_cyan", bevel=0)
    # Cup/stowage bin with a strap.
    box(p, (0.14, 0.02, 0.2), xform(V(-0.05, 1.285, -0.05)), "rubber", bevel=0.006)


def pod(p, pos, w, h, pitch=0.0):
    """Instrument pod: housing, bezel with screws, visor. Returns the pivot (screen at z=0)."""
    m = facing(pos, pitch)
    box(p, (w + 0.07, h + 0.07, 0.2), m @ Matrix.Translation((0, 0, -0.1)), "plastic", bevel=0.02, segs=3)
    frame(p, (w + 0.1, h + 0.1), (w + 0.006, h + 0.006), 0.025, 0.012, 0.012, m @ Matrix.Translation((0, 0, 0.012)), "paint", bevel=0.006)
    box(p, (w + 0.11, 0.022, 0.12), m @ Matrix.Translation((0, h / 2 + 0.05, 0.05)) @ rot_x(-8.0), "paint", bevel=0.009, segs=2)
    for sx in (1.0, -1.0):
        box(p, (0.022, h + 0.1, 0.07), m @ Matrix.Translation((sx * (w / 2 + 0.05), 0, 0.02)), "paint", bevel=0.008)
        for sy in (1.0, -1.0):
            screw(p, m @ Matrix.Translation((sx * (w / 2 + 0.03), sy * (h / 2 + 0.028), 0.013)), 0.005)
    return m


def build_screens(p, screens):
    for name, pos, w, h in (("ScreenDriver", V(0.45, 1.42, 0.92), 0.48, 0.16),
                            ("ScreenCentre", V(-0.1, 1.39, 0.93), 0.3, 0.17),
                            ("ScreenCondition", V(-0.54, 1.43, 0.95), 0.4, 0.22)):
        m = pod(p, pos, w, h)
        s = Part(name, m @ Matrix.Translation((0, 0, 0.002)))
        quad(s, (w, h), s.origin, "screen")
        screens.append(s)


def toggle(p, m, lamp, guard=False):
    box(p, (0.034, 0.03, 0.012), m, "metal", bevel=0.003)
    cyl(p, 0.005, 0.03, m @ Matrix.Translation((0, 0.006, 0.018)) @ rot_x(70.0), "metal", segs=8)
    box(p, (0.016, 0.012, 0.012), m @ Matrix.Translation((0, 0.022, 0.03)), lamp, bevel=0.003)
    if guard:
        for s in (1.0, -1.0):
            box(p, (0.004, 0.03, 0.04), m @ Matrix.Translation((s * 0.021, 0.005, 0.02)), "metal", bevel=0.001)


def button(p, m, lamp):
    box(p, (0.036, 0.028, 0.008), m, "rubber", bevel=0.003)
    box(p, (0.028, 0.02, 0.012), m @ Matrix.Translation((0, 0, 0.006)), lamp, bevel=0.003)


def knob(p, m, r=0.018):
    cyl(p, r, 0.022, m @ Matrix.Translation((0, 0, 0.011)) @ rot_x(90.0), "rubber", segs=18, bevel=0.004)
    for k in range(12):
        a = 2 * math.pi * k / 12
        box(p, (0.003, 0.003, 0.02), m @ Matrix.Translation((math.cos(a) * r, math.sin(a) * r, 0.011)), "rubber", bevel=0)
    box(p, (0.003, r * 0.8, 0.002), m @ Matrix.Translation((0, r * 0.4, 0.023)), "lamp_amber", bevel=0)


def lamp(name, lit):
    return name if lit else "lamp_dark"


def build_controls(p):
    # Row of push buttons above the centre screen.
    c = facing(V(-0.1, 1.53, 1.0))
    box(p, (0.42, 0.075, 0.05), c @ Matrix.Translation((0, 0, -0.03)), "paint", bevel=0.01, segs=2)
    for k, col in enumerate(("lamp_red", "lamp_amber", "lamp_amber", "lamp_cyan", "lamp_red")):
        button(p, c @ Matrix.Translation((-0.14 + k * 0.07, 0, 0.0)), lamp(col, k != 2))
    for sx in (1.0, -1.0):
        screw(p, c @ Matrix.Translation((sx * 0.195, 0, 0)), 0.005)
    # Switch bank below the centre screen: guarded toggles and two knobs.
    s = facing(V(-0.1, 1.2, 0.84), 22.0)
    box(p, (0.4, 0.18, 0.06), s @ Matrix.Translation((0, 0, -0.035)), "plastic", bevel=0.012, segs=3)
    for k, col in enumerate(("lamp_amber", "lamp_amber", "lamp_cyan", "lamp_cyan", "lamp_lavender")):
        toggle(p, s @ Matrix.Translation((-0.14 + k * 0.07, 0.035, 0)), lamp(col, k < 3), guard=k == 4)
    for k, col in enumerate(("lamp_cyan", "lamp_amber", "lamp_red")):
        button(p, s @ Matrix.Translation((-0.08 + k * 0.075, -0.045, 0)), lamp(col, k == 0))
    knob(p, s @ Matrix.Translation((-0.155, -0.045, -0.005)))
    knob(p, s @ Matrix.Translation((0.155, -0.045, -0.005)))
    # Under the driver pod: drive mode and wiper switches.
    d = facing(V(0.45, 1.24, 0.84), 15.0)
    box(p, (0.46, 0.085, 0.05), d @ Matrix.Translation((0, 0, -0.03)), "plastic", bevel=0.012, segs=3)
    for k, col in enumerate(("lamp_amber", "lamp_amber", "lamp_cyan", "lamp_cyan", "lamp_lavender", "lamp_red")):
        button(p, d @ Matrix.Translation((-0.17 + k * 0.068, 0, 0)), lamp(col, k in (0, 2, 4)))
    # Passenger side: arm and drone toggles under the condition screen, one guarded.
    a = facing(V(-0.54, 1.22, 0.84), 15.0)
    box(p, (0.44, 0.1, 0.05), a @ Matrix.Translation((0, 0, -0.03)), "plastic", bevel=0.012, segs=3)
    for k, col in enumerate(("lamp_cyan", "lamp_cyan", "lamp_amber", "lamp_lavender", "lamp_red")):
        toggle(p, a @ Matrix.Translation((-0.16 + k * 0.08, -0.01, 0)), lamp(col, k < 2), guard=k == 4)
    # Little legend plates over each switch row (blank amber strips).
    for m, w in ((s @ Matrix.Translation((0, 0.078, 0.0)), 0.36), (a @ Matrix.Translation((0, 0.04, 0.0)), 0.4)):
        box(p, (w, 0.008, 0.003), m, "lamp_dark", bevel=0)


def build_wheel():
    hub = EYE + V(0, -0.42, 0.33)
    to_eye = (EYE - hub).normalized()
    x = V(0, 1, 0).cross(to_eye).normalized()
    y = to_eye.cross(x)
    b = basis_from(x, y, to_eye)
    origin = xform(hub, b)
    w = Part("SteeringWheel", origin)
    # Rim with finger grips on the back, a leather wrap.
    torus(w, 0.182, 0.019, origin, "leather", segs=64, rsegs=12, bumps=18, bump_h=0.004)
    # Three spokes, a hub boss and a horn pad with the Shellbound lavender ring.
    for a in (0.0, 180.0, -90.0):
        box(w, (0.15, 0.04, 0.018), origin @ rot_z(a) @ Matrix.Translation((0.1, 0, -0.01)), "metal", bevel=0.007, segs=2)
        box(w, (0.11, 0.028, 0.008), origin @ rot_z(a) @ Matrix.Translation((0.1, 0, 0.002)), "rubber", bevel=0.004)
    cyl(w, 0.062, 0.05, origin @ Matrix.Translation((0, 0, -0.015)) @ rot_x(90.0), "plastic", segs=28, bevel=0.012, bsegs=3)
    cyl(w, 0.046, 0.012, origin @ Matrix.Translation((0, 0, 0.012)) @ rot_x(90.0), "rubber", segs=28, bevel=0.004)
    torus(w, 0.048, 0.003, origin @ Matrix.Translation((0, 0, 0.012)), "lamp_lavender", segs=32, rsegs=6)
    # Top-centre marker so a turned wheel reads at a glance.
    box(w, (0.012, 0.03, 0.04), origin @ Matrix.Translation((0, 0.182, 0.0)), "lamp_amber", bevel=0.003)
    return w, hub


def build_column(p, hub):
    col_end = V(0.45, 1.12, 0.86)
    mid = (hub + col_end) / 2
    m = xform(mid, along(hub, col_end))
    L = (col_end - hub).length
    cyl(p, 0.05, L, m, "plastic", segs=20)
    # Shroud with two stalks: lights on the left, wipers on the right.
    sh = xform(hub + (col_end - hub) * 0.25, along(hub, col_end))
    box(p, (0.14, 0.1, 0.11), sh, "plastic", bevel=0.025, segs=3)
    for s, tip in ((1.0, "lamp_amber"), (-1.0, "lamp_cyan")):
        st = sh @ Matrix.Translation((s * 0.07, 0.0, 0.0)) @ rot_z(-s * 80.0) @ rot_x(10.0)
        cyl(p, 0.008, 0.16, st @ Matrix.Translation((0, 0.08, 0)), "plastic", segs=10)
        cyl(p, 0.012, 0.04, st @ Matrix.Translation((0, 0.17, 0)), "rubber", segs=10, bevel=0.005)
        cyl(p, 0.0125, 0.008, st @ Matrix.Translation((0, 0.18, 0)), tip, segs=10)


def build_overhead(p):
    o = xform(V(0.1, 1.99, 0.6)) @ rot_x(-60.0)
    box(p, (1.12, 0.17, 0.07), o @ Matrix.Translation((0, 0, -0.03)), "paint", bevel=0.015, segs=3)
    for k in range(8):
        button(p, o @ Matrix.Translation((-0.42 + k * 0.12, 0.025, 0)), lamp(("lamp_amber", "lamp_cyan")[k % 2], k % 3 == 0))
    box(p, (0.26, 0.06, 0.012), o @ Matrix.Translation((0.3, -0.04, 0.004)), "metal", bevel=0.004)
    for sx in (1.0, -1.0):
        screw(p, o @ Matrix.Translation((sx * 0.53, 0, 0.006)), 0.006)
    # Radio handset clipped to the console, with its coiled lead.
    hs = o @ Matrix.Translation((-0.35, -0.045, 0.03))
    box(p, (0.16, 0.05, 0.035), hs, "plastic", bevel=0.012, segs=3)
    box(p, (0.06, 0.03, 0.01), hs @ Matrix.Translation((0.03, 0, 0.018)), "metal", bevel=0.003)
    base = (hs @ Matrix.Translation((-0.08, 0, 0))).to_translation()
    pts = []
    for k in range(60):
        t = k / 59
        c = base + V(0.02 + t * 0.05, -0.02 - t * 0.12, -0.02 - t * 0.06)
        pts.append(c + V(math.cos(t * 50) * 0.012, 0, math.sin(t * 50) * 0.012))
    tube(p, pts, 0.0035, "rubber", segs=5)
    # Dome lamp and a red warning lamp.
    box(p, (0.24, 0.025, 0.12), xform(V(0.0, 2.03, 0.0)), "metal", bevel=0.008)
    box(p, (0.2, 0.012, 0.09), xform(V(0.0, 2.02, 0.0)), "lamp_dark", bevel=0.004)
    cyl(p, 0.025, 0.03, xform(V(-0.35, 2.0, 0.45)), "lamp_red", segs=16, bevel=0.008)


def build_seats(p):
    for x in (0.45, -0.5):
        # Frame and runners.
        box(p, (0.5, 0.06, 0.5), xform(V(x, 1.2, -0.05)), "metal", bevel=0.01)
        for sx in (-0.2, 0.2):
            box(p, (0.04, 0.03, 0.62), xform(V(x + sx, 1.175, -0.05)), "metal", bevel=0.006)
        # Bolstered cushion: a fabric insert between leather bolsters.
        box(p, (0.52, 0.14, 0.5), xform(V(x, 1.3, -0.05)), "leather", bevel=0.04, segs=3)
        box(p, (0.3, 0.03, 0.44), xform(V(x, 1.375, -0.05)), "fabric", bevel=0.012, segs=2)
        tilt = rot_x(-12.0)
        box(p, (0.52, 0.7, 0.14), xform(V(x, 1.68, -0.32), tilt), "leather", bevel=0.04, segs=3)
        box(p, (0.3, 0.6, 0.03), xform(V(x, 1.66, -0.245), tilt), "fabric", bevel=0.012, segs=2)
        for sx in (0.22, -0.22):
            box(p, (0.08, 0.56, 0.18), xform(V(x + sx, 1.62, -0.29), tilt), "leather", bevel=0.035, segs=3)
        box(p, (0.3, 0.16, 0.1), xform(V(x, 2.0, -0.4), tilt), "leather", bevel=0.035, segs=3)
        # Harness straps over the shoulders.
        for sx in (0.1, -0.1):
            box(p, (0.05, 0.6, 0.008), xform(V(x + sx, 1.68, -0.22), tilt), "fabric", bevel=0)
        box(p, (0.07, 0.05, 0.02), xform(V(x, 1.5, -0.2), tilt), "metal", bevel=0.006)


def build_hood(ext):
    """The rover's white hood with its purple stripe, seen through the glass."""
    hb = rot_x(7.0)
    # The hood ends over the hull's nose (z 2.3), closed by skirts and a grille panel.
    box(ext, (2.1, 0.12, 1.15), xform(V(0, 1.3, 1.77), hb), "hull", bevel=0.04, segs=3)
    box(ext, (0.5, 0.004, 1.13), xform(V(0.0, 1.362, 1.77), hb), "stripe", bevel=0)
    for s in (1.0, -1.0):
        box(ext, (0.06, 0.2, 1.1), xform(V(s * 1.04, 1.2, 1.78), hb), "hull", bevel=0.02, segs=2)
    box(ext, (2.1, 0.22, 0.06), xform(V(0, 1.18, 2.33)), "hull", bevel=0.02, segs=2)
    for k in range(7):
        box(ext, (1.3, 0.012, 0.02), xform(V(0, 1.11 + k * 0.022, 2.365)), "rubber", bevel=0)
    for x in (0.82, -0.82):
        box(ext, (0.26, 0.1, 0.04), xform(V(x, 1.2, 2.36)), "rubber", bevel=0.01)
        box(ext, (0.22, 0.07, 0.01), xform(V(x, 1.2, 2.38)), "lamp_amber", bevel=0.003)
    # Panel seams down the hood, rivets along them.
    for x in (0.62, -0.62):
        box(ext, (0.008, 0.004, 1.1), xform(V(x, 1.361, 1.77), hb), "rubber", bevel=0)
        rivet_row(ext, xform(V(x + 0.03, 1.362, 1.77), hb) @ rot_x(-90.0), V(0, -0.53, 0), V(0, 0.53, 0), 8, 0.008)
    # Sensor hump with a lens, two air scoops with grilles.
    box(ext, (0.36, 0.1, 0.4), xform(V(0, 1.37, 1.55), hb), "hull", bevel=0.03, segs=3)
    box(ext, (0.2, 0.03, 0.18), xform(V(0, 1.43, 1.53), hb), "rubber", bevel=0.01)
    cyl(ext, 0.03, 0.02, xform(V(0, 1.45, 1.53), hb), "lamp_cyan", segs=16, bevel=0.005)
    for x in (0.6, -0.6):
        box(ext, (0.32, 0.06, 0.28), xform(V(x, 1.37, 1.7), hb), "cab", bevel=0.02, segs=3)
        for k in range(5):
            box(ext, (0.28, 0.01, 0.012), xform(V(x, 1.404, 1.6 + k * 0.045), hb), "metal", bevel=0)
    # Cowl between hood and glass, washer jets, wiper bosses.
    box(ext, (2.0, 0.06, 0.14), xform(V(0, 1.38, 1.24)), "plastic", bevel=0.015, segs=2)
    for k in range(18):
        box(ext, (0.06, 0.01, 0.08), xform(V(-0.85 + k * 0.1, 1.411, 1.24)), "rubber", bevel=0)
    for x in (0.35, -0.35):
        box(ext, (0.03, 0.025, 0.04), xform(V(x, 1.42, 1.28)), "metal", bevel=0.006)
    # Side mirrors on arms outside the A-pillars.
    for s in (1.0, -1.0):
        base = V(s * 1.1, 1.55, 1.05)
        tube(ext, [base, base + V(s * 0.12, 0.05, 0.05), base + V(s * 0.2, 0.08, 0.05)], 0.015, "metal")
        mh = xform(base + V(s * 0.26, 0.1, 0.03)) @ rot_y(s * -20.0)
        box(ext, (0.16, 0.24, 0.07), mh, "cab", bevel=0.02, segs=3)
        box(ext, (0.14, 0.22, 0.004), mh @ Matrix.Translation((0, 0, -0.036)), "mirror", bevel=0)


def build_cab_skin(ext):
    """A tidy outer skin for the cab so the drone view sees a closed cabin.
    The detailed exterior comes after the cabin."""
    # Roof (with a low equipment rail) and rear wall.
    box(ext, (2.12, 0.06, 2.2), xform(V(0, 2.14, -0.15)), "cab", bevel=0.03, segs=3)
    for x in (0.95, -0.95):
        box(ext, (0.05, 0.05, 1.9), xform(V(x, 2.19, -0.2)), "metal", bevel=0.01)
    box(ext, (2.12, 1.1, 0.05), xform(V(0, 1.62, -1.12)), "cab", bevel=0.02)
    # Sides: below, behind and above the windows, so the openings stay clear.
    for s in (1.0, -1.0):
        x = s * 1.06
        box(ext, (0.05, 0.36, 2.25), xform(V(x, 1.27, 0.0)), "cab", bevel=0.015)
        box(ext, (0.05, 0.75, 0.55), xform(V(x, 1.75, -0.85)), "cab", bevel=0.015)
        box(ext, (0.05, 0.1, 1.8), xform(V(x, 2.1, 0.05)), "cab", bevel=0.015)
        box(ext, (0.05, 0.62, 0.2), xform(V(x, 1.73, 1.06)), "cab", bevel=0.015)
        box(ext, (0.006, 0.05, 2.0), xform(V(x + s * 0.026, 1.3, -0.05)), "stripe", bevel=0)
        rivet_row(ext, xform(V(x + s * 0.026, 1.4, 0.0)) @ rot_y(s * 90.0), V(-1.0, 0, 0), V(1.0, 0, 0), 14, 0.009)
    # Windscreen surround seen from outside.
    b = ws_basis()
    center = (WS_BOTTOM + WS_TOP) / 2
    height = (WS_TOP - WS_BOTTOM).length
    frame(ext, (2.16, height + 0.4), (WS_WIDTH + 0.02, height + 0.05), 0.04, 0.12, 0.05,
          xform(center, b) @ Matrix.Translation((0, 0, 0.06)), "cab", bevel=0.01)
    # Twin roof lamps above the windscreen.
    for x in (0.6, -0.6):
        cyl(ext, 0.06, 0.08, xform(V(x, 2.22, 0.78)) @ rot_x(80.0), "metal", segs=16, bevel=0.01)
        cyl(ext, 0.05, 0.01, xform(V(x, 2.225, 0.825)) @ rot_x(80.0), "lamp_amber", segs=16)


# --- objects, AO and export -----------------------------------------------

def ensure_materials():
    mats = []
    for name, (r, g, b, rough, metal) in MATERIALS.items():
        m = bpy.data.materials.get(name) or bpy.data.materials.new(name)
        if not m.node_tree:
            m.use_nodes = True
        bsdf = m.node_tree.nodes.get("Principled BSDF")
        bsdf.inputs["Base Color"].default_value = (r, g, b, 1.0)
        bsdf.inputs["Roughness"].default_value = rough
        bsdf.inputs["Metallic"].default_value = metal
        mats.append(m)
    return mats


def make_object(part, mats, smooth=True):
    mesh = bpy.data.meshes.new(part.name)
    # Slots first: Blender clamps face material indices to the slots a mesh has.
    for m in mats:
        mesh.materials.append(m)
    part.bm.to_mesh(mesh)
    part.bm.free()
    # Drop unused slots so the game sees only what each object uses.
    used = {poly.material_index for poly in mesh.polygons}
    for i in reversed(range(len(mats))):
        if i not in used:
            mesh.materials.pop(index=i)  # shifts the faces' indices down with it
    mesh.transform(TO_BL)
    obj = bpy.data.objects.new(part.name, mesh)
    obj.matrix_world = TO_BL @ part.origin @ TO_GD
    bpy.context.scene.collection.objects.link(obj)
    if smooth:
        for poly in mesh.polygons:
            poly.use_smooth = True
        bpy.context.view_layer.objects.active = obj
        obj.select_set(True)
        bpy.ops.object.shade_smooth_by_angle(angle=math.radians(50.0))
        obj.select_set(False)
    return obj


def hemisphere(n):
    """n cosine-weighted directions around +Z (a Fibonacci spiral)."""
    dirs = []
    golden = math.pi * (3.0 - math.sqrt(5.0))
    for k in range(n):
        r = math.sqrt((k + 0.5) / n)
        a = k * golden
        dirs.append(Vector((r * math.cos(a), r * math.sin(a), math.sqrt(max(0.0, 1.0 - r * r)))))
    return dirs


def bake_occlusion(parts, rays=32, reach=0.3):
    """Ambient occlusion per vertex, cast against every part together, so the dash
    darkens under the glare shield and the floor darkens under the seats."""
    from mathutils.bvhtree import BVHTree
    verts, polys = [], []
    for part in parts:
        base = len(verts)
        verts += [part.origin @ v.co for v in part.bm.verts]
        part.bm.verts.index_update()
        polys += [[base + v.index for v in f.verts] for f in part.bm.faces]
    tree = BVHTree.FromPolygons(verts, polys, epsilon=0.0)
    dirs = hemisphere(rays)
    result = {}
    for part in parts:
        rot = part.origin.to_3x3()
        part.bm.normal_update()
        out = []
        for v in part.bm.verts:
            n = (rot @ v.normal).normalized()
            if n.length < 0.5:
                out.append(1.0)
                continue
            p = part.origin @ v.co + n * 0.003
            t = n.orthogonal().normalized()
            bt = n.cross(t)
            hit = 0.0
            for d in dirs:
                w = t * d.x + bt * d.y + n * d.z
                loc, _nrm, _i, dist = tree.ray_cast(p, w, reach)
                if loc is not None:
                    hit += 1.0 - (dist / reach) ** 2
            out.append(1.0 - hit / rays)
        result[part.name] = out
        print("occlusion", part.name, len(out), "verts")
    return result


def write_masks(obj, ao):
    """COLOR_0: red is ambient occlusion. The game finds worn edges itself."""
    mesh = obj.data
    attr = mesh.color_attributes.new("Col", "FLOAT_COLOR", "POINT")
    mesh.color_attributes.active_color = attr
    mesh.attributes.render_color_index = mesh.color_attributes.find("Col")
    for i, c in enumerate(attr.data):
        a = ao[i] if ao is not None and i < len(ao) else 1.0
        c.color = (a, 0.0, 0.0, 1.0)


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    mats = ensure_materials()
    interior = Part("CabinInterior")
    exterior = Part("CabExterior")
    glasses = []
    screens = []
    build_structure(interior)
    b = build_windscreen(interior, glasses)
    wipers = build_wipers(b)
    build_side_windows(interior, glasses)
    build_dash(interior)
    build_screens(interior, screens)
    build_controls(interior)
    wheel, hub = build_wheel()
    build_column(interior, hub)
    build_overhead(interior)
    build_seats(interior)
    build_hood(exterior)
    build_cab_skin(exterior)

    solid = [interior, exterior, wheel] + wipers
    for part in solid + glasses + screens:
        bmesh.ops.remove_doubles(part.bm, verts=part.bm.verts, dist=1e-5)
    ao = bake_occlusion(solid) if BAKE_AO else {}
    objs = []
    for part in solid:
        occ = ao.get(part.name)
        objs.append(make_object(part, mats))
        write_masks(objs[-1], occ)
    plain = [make_object(g, mats, smooth=False) for g in glasses] + [make_object(s, mats, smooth=False) for s in screens]
    for o in plain:
        write_masks(o, None)
    tris = sum(sum(len(p.vertices) - 2 for p in o.data.polygons) for o in objs + plain)
    print("triangles:", tris)

    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", export_yup=True,
                              export_apply=True, export_vertex_color="ACTIVE",
                              export_all_vertex_colors=False, export_materials="EXPORT",
                              export_texcoords=True, export_normals=True)
    print("wrote", OUT)


if __name__ == "__main__":
    main()
