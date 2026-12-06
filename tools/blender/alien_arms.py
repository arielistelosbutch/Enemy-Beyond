"""Enemy Beyond - the aliens' own guns as a mercenary picks them up (0.52 rework, own designs):
the same dark violet-black alloy as their ships, smooth lofted shells with bone-pale inlays, violet
light in the coils, the green glow of the Moskovium cell where a magazine would be, grips made for a
narrower hand. No stock. Same sizes and grip points as before.
Muzzle +Y, origin at the right-hand grip.
Run: python3 tools/blender/alien_arms.py <outdir> [--gallery out.png]"""
import sys, os, math
sys.path.insert(0, os.path.dirname(__file__))
from kit import *
PI = math.pi
from mathutils import Vector

ARGS = [a for a in sys.argv[1:] if not a.startswith("--") and not a.endswith(".png")]
OUTDIR = ARGS[0] if ARGS else "."

def mats():
    return dict(
        shell=mat2("XenoShell", (0.17, 0.14, 0.2), 0.3, 0.7),
        dark=mat2("XenoDark", (0.07, 0.06, 0.09), 0.35, 0.6),
        bone=mat2("XenoBone", (0.55, 0.52, 0.46), 0.35),
        glow=mat2("XenoGlow", (0.75, 0.3, 1.0), emit=5.0),
        dim=mat2("XenoGlowDim", (0.5, 0.18, 0.7), emit=1.8),
        green=mat2("XenoCore", (0.35, 1.0, 0.5), emit=4.0),
        lens=mat2("XenoLensGlass", (0.25, 0.9, 0.5), 0.05, emit=1.0),
    )

def save(parts, name):
    o = join(parts, name)
    export_glb(os.path.join(OUTDIR, name.lower() + ".glb"), [o])

def grip(m, c, h, ang=-0.4, w=0.024, d=0.032):
    """A slim raked grip: tapered tube segments down and back from c, pale finger ridges in front."""
    out = []
    rings = []
    for k in range(5):
        t = k / 4
        z = -t * h
        y = z * math.tan(abs(ang)) * 0.6               # the bottom sits further back (a raked grip)
        rings.append((c[0], c[1] + y, c[2] + z, (w + d) / 4 * (1.05 - 0.2 * t)))
    for k in range(len(rings) - 1):
        x0, y0, z0, r0 = rings[k]
        x1, y1, z1, r1 = rings[k + 1]
        out.append(tb(m["dark"], (x0, y0, z0), (x1, y1, z1), r0, 12, r2=r1))
        out.append(ball(m["dark"], (x1, y1, z1), r1, seg=12, rings=8))
    for k in range(3):                                   # finger ridges
        x, y, z, r = rings[k + 1]
        out.append(ball(m["bone"], (x, y + r * 0.85, z + 0.004), 0.008, (1.6, 0.8, 0.8), seg=10, rings=6))
    return out

def a_pistol():
    reset(); m = mats(); p = []
    # a tapering lofted body, a bulb at the rear, three violet rings, the emitter
    p.append(loft(m["shell"], [(-0.06, 0, 0.045, 0.012, 0.012), (-0.045, 0, 0.045, 0.032, 0.036), (0.0, 0, 0.044, 0.034, 0.038),
                               (0.1, 0, 0.042, 0.028, 0.03), (0.18, 0, 0.041, 0.02, 0.021), (0.205, 0, 0.041, 0.016, 0.016)], verts=18))
    p.append(loft(m["bone"], [(-0.03, 0, 0.074, 0.008, 0.004), (0.04, 0, 0.078, 0.012, 0.006), (0.15, 0, 0.06, 0.006, 0.004)], verts=10))
    for i in range(3):
        y = 0.04 + i * 0.045
        r = 0.032 - i * 0.004
        p.append(torus(m["dark"], (0, y, 0.042), r, 0.006, rot=(PI2, 0, 0), seg=18))
        p.append(torus(m["glow"], (0, y + 0.008, 0.042), r * 0.98, 0.003, rot=(PI2, 0, 0), seg=18))
    p.append(tb(m["dark"], (0, 0.2, 0.041), (0, 0.225, 0.041), 0.012, 12))
    p.append(ball(m["green"], (0, 0.226, 0.041), 0.009))
    p.append(ball(m["green"], (0, -0.01, 0.012), 0.018, (0.8, 1.3, 0.8)))         # the cell under the body
    p.append(ball(m["dark"], (0, -0.01, 0.01), 0.021, (0.9, 1.1, 0.6)))
    p.extend(grip(m, (0, -0.012, 0.01), 0.075, -0.45))
    p.append(tb(m["bone"], (0, 0.035, 0.02), (0, 0.035, -0.008), 0.004, 8))         # a trigger "stud"
    p.append(loft(m["shell"], [(0.0, 0, -0.012, 0.006, 0.004), (0.04, 0, -0.012, 0.007, 0.004), (0.06, 0, 0.012, 0.006, 0.004)], verts=8))
    save(p, "A_pistol")

def a_rifle():
    reset(); m = mats(); p = []
    p.append(loft(m["shell"], [(-0.17, 0, 0.04, 0.012, 0.012), (-0.14, 0, 0.042, 0.036, 0.042), (-0.05, 0, 0.045, 0.034, 0.042),
                               (0.12, 0, 0.044, 0.032, 0.038), (0.3, 0, 0.044, 0.028, 0.032), (0.45, 0, 0.045, 0.022, 0.024),
                               (0.6, 0, 0.045, 0.014, 0.015)], verts=20))
    p.append(loft(m["dark"], [(-0.1, 0, 0.083, 0.008, 0.006), (0.0, 0, 0.088, 0.016, 0.01), (0.3, 0, 0.08, 0.014, 0.008),
                              (0.4, 0, 0.068, 0.006, 0.004)], verts=12))                       # top spine
    for k in range(5):
        p.append(bx(m["glow"], (0, 0.02 + k * 0.06, 0.09), (0.004, 0.02, 0.006), 0.001))      # slits on the spine
    for side in (1, -1):
        p.append(loft(m["bone"], [(-0.12, 0.034 * side, 0.045, 0.004, 0.012), (0.0, 0.036 * side, 0.046, 0.005, 0.016),
                                  (0.2, 0.032 * side, 0.045, 0.004, 0.012), (0.3, 0.029 * side, 0.045, 0.002, 0.006)], verts=8))
    for i in range(4):                                                                          # the coil rings
        y = 0.08 + i * 0.07
        r = 0.04 - i * 0.003
        p.append(torus(m["dark"], (0, y, 0.045), r, 0.007, rot=(PI2, 0, 0), seg=20))
        p.append(torus(m["glow"], (0, y + 0.009, 0.045), r * 0.97, 0.0035, rot=(PI2, 0, 0), seg=20))
    p.append(tb(m["dark"], (0, 0.59, 0.045), (0, 0.625, 0.045), 0.016, 12, r2=0.012))
    p.append(ball(m["green"], (0, 0.626, 0.045), 0.012))
    p.append(ball(m["lens"], (0, 0.18, 0.1), 0.012, (1, 2.0, 1)))                              # a sight bulb
    # the green cell in a cradle where a magazine would be
    p.append(tb(m["dark"], (0, 0.09, 0.02), (0, 0.09, -0.04), 0.024, 14))
    p.append(tb(m["green"], (0, 0.09, 0.0), (0, 0.09, -0.035), 0.017, 12))
    p.extend(grip(m, (0, 0.0, 0.01), 0.09, -0.35, w=0.026, d=0.036))
    p.append(loft(m["shell"], [(0.0, 0, -0.014, 0.006, 0.004), (0.045, 0, -0.014, 0.007, 0.004), (0.065, 0, 0.012, 0.006, 0.004)], verts=8))
    # the fore grip: a hooked fin under the barrel
    p.append(loft(m["dark"], [(0.27, 0, 0.0, 0.016, 0.01), (0.3, 0, -0.04, 0.02, 0.016), (0.33, 0, -0.05, 0.016, 0.012), (0.35, 0, -0.03, 0.012, 0.008)], verts=12))
    for k in range(3):
        p.append(ball(m["bone"], (0, 0.3 + k * 0.012, -0.045 + k * 0.005), 0.006, (1.5, 0.6, 0.6), seg=8, rings=6))
    save(p, "A_rifle")

def a_heavy():
    reset(); m = mats(); p = []
    p.append(loft(m["shell"], [(-0.17, 0, 0.05, 0.03, 0.03), (-0.12, 0, 0.05, 0.068, 0.07), (0.1, 0, 0.05, 0.066, 0.066),
                               (0.4, 0, 0.05, 0.056, 0.056), (0.5, 0, 0.05, 0.05, 0.05)], verts=24))
    p.append(loft(m["dark"], [(0.46, 0, 0.05, 0.05, 0.05), (0.52, 0, 0.05, 0.046, 0.046), (0.58, 0, 0.05, 0.03, 0.03), (0.59, 0, 0.05, 0.012, 0.012)], verts=20))
    for k in range(6):                                                                          # muzzle vents
        a = TAU * k / 6
        p.append(bx(m["glow"], (math.cos(a) * 0.044, 0.54, 0.05 + math.sin(a) * 0.044), (0.008, 0.03, 0.008), 0.002))
    for i in range(5):                                                                          # big coils
        y = -0.04 + i * 0.1
        r = 0.07 - i * 0.002
        p.append(torus(m["dark"], (0, y, 0.05), r, 0.01, rot=(PI2, 0, 0), seg=24))
        p.append(torus(m["glow"] if i % 2 == 0 else m["dim"], (0, y + 0.013, 0.05), r * 0.97, 0.005, rot=(PI2, 0, 0), seg=24))
    for side in (1, -1):                                                                        # bone ribs along the sides
        for k in range(3):
            p.append(loft(m["bone"], [(-0.1 + k * 0.17, 0.066 * side, 0.05, 0.006, 0.03), (-0.03 + k * 0.17, 0.068 * side, 0.05, 0.007, 0.034),
                                      (0.04 + k * 0.17, 0.064 * side, 0.05, 0.005, 0.026)], verts=8))
    # the core at the back: a green sphere in a cage of claws
    p.append(ball(m["green"], (0, -0.19, 0.05), 0.05, seg=18, rings=12))
    for k in range(4):
        a = TAU * k / 4 + 0.785
        p.append(tb(m["dark"], (math.cos(a) * 0.05, -0.15, 0.05 + math.sin(a) * 0.05), (math.cos(a) * 0.035, -0.24, 0.05 + math.sin(a) * 0.035), 0.008, 8, r2=0.003))
    p.append(loft(m["dark"], [(-0.05, 0, 0.12, 0.012, 0.006), (0.1, 0, 0.125, 0.025, 0.012), (0.3, 0, 0.115, 0.02, 0.01), (0.38, 0, 0.1, 0.006, 0.004)], verts=12))   # carry spine
    p.append(ball(m["lens"], (0, 0.15, 0.14), 0.016, (1, 2.0, 1)))
    p.extend(grip(m, (0, 0.0, 0.0), 0.095, -0.35, w=0.03, d=0.04))
    p.append(loft(m["shell"], [(0.0, 0, -0.016, 0.007, 0.005), (0.05, 0, -0.016, 0.008, 0.005), (0.07, 0, 0.0, 0.007, 0.005)], verts=8))
    p.append(loft(m["dark"], [(0.28, 0, 0.0, 0.02, 0.012), (0.31, 0, -0.045, 0.024, 0.018), (0.35, 0, -0.06, 0.02, 0.015), (0.37, 0, -0.03, 0.014, 0.01)], verts=12))
    save(p, "A_heavy")

# ---- 2026-11-30: the heavier guns of their soldiers get their own look (Ari: the player must see
# they really fire something unknown). Same alloy, bone and coils as the three above.


# -- the small detail every new model has (Ari 2026-11-30: no more models without fine detail) --
def bolts(m, y, r, z=0.0, n=8, a0=0.0, s=0.0045, mat="bone"):
    """Rivet heads round a ring (the barrel axis is Y)."""
    out = []
    for k in range(n):
        a = a0 + TAU * k / n
        out.append(ball(m[mat], (math.cos(a) * r, y, z + math.sin(a) * r), s, (1, 0.6, 1), seg=8, rings=5))
    return out

def seam(m, y, r, z=0.0, t=0.0022):
    """A thin raised panel line round the hull."""
    return torus(m["dark"], (0, y, z), r, t, rot=(PI2, 0, 0), seg=32, mseg=4)

def stripe(m, y0, y1, r, a, z=0.0, w=0.004, mat="dark"):
    """A long panel line along the hull at angle a."""
    x, zz = math.cos(a) * r, z + math.sin(a) * r
    return beam(m[mat], (x, y0, zz), (x, y1, zz), w, w)

def vent(m, c, l, h, n=6, side=1, glow=True):
    """A side grille: a dark frame, slats across, the violet glow behind them."""
    out = [bx(m["dark"], c, (0.008, l, h), 0.002)]
    if glow:
        out.append(bx(m["dim"], (c[0] + 0.002 * side, c[1], c[2]), (0.007, l * 0.88, h * 0.7), 0.001))
    for k in range(n):
        y = c[1] - l * 0.42 + l * 0.84 * k / max(n - 1, 1)
        out.append(bx(m["shell"], (c[0] + 0.004 * side, y, c[2]), (0.006, l * 0.05, h * 0.82), 0.001))
    return out

def cable(m, pts, r, ribs=3):
    """A ribbed hose through the points."""
    out = []
    for a, b in zip(pts[:-1], pts[1:]):
        a, b = Vector(a), Vector(b)
        out.append(tb(m["dark"], a, b, r, 10))
        out.append(ball(m["dark"], b, r * 1.05, seg=10, rings=6))
        for k in range(ribs):
            t = (k + 0.5) / ribs
            q = a + (b - a) * t
            d = (b - a).normalized() * r * 0.35
            out.append(tb(m["bone"], q - d, q + d, r * 1.3, 10))
    return out

def trigger(m, c=(0, 0.0, 0.0)):
    """A slim trigger and the bone guard round it."""
    x, y, z = c
    return [loft(m["bone"], [(y + 0.012, x, z - 0.006, 0.006, 0.004), (y + 0.02, x, z - 0.03, 0.005, 0.004), (y + 0.012, x, z - 0.045, 0.004, 0.003)], verts=8),
            loft(m["dark"], [(y - 0.01, x, z - 0.05, 0.006, 0.004), (y + 0.035, x, z - 0.058, 0.007, 0.004), (y + 0.06, x, z - 0.03, 0.006, 0.004), (y + 0.062, x, z - 0.004, 0.005, 0.004)], verts=8)]

def coil(m, y, r, z=0.0, glow=True, t=0.008):
    out = [torus(m["dark"], (0, y, z), r, t, rot=(PI2, 0, 0), seg=24)]
    if glow:
        out.append(torus(m["glow"], (0, y + t * 1.3, z), r * 0.97, t * 0.45, rot=(PI2, 0, 0), seg=24))
    return out

def a_minigun():
    """The rotary plasma thrower (Bijec, Ještěřan later in the war): six thin emitter rods round a
    spine, held in a front shroud and two collars, a motor hull with bone ribs behind them, a green
    drum cell on the left fed by a ribbed cable, a carry handle on top, a spade grip and a fore grip."""
    reset(); m = mats(); p = []
    Z = 0.07
    p.append(tb(m["dark"], (0, 0.12, Z), (0, 0.98, Z), 0.018, 14))                        # the spine
    for k in range(6):
        a = TAU * k / 6
        x, z = math.cos(a) * 0.038, Z + math.sin(a) * 0.038
        p.append(tb(m["shell"], (x, 0.16, z), (x, 0.96, z), 0.0105, 10))
        p.append(tb(m["dark"], (x, 0.94, z), (x, 0.985, z), 0.0085, 10))                 # the emitter tips
        p.append(ball(m["glow"], (x, 0.988, z), 0.006, seg=10, rings=6))
        for y in (0.42, 0.7):                                                           # glowing bands on the rods
            p.append(tb(m["dim"], (x, y, z), (x, y + 0.03, z), 0.0115, 10))
    # collars and the front shroud with vents
    for y, r in ((0.2, 0.066), (0.55, 0.062), (0.86, 0.06)):
        p.append(disc(m["dark"], (0, y, Z), r, 0.028, axis='y', verts=28, b=0.004))
        p.append(torus(m["glow"], (0, y + 0.016, Z), r * 0.92, 0.0035, rot=(PI2, 0, 0), seg=28))
    p.append(loft(m["shell"], [(0.8, 0, Z, 0.064, 0.064), (0.84, 0, Z, 0.068, 0.068), (0.93, 0, Z, 0.066, 0.066), (0.95, 0, Z, 0.06, 0.06)], verts=28, cap=False))
    for k in range(8):
        a = TAU * k / 8 + 0.2
        p.append(bx(m["glow"], (math.cos(a) * 0.069, 0.885, Z + math.sin(a) * 0.069), (0.006, 0.05, 0.006), 0.001))
    # the motor hull
    p.append(loft(m["shell"], [(-0.2, 0, Z, 0.03, 0.03), (-0.16, 0, Z, 0.075, 0.08), (0.0, 0, Z, 0.082, 0.088),
                               (0.14, 0, Z, 0.074, 0.078), (0.2, 0, Z, 0.05, 0.05)], verts=26))
    for i in range(4):
        p.extend(coil(m, -0.13 + i * 0.075, 0.084 - i * 0.002, Z, glow=(i % 2 == 0), t=0.009))
    for side in (1, -1):
        for k in range(3):
            y0 = -0.14 + k * 0.1
            p.append(loft(m["bone"], [(y0, 0.083 * side, Z, 0.006, 0.03), (y0 + 0.04, 0.086 * side, Z, 0.007, 0.034), (y0 + 0.08, 0.082 * side, Z, 0.005, 0.026)], verts=8))
    p.append(ball(m["lens"], (0, -0.205, Z), 0.022, (1, 0.5, 1)))                       # the rear eye
    # the drum cell on the left, its glow window and the ribbed cable to the hull
    p.append(tb(m["dark"], (-0.13, 0.02, Z - 0.02), (-0.13, 0.2, Z - 0.02), 0.06, 20))
    p.append(tb(m["green"], (-0.13, 0.045, Z - 0.02), (-0.13, 0.175, Z - 0.02), 0.064, 20))
    for y in (0.04, 0.11, 0.18):
        p.append(torus(m["dark"], (-0.13, y, Z - 0.02), 0.065, 0.006, rot=(PI2, 0, 0), seg=22))
    # the carry handle and the grips
    p.append(loft(m["dark"], [(-0.04, 0, Z + 0.1, 0.01, 0.006), (0.0, 0, Z + 0.16, 0.014, 0.01), (0.2, 0, Z + 0.17, 0.014, 0.01),
                              (0.27, 0, Z + 0.12, 0.01, 0.006)], verts=12))
    for k in range(4):
        p.append(ball(m["bone"], (0, 0.04 + k * 0.045, Z + 0.172), 0.008, (1.4, 0.8, 0.8), seg=8, rings=6))
    p.extend(grip(m, (0, 0.0, 0.01), 0.1, -0.3, w=0.03, d=0.04))
    p.append(loft(m["shell"], [(0.0, 0, -0.016, 0.007, 0.005), (0.05, 0, -0.016, 0.008, 0.005), (0.07, 0, 0.0, 0.007, 0.005)], verts=8))
    p.append(loft(m["dark"], [(0.5, 0, Z - 0.05, 0.02, 0.012), (0.52, 0, Z - 0.11, 0.024, 0.018), (0.56, 0, Z - 0.15, 0.02, 0.015), (0.58, 0, Z - 0.1, 0.014, 0.01)], verts=12))
    for k in range(3):
        p.append(ball(m["bone"], (0, 0.52 + k * 0.014, Z - 0.13 + k * 0.012), 0.007, (1.5, 0.6, 0.6), seg=8, rings=6))
    # fine detail: bolts, seams, vents, the hose from the drum, the drum caps, the emitter rings
    for y, r in ((0.2, 0.06), (0.55, 0.056), (0.86, 0.054)):
        p.extend(bolts(m, y - 0.016, r, Z, 6, 0.26))
    p.extend(bolts(m, 0.955, 0.06, Z, 8, 0.2, 0.004))
    for k in range(6):
        a = TAU * k / 6
        p.append(torus(m["glow"], (math.cos(a) * 0.038, 0.99, Z + math.sin(a) * 0.038), 0.0055, 0.0012, rot=(PI2, 0, 0), seg=12, mseg=4))
    for y in (-0.165, -0.02, 0.12):
        p.append(seam(m, y, 0.083 if y > -0.1 else 0.078, Z))
    for side in (1, -1):
        p.extend(vent(m, (0.081 * side, 0.03, Z + 0.045), 0.12, 0.024, 7, side))
        p.append(stripe(m, -0.15, 0.15, 0.084, PI2 + 0.55 * side, Z))
    p.extend(cable(m, [(-0.13, 0.2, Z + 0.02), (-0.12, 0.25, Z + 0.06), (-0.075, 0.24, Z + 0.085), (-0.04, 0.17, Z + 0.075)], 0.011))
    for y in (0.02, 0.2):
        p.append(disc(m["shell"], (-0.13, y, Z - 0.02), 0.052, 0.012, axis='y', verts=24, b=0.003))
        p.extend([ball(m["bone"], (-0.13 + math.cos(a) * 0.04, y + (0.007 if y > 0.1 else -0.007), Z - 0.02 + math.sin(a) * 0.04), 0.004, seg=8, rings=5) for a in (0.4, 2.0, 3.6, 5.2)])
    for k in range(4):
        a = PI * 0.6 + k * 0.4
        p.append(beam(m["dark"], (-0.13 + math.cos(a) * 0.066, 0.045, Z - 0.02 + math.sin(a) * 0.066), (-0.13 + math.cos(a) * 0.066, 0.175, Z - 0.02 + math.sin(a) * 0.066), 0.006, 0.006))
    p.append(torus(m["dark"], (0, -0.205, Z), 0.026, 0.004, rot=(PI2, 0, 0), seg=20))
    p.extend(trigger(m))
    save(p, "A_minigun")

def a_cannon():
    """The plasma cannon: a short thick barrel flared by three great coils, a bulb chamber with the
    green core seen through slits, a crown of four bone prongs round the emitter lens at the muzzle,
    fins along the sides, a curved brace pad at the back (held at the hip), sight bulb on top."""
    reset(); m = mats(); p = []
    Z = 0.07
    p.append(loft(m["shell"], [(-0.3, 0, Z, 0.05, 0.05), (-0.25, 0, Z, 0.1, 0.105), (-0.1, 0, Z, 0.115, 0.12),
                               (0.06, 0, Z, 0.1, 0.104), (0.14, 0, Z, 0.07, 0.072), (0.62, 0, Z, 0.06, 0.06),
                               (0.7, 0, Z, 0.072, 0.072)], verts=30))
    for k in range(5):                                                                    # slits on the chamber
        a = PI * 0.15 + k * PI * 0.17
        x, z = math.cos(a) * 0.112, Z + math.sin(a) * 0.118
        p.append(bx(m["green"], (x, -0.1, z), (0.012, 0.16, 0.012), 0.003))
    p.append(ball(m["green"], (0, -0.1, Z), 0.09, seg=20, rings=12))
    for i, y in enumerate((0.22, 0.36, 0.5)):
        r = 0.1 - i * 0.008
        p.append(disc(m["dark"], (0, y, Z), r, 0.034, axis='y', verts=30, b=0.008))
        p.append(torus(m["glow"], (0, y + 0.02, Z), r * 0.88, 0.005, rot=(PI2, 0, 0), seg=30))
        p.append(torus(m["dim"], (0, y - 0.02, Z), r * 0.88, 0.004, rot=(PI2, 0, 0), seg=30))
    p.append(disc(m["dark"], (0, 0.71, Z), 0.075, 0.03, axis='y', verts=28, b=0.006))
    p.append(ball(m["lens"], (0, 0.73, Z), 0.045, (1, 0.45, 1), seg=20, rings=10))
    p.append(ball(m["glow"], (0, 0.735, Z), 0.022, (1, 0.5, 1)))
    for k in range(4):                                                                    # the prongs
        a = TAU * k / 4 + PI / 4
        cx, cz = math.cos(a), math.sin(a)
        p.append(loft(m["bone"], [(0.64, cx * 0.07, Z + cz * 0.07, 0.014, 0.014), (0.72, cx * 0.082, Z + cz * 0.082, 0.012, 0.012),
                                  (0.8, cx * 0.07, Z + cz * 0.07, 0.008, 0.008), (0.84, cx * 0.052, Z + cz * 0.052, 0.002, 0.002)], verts=10))
    for side in (1, -1):                                                                  # side fins with a violet line
        p.append(loft(m["dark"], [(-0.2, 0.11 * side, Z, 0.006, 0.02), (-0.05, 0.13 * side, Z, 0.008, 0.05),
                                  (0.12, 0.1 * side, Z, 0.006, 0.03), (0.2, 0.075 * side, Z, 0.003, 0.008)], verts=8))
        p.append(bx(m["glow"], (0.133 * side, -0.05, Z), (0.004, 0.16, 0.004), 0.001))
    p.append(loft(m["dark"], [(-0.42, 0, Z, 0.06, 0.03), (-0.37, 0, Z - 0.005, 0.085, 0.05), (-0.31, 0, Z, 0.07, 0.045)], verts=16))   # brace pad
    p.append(tb(m["bone"], (0, -0.42, Z - 0.03), (0, -0.42, Z + 0.03), 0.02, 10))
    p.append(loft(m["dark"], [(-0.15, 0, Z + 0.12, 0.012, 0.006), (0.0, 0, Z + 0.15, 0.022, 0.012), (0.2, 0, Z + 0.135, 0.018, 0.01), (0.28, 0, Z + 0.1, 0.006, 0.004)], verts=12))
    p.append(ball(m["lens"], (0, 0.1, Z + 0.165), 0.017, (1, 2.0, 1)))
    p.extend(grip(m, (0, 0.0, 0.0), 0.1, -0.3, w=0.03, d=0.042))
    p.append(loft(m["shell"], [(0.0, 0, -0.016, 0.007, 0.005), (0.05, 0, -0.016, 0.008, 0.005), (0.07, 0, 0.0, 0.007, 0.005)], verts=8))
    p.append(loft(m["dark"], [(0.3, 0, Z - 0.06, 0.022, 0.014), (0.33, 0, Z - 0.12, 0.026, 0.02), (0.37, 0, Z - 0.15, 0.022, 0.016), (0.39, 0, Z - 0.1, 0.015, 0.01)], verts=12))
    # fine detail: seams and panel lines on the chamber, bolts on the coils, a cell port, cooling
    # fins behind the lens, a hose to the brace, rail bolts on top
    for y in (-0.22, 0.02, 0.12):
        p.append(seam(m, y, 0.104 if y < 0.1 else 0.088, Z))
    for a in (0.0, PI, PI * 1.25, PI * 1.75):
        p.append(stripe(m, -0.2, 0.05, 0.116, a, Z))
    for i, y in enumerate((0.22, 0.36, 0.5)):
        p.extend(bolts(m, y, 0.1 - i * 0.008 - 0.004, Z, 8, 0.2, 0.0045))
    for side in (1, -1):
        p.extend(vent(m, (0.068 * side, 0.4, Z), 0.18, 0.03, 8, side))
    p.append(bx(m["dark"], (-0.105, -0.12, Z - 0.03), (0.02, 0.09, 0.05), 0.006))
    p.append(bx(m["green"], (-0.114, -0.12, Z - 0.03), (0.006, 0.07, 0.034), 0.002))
    for y in (-0.16, -0.08):
        p.append(ball(m["bone"], (-0.116, y, Z - 0.03), 0.005, seg=8, rings=5))
    for k in range(10):
        a = TAU * k / 10
        p.append(beam(m["dark"], (math.cos(a) * 0.062, 0.66, Z + math.sin(a) * 0.062), (math.cos(a) * 0.08, 0.69, Z + math.sin(a) * 0.08), 0.004, 0.012))
    p.append(torus(m["glow"], (0, 0.722, Z), 0.05, 0.003, rot=(PI2, 0, 0), seg=28))
    p.extend(cable(m, [(0.06, -0.3, Z - 0.06), (0.075, -0.2, Z - 0.1), (0.07, -0.05, Z - 0.1), (0.05, 0.05, Z - 0.07)], 0.01))
    for k in range(5):
        p.append(ball(m["bone"], (0, -0.1 + k * 0.08, Z + 0.152 - abs(k - 2) * 0.006), 0.005, (1.2, 0.8, 0.8), seg=8, rings=5))
    p.extend(trigger(m))
    save(p, "A_cannon")

def a_rocket():
    """The seed launcher: a long tube for the shoulder, its mouth a flared bell of bone fins with a
    green-tipped pod showing in it, a petal exhaust behind, a lens sight on the left, two grips."""
    reset(); m = mats(); p = []
    Z = 0.075
    p.append(loft(m["shell"], [(-0.5, 0, Z, 0.058, 0.058), (-0.45, 0, Z, 0.062, 0.062), (0.0, 0, Z, 0.064, 0.066),
                               (0.4, 0, Z, 0.062, 0.062), (0.5, 0, Z, 0.066, 0.066)], verts=28, cap=False))
    p.append(loft(m["dark"], [(-0.5, 0, Z, 0.052, 0.052), (0.5, 0, Z, 0.056, 0.056)], verts=28, cap=False))   # the bore
    for i in range(5):
        p.extend(coil(m, -0.36 + i * 0.17, 0.067, Z, glow=(i % 2 == 1), t=0.007))
    p.append(loft(m["bone"], [(0.48, 0, Z, 0.066, 0.066), (0.56, 0, Z, 0.074, 0.074), (0.62, 0, Z, 0.085, 0.085)], verts=28, cap=False))
    for k in range(3):                                                                    # bone fins on the bell
        a = TAU * k / 3 + PI / 2
        p.append(loft(m["bone"], [(0.44, math.cos(a) * 0.07, Z + math.sin(a) * 0.07, 0.004, 0.004),
                                  (0.56, math.cos(a) * 0.09, Z + math.sin(a) * 0.09, 0.006, 0.006),
                                  (0.63, math.cos(a) * 0.1, Z + math.sin(a) * 0.1, 0.003, 0.003)], verts=8))
    p.append(loft(m["dark"], [(0.38, 0, Z, 0.04, 0.04), (0.5, 0, Z, 0.044, 0.044), (0.56, 0, Z, 0.03, 0.03)], verts=18))       # the pod in the mouth
    p.append(ball(m["green"], (0, 0.565, Z), 0.03, (1, 1.4, 1)))
    for k in range(6):                                                                    # the exhaust petals
        a = TAU * k / 6
        p.append(loft(m["dark"], [(-0.5, math.cos(a) * 0.05, Z + math.sin(a) * 0.05, 0.016, 0.006),
                                  (-0.56, math.cos(a) * 0.066, Z + math.sin(a) * 0.066, 0.014, 0.005),
                                  (-0.6, math.cos(a) * 0.072, Z + math.sin(a) * 0.072, 0.008, 0.003)], verts=8))
    p.append(ball(m["dim"], (0, -0.5, Z), 0.04, (1, 0.25, 1)))
    # the sight on the left: an arm and a glass bulb
    p.append(tb(m["dark"], (-0.06, 0.12, Z + 0.02), (-0.1, 0.12, Z + 0.07), 0.008, 8))
    p.append(ball(m["lens"], (-0.105, 0.12, Z + 0.08), 0.022, (1, 1.8, 1)))
    p.append(torus(m["dark"], (-0.105, 0.12, Z + 0.08), 0.023, 0.004, rot=(PI2, 0, 0), seg=16))
    p.append(loft(m["shell"], [(-0.2, 0, Z - 0.06, 0.03, 0.01), (0.0, 0, Z - 0.068, 0.036, 0.016), (0.25, 0, Z - 0.06, 0.03, 0.01)], verts=12))
    p.extend(grip(m, (0, 0.0, 0.0), 0.1, -0.3, w=0.028, d=0.038))
    p.append(loft(m["shell"], [(0.0, 0, -0.016, 0.007, 0.005), (0.05, 0, -0.016, 0.008, 0.005), (0.07, 0, 0.0, 0.007, 0.005)], verts=8))
    p.append(loft(m["dark"], [(0.26, 0, Z - 0.06, 0.02, 0.012), (0.28, 0, Z - 0.12, 0.024, 0.018), (0.31, 0, Z - 0.15, 0.02, 0.015), (0.33, 0, Z - 0.1, 0.014, 0.01)], verts=12))
    # fine detail: armour bands with bolts, the loading hatch with its latch, seed windows by the
    # mouth, long panel lines, strap lugs, the sight's frame and range scale
    for y in (-0.44, -0.12, 0.2, 0.44):
        p.append(disc(m["dark"], (0, y, Z), 0.068, 0.022, axis='y', verts=28, b=0.003))
        p.extend(bolts(m, y, 0.069, Z, 8, 0.2))
    for a in (PI2 * 0.35, PI2 * 1.65, PI * 1.5 + 0.5, PI * 1.5 - 0.5):
        p.append(stripe(m, -0.42, 0.42, 0.065, a, Z))
    p.append(bx(m["dark"], (0.064, -0.28, Z + 0.01), (0.012, 0.14, 0.06), 0.004))        # the hatch
    p.append(bx(m["shell"], (0.07, -0.28, Z + 0.01), (0.006, 0.12, 0.048), 0.003))
    p.append(tb(m["bone"], (0.075, -0.33, Z + 0.035), (0.075, -0.23, Z + 0.035), 0.004, 8))
    p.append(bx(m["glow"], (0.074, -0.26, Z - 0.01), (0.003, 0.03, 0.006), 0.001))
    for k in range(3):                                                                    # seed windows
        y = 0.3 + k * 0.05
        for side in (1, -1):
            p.append(bx(m["dark"], (0.062 * side, y, Z), (0.01, 0.034, 0.024), 0.004))
            p.append(bx(m["green"], (0.066 * side, y, Z), (0.004, 0.024, 0.016), 0.002))
    for y in (-0.35, 0.35):                                                               # strap lugs
        p.append(torus(m["bone"], (0.072, y, Z + 0.035), 0.012, 0.0035, rot=(0, PI2, 0), seg=12, mseg=4))
    p.append(bx(m["dark"], (-0.08, 0.12, Z + 0.06), (0.03, 0.05, 0.008), 0.003))         # the sight's frame and scale
    for k in range(5):
        p.append(bx(m["dim"], (-0.105, 0.105 + k * 0.008, Z + 0.105), (0.002, 0.002, 0.008 - (k % 2) * 0.003), 0.0005))
    p.append(tb(m["dark"], (-0.08, 0.1, Z + 0.065), (-0.105, 0.1, Z + 0.1), 0.004, 8))
    p.append(torus(m["glow"], (0, 0.62, Z), 0.083, 0.0025, rot=(PI2, 0, 0), seg=30))
    p.append(torus(m["dark"], (0, -0.5, Z), 0.058, 0.004, rot=(PI2, 0, 0), seg=28))
    p.extend(trigger(m))
    save(p, "A_rocket")

def a_mg():
    """The plasma machine gun: the rifle's body grown long, a ribbed heat-sink shroud on the barrel,
    a long green cell under the body, a carry spine, a folded pair of bone legs under the shroud."""
    reset(); m = mats(); p = []
    Z = 0.05
    p.append(loft(m["shell"], [(-0.22, 0, Z, 0.014, 0.014), (-0.18, 0, Z, 0.04, 0.048), (0.0, 0, Z, 0.045, 0.052),
                               (0.25, 0, Z, 0.04, 0.046), (0.32, 0, Z, 0.03, 0.032)], verts=22))
    p.append(tb(m["dark"], (0, 0.3, Z), (0, 0.92, Z), 0.017, 14))
    for i in range(10):                                                                   # the heat sink
        y = 0.34 + i * 0.045
        p.append(disc(m["shell"] if i % 3 else m["dark"], (0, y, Z), 0.034, 0.014, axis='y', verts=20, b=0.003))
        if i % 3 == 0:
            p.append(torus(m["glow"], (0, y + 0.009, Z), 0.031, 0.0028, rot=(PI2, 0, 0), seg=20))
    p.append(tb(m["dark"], (0, 0.88, Z), (0, 0.94, Z), 0.022, 14, r2=0.016))
    p.append(ball(m["green"], (0, 0.945, Z), 0.013))
    p.append(loft(m["dark"], [(-0.14, 0, Z + 0.045, 0.008, 0.006), (0.0, 0, Z + 0.06, 0.016, 0.01), (0.28, 0, Z + 0.055, 0.014, 0.008), (0.36, 0, Z + 0.04, 0.006, 0.004)], verts=12))
    for k in range(6):
        p.append(bx(m["glow"], (0, -0.08 + k * 0.07, Z + 0.066), (0.004, 0.022, 0.006), 0.001))
    for side in (1, -1):
        p.append(loft(m["bone"], [(-0.15, 0.042 * side, Z, 0.004, 0.014), (0.05, 0.046 * side, Z, 0.005, 0.018), (0.25, 0.04 * side, Z, 0.004, 0.012)], verts=8))
    for i in range(3):
        p.extend(coil(m, 0.05 + i * 0.08, 0.05, Z, glow=True, t=0.007))
    p.append(loft(m["dark"], [(0.03, 0, Z - 0.03, 0.026, 0.02), (0.06, 0, Z - 0.08, 0.03, 0.024), (0.2, 0, Z - 0.085, 0.03, 0.024), (0.23, 0, Z - 0.035, 0.026, 0.02)], verts=14))
    p.append(loft(m["green"], [(0.07, 0, Z - 0.06, 0.026, 0.02), (0.19, 0, Z - 0.062, 0.026, 0.02)], verts=14))
    for side in (1, -1):                                                                  # the folded legs
        p.append(tb(m["bone"], (0.015 * side, 0.6, Z - 0.025), (0.02 * side, 0.85, Z - 0.03), 0.007, 8, r2=0.005))
        p.append(ball(m["dark"], (0.015 * side, 0.6, Z - 0.025), 0.011))
    p.append(ball(m["lens"], (0, 0.1, Z + 0.075), 0.013, (1, 2.0, 1)))
    p.extend(grip(m, (0, 0.0, 0.01), 0.09, -0.35, w=0.026, d=0.036))
    p.append(loft(m["shell"], [(0.0, 0, -0.014, 0.006, 0.004), (0.045, 0, -0.014, 0.007, 0.004), (0.065, 0, 0.012, 0.006, 0.004)], verts=8))
    # fine detail: seams and bolts on the body, side vents, a muzzle brake with slits, the cell frame
    for y in (-0.16, 0.08):
        p.append(seam(m, y, 0.049, Z))
    for side in (1, -1):
        p.extend(vent(m, (0.045 * side, -0.07, Z + 0.012), 0.1, 0.02, 6, side))
        for y in (0.15, 0.22):
            p.append(ball(m["bone"], (0.047 * side, y, Z + 0.02), 0.0045, seg=8, rings=5))
    p.append(tb(m["shell"], (0, 0.92, Z), (0, 0.99, Z), 0.021, 16))
    for k in range(3):
        for side in (1, -1):
            p.append(bx(m["glow"], (0.021 * side, 0.94 + k * 0.018, Z), (0.004, 0.008, 0.014), 0.001))
    p.append(ball(m["green"], (0, 0.993, Z), 0.011))
    for y in (0.065, 0.185):
        p.append(bx(m["dark"], (0, y, Z - 0.088), (0.034, 0.008, 0.008), 0.002))
    p.extend(bolts(m, 0.33, 0.034, Z, 6, 0.2, 0.004))
    p.extend(trigger(m, (0, 0.0, 0.01)))
    save(p, "A_mg")

NEW = ("a_minigun", "a_cannon", "a_rocket", "a_mg")

if __name__ == "__main__":
    only = [a for a in sys.argv[1:] if a.startswith("--only=")]
    want = only[0][7:].split(",") if only else ["a_pistol", "a_rifle", "a_heavy", "a_minigun", "a_cannon", "a_rocket", "a_mg"]
    for n in want:
        globals()[n]()
    print("built alien arms")
    if "--gallery" in sys.argv:
        out = sys.argv[sys.argv.index("--gallery") + 1]
        gun_gallery(out, [os.path.join(OUTDIR, n + ".glb") for n in want], cols=2, dx=1.6)
