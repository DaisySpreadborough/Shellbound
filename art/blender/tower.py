"""Builds the tower that holds up the roof, ground to roof, and exports it to
game/art/world/tower.glb:

    TowerNear   the whole tower in detail: domed foundation with buttresses, a tapering
                trunk clad in plates, sixteen piers running up it, ring girders, window
                bands, three service platforms, and the trumpet flare that spreads into
                the roof, its piers turning into the roof's sixteen beams.
    TowerFar    the same silhouette, light, for towers kilometres away.

Run it like the other scripts:
    python art/blender/tower.py          # with `pip install bpy==5.2.*`

Built for a trunk radius of 220 m and a roof 6000 m up; the game scales it to the
region's numbers (TowerModel). Game space, +Y up, metres. Piers sit at angles k * 22.5
degrees measured from +X toward +Z, the same as the sky shader's roof beams, so the game
only has to turn the tower to line them up.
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
from rover_cabin import V  # noqa: E402

OUT = os.path.normpath(os.path.join(HERE, "..", "..", "game", "art", "world", "tower.glb"))

rc.MATERIALS = {
    "t_body": (0.42, 0.40, 0.45, 0.6, 0.4),     # plated cladding
    "t_pier": (0.22, 0.21, 0.24, 0.5, 0.6),     # dark structural steel
    "t_band": (0.3, 0.29, 0.32, 0.5, 0.6),      # ring girders, platforms
    "t_base": (0.5, 0.49, 0.48, 0.9, 0.0),      # foundation concrete
    "t_window": (0.75, 0.9, 1.0, 0.3, 0.0),     # cold lit window bands
    "t_lamp": (1.0, 0.85, 0.65, 0.3, 0.0),      # warm lamps
}
rc.MAT_INDEX = {name: i for i, name in enumerate(rc.MATERIALS)}

R = 220.0
H = 6000.0
WAIST = 0.55 * H     # where the taper ends and the flare begins
TOP_R = 820.0        # flare radius at the roof
PIERS = 16


def radius(y):
    """The trunk's outer radius at height y."""
    if y <= WAIST:
        t = y / WAIST
        return R * (1.25 - 0.25 * (1.0 - (1.0 - t) ** 1.6))
    t = (y - WAIST) / (H - WAIST)
    return R + (TOP_R - R) * t ** 2.6


def heights(step_lo, step_hi):
    ys = []
    y = 0.0
    while y < H:
        ys.append(y)
        y += step_lo if y < WAIST else step_hi * (1.0 - 0.75 * (y - WAIST) / (H - WAIST))
    ys.append(H)
    return ys


def lathe(part, profile, segs, mat, a0=0.0):
    """A surface of revolution from (radius, y) points, outward facing."""
    bm = bmesh.new()
    rings = []
    for r, y in profile:
        rings.append([bm.verts.new((math.cos(a0 + 2 * math.pi * k / segs) * r, y,
                                    math.sin(a0 + 2 * math.pi * k / segs) * r)) for k in range(segs)])
    for i in range(len(rings) - 1):
        a, b = rings[i], rings[i + 1]
        for k in range(segs):
            k2 = (k + 1) % segs
            bm.faces.new((a[k], b[k], b[k2], a[k2]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    part.add(bm, Matrix.Identity(4), mat)


def sweep(part, pts, width, depth, mat):
    """A rectangular bar along a path of (point, outward normal) pairs: `width` across,
    `depth` out from the path."""
    bm = bmesh.new()
    rings = []
    for k, (p, n) in enumerate(pts):
        a = pts[max(k - 1, 0)][0]
        b = pts[min(k + 1, len(pts) - 1)][0]
        t = (b - a).normalized()
        side = t.cross(n).normalized()
        nn = side.cross(t).normalized()
        if nn.dot(n) < 0:
            nn = -nn
        w = side * (width / 2)
        rings.append([bm.verts.new(p - w), bm.verts.new(p + w),
                      bm.verts.new(p + w + nn * depth), bm.verts.new(p - w + nn * depth)])
    for i in range(len(rings) - 1):
        a, b = rings[i], rings[i + 1]
        for k in range(4):
            k2 = (k + 1) % 4
            bm.faces.new((a[k], a[k2], b[k2], b[k]))
    bm.faces.new(list(reversed(rings[0])))
    bm.faces.new(rings[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    part.add(bm, Matrix.Identity(4), mat)


def profile_point(y, a, out=0.0):
    """A point on the trunk's surface at height y and angle a, pushed `out` along the
    surface normal, and that normal."""
    r = radius(y)
    dy = 5.0
    slope = (radius(min(y + dy, H)) - radius(max(y - dy, 0.0))) / (2 * dy)
    radial = V(math.cos(a), 0, math.sin(a))
    n = (radial - V(0, 1, 0) * slope).normalized()
    return V(math.cos(a) * r, y, math.sin(a) * r) + n * out, n


def ring_band(part, y, height, out, mat, segs=96):
    r0 = radius(y)
    r1 = radius(min(y + height, H))
    lathe(part, [(r0 - 1, y), (r0 + out, y), (r1 + out, y + height), (r1 - 1, y + height)], segs, mat)


def build_near(p):
    # Foundation: a squashed dome, a ring platform with lit edge, and buttresses.
    dome_r = 3.2 * R
    prof = []
    for k in range(13):
        t = k / 12
        prof.append((dome_r * math.cos(t * math.pi / 2) + R * 1.2 * t ** 3, R * 0.8 * math.sin(t * math.pi / 2) - 40.0))
    lathe(p, prof, 96, "t_base")
    lathe(p, [(R * 2.7, R * 0.55 - 10), (R * 2.75, R * 0.55 - 10), (R * 2.75, R * 0.55 + 10), (R * 2.6, R * 0.55 + 10)], 96, "t_band")
    lathe(p, [(R * 2.76, R * 0.55 - 2), (R * 2.76, R * 0.55 + 1.5)], 96, "t_window")
    for k in range(PIERS):
        a = 2 * math.pi * (k + 0.5) / PIERS
        d = V(math.cos(a), 0, math.sin(a))
        pts = []
        for j in range(9):
            t = j / 8
            rr = radius(0) + (dome_r * 0.92 - radius(0)) * t
            y = 420.0 * (1 - t) ** 1.8 + 20.0
            pts.append((d * rr + V(0, y, 0), V(0, 1, 0)))
        sweep(p, pts, 34.0, -60.0, "t_pier")

    # Trunk: plated cladding, dense rings for a smooth flare.
    ys = heights(120.0, 90.0)
    lathe(p, [(radius(y), y) for y in ys], 96, "t_body")
    # Piers up the trunk, turning into the roof's beams at the top.
    for k in range(PIERS):
        a = 2 * math.pi * k / PIERS
        pts = [profile_point(y, a) for y in heights(200.0, 120.0)]
        sweep(p, pts, 26.0, 22.0, "t_pier")
        # Lamps along each pier, warm, every 300 m, more on the flare.
        for y in list(range(400, int(WAIST), 400)) + list(range(int(WAIST) + 150, int(H) - 60, 220)):
            c, n = profile_point(y, a, 23.0)
            rc.box(p, (8, 8, 8), Matrix.Translation(c) @ Matrix.Rotation(-a, 4, "Y"), "t_lamp", bevel=0)
    # Ring girders: heavy low down, lighter up the flare.
    y = 260.0
    while y < H - 100:
        ring_band(p, y, 14.0 if y < WAIST else 9.0, 10.0 if y < WAIST else 7.0, "t_band")
        y += 260.0 if y < WAIST else 200.0
    # Window bands between the girders on the trunk: thin recessed lit strips.
    y = 390.0
    while y < WAIST - 100:
        ring_band(p, y, 4.0, 1.5, "t_window", segs=96)
        y += 520.0
    # Service platforms: wide decks on struts, three of them.
    for y in (700.0, 1650.0, 2700.0):
        r = radius(y)
        lathe(p, [(r - 1, y - 6), (r + 70, y - 6), (r + 72, y), (r + 72, y + 3), (r - 1, y + 3)], 96, "t_band")
        lathe(p, [(r + 72.5, y + 3), (r + 72.5, y + 7)], 96, "t_window")
        for k in range(PIERS):
            a = 2 * math.pi * (k + 0.5) / PIERS
            lo, n = profile_point(y - 90.0, a)
            hi = V(math.cos(a) * (r + 64), y - 6, math.sin(a) * (r + 64))
            sweep(p, [(lo, V(0, -1, 0)), (hi, V(0, -1, 0))], 8.0, 6.0, "t_pier")
    # The roof collar: a ring where the flare meets the roof.
    lathe(p, [(TOP_R - 40, H - 40), (TOP_R + 30, H - 40), (TOP_R + 30, H), (TOP_R - 40, H)], 96, "t_pier")


def build_far(p):
    ys = heights(400.0, 300.0)
    lathe(p, [(3.2 * R, -40.0), (2.8 * R, R * 0.6)] + [(radius(y), y) for y in ys if y > R * 0.6], 32, "t_body")
    for k in range(PIERS):
        a = 2 * math.pi * k / PIERS
        sweep(p, [profile_point(y, a) for y in heights(600.0, 400.0)], 26.0, 22.0, "t_pier")
    y = 260.0
    while y < H - 100:
        ring_band(p, y, 14.0, 10.0, "t_band", segs=32)
        y += 520.0 if y < WAIST else 400.0


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    mats = rc.ensure_materials()
    objs = []
    for name, build in (("TowerNear", build_near), ("TowerFar", build_far)):
        part = rc.Part(name)
        build(part)
        bmesh.ops.remove_doubles(part.bm, verts=part.bm.verts, dist=1e-3)
        obj = rc.make_object(part, mats)
        rc.write_masks(obj, None)
        print(f"{name}: {sum(len(q.vertices) - 2 for q in obj.data.polygons)} triangles")
        objs.append(obj)
    for o in objs:
        o.select_set(True)
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", export_yup=True, use_selection=True,
                              export_apply=True, export_vertex_color="ACTIVE", export_all_vertex_colors=False,
                              export_materials="EXPORT", export_texcoords=False, export_normals=True)
    print("wrote", OUT)


if __name__ == "__main__":
    main()
