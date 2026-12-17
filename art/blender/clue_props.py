"""Builds the props the tower clues need and exports them to game/art/world/clue_props.glb:
the abandoned convoy trucks, the stencilled manifest crates, the cable trays that run
toward the true tower, its junction cabinet, and the rubble heap in a collapsed ramp.

Run it like world_props.py (whose helpers and material slots it shares):
    python art/blender/clue_props.py            # with `pip install bpy==5.2.*`
    python art/blender/clue_props.py --no-bake  # skip ambient occlusion (fast)

The game picks meshes out by name (PropLibrary, prefix "Clue"). Sizes it relies on:
- ClueTruck: an abandoned hauler, 3.0 wide, 11.6 long, front at +Z, wheels on y 0,
  centred on its wheelbase. ClueTruckBurnt: the same, stripped and burnt out.
- ClueCrate: a 3 m crate, centred on x/z, on y 0. Its +Z face is left plain for the
  stencil the game paints on (TowerMarks).
- ClueCableSpan: one post at z 0 carrying a cable tray 20 m along +Z (the game stretches
  it to each road step); tray top at y 1.25.
- ClueJunction: the cabinet the trays end at, 3 x 2.4 x 1.4, front at +Z, on y 0.
- ClueRubble: fallen roof girders and broken concrete, about 22 x 9 x 18, on y 0.
"""

import math
import os
import random
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import bpy  # noqa: E402,I001
import bmesh  # noqa: E402

import rover_cabin as rc  # noqa: E402
from rover_cabin import rot_x, rot_y, rot_z  # noqa: E402
import world_props as wp  # noqa: E402  (sets the w_ material slots)
from world_props import Part, box, cyl, tube, ibeam  # noqa: E402

OUT = os.path.normpath(os.path.join(HERE, "..", "..", "game", "art", "world", "clue_props.glb"))
BAKE_AO = "--no-bake" not in sys.argv


# --- convoy truck -------------------------------------------------------------

def wheel(p, x, z, flat=False):
    r = 0.62 if not flat else 0.5
    y = r if not flat else 0.42
    b = rot_z(90).to_3x3()
    cyl(p, r, 0.5, (x, y, z), "w_rubber", basis=b, segs=18, bevel=0.05)
    cyl(p, 0.34, 0.52, (x, y, z), "w_metal", basis=b, segs=12)


def build_truck(p, burnt=False):
    body = "w_steel" if burnt else "w_robot"
    # Chassis rails and the wheels: two at the front axle, four at the back.
    for sx in (-1, 1):
        box(p, (0.25, 0.35, 11.0), (sx * 0.55, 0.95, 0.0), "w_steel")
    for z in (3.9, -2.6, -4.1):
        for sx in (-1, 1):
            wheel(p, sx * 1.2, z, flat=burnt and z < 0 and sx < 0)
    for z in (-2.6, -4.1, 3.9):
        cyl(p, 0.12, 2.2, (0, 0.62, z), "w_metal", basis=rot_z(90).to_3x3(), segs=8)
    # Cab: a squat forward-control box with a sloped nose, a dark windscreen and a visor.
    box(p, (2.9, 2.5, 2.3), (0, 2.45, 4.35), body, bevel=0.12, segs=2)
    box(p, (2.95, 0.5, 0.25), (0, 0.95, 5.55), "w_steel", bevel=0.05)  # bumper
    box(p, (2.6, 0.9, 0.08), (0, 2.9, 5.52), "w_glass", basis=rot_x(-8).to_3x3())
    box(p, (2.9, 0.12, 0.5), (0, 3.55, 5.55), "w_steel")
    for sx in (-1, 1):
        box(p, (0.08, 0.8, 1.1), (sx * 1.47, 2.85, 4.4), "w_glass")
        box(p, (0.5, 0.3, 0.35), (sx * 1.05, 1.5, 5.58), "w_lamp_cold" if not burnt else "w_glass")
        box(p, (0.12, 0.7, 0.08), (sx * 1.65, 3.0, 5.2), "w_steel")  # mirror arm
        box(p, (0.08, 0.45, 0.25), (sx * 1.72, 3.1, 5.25), "w_glass")
    box(p, (2.4, 0.5, 1.6), (0, 3.95, 4.2), "w_steel", bevel=0.06)  # roof pod
    # Cargo box: clad panels on a steel frame, doors at the back.
    if not burnt:
        box(p, (2.95, 3.1, 7.6), (0, 2.85, -1.25), "w_cladding", bevel=0.05)
        for z in (-5.05, 2.55):
            box(p, (3.05, 3.2, 0.2), (0, 2.85, z), "w_steel", bevel=0.03)
        for k in range(5):
            box(p, (3.05, 0.12, 0.12), (0, 1.3 + k * 0.78, -5.12), "w_steel")
        box(p, (3.0, 0.4, 7.7), (0, 1.25, -1.25), "w_hazard")
    else:
        # Burnt out: just the frame of the box and a few hanging panels.
        for sx in (-1, 1):
            for z in (-5.0, -1.25, 2.5):
                box(p, (0.16, 3.1, 0.16), (sx * 1.42, 2.85, z), "w_steel")
            box(p, (0.16, 0.16, 7.6), (sx * 1.42, 4.35, -1.25), "w_steel")
            box(p, (0.16, 0.2, 7.6), (sx * 1.42, 1.35, -1.25), "w_steel")
        box(p, (2.9, 0.12, 7.6), (0, 1.25, -1.25), "w_steel")
        box(p, (0.05, 1.8, 2.2), (1.5, 2.9, -3.0), "w_cladding", basis=rot_z(-14).to_3x3())
        box(p, (2.0, 0.6, 1.5), (0.2, 1.6, 0.0), "w_cladding", basis=rot_y(30).to_3x3())


# --- manifest crate --------------------------------------------------------

def build_crate(p):
    s = 3.0
    h = s / 2
    box(p, (s - 0.12, s - 0.12, s - 0.12), (0, h, 0), "w_cladding", bevel=0.02)
    # Steel corner posts and edge rails; the +Z face is clear for the stencil.
    for sx in (-1, 1):
        for sz in (-1, 1):
            box(p, (0.18, s, 0.18), (sx * (h - 0.05), h, sz * (h - 0.05)), "w_steel")
        for y in (0.09, s - 0.09):
            box(p, (0.18, 0.18, s), (sx * (h - 0.05), y, 0), "w_steel")
    for sz in (-1, 1):
        for y in (0.09, s - 0.09):
            box(p, (s, 0.18, 0.18), (0, y, sz * (h - 0.05)), "w_steel")
    # Lifting lugs on top.
    for sx in (-1, 1):
        for sz in (-1, 1):
            box(p, (0.3, 0.2, 0.3), (sx * (h - 0.25), s + 0.05, sz * (h - 0.25)), "w_steel")


# --- cables ---------------------------------------------------------------

def build_cable_span(p):
    length = 20.0
    top = 1.25
    # The post: a steel channel on a concrete foot, an arm carrying the tray.
    cyl(p, 0.35, 0.3, (0, 0.15, 0), "w_concrete", segs=10)
    box(p, (0.16, top, 0.16), (0, top / 2, 0), "w_steel")
    box(p, (0.9, 0.12, 0.2), (0, top - 0.2, 0), "w_steel")
    # The tray: a shallow channel the length of the span.
    box(p, (0.7, 0.05, length), (0, top - 0.12, length / 2), "w_metal")
    for sx in (-1, 1):
        box(p, (0.04, 0.16, length), (sx * 0.35, top - 0.05, length / 2), "w_metal")
    # Three heavy cables lying in it, bunched and slightly wandering.
    for k, x in enumerate((-0.18, 0.0, 0.18)):
        pts = []
        for j in range(11):
            z = length * j / 10
            w = math.sin(j * 1.3 + k) * 0.03
            pts.append((x + w, top - 0.02 + (0.06 if k == 1 else 0.0), z))
        tube(p, pts, 0.08 if k != 1 else 0.1, "w_rubber", segs=8)


def build_junction(p):
    box(p, (3.0, 0.3, 1.6), (0, 0.15, 0), "w_concrete", bevel=0.03)
    box(p, (2.8, 2.1, 1.2), (0, 1.35, 0), "w_cladding", bevel=0.04)
    box(p, (3.0, 0.15, 1.4), (0, 2.45, 0), "w_steel")
    for sx in (-1, 1):
        box(p, (1.3, 1.8, 0.05), (sx * 0.68, 1.3, 0.62), "w_steel", bevel=0.01)
        box(p, (0.06, 0.3, 0.08), (sx * 0.12, 1.3, 0.67), "w_metal")
    box(p, (0.5, 0.12, 0.08), (0, 2.25, 0.66), "w_lamp_cold")
    # Cables rising out of the ground into its back.
    for k, x in enumerate((-0.6, 0.0, 0.6)):
        tube(p, [(x, -0.3, -1.6), (x, 0.4, -1.0), (x, 0.9, -0.62)], 0.1, "w_rubber", segs=8)


# --- rubble -----------------------------------------------------------------

def build_rubble(p):
    rnd = random.Random(7)
    # Concrete slabs and chunks, piled highest in the middle.
    for k in range(46):
        a = rnd.uniform(0, math.tau)
        r = rnd.uniform(0, 1) ** 0.7
        x = math.cos(a) * r * 10.0
        z = math.sin(a) * r * 8.0
        heap = (1.0 - r) * 5.5
        sx, sy, sz = rnd.uniform(1.2, 4.0), rnd.uniform(0.6, 2.2), rnd.uniform(1.2, 3.5)
        b = (rot_y(rnd.uniform(0, 360)) @ rot_x(rnd.uniform(-35, 35)) @ rot_z(rnd.uniform(-35, 35))).to_3x3()
        box(p, (sx, sy, sz), (x, heap + sy * 0.3, z), "w_concrete", basis=b, bevel=0.08)
    # Girders fallen from the roof, jammed into the heap at angles.
    for k in range(6):
        yaw = rnd.uniform(0, 360)
        pitch = rnd.uniform(15, 40)
        m = rc.xform(rc.V(rnd.uniform(-5, 5), 4.0 + rnd.uniform(-1, 2), rnd.uniform(-4, 4)),
                     (rot_y(yaw) @ rot_x(pitch)).to_3x3())
        ibeam(p, rnd.uniform(12.0, 20.0), 1.2, 0.7, 0.08, 0.1, m, "w_steel")
    # Torn cladding sheets.
    for k in range(8):
        b = (rot_y(rnd.uniform(0, 360)) @ rot_x(rnd.uniform(-60, 60))).to_3x3()
        box(p, (rnd.uniform(3, 6), 0.06, rnd.uniform(1.5, 3)), (rnd.uniform(-8, 8), rnd.uniform(0.5, 4), rnd.uniform(-6, 6)),
            "w_cladding", basis=b)


# --- export -----------------------------------------------------------------

def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    mats = rc.ensure_materials()
    builders = [
        ("ClueTruck", build_truck, 2.0),
        ("ClueTruckBurnt", lambda p: build_truck(p, burnt=True), 2.0),
        ("ClueCrate", build_crate, 1.0),
        ("ClueCableSpan", build_cable_span, 0.0),
        ("ClueJunction", build_junction, 1.0),
        ("ClueRubble", build_rubble, 3.0),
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
