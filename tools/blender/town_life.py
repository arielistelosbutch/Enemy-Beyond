"""Enemy Beyond - the living town (2026-12-10, Ari: "vlající prádlo a vlajky, papír a listí, hmyz u lamp,
ptáci, kteří vzlétnou při výstřelu"). Own designs, the look of village.py / nature.py.

  v_bird_pigeon.glb, v_bird_crow.glb - three pieces: Body (origin on the ground between the feet),
      Wing_L / Wing_R (origin in the shoulder, modelled spread for flight - the game folds them onto the
      back while the bird sits, see town_life.gd). Front = +Y (Godot -Z), the wings along X.
  v_flag_mount.glb - a wall bracket with a slanted flagpole (35 deg up, out of the wall = +Y), a gilt
      finial and two clips for the flag; origin where the plate touches the wall. The cloth itself is a
      mesh the game builds (it waves in the wind).

Run: python3 tools/blender/town_life.py <outdir> [--only pigeon,crow,flag] [--preview out.png]"""
import sys, os, math, random
sys.path.insert(0, os.path.dirname(__file__))
from kit import *
from kit import _two_tone

ARGS = [a for a in sys.argv[1:] if not a.startswith("--") and not a.endswith(".png") and "," not in a]
OUTDIR = ARGS[0] if ARGS else "."
ONLY = sys.argv[sys.argv.index("--only") + 1].split(",") if "--only" in sys.argv else []
PREVIEW = next((a for a in sys.argv[1:] if a.endswith(".png")), "")

POLE_UP = math.radians(35.0)

SPECIES = {
    # top, belly, wing bar / tips, beak, legs, eye ring, size, neck sheen
    "pigeon": dict(top=(0.38, 0.4, 0.46), under=(0.5, 0.52, 0.58), dark=(0.13, 0.13, 0.16), beak=(0.2, 0.18, 0.18),
                   cere=(0.82, 0.8, 0.76), legs=(0.62, 0.22, 0.24), ring=(0.85, 0.42, 0.1), k=1.0,
                   neck=(0.16, 0.38, 0.3), neck2=(0.38, 0.2, 0.42), tail=0.1, span=0.3, beak_len=0.022),
    "crow": dict(top=(0.05, 0.05, 0.065), under=(0.07, 0.07, 0.08), dark=(0.02, 0.02, 0.03), beak=(0.04, 0.04, 0.045),
                 cere=None, legs=(0.04, 0.04, 0.04), ring=None, k=1.35, neck=None, neck2=None, tail=0.13, span=0.34,
                 beak_len=0.034),
}

def _feather(m, a, b, w, t=0.004):
    """A long flat feather from a to b, w wide, tapering to a rounded tip."""
    o = beam(m, a, b, w, t)
    # taper: the half towards b narrows
    a = Vector(a); b = Vector(b); L = (b - a).length; d = (b - a).normalized()
    for v in o.data.vertices:
        s = (v.co - a).dot(d) / max(L, 1e-5)
        if s > 0.55:
            c = a + d * (s * L)
            side = v.co - c
            v.co = c + side * (1.0 - 0.55 * (s - 0.55) / 0.45)
    return o

def bird(sp):
    reset()
    P = SPECIES[sp]; k = P["k"]
    top = mat2("BirdTop_" + sp, P["top"], 0.8, 0.15 if sp == "crow" else 0.0)
    under = mat2("BirdUnder_" + sp, P["under"], 0.9)
    dark = mat2("BirdDark_" + sp, P["dark"], 0.8, 0.2 if sp == "crow" else 0.0)
    beak_m = mat2("BirdBeak_" + sp, P["beak"], 0.5)
    legs_m = mat2("BirdLegs_" + sp, P["legs"], 0.7)
    eye_m = mat2("BirdEye", (0.01, 0.01, 0.01), 0.15)
    body = []
    # body: a lofted egg, tail end high, chest full
    rings = [(-0.13, 0, 0.145, 0.018, 0.014), (-0.1, 0, 0.138, 0.04, 0.034), (-0.05, 0, 0.128, 0.058, 0.055),
             (0.01, 0, 0.125, 0.064, 0.064), (0.055, 0, 0.138, 0.054, 0.058), (0.085, 0, 0.162, 0.036, 0.04),
             (0.1, 0, 0.19, 0.026, 0.028)]
    b = loft(top, [(y * k, x * k, z * k, rx * k, rz * k) for (y, x, z, rx, rz) in rings], verts=14)
    _two_tone(b, top, under, -0.2)
    body.append(b)
    # head and beak
    hy, hz, hr = 0.112 * k, 0.205 * k, 0.03 * k
    body.append(ball(top, (0, hy, hz), hr, (0.9, 1.1, 0.95), seg=14, rings=10))
    bl = P["beak_len"] * k
    body.append(tb(beak_m, (0, hy + hr * 0.85, hz - 0.004 * k), (0, hy + hr * 0.85 + bl, hz - 0.01 * k), 0.008 * k, 8, r2=0.0015 * k))
    if sp == "crow":
        # a heavy bill with a ridge, bristles over the nostrils
        body.append(tb(beak_m, (0, hy + hr * 0.8, hz + 0.004 * k), (0, hy + hr * 0.85 + bl * 0.9, hz - 0.006 * k), 0.005 * k, 6, r2=0.001 * k))
        body.append(ball(dark, (0, hy + hr * 0.95, hz + 0.006 * k), 0.012 * k, (1.2, 0.8, 0.5), seg=8, rings=6))
    if P["cere"]:
        body.append(ball(mat2("BirdCere", P["cere"], 0.9), (0, hy + hr * 0.95, hz + 0.004 * k), 0.007 * k, (1.3, 1.0, 0.7), seg=8, rings=6))
    for sx in (-1, 1):
        ex, ey, ez = sx * hr * 0.72, hy + hr * 0.35, hz + hr * 0.22
        if P["ring"]:
            body.append(ball(mat2("BirdEyeRing", P["ring"], 0.5), (ex, ey, ez), 0.0065 * k, (0.6, 1, 1), seg=8, rings=6))
            body.append(ball(eye_m, (ex + sx * 0.002, ey, ez), 0.0038 * k, seg=8, rings=6))
        else:
            body.append(ball(eye_m, (ex, ey, ez), 0.0055 * k, (0.7, 1, 1), seg=8, rings=6))
    # the pigeon's shimmering collar
    if P["neck"]:
        body.append(torus(mat2("BirdNeck_" + sp, P["neck"], 0.35, 0.6), (0, 0.088 * k, 0.168 * k), 0.028 * k, 0.009 * k,
                          rot=(math.radians(55), 0, 0), seg=14, mseg=6))
        body.append(torus(mat2("BirdNeck2_" + sp, P["neck2"], 0.35, 0.6), (0, 0.074 * k, 0.153 * k), 0.036 * k, 0.008 * k,
                          rot=(math.radians(60), 0, 0), seg=14, mseg=6))
    # the tail: a fan of feathers, a dark band at the end (pigeon) / a long black wedge (crow)
    tl = P["tail"] * k
    for i in range(7):
        a = (i - 3) * math.radians(6.5)
        s = Vector((math.sin(a), -math.cos(a), -0.12))
        p0 = Vector((0, -0.115 * k, 0.142 * k))
        body.append(_feather(top if sp == "pigeon" else dark, p0, p0 + s * tl, 0.022 * k, 0.004 * k))
        if sp == "pigeon":
            body.append(_feather(dark, p0 + s * tl * 0.78, p0 + s * tl * 1.02, 0.022 * k, 0.005 * k))
    # the folded wings lie along the sides of a sitting bird (the flying wings are separate pieces the
    # game shows only in the air): a smooth shield of coverts, the pigeon's two black bars on it
    for sx in (-1, 1):
        body.append(ball(top, (sx * 0.044 * k, -0.025 * k, 0.152 * k), 0.05 * k, (0.32, 1.55, 0.68), seg=14, rings=8,
                         rot=(math.radians(-8), 0, sx * math.radians(-6))))
        if sp == "pigeon":
            for f, dy in ((0.0, 0.0), (1.0, -0.024)):
                body.append(ball(dark, (sx * 0.0595 * k, (-0.03 + dy) * k, (0.148 - f * 0.004) * k), 0.016 * k, (0.12, 1.0, 0.32), seg=10, rings=6,
                                 rot=(math.radians(-25), 0, sx * math.radians(-6))))
    # folded flight feathers' tips crossing over the tail (they stay on the body: the moving wing is
    # only the arm; seen from afar a sitting bird has these long dark tips at the back)
    for sx in (-1, 1):
        body.append(_feather(dark, (sx * 0.035 * k, -0.06 * k, 0.17 * k), (sx * 0.012 * k, -0.16 * k, 0.15 * k), 0.018 * k, 0.004 * k))
    # legs with three toes forward, one back
    for sx in (-1, 1):
        x = sx * 0.02 * k
        knee = (x, 0.012 * k, 0.07 * k)
        foot = (x, 0.008 * k, 0.004)
        body.append(tb(legs_m, knee, foot, 0.0045 * k, 6))
        body.append(ball(under, knee, 0.012 * k, (1, 1.2, 1), seg=8, rings=6))     # the feathered "trousers"
        for ta in (-0.45, 0.0, 0.45):
            body.append(tb(legs_m, foot, (x + math.sin(ta) * 0.026 * k, foot[1] + math.cos(ta) * 0.026 * k, 0.002), 0.0025 * k, 5))
        body.append(tb(legs_m, foot, (x, foot[1] - 0.018 * k, 0.002), 0.0025 * k, 5))
    B = join(body, "Body")
    objs = [B]
    # wings: spread, the shoulder at the origin, along +X (right) / -X (left)
    sh = Vector((0.036 * k, 0.03 * k, 0.16 * k))
    span = P["span"] * k
    for side, name in ((1, "Wing_R"), (-1, "Wing_L")):
        parts = []
        def X(x):
            return x * side
        # the leading edge of the arm: a rounded bone under the feathers
        parts.append(tb(top, (0, 0.026 * k, 0.0), (X(span * 0.56), 0.022 * k, 0.0), 0.008 * k, 8, r2=0.005 * k))
        # the covert plate: chord narrowing to the wrist
        pts = [(X(0.0), 0.035 * k), (X(span * 0.55), 0.028 * k), (X(span * 0.6), -0.03 * k), (X(0.0), -0.07 * k)]
        cov = plate(top, pts if side > 0 else pts[::-1], -0.004 * k, 0.004 * k)
        parts.append(cov)
        if sp == "pigeon":
            # two dark bars across the inner wing
            for f in (0.35, 0.55):
                parts.append(beam(dark, (X(span * 0.08), -0.02 * k - f * 0.05 * k, 0.0045 * k), (X(span * 0.5), -0.015 * k - f * 0.04 * k, 0.0045 * k), 0.012 * k, 0.0012 * k))
        # secondaries along the trailing edge, primaries fanned at the hand
        for i in range(5):
            x = span * (0.08 + i * 0.1)
            parts.append(_feather(top if sp == "pigeon" else dark, (X(x), -0.03 * k, -0.001 * k), (X(x + 0.012 * k), -0.08 * k, -0.002 * k), 0.05 * k, 0.003 * k))
        n = 5 if sp == "pigeon" else 6
        for i in range(n):
            a = math.radians(-8 - i * (11 if sp == "crow" else 8))
            root = Vector((X(span * 0.55), -0.005 * k - i * 0.009 * k, 0.0))
            d = Vector((X(math.cos(a)), math.sin(a), -0.01))
            ln = span * (0.48 - abs(i - 1.5) * 0.035)
            parts.append(_feather(dark, root + Vector((0, 0, -0.001 * i)), root + d * ln, (0.034 if sp == "pigeon" else 0.03) * k, 0.003 * k))
        w = join(parts, name)
        w.location = (sh.x * side, sh.y, sh.z)
        objs.append(w)
    export_glb(os.path.join(OUTDIR, "v_bird_%s.glb" % sp), objs)
    return objs

def flag_mount():
    reset()
    white = mat2("VFlagPole", (0.82, 0.82, 0.8), 0.4, 0.3)
    iron = mat2("VMetalDark", (0.12, 0.12, 0.13), 0.5, 0.6)
    gold = mat2("VGilt", (0.75, 0.55, 0.18), 0.3, 1.0)
    vis = []
    # the wall plate with four bolts, a cast socket on it
    vis.append(bx(iron, (0, 0.006, 0), (0.12, 0.012, 0.2), 0.004))
    for sx in (-1, 1):
        for sz in (-1, 1):
            vis.append(screw(iron, (sx * 0.042, 0.014, sz * 0.075), 0.009, 'y', 0.008))
    d = Vector((0, math.cos(POLE_UP), math.sin(POLE_UP)))
    s0 = Vector((0, 0.03, -0.03))
    vis.append(tb(iron, s0, s0 + d * 0.2, 0.026, 12))
    vis.append(beam(iron, (0, 0.012, -0.09), s0 + d * 0.12 + Vector((0, 0, -0.02)), 0.018, 0.012))     # the strut under it
    vis.append(torus(iron, s0 + d * 0.2, 0.027, 0.006, rot=(math.pi / 2 - POLE_UP, 0, 0), seg=12, mseg=6))
    # the pole, its clips for the flag and the gilt ball on the end
    L = 2.0
    vis.append(tb(white, s0 + d * 0.1, s0 + d * L, 0.019, 12, r2=0.016))
    for f in (0.85, 1.85):
        c = s0 + d * f
        vis.append(torus(iron, c, 0.021, 0.005, rot=(math.pi / 2 - POLE_UP, 0, 0), seg=12, mseg=5))
        vis.append(ball(iron, c + Vector((0, math.sin(POLE_UP), -math.cos(POLE_UP))) * 0.022, 0.007, seg=8, rings=6))
    tip = s0 + d * L
    vis.append(tb(gold, tip, tip + d * 0.04, 0.012, 10, r2=0.007))
    vis.append(ball(gold, tip + d * 0.08, 0.035, seg=16, rings=10))
    o = join(vis, "FlagMount")
    export_glb(os.path.join(OUTDIR, "v_flag_mount.glb"), [o])

ALL = dict(pigeon=lambda: bird("pigeon"), crow=lambda: bird("crow"), flag=flag_mount)
for key, f in ALL.items():
    if not ONLY or key in ONLY:
        f()
# the game folds the wings onto the back while the bird sits: roll the plate down, swing it back, shorten
FOLD_ROLL = math.radians(-80.0)
FOLD_SCALE = 0.72
def show(out):
    reset()
    for i, (sp, pose) in enumerate((("pigeon", "sit"), ("pigeon", "fly"), ("crow", "sit"), ("crow", "fly"))):
        before = set(bpy.data.objects)
        bpy.ops.import_scene.gltf(filepath=os.path.join(OUTDIR, "v_bird_%s.glb" % sp))
        new = [o for o in set(bpy.data.objects) - before]
        off = Vector(((i % 2) * 0.55 - 0.27, -(i // 2) * 0.55, 0.0 if pose == "sit" else 0.12))
        for o in new:
            o.location += off
            o.rotation_mode = 'XYZ'
            side = 1 if o.name.startswith("Wing_R") else (-1 if o.name.startswith("Wing_L") else 0)
            if side and pose == "sit":
                o.hide_render = True        # (sitting: the game hides the flying wings)
            elif side:
                o.rotation_euler = (0, -side * 0.45, 0)
    preview(out, target=(0, -0.27, 0.15), dist=1.25, angle=0.8, height=0.55, res=(1000, 700))

if PREVIEW:
    show(PREVIEW)
if "--gallery" in sys.argv:
    gallery(PREVIEW, [os.path.join(OUTDIR, f) for f in ("v_bird_pigeon.glb", "v_bird_crow.glb")], cols=2, spacing=0.6,
            dist=1.1, height=0.35, target_z=0.12, res=(900, 520), angle=0.9)
