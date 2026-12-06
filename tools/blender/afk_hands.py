"""Enemy Beyond (2026-11-30, Ari: „Ty ruce jsou u bijců divný… ty koule s prsty“) - real hands for
the afk Bijec models (afk_bijec.glb, afk_drtic.glb): the ball fist and its five little balls go, a
modelled hand comes in its place - a heavy palm, four fingers of three joints each with knuckles
and dark claw nails, a thumb with its muscle, an armoured back of the hand with a glowing slit, a
wrist cuff. Every finger joint gets a bone of its own (bf<finger>_<joint>_<l|r>, bth_<joint>_<l|r>,
under hand_<l|r>); the afk moves never key them, the game curls them (alien.gd _finger_tick):
around the grip of the gun, or a fist.
Run (Python with bpy, e.g. the venv): python tools/blender/afk_hands.py <in.glb> <out.glb> [--preview out.png]
Coordinates: the glTF mesh space of the model (Y up, the right arm along -X, the face toward +Z)."""
import sys, os, math
import numpy as np
sys.path.insert(0, os.path.dirname(__file__))
import bpy, bmesh
from mathutils import Vector, Matrix
from afk_glb import GLB, parents, joint_names, add_joints, pieces, get_weights

SRC, DST = sys.argv[1], sys.argv[2]
TAU = math.tau

# ---- the hand, built for the right side in a local frame: o = out along the arm, u = up (back of
# the hand), s = sideways toward the thumb (the face) ----------------------------------------
WRIST = 1.19          # |x| where the old fist began (the arm tube ends inside the palm)
CY = 1.715            # height of the hand's middle
FINGERS = [           # side offset, segment lengths, radius at the root
    (0.063, (0.060, 0.046, 0.036), 0.024),
    (0.021, (0.066, 0.050, 0.038), 0.025),
    (-0.021, (0.061, 0.047, 0.036), 0.024),
    (-0.061, (0.050, 0.039, 0.031), 0.021)]
KNUCKLE = 0.168       # out-distance of the knuckle row

def frame(side):
    """local (o, u, s) -> glTF mesh space"""
    sx = -1.0 if side == "r" else 1.0
    def P(o, u, s):
        return Vector((sx * (WRIST + o), CY + u, s))
    def D(o, u, s):
        return Vector((sx * o, u, s))
    return P, D

def _obj(name, bm, mat):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me); bm.free()
    o = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(o)
    o["mat"] = mat
    for p in me.polygons:
        p.use_smooth = True
    return o

def capsule(name, mat, a, b, ra, rb, up, flat=0.85, bulge=0.12, n=10, rings=5):
    """A rounded segment from a to b (radius ra -> rb), a little flatter on the palm side, a soft
    swelling at both knuckles; capped with half-spheres."""
    a = Vector(a); b = Vector(b); d = (b - a); L = d.length; d.normalize()
    up = Vector(up); up = (up - d * up.dot(d)).normalized(); sd = d.cross(up)
    bm = bmesh.new(); rows = []
    prof = []
    # the end caps: half spheres of the end radius
    for k in range(2, 0, -1):
        t = k / 2.0 * math.pi / 2
        prof.append((-ra * math.sin(t), ra * math.cos(t)))
    for k in range(rings + 1):
        f = k / rings
        r = ra + (rb - ra) * f
        r *= 1.0 + bulge * (math.exp(-((f - 0.08) / 0.12) ** 2) + 0.7 * math.exp(-((f - 0.95) / 0.1) ** 2) - 0.25 * math.sin(math.pi * f))
        prof.append((L * f, r))
    for k in range(1, 3):
        t = k / 2.0 * math.pi / 2
        prof.append((L + rb * math.sin(t) * 0.9, rb * math.cos(t)))
    for (x, r) in prof:
        row = []
        for i in range(n):
            ang = TAU * i / n
            cu, cs = math.cos(ang), math.sin(ang)
            ru = r * (1.0 if cu > 0 else flat)      # the palm side (-up) a bit flatter
            row.append(bm.verts.new(a + d * x + up * (cu * ru) + sd * (cs * r)))
        rows.append(row)
    for k in range(len(rows) - 1):
        for i in range(n):
            j = (i + 1) % n
            if rows[k][i].co == rows[k][j].co and rows[k + 1][i].co == rows[k + 1][j].co:
                continue
            try:
                bm.faces.new([rows[k][i], rows[k][j], rows[k + 1][j], rows[k + 1][i]])
            except ValueError:
                pass
    bm.faces.new(rows[0][::-1]); bm.faces.new(rows[-1])
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return _obj(name, bm, mat)

def ellipsoid(name, mat, c, r, axes, n=10, rings=7):
    c = Vector(c); ax = [Vector(v).normalized() for v in axes]
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=n, v_segments=rings, radius=1.0)
    for v in bm.verts:
        p = v.co.copy()
        v.co = c + ax[0] * (p.x * r[0]) + ax[1] * (p.z * r[1]) + ax[2] * (p.y * r[2])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return _obj(name, bm, mat)

def slab(name, mat, c, size, axes, bevel=0.006, segs=2):
    """A box (o, u, s sizes along the given axes) with rounded edges."""
    c = Vector(c); ax = [Vector(v).normalized() for v in axes]
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts:
        p = v.co.copy()
        v.co = c + ax[0] * (p.x * size[0]) + ax[1] * (p.y * size[1]) + ax[2] * (p.z * size[2])
    bmesh.ops.bevel(bm, geom=list(bm.edges), offset=bevel, segments=segs, affect='EDGES', profile=0.5)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    o = _obj(name, bm, mat)
    return o

def claw(name, mat, base, d, up, w, L):
    """A dark nail: a thick curved wedge on the back of the last joint, its point hooked down."""
    base = Vector(base); d = Vector(d).normalized(); up = Vector(up).normalized(); sd = d.cross(up)
    bm = bmesh.new(); rows = []
    N = 5
    for k in range(N + 1):
        f = k / N
        wid = w * (1.0 - f) ** 0.8 + 0.0015
        th = w * 0.55 * (1.0 - f) + 0.0012
        c = base + d * (L * f) - up * (L * 0.55 * f * f)
        tang = (d - up * (L * 1.1 * f) / max(L, 1e-4)).normalized()
        nu = (up - tang * up.dot(tang)).normalized(); ns = tang.cross(nu)
        row = []
        for i in range(6):
            ang = TAU * i / 6
            row.append(bm.verts.new(c + ns * (math.cos(ang) * wid) + nu * (math.sin(ang) * th)))
        rows.append(row)
    for k in range(N):
        for i in range(6):
            j = (i + 1) % 6
            bm.faces.new([rows[k][i], rows[k][j], rows[k + 1][j], rows[k + 1][i]])
    bm.faces.new(rows[0][::-1]); bm.faces.new(rows[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return _obj(name, bm, mat)

def build(side):
    """-> list of (object, bone name, material), and the new bones [(name, pos, parent)]"""
    P, D = frame(side)
    o_, u_, s_ = D(1, 0, 0), D(0, 1, 0), D(0, 0, 1)
    out, bones = [], []
    sfx = "_" + side
    hand = "hand" + sfx
    # palm: a lofted slab, broad and heavy, the back a little domed
    out.append((ellipsoid("palm", "BijSkin", P(0.085, -0.005, 0.0), (0.098, 0.058, 0.092), (o_, u_, s_), n=10, rings=7), hand))
    out.append((ellipsoid("heel", "BijSkin", P(0.035, -0.01, 0.0), (0.06, 0.06, 0.08), (o_, u_, s_), n=12, rings=8), hand))
    out.append((ellipsoid("thenar", "BijSkin", P(0.07, -0.025, 0.058), (0.055, 0.04, 0.04), (o_ + s_ * 0.3, u_, s_), n=10, rings=7), hand))
    out.append((ellipsoid("hypothenar", "BijSkin", P(0.09, -0.02, -0.07), (0.06, 0.035, 0.03), (o_, u_, s_), n=12, rings=8), hand))
    # the armoured back of the hand, a glowing slit, rivets, the wrist cuff
    out.append((slab("plate", "BijArmor", P(0.085, 0.040, -0.004), (0.112, 0.030, 0.136), (o_, u_, s_), bevel=0.008), hand))
    out.append((slab("plate2", "BijArmor2", P(0.146, 0.038, -0.004), (0.03, 0.026, 0.15), (o_, u_, s_), bevel=0.006), hand))
    out.append((slab("slit", "BijGlow", P(0.08, 0.0555, -0.004), (0.085, 0.004, 0.012), (o_, u_, s_), bevel=0.0015, segs=1), hand))
    for so in (0.055, -0.063):
        for oo in (0.04, 0.13):
            out.append((ellipsoid("rivet", "BijArmor2", P(oo, 0.0565, so), (0.007, 0.004, 0.007), (o_, u_, s_), n=6, rings=4), hand))
    out.append((slab("cuff", "BijArmor2", P(-0.005, 0.0, 0.0), (0.04, 0.125, 0.165), (o_, u_, s_), bevel=0.012, segs=3), hand))
    out.append((slab("cuffglow", "BijGlow", P(-0.005, 0.064, 0.0), (0.012, 0.004, 0.1), (o_, u_, s_), bevel=0.0015, segs=1), hand))
    # four fingers: knuckle, three joints, a claw; an armour cap on the first joint
    for k, (so, segs, r0) in enumerate(FINGERS):
        pos = P(KNUCKLE, 0.004, so)
        out.append((ellipsoid("knuckle", "BijSkin", pos + u_ * 0.006, (0.03, r0 * 1.05, r0 * 1.12), (o_, u_, s_), n=8, rings=6), hand))
        parent = hand
        r = r0
        for j, L in enumerate(segs):
            bn = "bf%d_%d%s" % (k, j, sfx)
            bones.append((bn, (pos.x, pos.y, pos.z), parent))
            r1 = r * 0.86
            a = pos; b = pos + o_ * L
            out.append((capsule("seg", "BijSkin", a, b, r, r1, u_), bn))
            if j == 0:
                out.append((slab("cap", "BijArmor2", pos + o_ * (L * 0.5) + u_ * (r * 0.92), (L * 0.62, 0.009, r * 1.5), (o_, u_, s_), bevel=0.003), bn))
            if j == 2:
                out.append((claw("claw", "BijSkinDark", pos + o_ * (L * 0.35) + u_ * (r1 * 0.75), o_, u_, r1 * 0.85, L * 0.95 + r1), bn))
            parent = bn; pos = b; r = r1
    # the thumb: off the side of the palm, pointing out and forward, a little down
    tdir = (o_ * 0.66 + s_ * 0.6 - u_ * 0.12).normalized()
    tup = (u_ * 0.8 + s_ * 0.6).normalized()
    pos = P(0.055, -0.012, 0.078)
    parent = hand; r = 0.028
    for j, L in enumerate((0.058, 0.046, 0.036)):
        bn = "bth_%d%s" % (j, sfx)
        bones.append((bn, (pos.x, pos.y, pos.z), parent))
        r1 = r * 0.86
        b = pos + tdir * L
        out.append((capsule("th", "BijSkin", pos, b, r, r1, tup), bn))
        if j == 2:
            out.append((claw("thclaw", "BijSkinDark", pos + tdir * (L * 0.35) + tup * (r1 * 0.75), tdir, tup, r1 * 0.85, L * 0.95 + r1), bn))
        parent = bn; pos = b; r = r1
    return out, bones

def mesh_data(o):
    """triangles of an object: positions, normals (per corner, split), indices"""
    me = o.data
    me.calc_loop_triangles()
    try:
        me.corner_normals
        normals = [Vector(n.vector) for n in me.corner_normals]
    except AttributeError:
        me.calc_normals_split()
        normals = [Vector(l.normal) for l in me.loops]
    P, N = [], []
    for t in me.loop_triangles:
        for li in t.loops:
            v = me.vertices[me.loops[li].vertex_index].co
            P.append((v.x, v.y, v.z)); N.append(tuple(normals[li]))
    return np.array(P), np.array(N)

def main():
    g = GLB(SRC); j = g.j
    mat_idx = {m['name']: i for i, m in enumerate(j['materials'])}
    jn = joint_names(g)
    # 1) drop the old fist: islands of BijSkin bound only to hand_l / hand_r, out past the wrist
    for ni, n in enumerate(j['nodes']):
        if 'mesh' not in n or 'skin' not in n:
            continue
        prim = j['meshes'][n['mesh']]['primitives'][0]
        if j['materials'][prim.get('material', 0)]['name'] != 'BijSkin':
            continue
        Pp, isl = pieces(g, ni); J, W = get_weights(g, ni)
        drop = set()
        for pc in isl:
            names = set(jn[J[v, k]] for v in pc for k in range(4) if W[v, k] > 0.05)
            c = Pp[pc].mean(0)
            if names <= {"hand_l", "hand_r"} and abs(c[0]) > 1.15 and len(pc) < 200:
                drop.update(pc)
        I = g.read(prim['indices']).ravel().astype(int)
        keep = [I[t:t + 3] for t in range(0, len(I), 3) if not (I[t] in drop or I[t + 1] in drop or I[t + 2] in drop)]
        I2 = np.array(keep).ravel()
        print("fist: %d vertices dropped, %d -> %d triangles" % (len(drop), len(I) // 3, len(I2) // 3))
        prim['indices'] = g.add(I2.astype(np.uint32), 5125, 'SCALAR', 34963)
        skin_node = ni
    # 2) the new hands
    for o in list(bpy.data.objects):
        bpy.data.objects.remove(o)
    parts, specs = [], []
    for side in ("r", "l"):
        p, b = build(side); parts += p; specs += b
    idx = add_joints(g, specs, None)
    jn = joint_names(g)
    groups = {}
    for (o, bone) in parts:
        Pv, Nv = mesh_data(o)
        groups.setdefault(o["mat"], []).append((Pv, Nv, jn.index(bone)))
    mesh = j['meshes'][j['nodes'][skin_node]['mesh']]
    for mname, lst in groups.items():
        Pv = np.vstack([a for a, _, _ in lst]); Nv = np.vstack([b for _, b, _ in lst])
        Jv = np.zeros((len(Pv), 4), dtype=np.int64); Wv = np.zeros((len(Pv), 4))
        k = 0
        for a, _, bi in lst:
            Jv[k:k + len(a), 0] = bi; Wv[k:k + len(a), 0] = 1.0; k += len(a)
        Nv = Nv / np.maximum(np.linalg.norm(Nv, axis=1, keepdims=True), 1e-9)
        prim = {'attributes': {
            'POSITION': g.add(Pv, 5126, 'VEC3', 34962, minmax=True),
            'NORMAL': g.add(Nv, 5126, 'VEC3', 34962),
            'TEXCOORD_0': g.add(np.zeros((len(Pv), 2)), 5126, 'VEC2', 34962),
            'JOINTS_0': g.add(Jv, 5123, 'VEC4', 34962),
            'WEIGHTS_0': g.add(Wv, 5126, 'VEC4', 34962)},
            'indices': g.add(np.arange(len(Pv), dtype=np.uint32), 5125, 'SCALAR', 34963),
            'material': mat_idx[mname]}
        mesh['primitives'].append(prim)
        print("  %s: %d triangles" % (mname, len(Pv) // 3))
    g.save(DST)
    print("saved", DST, "bones", len(specs))

if any(n.get('name','').startswith('bf0_0_') for n in GLB(SRC).j['nodes']):
    sys.exit('the hands are already there: run it on the afk export, not on its output')
main()
