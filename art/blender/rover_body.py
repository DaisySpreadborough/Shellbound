"""Builds the rover's outside (body, airlock module, wheels and robot arm) in Blender and
exports three files next to the cabin:

    game/art/rover/body.glb   hull, chassis, bumpers, flares, lamps, airlock module, snorkel
    game/art/rover/tire.glb   one wheel: tyre with tread, rim, hub (used on all four)
    game/art/rover/arm.glb    the robot arm, one object per joint, origins on the pivots

Run it like the cabin script:
    blender --background --python art/blender/rover_body.py
    python art/blender/rover_body.py          # with `pip install bpy==5.2.*`

Same conventions as rover_cabin.py (whose helpers it uses): rover space, +Y up, +Z
forward, +X the driver's (left) side, metres; named material slots that the game swaps
for its own; red vertex colour is ray-cast ambient occlusion.

The body is visual only. It has to fit what the physics already uses, which this does
not change: the hull's collision box is 2.2 x 1.5 x 4.6 m centred at y 1.05, and the
wheels (radius 0.5, about 0.4 wide) hang from y 0.45 at x +-1.05, z +-1.5, with 0.35 m
of suspension travel below that.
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
from rover_cabin import V, box, cyl, dome, frame, quad, rivet_row, rot_x, rot_y, rot_z, screw, torus, tube, xform  # noqa: E402

OUT_DIR = os.path.normpath(os.path.join(HERE, "..", "..", "game", "art", "rover"))
BAKE_AO = "--no-bake" not in sys.argv

WHEEL_X = 1.05
WHEEL_Z = 1.5
ARCH_Y = 0.42  # centre of the wheel arches: the wheels ride a little below their mounts
AIRLOCK_FRONT = -1.15
AIRLOCK_BACK = -2.2
AIRLOCK_TOP = 2.05
DOOR_HINGE = V(0.4, 1.56, AIRLOCK_BACK - 0.03)

# The arm, in its own space: the turret sits on the airlock roof; every length here is
# mirrored in game/systems/arm/robot_arm.gd.
SHOULDER = V(0.0, 0.36, 0.0)
UPPER_LEN = 1.35
FORE_LEN = 1.2
FORE_SIDE = 0.17  # the forearm runs beside the upper arm so it can fold flat
CLAW_LEN = 0.3


# --- body ------------------------------------------------------------------

def arch(p, x_side, z, mat="chassis"):
    """A wheel-arch flare: a ring of bevelled segments over the top of the tyre."""
    segs = 14
    r_in, r_out = 0.6, 0.7
    for k in range(segs):
        a0 = math.pi * k / segs
        a1 = math.pi * (k + 1) / segs
        am = (a0 + a1) / 2
        r = (r_in + r_out) / 2
        c = V(x_side * 1.08, ARCH_Y + math.sin(am) * r, z + math.cos(am) * r)
        L = 2 * r_out * math.sin((a1 - a0) / 2) + 0.01
        box(p, (0.36, r_out - r_in, L), xform(c) @ rot_x(-math.degrees(am) + 90.0), mat, bevel=0.015, segs=2)
        if k % 2 == 0:
            dome(p, 0.01, xform(V(x_side * 1.265, ARCH_Y + math.sin(am) * r, z + math.cos(am) * r)) @ rot_y(x_side * 90.0), "metal")


def build_hull(p):
    # Chassis: rails, cross members and a belly pan, dark and heavy.
    for x in (0.55, -0.55):
        box(p, (0.16, 0.2, 4.7), xform(V(x, 0.44, 0.0)), "chassis", bevel=0.012)
    for z in (-1.9, -0.9, 0.0, 0.9, 1.9):
        box(p, (1.1, 0.12, 0.12), xform(V(0, 0.44, z)), "chassis", bevel=0.01)
    box(p, (1.5, 0.08, 4.3), xform(V(0, 0.33, 0.0)), "chassis", bevel=0.02)
    # Body: a centre block clear of the tyres, sides between and beyond the arches.
    box(p, (1.66, 0.7, 4.6), xform(V(0, 0.76, 0.0)), "hull", bevel=0.03, segs=3)
    for s in (1.0, -1.0):
        x = s * 1.0
        box(p, (0.24, 0.68, 1.76), xform(V(x, 0.76, 0.0)), "hull", bevel=0.03, segs=3)
        for z, L in ((2.24, 0.26), (-2.24, 0.26)):
            box(p, (0.24, 0.68, L), xform(V(x, 0.76, z)), "hull", bevel=0.03, segs=3)
        # Fender tops over the arches, the hull's shoulder line.
        for z in (WHEEL_Z, -WHEEL_Z):
            box(p, (0.3, 0.08, 1.4), xform(V(s * 0.98, 1.08, z)), "hull", bevel=0.025, segs=3)
            arch(p, s, z)
        # Rub rail and the purple stripe along the side.
        box(p, (0.05, 0.05, 1.8), xform(V(s * 1.13, 0.98, 0.0)), "metal", bevel=0.012)
        box(p, (0.008, 0.12, 1.76), xform(V(s * 1.121, 0.8, 0.0)), "stripe", bevel=0)
        rivet_row(p, xform(V(s * 1.124, 0.62, 0.0)) @ rot_y(s * 90.0), V(-0.86, 0, 0), V(0.86, 0, 0), 12, 0.009)
        # A step under the door, diamond plate on brackets.
        box(p, (0.24, 0.04, 0.8), xform(V(s * 1.2, 0.46, 0.3)), "floor", bevel=0.008)
        for z in (0.0, 0.6):
            box(p, (0.2, 0.08, 0.04), xform(V(s * 1.1, 0.5, z)), "chassis", bevel=0.006)
        # Tool box behind the step, with latches and a padlock eye.
        tb = xform(V(s * 1.17, 0.74, -0.5))
        box(p, (0.12, 0.34, 0.62), tb, "chassis", bevel=0.02, segs=2)
        for z in (-0.2, 0.2):
            box(p, (0.02, 0.06, 0.05), tb @ Matrix.Translation((s * 0.065, 0.08, z)), "metal", bevel=0.005)
        box(p, (0.02, 0.012, 0.5), tb @ Matrix.Translation((s * 0.065, -0.12, 0)), "metal", bevel=0.003)
        # Side marker lamps fore and aft.
        for z in (2.0, -2.0):
            box(p, (0.02, 0.05, 0.12), xform(V(s * 1.125, 0.95, z)), "lamp_amber", bevel=0.006)
        # Mud flaps behind the rear wheels.
        box(p, (0.36, 0.42, 0.015), xform(V(s * 1.05, 0.45, -2.12)), "rubber", bevel=0.004)


def build_bumpers(p):
    # Front: a heavy beam with a winch, tow hooks, fog lamps and a bull bar.
    box(p, (2.36, 0.26, 0.22), xform(V(0, 0.52, 2.45)), "chassis", bevel=0.03, segs=3)
    box(p, (1.6, 0.04, 0.5), xform(V(0, 0.36, 2.2)) @ rot_x(-12.0), "metal", bevel=0.01)
    cyl(p, 0.09, 0.5, xform(V(0, 0.52, 2.6)) @ rot_z(90.0), "metal", segs=20, bevel=0.01)
    for x in (0.25, -0.25):
        box(p, (0.03, 0.22, 0.2), xform(V(x, 0.52, 2.62)), "chassis", bevel=0.006)
    box(p, (0.12, 0.1, 0.08), xform(V(0, 0.48, 2.72)), "hazard", bevel=0.01)
    for x in (0.85, -0.85):
        torus(p, 0.05, 0.016, xform(V(x, 0.4, 2.6)) @ rot_y(90.0), "lamp_amber", segs=16, rsegs=6)
        cyl(p, 0.07, 0.06, xform(V(x - 0.25 * (1 if x > 0 else -1), 0.55, 2.58)) @ rot_x(90.0), "metal", segs=18, bevel=0.01)
        cyl(p, 0.058, 0.01, xform(V(x - 0.25 * (1 if x > 0 else -1), 0.55, 2.612)) @ rot_x(90.0), "lamp_white", segs=18)
    for x in (0.62, -0.62):
        tube(p, [V(x, 0.62, 2.5), V(x, 0.95, 2.52), V(x * 0.9, 1.12, 2.4)], 0.035, "chassis")
    tube(p, [V(0.62, 0.95, 2.52), V(-0.62, 0.95, 2.52)], 0.03, "chassis")
    # Rear: bumper with a step, a hitch and the tail lamps.
    box(p, (2.3, 0.24, 0.2), xform(V(0, 0.52, -2.45)), "chassis", bevel=0.03, segs=3)
    box(p, (0.8, 0.04, 0.22), xform(V(0, 0.66, -2.5)), "floor", bevel=0.006)
    box(p, (0.12, 0.1, 0.25), xform(V(0, 0.42, -2.62)), "metal", bevel=0.01)
    cyl(p, 0.04, 0.06, xform(V(0, 0.5, -2.7)), "metal", segs=14)
    for s in (1.0, -1.0):
        tl = xform(V(s * 0.92, 0.92, -2.31))
        box(p, (0.28, 0.16, 0.04), tl, "chassis", bevel=0.01)
        box(p, (0.12, 0.12, 0.012), tl @ Matrix.Translation((s * 0.06, 0, -0.024)), "lamp_red", bevel=0.004)
        box(p, (0.08, 0.12, 0.012), tl @ Matrix.Translation((-s * 0.07, 0, -0.024)), "lamp_amber", bevel=0.004)


def build_snorkel(p):
    """The air intake up the passenger A-pillar: the rover breathes dust, not water."""
    pts = [V(-1.18, 1.0, 0.8), V(-1.2, 1.3, 0.8), V(-1.2, 1.7, 0.72), V(-1.18, 2.05, 0.62), V(-1.15, 2.28, 0.58)]
    tube(p, pts, 0.055, "chassis", segs=12)
    for t in (1, 2, 3):
        torus(p, 0.058, 0.008, xform(pts[t]) @ rot_x(90.0 - 25.0 * (t - 1)), "metal", segs=16, rsegs=6)
    cyl(p, 0.08, 0.14, xform(V(-1.15, 2.33, 0.6)) @ rot_x(-20.0), "chassis", segs=16, bevel=0.015)
    box(p, (0.12, 0.012, 0.1), xform(V(-1.15, 2.41, 0.63)) @ rot_x(-20.0), "metal", bevel=0)


def build_airlock(p, door):
    """The airlock and arm bay behind the cab: the hatch in the cabin's bulkhead leads
    into it, and its outer door at the back opens at shelters."""
    z0, z1 = AIRLOCK_FRONT, AIRLOCK_BACK
    zc, L = (z0 + z1) / 2, z0 - z1
    h = AIRLOCK_TOP - 1.1
    box(p, (1.86, h, L), xform(V(0, 1.1 + h / 2, zc)), "cab", bevel=0.04, segs=3)
    # Ribs round the module, riveted.
    for z in (z0 - 0.15, zc, z1 + 0.15):
        box(p, (1.92, 0.06, 0.07), xform(V(0, AIRLOCK_TOP + 0.01, z)), "chassis", bevel=0.012)
        for s in (1.0, -1.0):
            box(p, (0.06, h - 0.05, 0.07), xform(V(s * 0.95, 1.1 + h / 2, z)), "chassis", bevel=0.012)
            rivet_row(p, xform(V(s * 0.982, 1.1 + h / 2, z)) @ rot_y(s * 90.0), V(0, -0.38, 0), V(0, 0.38, 0), 5, 0.008)
    # Roof plate the arm turret bolts to.
    box(p, (1.2, 0.03, 0.8), xform(V(0, AIRLOCK_TOP + 0.015, -1.72)), "floor", bevel=0.008)
    # Rear face: the door frame, a warning lamp, a ladder, the stencil plate.
    back = xform(V(0, 1.56, z1)) @ rot_y(180.0)
    frame(p, (0.9, 0.98), (0.74, 0.86), 0.1, 0.12, 0.05, back @ Matrix.Translation((0, 0, 0.012)), "chassis", bevel=0.01)
    for k in range(18):
        x, y = rc.rect_perimeter(0.82, 0.92, k / 18)
        dome(p, 0.008, back @ Matrix.Translation((x, y, 0.014)), "metal")
    cyl(p, 0.05, 0.06, xform(V(0, 2.02, z1 - 0.03)) @ rot_x(90.0), "chassis", segs=16, bevel=0.01)
    cyl(p, 0.04, 0.03, xform(V(0, 2.02, z1 - 0.06)) @ rot_x(90.0), "lamp_amber", segs=16, bevel=0.008)
    for x in (-0.72, -0.56):
        tube(p, [V(x, 0.7, z1 - 0.05), V(x, 1.95, z1 - 0.05), V(x, 2.12, z1 + 0.1)], 0.018, "metal", segs=8)
    for k in range(6):
        cyl(p, 0.014, 0.16, xform(V(-0.64, 0.8 + k * 0.22, z1 - 0.05)) @ rot_z(90.0), "metal", segs=8)
    # Jerrycans in a rack on the driver's side of the module.
    for k, z in enumerate((-1.45, -1.9)):
        jc = xform(V(1.03, 1.42, z))
        box(p, (0.16, 0.46, 0.34), jc, "hazard" if k == 0 else "chassis", bevel=0.03, segs=2)
        for dz in (-0.08, 0.08):
            box(p, (0.17, 0.3, 0.02), jc @ Matrix.Translation((0, -0.02, dz)), "hazard" if k == 0 else "chassis", bevel=0.006)
        box(p, (0.04, 0.05, 0.12), jc @ Matrix.Translation((0, 0.26, -0.05)), "metal", bevel=0.01)
        cyl(p, 0.025, 0.04, jc @ Matrix.Translation((0, 0.25, 0.1)), "chassis", segs=10)
        box(p, (0.2, 0.02, 0.4), jc @ Matrix.Translation((0, -0.24, 0)), "metal", bevel=0.004)
    for z in (-1.3, -2.05):
        box(p, (0.16, 0.5, 0.03), xform(V(1.0, 1.42, z)), "metal", bevel=0.006)
    # Passenger side: an equipment locker with louvres and the fuel filler.
    lk = xform(V(-0.94, 1.5, -1.68))
    box(p, (0.04, 0.6, 0.7), lk, "cab", bevel=0.015)
    for k in range(6):
        box(p, (0.02, 0.012, 0.5), lk @ Matrix.Translation((-0.02, -0.2 + k * 0.07, 0)) @ rot_z(20.0), "chassis", bevel=0)
    cyl(p, 0.07, 0.04, xform(V(-1.12, 0.95, -1.1)) @ rot_z(90.0), "metal", segs=18, bevel=0.01)
    cyl(p, 0.05, 0.02, xform(V(-1.145, 0.95, -1.1)) @ rot_z(90.0), "hazard", segs=18)

    # The outer door: its own object, hinged on the driver's side, so it can swing open.
    dm = xform(DOOR_HINGE)
    c = Matrix.Translation((-0.37, 0.0, 0.0))  # door centre from the hinge, in door space
    box(door, (0.72, 0.84, 0.06), dm @ c, "hull", bevel=0.03, segs=3)
    frame(door, (0.3, 0.3), (0.2, 0.2), 0.15, 0.1, 0.03, dm @ c @ Matrix.Translation((0, 0.16, -0.035)) @ rot_y(180.0), "metal", bevel=0.006)
    porthole = Part_glass("AirlockPorthole", dm @ c @ Matrix.Translation((0, 0.16, -0.04)) @ rot_y(180.0))
    quad(porthole, (0.22, 0.22), porthole.origin, "glass")
    torus(door, 0.09, 0.01, dm @ c @ Matrix.Translation((0, -0.12, -0.05)), "metal", segs=28, rsegs=8)
    cyl(door, 0.025, 0.05, dm @ c @ Matrix.Translation((0, -0.12, -0.04)) @ rot_x(90.0), "metal", segs=14)
    for a in (0, 120, 240):
        box(door, (0.01, 0.09, 0.01), dm @ c @ Matrix.Translation((0, -0.12, -0.05)) @ rot_z(a) @ Matrix.Translation((0, 0.045, 0)), "metal", bevel=0.002)
    for k in range(5):
        box(door, (0.1, 0.06, 0.004), dm @ c @ Matrix.Translation((-0.24 + k * 0.12, -0.36, -0.032)) @ rot_z(35.0),
            "hazard" if k % 2 == 0 else "chassis", bevel=0)
    for y in (0.3, -0.3):
        cyl(door, 0.025, 0.12, dm @ Matrix.Translation((0, y, -0.01)), "metal", segs=12, bevel=0.005)
    box(door, (0.04, 0.16, 0.05), dm @ c @ Matrix.Translation((-0.28, 0.0, -0.05)), "metal", bevel=0.01)
    return porthole


_extra_glass = []


def Part_glass(name, origin):
    g = rc.Part(name, origin)
    _extra_glass.append(g)
    return g


def build_roof_gear(p):
    """Odds and ends on the cab roof rack: an antenna and a strapped crate."""
    cyl(p, 0.03, 0.06, xform(V(0.8, 2.2, -0.9)), "chassis", segs=12)
    cyl(p, 0.006, 1.2, xform(V(0.8, 2.8, -0.9)), "chassis", segs=6)
    cyl(p, 0.012, 0.04, xform(V(0.8, 3.4, -0.9)), "lamp_red", segs=8)
    cr = xform(V(0.62, 2.3, -0.55))
    box(p, (0.5, 0.22, 0.4), cr, "chassis", bevel=0.02, segs=2)
    for x in (-0.15, 0.15):
        box(p, (0.04, 0.23, 0.41), cr @ Matrix.Translation((x, 0, 0)), "rubber", bevel=0.004)
    box(p, (0.3, 0.004, 0.2), cr @ Matrix.Translation((0, 0.111, 0)), "hazard", bevel=0)


# --- wheel -----------------------------------------------------------------

def build_tire(w):
    """One wheel, axle along local +Y (outer face at +Y), radius 0.5, about 0.38 wide."""
    bm = bmesh.new()
    # Tyre carcass: a lathe of the profile (radius, y) round the axle.
    prof = [(0.33, 0.17), (0.38, 0.19), (0.44, 0.19), (0.475, 0.175), (0.49, 0.14), (0.495, 0.07),
            (0.495, -0.07), (0.49, -0.14), (0.475, -0.175), (0.44, -0.19), (0.38, -0.19), (0.33, -0.17)]
    segs = 64
    rings = []
    for k in range(segs):
        a = 2 * math.pi * k / segs
        rings.append([bm.verts.new((r * math.cos(a), y, r * math.sin(a))) for r, y in prof])
    for k in range(segs):
        a, b = rings[k], rings[(k + 1) % segs]
        for j in range(len(prof) - 1):
            bm.faces.new((a[j], a[j + 1], b[j + 1], b[j]))
    w.add(bm, Matrix.Identity(4), "tire")
    # Tread: staggered chevron blocks, and lugs on the shoulders.
    blocks = 36
    for k in range(blocks):
        a = 360.0 * k / blocks
        for side, off in ((1.0, 0.0), (-1.0, 180.0 / blocks)):
            m = rot_y(-(a + off)) @ Matrix.Translation((0.505, side * 0.075, 0.0)) @ rot_x(side * 25.0)
            box(w, (0.03, 0.13, 0.075), m, "tire", bevel=0.008, segs=1)
            m2 = rot_y(-(a + off)) @ Matrix.Translation((0.47, side * 0.18, 0.0))
            box(w, (0.05, 0.04, 0.05), m2, "tire", bevel=0.008, segs=1)
    # Sidewall lettering ribs, a ring of small bumps.
    for k in range(24):
        a = 2 * math.pi * k / 24
        box(w, (0.03, 0.01, 0.012), xform(V(0.41 * math.cos(a), 0.19, 0.41 * math.sin(a))) @ rot_y(-math.degrees(a)), "tire", bevel=0)
    # Rim: a deep dish with a beadlock ring of bolts, spokes, hub and lug nuts.
    cyl(w, 0.335, 0.3, Matrix.Identity(4), "paint", segs=48, bevel=0.01)
    cyl(w, 0.3, 0.02, Matrix.Translation((0, 0.12, 0)), "chassis", segs=48)
    torus(w, 0.32, 0.016, Matrix.Translation((0, 0.16, 0)) @ rot_x(-90.0), "paint", segs=48, rsegs=8)
    for k in range(16):
        a = 2 * math.pi * k / 16
        cyl(w, 0.009, 0.02, xform(V(0.32 * math.cos(a), 0.175, 0.32 * math.sin(a))), "metal", segs=6)
    for k in range(6):
        a = 360.0 * k / 6
        box(w, (0.24, 0.03, 0.06), rot_y(a) @ Matrix.Translation((0.17, 0.13, 0.0)), "paint", bevel=0.012, segs=2)
    cyl(w, 0.1, 0.08, Matrix.Translation((0, 0.15, 0)), "paint", segs=24, bevel=0.015, bsegs=2)
    for k in range(8):
        a = 2 * math.pi * k / 8
        cyl(w, 0.013, 0.035, xform(V(0.07 * math.cos(a), 0.2, 0.07 * math.sin(a))), "metal", segs=6)
    cyl(w, 0.045, 0.04, Matrix.Translation((0, 0.21, 0)), "metal", segs=20, bevel=0.01)
    torus(w, 0.046, 0.004, Matrix.Translation((0, 0.231, 0)) @ rot_x(-90.0), "lamp_lavender", segs=24, rsegs=6)


# --- arm -------------------------------------------------------------------

def build_arm():
    """The robot arm in its straight pose (everything pointing +Z). Each joint is its own
    object with its origin on its pivot; the game builds the chain from them."""
    E = SHOULDER + V(0, 0, UPPER_LEN)
    W = E + V(FORE_SIDE, 0, FORE_LEN)
    parts = {}

    turret = rc.Part("ArmTurret")
    cyl(turret, 0.3, 0.1, xform(V(0, 0.05, 0)), "chassis", segs=32, bevel=0.015, bsegs=2)
    torus(turret, 0.27, 0.012, xform(V(0, 0.1, 0)) @ rot_x(-90.0), "metal", segs=40, rsegs=6)
    for k in range(12):
        a = 2 * math.pi * k / 12
        cyl(turret, 0.012, 0.02, xform(V(0.25 * math.cos(a), 0.105, 0.25 * math.sin(a))), "metal", segs=6)
    parts["ArmTurret"] = turret

    base = rc.Part("ArmBase", Matrix.Identity(4))
    cyl(base, 0.24, 0.1, xform(V(0, 0.16, 0)), "hull", segs=32, bevel=0.02, bsegs=2)
    for x in (0.13, -0.13):
        box(base, (0.05, 0.3, 0.3), xform(V(x, 0.3, 0.0)), "hull", bevel=0.02, segs=2)
        cyl(base, 0.07, 0.06, xform(SHOULDER + V(x, 0, 0)) @ rot_z(90.0), "metal", segs=20, bevel=0.01)
    box(base, (0.16, 0.08, 0.14), xform(V(0, 0.24, -0.14)), "chassis", bevel=0.015)
    box(base, (0.1, 0.03, 0.01), xform(V(0, 0.24, -0.215)), "hazard", bevel=0)
    parts["ArmBase"] = base

    upper = rc.Part("ArmUpper", xform(SHOULDER))
    m = xform(SHOULDER)
    box(upper, (0.16, 0.18, UPPER_LEN), m @ Matrix.Translation((0, 0, UPPER_LEN / 2)), "hull", bevel=0.025, segs=3)
    box(upper, (0.006, 0.12, UPPER_LEN - 0.3), m @ Matrix.Translation((0.081, 0, UPPER_LEN / 2)), "stripe", bevel=0)
    cyl(upper, 0.08, 0.2, m @ rot_z(90.0), "chassis", segs=24, bevel=0.012)
    # Hydraulic ram under the beam, and its cable loom.
    cyl(upper, 0.035, 0.7, m @ Matrix.Translation((0, -0.14, 0.45)) @ rot_x(90.0), "chassis", segs=14)
    cyl(upper, 0.02, 0.5, m @ Matrix.Translation((0, -0.14, 0.9)) @ rot_x(90.0), "metal", segs=12)
    tube(upper, [V(-0.09, 0.05, 0.1), V(-0.1, 0.07, 0.6), V(-0.1, 0.07, 1.25)], 0.012, "rubber")
    tube(upper, [V(-0.09, 0.03, 0.1), V(-0.1, 0.05, 0.6), V(-0.1, 0.04, 1.25)], 0.01, "lamp_red")
    cyl(upper, 0.085, 0.22, m @ Matrix.Translation((0, 0, UPPER_LEN)) @ rot_z(90.0), "metal", segs=24, bevel=0.012)
    parts["ArmUpper"] = upper

    fore = rc.Part("ArmFore", xform(E))
    f = xform(E)
    box(fore, (0.05, 0.16, 0.2), f @ Matrix.Translation((FORE_SIDE / 2 + 0.03, 0, 0.0)), "hull", bevel=0.015)
    box(fore, (0.13, 0.14, FORE_LEN), f @ Matrix.Translation((FORE_SIDE, 0, FORE_LEN / 2)), "hull", bevel=0.022, segs=3)
    box(fore, (0.006, 0.09, FORE_LEN - 0.3), f @ Matrix.Translation((FORE_SIDE + 0.066, 0, FORE_LEN / 2)), "stripe", bevel=0)
    cyl(fore, 0.028, 0.55, f @ Matrix.Translation((FORE_SIDE, 0.11, 0.45)) @ rot_x(90.0), "chassis", segs=12)
    cyl(fore, 0.016, 0.4, f @ Matrix.Translation((FORE_SIDE, 0.11, 0.85)) @ rot_x(90.0), "metal", segs=10)
    # Work lamp on the forearm.
    wl = f @ Matrix.Translation((FORE_SIDE, 0.1, FORE_LEN - 0.25))
    box(fore, (0.1, 0.06, 0.08), wl, "chassis", bevel=0.012)
    box(fore, (0.08, 0.004, 0.06), wl @ Matrix.Translation((0, 0.031, 0)), "lamp_cyan", bevel=0)
    parts["ArmFore"] = fore

    wrist = rc.Part("ArmWrist", xform(W))
    wm = xform(W)
    cyl(wrist, 0.075, 0.16, wm @ rot_z(90.0), "metal", segs=20, bevel=0.01)
    box(wrist, (0.18, 0.1, 0.14), wm @ Matrix.Translation((0, 0, 0.09)), "chassis", bevel=0.02, segs=2)
    box(wrist, (0.14, 0.04, 0.03), wm @ Matrix.Translation((0, 0.06, 0.12)), "lamp_amber", bevel=0.006)
    parts["ArmWrist"] = wrist

    for name, s in (("ClawLeft", 1.0), ("ClawRight", -1.0)):
        piv = W + V(s * 0.06, 0, 0.16)
        claw = rc.Part(name, xform(piv))
        c = xform(piv)
        box(claw, (0.03, 0.08, 0.16), c @ Matrix.Translation((s * 0.01, 0, 0.08)), "chassis", bevel=0.01)
        box(claw, (0.03, 0.07, 0.14), c @ Matrix.Translation((-s * 0.01, 0, 0.2)) @ rot_y(-s * 20.0), "chassis", bevel=0.01)
        box(claw, (0.012, 0.06, 0.1), c @ Matrix.Translation((-s * 0.03, 0, 0.21)) @ rot_y(-s * 20.0), "rubber", bevel=0.003)
        parts[name] = claw
    return parts


# --- export ----------------------------------------------------------------

def export(path, objects):
    for o in bpy.context.selected_objects:
        o.select_set(False)
    for o in objects:
        o.select_set(True)
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", export_yup=True, use_selection=True,
                              export_apply=True, export_vertex_color="ACTIVE", export_all_vertex_colors=False,
                              export_materials="EXPORT", export_texcoords=True, export_normals=True)
    print("wrote", path)


def finish(parts, mats, glass=()):
    solid = list(parts)
    for part in solid + list(glass):
        bmesh.ops.remove_doubles(part.bm, verts=part.bm.verts, dist=1e-5)
    ao = rc.bake_occlusion(solid) if BAKE_AO else {}
    objs = []
    for part in solid:
        objs.append(rc.make_object(part, mats))
        rc.write_masks(objs[-1], ao.get(part.name))
    for g in glass:
        o = rc.make_object(g, mats, smooth=False)
        rc.write_masks(o, None)
        objs.append(o)
    tris = sum(sum(len(p.vertices) - 2 for p in o.data.polygons) for o in objs)
    print("triangles:", tris)
    return objs


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    mats = rc.ensure_materials()

    hull = rc.Part("RoverHull")
    door = rc.Part("AirlockDoor", xform(DOOR_HINGE))
    build_hull(hull)
    build_bumpers(hull)
    build_snorkel(hull)
    build_roof_gear(hull)
    build_airlock(hull, door)
    export(os.path.join(OUT_DIR, "body.glb"), finish([hull, door], mats, _extra_glass))

    bpy.ops.wm.read_factory_settings(use_empty=True)
    mats = rc.ensure_materials()
    tire = rc.Part("Tire")
    build_tire(tire)
    export(os.path.join(OUT_DIR, "tire.glb"), finish([tire], mats))

    bpy.ops.wm.read_factory_settings(use_empty=True)
    mats = rc.ensure_materials()
    arm = build_arm()
    export(os.path.join(OUT_DIR, "arm.glb"), finish(list(arm.values()), mats))


if __name__ == "__main__":
    main()
