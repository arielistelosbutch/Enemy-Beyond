"""Enemy Beyond (2026-12-09, Ari: "stopy po civilistech" - jen vzhled): what the people left behind
when they ran from the aliens. Own designs, Czechoslovakia 1990, the style of village.py / street.py.
  v_trace_bag      a spilled shopping: a torn paper bag, a string bag (sitovka) with oranges, a loaf,
                   rolls, milk bottles (one broken, a milk puddle), apples, a tin, an egg box with broken eggs
  v_trace_bike     an old town bicycle lying on its side (front wheel turned, mudguards, rack, dynamo lamp)
  v_trace_pane     what is left of a shop window pane: jagged shards along the frame, cracks (1 x 1 m,
                   the game stretches it to the pane), material ends in "Glass" = see-through
  v_trace_shards   broken glass on the pavement below the window (spreads to +Y from the wall)
  v_car_<c>_open   the old hatchback (village.py car) left with the driver's door wide open, the lights on,
                   the dome light on; you see the seats, the dashboard, the wheel through the door
Front = +Y (Godot -Z), origin on the ground. No collision on the small things (you walk over them);
the car keeps the car's box plus a box for the open door.
Run: python3 tools/blender/civ_traces.py <outdir> [--only bag,bike,pane,shards,car] [--gallery out.png]
After: python3 tools/blender/zfight_glb.py --fix <the glbs>"""
import sys, os, math, random
sys.path.insert(0, os.path.dirname(__file__))
from kit import *
import bmesh
from mathutils import Vector, Matrix, noise as nz

ARGS = [a for a in sys.argv[1:] if not a.startswith("--") and not a.endswith(".png") and "," not in a]
OUTDIR = ARGS[0] if ARGS else "."
ONLY = sys.argv[sys.argv.index("--only") + 1].split(",") if "--only" in sys.argv else []

def want(k):
    return not ONLY or k in ONLY

def save(name, vis, col, fname):
    o = join(vis, name)
    export_glb(os.path.join(OUTDIR, "v_%s.glb" % fname), [o] + col)
    return os.path.join(OUTDIR, "v_%s.glb" % fname)

def xform(objs, mtx):
    """Bake a matrix into the meshes (for groups: the turned front wheel, the bike laid down)."""
    for o in objs:
        for v in o.data.vertices:
            v.co = mtx @ v.co
        o.data.update()

def poly3(m, pts, t=0.0):
    """A flat polygon through 3D points (optionally given a thickness along its normal)."""
    me = bpy.data.meshes.new("p3")
    o = bpy.data.objects.new("p3", me)
    bpy.context.scene.collection.objects.link(o)
    bm = bmesh.new()
    vs = [bm.verts.new(p) for p in pts]
    f = bm.faces.new(vs)
    if t > 0:
        bm.normal_update()
        n = f.normal.copy()
        ex = bmesh.ops.extrude_face_region(bm, geom=[f])
        for v in [g for g in ex["geom"] if isinstance(g, bmesh.types.BMVert)]:
            v.co -= n * t
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(me); bm.free()
    o.data.materials.append(m)
    return o

def arc_band(m, c, R, w, t, a0, a1, axis='x', seg=14):
    """A curved strip (mudguards, chain guard): an arc of radius R round centre c in the plane normal to axis."""
    me = bpy.data.meshes.new("arc")
    o = bpy.data.objects.new("arc", me)
    bpy.context.scene.collection.objects.link(o)
    bm = bmesh.new()
    rows = []
    for i in range(seg + 1):
        a = a0 + (a1 - a0) * i / seg
        ca, sa = math.cos(a), math.sin(a)
        row = []
        for (rr, ww) in ((R, -w / 2), (R, w / 2), (R + t, w / 2), (R + t, -w / 2)):
            if axis == 'x':
                row.append(bm.verts.new((c[0] + ww, c[1] + ca * rr, c[2] + sa * rr)))
            else:
                row.append(bm.verts.new((c[0] + ca * rr, c[1] + ww, c[2] + sa * rr)))
        rows.append(row)
    for k in range(seg):
        for i in range(4):
            j = (i + 1) % 4
            bm.faces.new([rows[k][i], rows[k][j], rows[k + 1][j], rows[k + 1][i]])
    bm.faces.new(rows[0][::-1]); bm.faces.new(rows[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(me); bm.free()
    o.data.materials.append(m)
    return smooth(o)

def crumple(o, amt, seed, freq=6.0):
    off = Vector((seed * 3.1, seed * 1.7, seed * 2.3))
    for v in o.data.vertices:
        d = nz.noise_vector(v.co * freq + off)
        v.co += Vector(d) * amt
    o.data.update()
    return o

# ---------------------------------------------------------------- the spilled shopping
def bag():
    reset(); vis = []; rnd = random.Random(7)
    kraft = mat2("VPaperBag", (0.55, 0.42, 0.26), 0.95)
    kraft2 = mat2("VPaperBagDark", (0.42, 0.31, 0.19), 0.95)
    net = mat2("VStringBag", (0.62, 0.16, 0.08), 0.85)
    orange = mat2("VOrange", (0.85, 0.42, 0.06), 0.55)
    peel = mat2("VOrangeDark", (0.55, 0.25, 0.04), 0.7)
    crust = mat2("VBreadCrust", (0.45, 0.25, 0.1), 0.85)
    crust2 = mat2("VBreadDark", (0.28, 0.15, 0.06), 0.9)
    roll = mat2("VRollCrust", (0.68, 0.45, 0.2), 0.8)
    milk = mat2("VMilk", (0.86, 0.87, 0.85), 0.3)
    bglass = mat2("VBottleGlass", (0.75, 0.82, 0.82), 0.05, 0.2)
    foil = mat2("VFoilGreen", (0.15, 0.45, 0.22), 0.25, 0.9)
    apple_r = mat2("VAppleRed", (0.6, 0.08, 0.06), 0.45)
    apple_g = mat2("VAppleGreen", (0.45, 0.6, 0.15), 0.5)
    stem = mat2("VStem", (0.2, 0.13, 0.06), 0.9)
    tin = mat2("VTinMetal", (0.62, 0.62, 0.6), 0.3, 0.9)
    label = mat2("VTinLabel", (0.7, 0.12, 0.1), 0.6)
    label2 = mat2("VTinLabelLight", (0.85, 0.8, 0.6), 0.7)
    egg_box = mat2("VEggCarton", (0.62, 0.6, 0.55), 0.95)
    shell = mat2("VEggShell", (0.86, 0.78, 0.66), 0.6)
    white = mat2("VEggWhite", (0.95, 0.95, 0.9), 0.1)
    yolk = mat2("VEggYolk", (0.95, 0.6, 0.05), 0.2)
    butter = mat2("VButterPaper", (0.9, 0.85, 0.55), 0.8)
    butter2 = mat2("VButterBlue", (0.15, 0.25, 0.55), 0.7)
    # the paper bag on its side, mouth to +Y, crumpled, torn at the mouth
    rings = []
    for k in range(9):
        y = -0.18 + k * 0.045
        w = 0.26 + (0.02 if k > 6 else 0.0)
        rings.append((y, 0.0, 0.12, w, 0.17 if k < 8 else 0.19))
    b = box_loft(kraft, rings, cap=False)
    me = b.data
    bm = bmesh.new(); bm.from_mesh(me)
    # close the bottom only (the mouth stays open), give the paper a thickness
    ends = [v for v in bm.verts if abs(v.co.y + 0.18) < 1e-4]
    if len(ends) == 4:
        bm.faces.new(sorted(ends, key=lambda v: math.atan2(v.co.z - 0.12, v.co.x)))
    bm.to_mesh(me); bm.free()
    md = b.modifiers.new("S", 'SOLIDIFY'); md.thickness = 0.004
    sel(b); bpy.ops.object.modifier_apply(modifier="S")
    md = b.modifiers.new("Sub", 'SUBSURF'); md.levels = 2
    sel(b); bpy.ops.object.modifier_apply(modifier="Sub")
    crumple(b, 0.018, 3, 9.0)
    # torn lip: pull some mouth verts down/out unevenly
    for v in b.data.vertices:
        if v.co.y > 0.15:
            v.co.z -= rnd.uniform(0.0, 0.03)
            v.co.y += rnd.uniform(-0.02, 0.01)
    smooth(b)
    for v in b.data.vertices:
        x, y, z = v.co
        v.co = Vector((x * 0.98, y, z))
    b.rotation_euler = (0, 0.18, 0.5)
    b.location = (-0.25, -0.15, 0.0)
    apply_xf(b)
    vis.append(b)
    # the fold lines and the printed band on the bag
    vis.append(bx(kraft2, (-0.25, -0.15, 0.24), (0.005, 0.005, 0.005), 0.0))
    # spilled from the mouth: a loaf with scored top
    lo = ball(crust, (0.05, 0.15, 0.075), 0.1, scale=(1.0, 1.45, 0.72), seg=24, rings=14)
    crumple(lo, 0.006, 11, 10.0)
    vis.append(lo)
    for k in range(4):
        y = 0.15 - 0.09 + k * 0.06
        g = bx(crust2, (0.05, y, 0.142), (0.15, 0.012, 0.01), 0.004, rot=(0, 0, 0.5))
        vis.append(g)
    # three rolls (rohliky): bent tapered tubes with the twist lines
    for i, (x, y, a) in enumerate(((0.32, 0.05, 0.3), (0.42, -0.08, -0.7), (0.24, 0.32, 1.4))):
        pts = [Vector((-0.1, 0.0, 0.0)), Vector((-0.035, 0.02, 0.0)), Vector((0.035, 0.02, 0.0)), Vector((0.1, 0.0, 0.0))]
        rr = [0.012, 0.03, 0.03, 0.012]
        parts = []
        for k in range(3):
            parts.append(tb(roll, pts[k], pts[k + 1], rr[k], 12, r2=rr[k + 1]))
        for k in range(1, 4):
            parts.append(torus(crust, ((pts[1] + pts[2]) / 2 + Vector(((k - 2) * 0.045, 0, 0))), 0.031, 0.004, rot=(0, PI2, 0), seg=14, mseg=4))
        r = join(parts, "roll")
        r.rotation_euler = (0, 0, a); r.location = (x, y, 0.028)
        apply_xf(r)
        vis.append(r)
    # milk bottles (1 l, foil caps): one whole lying, one broken with a puddle
    prof = [(0.0, 0.0), (0.038, 0.0), (0.042, 0.01), (0.042, 0.15), (0.036, 0.19), (0.019, 0.235), (0.018, 0.26),
            (0.021, 0.265), (0.021, 0.272), (0.0, 0.272)]
    mb = lathe(milk, [(r * 0.96, z) for r, z in prof[:-3]] + [(0.0, 0.25)], verts=20)
    gl = lathe(bglass, prof, verts=20)
    cap = disc(foil, (0, 0, 0.27), 0.022, 0.01, verts=16)
    bot = join([mb, gl, cap], "bottle")
    bot.rotation_euler = (PI2, 0, 2.2); bot.location = (0.55, 0.32, 0.043)
    apply_xf(bot); vis.append(bot)
    # the broken one: the bottom third, jagged rim, shards and the milk
    prof2 = [(0.0, 0.0), (0.038, 0.0), (0.042, 0.01), (0.042, 0.07)]
    br = lathe(bglass, prof2, verts=20, sm=False)
    for v in br.data.vertices:
        if v.co.z > 0.06:
            v.co.z += rnd.uniform(-0.03, 0.03)
    br.location = (0.78, -0.18, 0.0); br.rotation_euler = (0.15, 0.1, 0.0)
    apply_xf(br); vis.append(br)
    # the puddle: a flat blob, ragged edge from noise
    pts = []
    for i in range(28):
        a = TAU * i / 28
        r = 0.17 * (0.75 + 0.35 * nz.noise(Vector((math.cos(a) * 1.7, math.sin(a) * 1.7, 4.0))))
        pts.append((0.82 + math.cos(a) * r * 1.3, -0.1 + math.sin(a) * r, 0.004))
    pu = poly3(milk, pts); vis.append(pu)
    for k in range(10):
        a = rnd.uniform(0, TAU); d = rnd.uniform(0.05, 0.4)
        c = Vector((0.78 + math.cos(a) * d, -0.18 + math.sin(a) * d, 0.006))
        s = rnd.uniform(0.012, 0.035)
        tri = [c + Vector((math.cos(a + q) * s * rnd.uniform(0.6, 1.3), math.sin(a + q) * s * rnd.uniform(0.6, 1.3), 0)) for q in (0.0, 2.1, 4.0)]
        vis.append(poly3(bglass, tri, 0.003))
    # apples and oranges rolled away (an orange left the string bag)
    for (x, y, m_, r) in ((0.62, 0.62, apple_r, 0.038), (0.95, 0.28, apple_g, 0.036), (-0.55, 0.55, apple_r, 0.037),
                          (0.18, 0.62, orange, 0.042), (1.05, -0.45, apple_r, 0.036)):
        a = ball(m_, (x, y, r * 0.92), r, scale=(1, 1, 0.9), seg=18, rings=12)
        for v in a.data.vertices:          # the dimple at the stem
            dz = v.co.z - (r * 0.92 + r * 0.9)
            if dz > -0.012:
                v.co.z -= 0.006
        vis.append(a)
        if m_ is not orange:
            vis.append(tb(stem, (x, y, r * 1.6), (x + 0.004, y, r * 1.6 + 0.018), 0.0025, 5))
        else:
            vis.append(disc(peel, (x, y, r * 1.78), 0.007, 0.004, verts=8))
    # the string bag: an open-mesh sack lying flat, oranges inside, two loop handles
    sb = ball(net, (-0.6, -0.15, 0.08), 0.15, scale=(1.0, 1.5, 0.55), seg=16, rings=10)
    crumple(sb, 0.012, 21, 5.0)
    md = sb.modifiers.new("W", 'WIREFRAME'); md.thickness = 0.004; md.use_replace = True
    sel(sb); bpy.ops.object.modifier_apply(modifier="W")
    vis.append(sb)
    for (dx, dy) in ((-0.05, -0.2), (0.06, -0.12), (-0.03, -0.05), (0.04, 0.0), (-0.07, -0.29)):
        vis.append(ball(orange, (-0.6 + dx, -0.15 + dy * 0.9 + 0.03, 0.045), 0.042, seg=16, rings=10))
        vis.append(disc(peel, (-0.6 + dx, -0.15 + dy * 0.9 + 0.03, 0.086), 0.006, 0.003, verts=6))
    for s in (-1, 1):
        h = torus(net, (-0.6 + s * 0.035, 0.12, 0.012), 0.08, 0.005, rot=(0, 0, 0), seg=18, mseg=5)
        for v in h.data.vertices:
            v.co.z *= 0.2; v.co.z += 0.008
        vis.append(h)
    # a tin (no brand, a red label with a light band), dented
    t = disc(label, (0, 0, 0.0), 0.037, 0.1, 'z', verts=20)
    t2 = disc(label2, (0, 0, 0.0), 0.0372, 0.035, 'z', verts=20)
    r1 = torus(tin, (0, 0, 0.05), 0.037, 0.004, seg=20, mseg=4)
    r2 = torus(tin, (0, 0, -0.05), 0.037, 0.004, seg=20, mseg=4)
    lid = disc(tin, (0, 0, 0.051), 0.034, 0.003, verts=20)
    can = join([t, t2, r1, r2, lid], "tin")
    for v in can.data.vertices:
        if v.co.x > 0.025 and v.co.z > 0.0:
            v.co.x -= 0.008
    can.rotation_euler = (PI2, 0, 0.6); can.location = (-0.1, 0.55, 0.037)
    apply_xf(can); vis.append(can)
    # the egg box, lid open, two eggs broken on the ground
    eb = bx(egg_box, (0, 0, 0.025), (0.3, 0.11, 0.05), 0.008)
    lid = bx(egg_box, (0, 0.105, 0.006), (0.3, 0.11, 0.012), 0.004, rot=(0.25, 0, 0))
    cups = []
    for i in range(5):
        for j in range(2):
            cups.append(disc(egg_box, (-0.12 + i * 0.06, -0.025 + j * 0.05, 0.054), 0.022, 0.012, verts=10, r2=0.016))
    eggs = []
    for (i, j) in ((0, 0), (2, 1), (3, 0), (4, 1)):
        eggs.append(ball(shell, (-0.12 + i * 0.06, -0.025 + j * 0.05, 0.078), 0.022, scale=(1, 1, 1.25), seg=12, rings=8))
    box_ = join([eb, lid] + cups + eggs, "eggbox")
    box_.rotation_euler = (0, 0, -0.35); box_.location = (0.45, -0.52, 0.0)
    apply_xf(box_); vis.append(box_)
    for (x, y, s) in ((0.76, -0.62, 1.0), (0.2, -0.72, 0.8)):
        pts = []
        for i in range(18):
            a = TAU * i / 18
            r = 0.07 * s * (0.7 + 0.45 * nz.noise(Vector((math.cos(a) * 2 + x * 10, math.sin(a) * 2, 1.0))))
            pts.append((x + math.cos(a) * r, y + math.sin(a) * r * 0.8, 0.003))
        vis.append(poly3(white, pts))
        yk = ball(yolk, (x + 0.01, y, 0.006), 0.022 * s, scale=(1, 1, 0.35), seg=12, rings=6)
        vis.append(yk)
        for k in range(3):
            sh = ball(shell, (x - 0.07 + k * 0.05, y + 0.05 * (k - 1), 0.012), 0.02, scale=(1, 1, 1.2), seg=10, rings=6)
            for v in sh.data.vertices:          # half shells: the top is gone
                if v.co.z > 0.016:
                    v.co.z = 0.016
            vis.append(sh)
    # a block of butter in its paper
    bu = bx(butter, (-0.35, 0.3, 0.022), (0.12, 0.065, 0.044), 0.006, rot=(0, 0, 0.9))
    bb = bx(butter2, (-0.35, 0.3, 0.045), (0.07, 0.035, 0.002), 0.0005, rot=(0, 0, 0.9))
    vis += [bu, bb]
    return save("Nakup", vis, [], "trace_bag")

# ---------------------------------------------------------------- the bicycle on its side
def bike():
    reset(); vis = []; rnd = random.Random(3)
    paint = mat2("VBikePaint", (0.12, 0.28, 0.42), 0.35, 0.4)
    chrome = mat2("VChrome", (0.6, 0.62, 0.64), 0.2, 1.0)
    dmetal = mat2("VMetalDark", (0.12, 0.12, 0.13), 0.5, 0.6)
    tyre = mat2("VTyre", (0.04, 0.04, 0.04), 0.9)
    rubber = mat2("VGrip", (0.09, 0.08, 0.07), 0.9)
    saddle_m = mat2("VSaddle", (0.2, 0.12, 0.07), 0.6)
    white = mat2("VWhite", (0.85, 0.85, 0.8), 0.8)
    refl = mat2("VReflectorRed", (0.7, 0.05, 0.04), 0.3)
    refl_y = mat2("VReflectorAmber", (0.9, 0.55, 0.05), 0.3)
    lampg = mat2("VLampGlass", (0.85, 0.85, 0.75), 0.1)
    R = 0.33
    rear = Vector((0, -0.52, R)); front = Vector((0, 0.53, R))
    bb = Vector((0, -0.07, 0.28))
    seat_top = Vector((0, -0.25, 0.8)); head_top = Vector((0, 0.39, 0.84)); head_bot = Vector((0, 0.43, 0.68))

    def wheel(c, objs):
        objs.append(torus(tyre, c, R - 0.018, 0.02, rot=(0, PI2, 0), seg=40, mseg=8))
        objs.append(torus(chrome, c, R - 0.045, 0.008, rot=(0, PI2, 0), seg=40, mseg=5))
        objs.append(disc(dmetal, c, 0.022, 0.1, 'x', verts=12))
        for k in range(28):
            a = TAU * k / 28
            side = 0.035 if k % 2 else -0.035
            hub = c + Vector((side, 0, 0))
            rim = c + Vector((0, math.cos(a + 0.12 * (1 if k % 2 else -1)) * (R - 0.05), math.sin(a + 0.12 * (1 if k % 2 else -1)) * (R - 0.05)))
            objs.append(tb(chrome, hub, rim, 0.0016, 4, sm=False))
        # the valve
        objs.append(tb(dmetal, c + Vector((0, 0, R - 0.06)), c + Vector((0, 0, R - 0.03)), 0.004, 6))
    back = []; fr = []
    wheel(rear, back)
    wheel(front, fr)
    # frame tubes
    tube = lambda a, b, r=0.016: tb(paint, a, b, r, 12)
    back += [tube(seat_top, bb, 0.017), tube(seat_top + Vector((0, 0.02, 0)), head_top), tube(bb, head_bot, 0.019),
             tube(head_bot, head_top, 0.021)]
    for s in (-1, 1):
        back.append(tube(bb + Vector((s * 0.02, 0, 0)), rear + Vector((s * 0.06, 0, 0)), 0.011))
        back.append(tube(seat_top + Vector((s * 0.015, 0, -0.03)), rear + Vector((s * 0.06, 0, 0)), 0.01))
    back.append(disc(paint, bb, 0.026, 0.09, 'x', verts=14))
    # head badge, lugs
    back.append(bx(white, (0, 0.425, 0.77), (0.045, 0.005, 0.05), 0.003, rot=(-0.25, 0, 0)))
    for p in (seat_top, head_top, head_bot):
        back.append(ball(paint, p, 0.022, seg=10, rings=6))
    # seat post and saddle (sprung, leather)
    sp_top = seat_top + Vector((0, -0.04, 0.12))
    back.append(tb(chrome, seat_top, sp_top, 0.012, 10))
    sad = loft(saddle_m, [(-0.08, 0, 0, 0.085, 0.025), (-0.03, 0, 0.004, 0.08, 0.03), (0.04, 0, 0.0, 0.045, 0.024),
                          (0.11, 0, -0.004, 0.022, 0.018), (0.13, 0, -0.006, 0.01, 0.012)], verts=14)
    sad.location = sp_top + Vector((0, 0.0, 0.035)); apply_xf(sad); back.append(sad)
    for s in (-1, 1):
        sprg = torus(chrome, (0, 0, 0), 0.012, 0.0035, rot=(0, 0, 0), seg=8, mseg=4)
        for v in sprg.data.vertices:
            v.co.z *= 2.2
            v.co += sp_top + Vector((s * 0.05, -0.08, 0.0))
        back.append(sprg)
        back.append(tb(chrome, sp_top + Vector((s * 0.02, 0.05, 0.02)), sp_top + Vector((s * 0.05, -0.08, 0.01)), 0.004, 6))
    # drive: chainring (teeth), crank arms, pedals, chain, a chain guard
    cr = disc(chrome, bb + Vector((0.07, 0, 0)), 0.1, 0.006, 'x', verts=44)
    for v in cr.data.vertices:
        d = Vector((0, v.co.y - bb.y, v.co.z - bb.z))
        a = math.atan2(d.z, d.y)
        if d.length > 0.09:
            k = 1.0 + (0.06 if int(round(a / TAU * 44)) % 2 == 0 else -0.02)
            v.co.y = bb.y + d.y * k; v.co.z = bb.z + d.z * k
    back.append(cr)
    for k in range(5):
        a = TAU * k / 5 + 0.3
        back.append(beam(chrome, bb + Vector((0.073, 0, 0)), bb + Vector((0.073, math.cos(a) * 0.08, math.sin(a) * 0.08)), 0.012, 0.004))
    ca = 0.9
    for s, a in ((1, ca), (-1, ca + math.pi)):
        e = bb + Vector((s * 0.09, math.cos(a) * 0.17, math.sin(a) * 0.17))
        back.append(beam(chrome, bb + Vector((s * 0.08, 0, 0)), e, 0.02, 0.012, 0.003))
        pc = e + Vector((s * 0.06, 0, 0))
        back.append(tb(dmetal, e, pc + Vector((s * 0.02, 0, 0)), 0.006, 8))
        back.append(bx(rubber, pc, (0.08, 0.1, 0.022), 0.005))
        back.append(bx(refl_y, pc + Vector((0, 0.052, 0)), (0.05, 0.004, 0.014), 0.001))
        back.append(bx(refl_y, pc + Vector((0, -0.052, 0)), (0.05, 0.004, 0.014), 0.001))
    sprocket = rear + Vector((0.065, 0, 0))
    back.append(disc(dmetal, sprocket, 0.04, 0.006, 'x', verts=18))
    for z0, z1 in ((0.1, 0.04), (-0.1, -0.04)):
        a = bb + Vector((0.068, 0, z0)); b = sprocket + Vector((0, 0, z1))
        n = 26
        for k in range(n):
            p = a.lerp(b, (k + 0.5) / n)
            back.append(bx(dmetal, p, (0.008, 0.016, 0.009), 0.002))
    back.append(arc_band(paint, (bb.x + 0.1, bb.y, bb.z), 0.11, 0.02, 0.004, 0.2, 2.6, seg=10))
    cg = bx(paint, ((bb.x + 0.1), (bb.y + sprocket.y) / 2 - 0.02, bb.z + 0.115), (0.004, 0.42, 0.035), 0.002)
    cg.rotation_euler = (math.atan2(0.065, 0.45), 0, 0); apply_xf(cg); back.append(cg)
    # rear mudguard, rack with a spring clip, rear lamp, reflector, kickstand, dynamo
    back.append(arc_band(paint, rear, R + 0.025, 0.06, 0.004, -0.3, 2.3, seg=18))
    back.append(bx(refl, rear + Vector((0, -0.37, 0.12)), (0.04, 0.01, 0.06), 0.004, rot=(0.4, 0, 0)))
    rk = rear + Vector((0, 0.02, R + 0.08))
    for s in (-1, 1):
        back.append(tb(chrome, rk + Vector((s * 0.06, 0.12, 0)), rk + Vector((s * 0.06, -0.24, 0)), 0.005, 6))
        back.append(tb(chrome, rk + Vector((s * 0.06, -0.18, 0)), rear + Vector((s * 0.06, 0, 0)), 0.005, 6))
        back.append(tb(chrome, rk + Vector((s * 0.06, 0.12, 0)), seat_top + Vector((s * 0.02, -0.02, -0.06)), 0.004, 6))
    for k in range(4):
        y = rk.y + 0.1 - k * 0.1
        back.append(tb(chrome, (rk.x - 0.06, y, rk.z), (rk.x + 0.06, y, rk.z), 0.004, 6))
    back.append(tb(chrome, rk + Vector((-0.05, 0.08, 0.015)), rk + Vector((0.05, 0.08, 0.015)), 0.003, 6))
    back.append(bx(refl, rk + Vector((0, -0.25, -0.02)), (0.07, 0.03, 0.04), 0.008))
    back.append(beam(dmetal, bb + Vector((-0.04, -0.05, -0.02)), bb + Vector((-0.12, -0.25, -0.24)), 0.015, 0.008, 0.002))
    dy = rear + Vector((-0.07, 0.12, 0.2))
    back.append(tb(chrome, dy, dy + Vector((0.0, 0.06, -0.06)), 0.012, 10, r2=0.009))
    # front: fork, mudguard, lamp, handlebar (an upright town bar), grips, the bell, the front reflector
    fdir = (front - head_bot)
    for s in (-1, 1):
        a = head_bot + Vector((s * 0.03, 0, 0)); b = front + Vector((s * 0.05, 0, 0))
        mid = a.lerp(b, 0.6) + Vector((0, 0.02, 0))
        fr += [tube(a, mid, 0.011), tube(mid, b, 0.01)]
    fr.append(ball(chrome, head_bot + Vector((0, 0, -0.01)), 0.03, seg=12, rings=8, scale=(1.5, 1, 0.6)))
    fr.append(arc_band(paint, front, R + 0.025, 0.06, 0.004, 0.3, 2.6, seg=16))
    lp = head_bot + Vector((0, 0.06, 0.02))
    lamp = lathe(chrome, [(0.0, 0.0), (0.03, 0.0), (0.04, 0.02), (0.042, 0.06), (0.0, 0.065)], verts=16)
    lamp.rotation_euler = (-PI2, 0, 0); lamp.location = lp + Vector((0, -0.01, 0)); apply_xf(lamp)
    fr.append(lamp); fr.append(disc(lampg, lp + Vector((0, 0.058, 0)), 0.036, 0.006, 'y', verts=16))
    stem_top = head_top + Vector((0, -0.02, 0.17))
    fr.append(tb(chrome, head_top, stem_top, 0.012, 10))
    bar_c = stem_top + Vector((0, 0.04, 0))
    fr.append(tb(chrome, stem_top, bar_c, 0.011, 8))
    pts = [Vector((-0.3, -0.16, 0.05)), Vector((-0.26, -0.02, 0.02)), Vector((-0.16, 0.05, 0.0)), Vector((0, 0.06, 0.0)),
           Vector((0.16, 0.05, 0.0)), Vector((0.26, -0.02, 0.02)), Vector((0.3, -0.16, 0.05))]
    for k in range(len(pts) - 1):
        fr.append(tb(chrome, bar_c + pts[k], bar_c + pts[k + 1], 0.011, 10))
    for s in (0, -1):
        a = bar_c + pts[s if s == 0 else -1]; b = bar_c + pts[1 if s == 0 else -2]
        d = (a - b).normalized()
        fr.append(tb(rubber, a - d * 0.0, a - d * 0.11, 0.016, 12))
        fr.append(disc(rubber, a + d * 0.004, 0.017, 0.012, verts=12))
    bell = bar_c + Vector((0.12, 0.08, 0.03))
    fr.append(ball(chrome, bell, 0.026, scale=(1, 1, 0.55), seg=14, rings=8))
    fr.append(tb(chrome, bell + Vector((-0.02, 0, -0.01)), bell + Vector((-0.02, -0.035, -0.012)), 0.003, 5))
    fr.append(bx(white, front + Vector((0, 0.38, 0.05)), (0.04, 0.008, 0.05), 0.004))
    # turn the front about the steering axis (it fell, the bar swung round)
    axis = (head_top - head_bot).normalized()
    turn = Matrix.Translation(head_bot) @ Matrix.Rotation(-0.55, 4, axis) @ Matrix.Translation(-head_bot)
    xform(fr, turn)
    allp = back + fr
    # lay it down on its left side (drive side up), a touch of lean on the bar and pedal
    lay = Matrix.Rotation(-math.radians(82), 4, 'Y')
    xform(allp, lay)
    zmin = min((o.matrix_world @ v.co).z for o in allp for v in o.data.vertices)
    xform(allp, Matrix.Translation((0, 0, -zmin + 0.002)))
    # centre it
    xs = [v.co.x for o in allp for v in o.data.vertices]
    ys = [v.co.y for o in allp for v in o.data.vertices]
    xform(allp, Matrix.Translation((-(min(xs) + max(xs)) / 2, -(min(ys) + max(ys)) / 2, 0)))
    return save("Kolo", allp, [], "trace_bike")

# ---------------------------------------------------------------- the broken shop window
def pane():
    """1 x 1 m (X across, Z up, centred), 1 cm thick (Y). What is left in the frame after a stone or a burst."""
    reset(); vis = []; rnd = random.Random(5)
    gl = mat2("VShopGlass", (0.62, 0.74, 0.8), 0.04, 0.6)
    crack = mat2("VGlassCrackGlass", (0.92, 0.95, 0.97), 0.2, 0.2)
    # walk round the frame; every tooth = a shard from the frame inwards (deeper at the corners)
    edge = []
    n_side = 9
    corners = [(-0.5, -0.5), (0.5, -0.5), (0.5, 0.5), (-0.5, 0.5)]
    for s in range(4):
        a = Vector(corners[s]); b = Vector(corners[(s + 1) % 4])
        for k in range(n_side):
            edge.append(a.lerp(b, k / n_side))
    n = len(edge)
    inward = []
    for i, p in enumerate(edge):
        # depth: corners keep more glass, the bottom keeps more than the top
        dc = min((p - Vector(c)).length for c in corners)
        depth = 0.06 + 0.22 * max(0.0, 0.32 - dc) / 0.32 + rnd.uniform(0.0, 0.12)
        if p.y < -0.45:
            depth += 0.1
        dirv = -p.normalized()
        inward.append(p + dirv * depth * (1.0 if i % 2 == 0 else rnd.uniform(0.25, 0.6)))
    for i in range(n):
        j = (i + 1) % n
        a, b = edge[i], edge[j]
        tip = inward[i] if i % 2 == 0 else inward[j]
        poly = [a, b, tip] if i % 2 == 0 else [a, b, (inward[j] + inward[i]) / 2]
        pts = [(q.x, 0.0, q.y) for q in poly]
        o = poly3(gl, pts, 0.008)
        vis.append(o)
    # two big shards still hanging (bottom left, top right corner) and a cracked one
    for (cx, cz, s) in ((-0.36, -0.3, 0.24), (0.33, 0.34, 0.2), (0.2, -0.36, 0.18)):
        pts = []
        for k in range(5):
            a = TAU * k / 5 + rnd.uniform(-0.3, 0.3)
            r = s * rnd.uniform(0.6, 1.0)
            x = max(-0.5, min(0.5, cx + math.cos(a) * r)); z = max(-0.5, min(0.5, cz + math.sin(a) * r))
            pts.append((x, 0.0, z))
        vis.append(poly3(gl, pts, 0.008))
    # crack lines on what is left (thin white bars on the glass, both faces)
    for k in range(14):
        p = Vector(edge[rnd.randrange(n)]); q = p * rnd.uniform(0.55, 0.85)
        for yy in (-0.0005, 0.0085):
            vis.append(beam(crack, (p.x, yy, p.y), (q.x, yy, q.y), 0.0025, 0.0008))
    return save("Vyloha_Rozbita", vis, [], "trace_pane")

def shards():
    """Broken glass on the pavement: the wall at y = 0, the glass lies out to +Y (thick near the wall)."""
    reset(); vis = []; rnd = random.Random(9)
    gl = mat2("VShopGlass", (0.62, 0.74, 0.8), 0.04, 0.6)
    for k in range(120):
        y = abs(rnd.gauss(0.0, 0.5)) + 0.05
        x = rnd.uniform(-1.4, 1.4) * (1.0 - min(y, 1.4) * 0.25)
        s = rnd.uniform(0.015, 0.08) * (1.6 if rnd.random() < 0.08 else 1.0)
        nv = rnd.choice((3, 3, 4, 5))
        a0 = rnd.uniform(0, TAU)
        pts = []
        for i in range(nv):
            a = a0 + TAU * i / nv + rnd.uniform(-0.4, 0.4)
            r = s * rnd.uniform(0.45, 1.0)
            pts.append((x + math.cos(a) * r, y + math.sin(a) * r, 0.0))
        o = poly3(gl, pts, 0.005)
        tilt = rnd.uniform(-0.25, 0.25) if rnd.random() < 0.7 else rnd.uniform(-0.9, 0.9)
        o.location = (0, 0, 0)
        c = Vector((x, y, 0))
        xform([o], Matrix.Translation(c + Vector((0, 0, abs(math.sin(tilt)) * s * 0.5 + 0.003))) @ Matrix.Rotation(tilt, 4, Vector((rnd.uniform(-1, 1), rnd.uniform(-1, 1), 0)).normalized()) @ Matrix.Translation(-c))
        vis.append(o)
    return save("Strepy", vis, [], "trace_shards")

# ---------------------------------------------------------------- the car left with the door open
def car_open(paint):
    """village.py car() with the driver's door open (left = -X), the cabin hollow with seats and
    a dashboard, headlamps and the dome light on. The glass, the pillars and the windscreen lean in
    as the fixed cars do (car_glass / car_pillars / car_windows are not needed on this one)."""
    reset(); vis = []; col = []
    pm = mat2("VCar%s" % paint[0], paint[1], 0.35, 0.3)
    glass = mat2("VCarGlass", (0.06, 0.08, 0.1), 0.05, 0.3)
    chrome = mat2("VChrome", (0.6, 0.62, 0.64), 0.2, 1.0)
    dmetal = mat2("VMetalDark", (0.12, 0.12, 0.13), 0.5, 0.6)
    black = mat2("VBlack", (0.03, 0.03, 0.03), 0.9)
    tyre = mat2("VTyre", (0.04, 0.04, 0.04), 0.9)
    white = mat2("VWhite", (0.85, 0.85, 0.8), 0.8)
    amber = mat2("VAmberLight", (1.0, 0.55, 0.1), emit=2.0)
    head = mat2("VCarHeadlamp", (1.0, 0.92, 0.7), 0.1, emit=4.0)
    tail = mat2("VCarTaillamp", (0.95, 0.1, 0.06), 0.2, emit=2.5)
    dome = mat2("VCarDome", (1.0, 0.85, 0.55), 0.3, emit=3.0)
    seat = mat2("VCarSeat", (0.24, 0.16, 0.11), 0.75)
    seat2 = mat2("VCarSeatStripe", (0.38, 0.27, 0.17), 0.85)
    carpet = mat2("VCarCarpet", (0.1, 0.1, 0.1), 0.95)
    trim = mat2("VCarTrim", (0.2, 0.2, 0.21), 0.6)
    dash = mat2("VCarDash", (0.08, 0.08, 0.085), 0.55)
    gauge = mat2("VCarGauge", (0.9, 0.75, 0.4), 0.3, emit=1.2)
    body = box_loft(pm, [(1.92, 0, 0.55, 1.5, 0.4), (1.75, 0, 0.6, 1.62, 0.55), (0.75, 0, 0.66, 1.64, 0.62),
                         (-1.6, 0, 0.64, 1.64, 0.62), (-1.9, 0, 0.62, 1.55, 0.5)], b=0.06)
    door_shell = body.copy(); door_shell.data = body.data.copy()
    bpy.context.scene.collection.objects.link(door_shell)
    DY0, DY1, DZ0, DZ1 = -0.36, 0.6, 0.36, 0.99
    def cut(o, c, s, op):
        cutter = box(mat("Cut", (1, 0, 0)), c, s)
        md = o.modifiers.new("B", 'BOOLEAN'); md.operation = op; md.object = cutter; md.solver = 'EXACT'
        sel(o); bpy.ops.object.modifier_apply(modifier="B")
        bpy.data.objects.remove(cutter)
        # the new faces (cabin walls, the door's edges) get the trim, not the cutter's colour
        for i, m_ in enumerate(o.data.materials):
            if m_ and m_.name.startswith("Cut"):
                o.data.materials[i] = trim
    cut(body, (0, -0.42, 0.73), (1.42, 2.06, 0.62), 'DIFFERENCE')                          # the cabin
    cut(body, (-0.8, (DY0 + DY1) / 2, (DZ0 + DZ1) / 2), (0.3, DY1 - DY0, DZ1 - DZ0), 'DIFFERENCE')   # the doorway
    cut(door_shell, (-0.78, (DY0 + DY1) / 2 + 0.002, (DZ0 + DZ1) / 2), (0.16, DY1 - DY0 - 0.012, DZ1 - DZ0 - 0.01), 'INTERSECT')
    for p in body.data.polygons:
        p.use_smooth = False
    vis.append(body)
    # the cabin: roof, pillars leaning in, glass (front left side glass goes with the door)
    vis.append(bx(pm, (0, -0.4, 1.42), (1.38, 1.6, 0.06), 0.02))
    vis.append(bx(trim, (0, -0.4, 1.385), (1.3, 1.52, 0.012), 0.004))               # headliner
    vis.append(bx(dome, (0, -0.42, 1.375), (0.16, 0.07, 0.012), 0.004))              # the dome lamp, on
    for sx in (1, -1):
        vis.append(beam(pm, (sx * 0.74, 0.62, 0.95), (sx * 0.675, 0.4, 1.4), 0.07, 0.06))
        vis.append(beam(pm, (sx * 0.75, -0.36, 0.95), (sx * 0.68, -0.36, 1.4), 0.07, 0.1))
        # C pillar: a wedge between the rear side glass and the rear window, ending under the roof
        vis.append(poly3(pm, [(sx * 0.752, -1.52, 0.95), (sx * 0.752, -1.37, 0.95), (sx * 0.69, -1.15, 1.4), (sx * 0.69, -1.24, 1.4)], 0.05))
        # rear side glass (the back seat window)
        vis.append(poly3(glass, [(sx * 0.743, -0.42, 0.96), (sx * 0.743, -1.38, 0.96), (sx * 0.695, -1.17, 1.37), (sx * 0.695, -0.42, 1.37)], 0.01))
        if sx > 0:
            vis.append(poly3(glass, [(0.743, 0.56, 0.96), (0.743, -0.3, 0.96), (0.695, -0.3, 1.37), (0.695, 0.38, 1.37)], 0.01))
            vis.append(bx(chrome, (0.83, -0.0, 0.85), (0.02, 0.18, 0.03), 0.005))
            vis.append(bx(dmetal, (0.82, 0.12, 0.62), (0.01, 0.02, 0.5), 0.002))
        vis.append(bx(dmetal, (sx * 0.82, -0.85, 0.62), (0.01, 0.02, 0.5), 0.002))
        vis.append(bx(black, (sx * 0.85, 0.6, 1.0), (0.08, 0.05, 0.08), 0.01))
    # windscreen and rear window: between the pillars, the tops lean in (as the fixed GLBs)
    vis.append(poly3(glass, [(-0.7, 0.61, 0.96), (0.7, 0.61, 0.96), (0.655, 0.4, 1.385), (-0.655, 0.4, 1.385)], 0.01))
    vis.append(poly3(glass, [(0.7, -1.42, 0.96), (-0.7, -1.42, 0.96), (-0.655, -1.2, 1.385), (0.655, -1.2, 1.385)], 0.01))
    vis.append(bx(black, (0, 0.86, 0.94), (1.4, 0.06, 0.04), 0.01))
    for sx in (-1, 1):
        vis.append(beam(black, (sx * 0.25, 0.8, 0.965), (sx * 0.05 + 0.03, 0.62, 1.01), 0.012, 0.008))   # wipers
    # inside: carpet, front seats (stitched panels, headrests), the rear bench, the dashboard
    vis.append(bx(carpet, (0, -0.42, 0.43), (1.4, 2.0, 0.04), 0.01))
    vis.append(bx(carpet, (0, 0.05, 0.47), (0.22, 0.6, 0.1), 0.03))                   # the tunnel
    for sx in (-1, 1):
        x = sx * 0.36
        vis.append(bx(seat, (x, -0.06, 0.56), (0.5, 0.52, 0.14), 0.04))
        vis.append(bx(seat2, (x, -0.06, 0.635), (0.36, 0.44, 0.012), 0.004))
        bk = bx(seat, (x, -0.32, 0.92), (0.5, 0.12, 0.62), 0.04, rot=(-0.18, 0, 0))
        vis.append(bk)
        vis.append(bx(seat2, (x, -0.255, 0.92), (0.36, 0.012, 0.5), 0.004, rot=(-0.18, 0, 0)))
        vis.append(bx(seat, (x, -0.41, 1.29), (0.26, 0.09, 0.16), 0.03, rot=(-0.18, 0, 0)))
        for ex in (-0.07, 0.07):
            vis.append(tb(chrome, (x + ex, -0.41, 1.2), (x + ex, -0.39, 1.12), 0.006, 6))
        vis.append(bx(dmetal, (x, -0.06, 0.47), (0.4, 0.4, 0.06), 0.01))             # the seat frame on its rails
        if sx > 0:
            vis.append(bx(trim, (sx * 0.665, -0.05, 0.66), (0.02, 0.8, 0.42), 0.01))  # the passenger's door card
        vis.append(bx(trim, (sx * 0.665, -0.95, 0.66), (0.02, 0.9, 0.42), 0.01))
    vis.append(bx(seat, (0, -1.1, 0.56), (1.24, 0.5, 0.16), 0.05))
    vis.append(bx(seat, (0, -1.32, 0.86), (1.24, 0.12, 0.52), 0.05, rot=(-0.25, 0, 0)))
    for k in range(5):
        vis.append(bx(seat2, (-0.48 + k * 0.24, -1.1, 0.645), (0.012, 0.44, 0.006), 0.002))
    vis.append(bx(dash, (0, 0.5, 0.88), (1.38, 0.28, 0.2), 0.04))
    vis.append(bx(dash, (0, 0.56, 0.99), (1.36, 0.2, 0.04), 0.015, rot=(0.25, 0, 0)))
    vis.append(bx(dash, (-0.36, 0.38, 0.86), (0.4, 0.06, 0.16), 0.02))               # the instrument binnacle
    for gx in (-0.44, -0.28):
        vis.append(disc(gauge, (gx, 0.346, 0.87), 0.05, 0.008, 'y', verts=18))
        vis.append(beam(black, (gx, 0.34, 0.87), (gx + 0.025, 0.34, 0.9), 0.004, 0.002))
    vis.append(bx(trim, (0.15, 0.37, 0.82), (0.2, 0.03, 0.06), 0.006))               # the radio
    for k in range(4):
        vis.append(bx(chrome, (0.08 + k * 0.045, 0.354, 0.82), (0.02, 0.006, 0.012), 0.002))
    # the steering wheel (left), its column, the gear stick
    sw_c = Vector((-0.36, 0.22, 0.95))
    tilt = Matrix.Translation(sw_c) @ Matrix.Rotation(-0.45, 4, 'X')
    rim = torus(black, (0, 0, 0), 0.19, 0.017, rot=(PI2, 0, 0), seg=28, mseg=8)
    hub = disc(dash, (0, 0, 0), 0.05, 0.04, 'y', verts=14)
    spk = [beam(dash, (0, 0, 0), (math.cos(a) * 0.18, 0, math.sin(a) * 0.18), 0.03, 0.012) for a in (math.pi, 0.0, -PI2)]
    xform([rim, hub] + spk, tilt)
    vis += [rim, hub] + spk
    vis.append(tb(dash, sw_c + Vector((0, 0.03, -0.02)), sw_c + Vector((0, 0.26, -0.12)), 0.03, 10))
    vis.append(tb(chrome, (0.0, -0.02, 0.52), (-0.02, 0.02, 0.72), 0.008, 8))
    vis.append(ball(black, (-0.02, 0.02, 0.74), 0.028, seg=12, rings=8))
    vis.append(bx(black, (0.0, -0.02, 0.53), (0.12, 0.14, 0.03), 0.01))
    vis.append(bx(dash, (0.0, 0.8, 1.32), (0.18, 0.04, 0.05), 0.01))                  # rear-view mirror
    vis.append(tb(dash, (0.0, 0.8, 1.35), (0.0, 0.62, 1.4), 0.006, 6))
    # the open door: the skin from the body, its window frame and glass, the inner card
    door = [door_shell]
    door.append(beam(pm, (-0.74, 0.58, 0.97), (-0.682, 0.4, 1.385), 0.04, 0.05))
    door.append(beam(pm, (-0.682, 0.4, 1.385), (-0.682, DY0 + 0.03, 1.385), 0.04, 0.05))
    door.append(beam(pm, (-0.682, DY0 + 0.03, 1.385), (-0.742, DY0 + 0.03, 0.97), 0.04, 0.05))
    door.append(poly3(glass, [(-0.743, 0.54, 0.985), (-0.743, DY0 + 0.05, 0.985), (-0.695, DY0 + 0.05, 1.365), (-0.695, 0.38, 1.365)], 0.008))
    door.append(bx(trim, (-0.685, (DY0 + DY1) / 2, 0.66), (0.03, DY1 - DY0 - 0.08, 0.5), 0.01))
    door.append(bx(seat, (-0.66, (DY0 + DY1) / 2 - 0.08, 0.74), (0.05, 0.4, 0.05), 0.015))       # armrest
    door.append(bx(chrome, (-0.665, 0.2, 0.83), (0.015, 0.08, 0.02), 0.004))                     # inner handle
    door.append(beam(chrome, (-0.672, 0.1, 0.9), (-0.672, -0.02, 0.92), 0.012, 0.01))            # window winder
    door.append(bx(chrome, (-0.83, -0.0, 0.85), (0.02, 0.18, 0.03), 0.005))                      # outer handle
    door.append(bx(black, (-0.85, 0.56, 1.0), (0.08, 0.05, 0.08), 0.01))                         # mirror
    hinge = Vector((-0.8, 0.58, 0.0))
    swing = Matrix.Translation(hinge) @ Matrix.Rotation(-1.05, 4, 'Z') @ Matrix.Translation(-hinge)
    xform(door, swing)
    vis += door
    # wheels, lamps (on), bumpers, plate, exhaust
    for sx in (1, -1):
        for sy in (1, -1):
            y = sy * 1.2 - (0.05 if sy < 0 else 0)
            vis.append(disc(tyre, (sx * 0.74, y, 0.32), 0.32, 0.2, 'x', verts=20, b=0.03))
            vis.append(disc(chrome, (sx * 0.85, y, 0.32), 0.17, 0.02, 'x', verts=16))
            vis.append(disc(dmetal, (sx * 0.86, y, 0.32), 0.05, 0.02, 'x', verts=10))
            vis.append(beam(black, (sx * 0.8, y - 0.38, 0.48), (sx * 0.8, y + 0.38, 0.48), 0.04, 0.05))
        vis.append(bx(head, (sx * 0.55, 1.93, 0.72), (0.32, 0.03, 0.16), 0.01))
        vis.append(bx(chrome, (sx * 0.55, 1.925, 0.72), (0.35, 0.02, 0.19), 0.01))
        vis.append(bx(amber, (sx * 0.74, 1.9, 0.6), (0.08, 0.03, 0.06), 0.005))
        vis.append(bx(tail, (sx * 0.6, -1.92, 0.78), (0.26, 0.03, 0.14), 0.01))
    vis.append(bx(dmetal, (0, 1.94, 0.6), (0.7, 0.02, 0.16), 0.005))
    for k in range(5):
        vis.append(box(chrome, (0, 1.955, 0.54 + k * 0.03), (0.66, 0.01, 0.006)))
    vis.append(bx(chrome, (0, 1.98, 0.4), (1.62, 0.08, 0.12), 0.02))
    vis.append(bx(chrome, (0, -1.98, 0.42), (1.62, 0.08, 0.12), 0.02))
    vis.append(bx(white, (0, -1.95, 0.6), (0.4, 0.02, 0.1), 0.005))
    vis.append(bx(black, (0, -1.952, 0.6), (0.34, 0.02, 0.05), 0.002))
    vis.append(tb(dmetal, (0.4, -1.85, 0.28), (0.4, -2.05, 0.28), 0.03, 8))
    col.append(colbox("Car", (0, 0, 0.75), (1.6, 3.9, 1.5)))
    dc = swing @ Vector((-0.78, (DY0 + DY1) / 2, 0.7))
    col.append(colbox("Door", tuple(dc), (0.12, DY1 - DY0, 0.9), rot=(0, 0, -1.05)))
    return save("Auto_%s_Open" % paint[0], vis, col, "car_%s_open" % paint[0].lower())

CARS = [("Red", (0.45, 0.1, 0.08)), ("Blue", (0.15, 0.25, 0.45)), ("Beige", (0.6, 0.55, 0.42))]

files = []
if want("bag"): files.append(bag())
if want("bike"): files.append(bike())
if want("pane"): files.append(pane())
if want("shards"): files.append(shards())
if want("car"):
    for c in CARS:
        files.append(car_open(c))

if "--gallery" in sys.argv:
    out = sys.argv[sys.argv.index("--gallery") + 1]
    gallery(out, files, cols=4, spacing=4.5, target_z=0.5, angle=0.7)
