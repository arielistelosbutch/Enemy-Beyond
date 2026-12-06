# (2026-11-30, Ari: „Může ten ještěřan zavírat tlamu, když není v bojovém módu?")
# Ještěřan's afk export has its crocodile jaws modelled open and no jaw bone: this adds a bone "jaw"
# under "head" at the hinge (global rest = identity, like the model) and puts the lower jaw, the
# tongue and the lower teeth (separate pieces in the export) fully on it. The game turns it about
# its X axis (alien_aim.jaw): -JAW_OPEN closes the mouth. Only Python + numpy.
# python3 afk_jaw.py <afk Ještěřan or velitel glb> <out glb>   (rerun after every new afk export)
import sys, numpy as np
sys.path.insert(0, __file__.rsplit('/', 1)[0] if '/' in __file__ else '.')
from afk_glb import *
HINGE = np.array([0.0, 2.04, 0.27])      # jestetan_v2.py HG (Blender x, y fwd, z up) -> glTF (x, z, y)

def lower(mat, c):
    if c[1] < 1.85 or c[1] > 2.1 or c[2] < 0.26: return False
    if mat == 'JesScale': return c[1] < 2.0           # the lower jaw (upper jaw / cranium sit at 2.11, 2.12)
    if mat == 'JesMouth': return c[1] < 2.02          # the tongue (the palate at 2.075)
    if mat == 'JesTooth': return c[1] < 2.05          # the lower teeth (the upper ones at 2.064-2.068)
    return False

def main(src, out):
    g = GLB(src); j = g.j
    if any(n.get('name') == 'jaw' for n in j['nodes']):
        print('already has a jaw'); g.save(out); return
    idx = add_joints(g, [('jaw', HINGE, 'head')], 'head')
    ji = idx['jaw']; moved = 0
    for ni, n in enumerate(j['nodes']):
        if 'mesh' not in n or 'skin' not in n: continue
        p = j['meshes'][n['mesh']]['primitives'][0]
        mat = j['materials'][p['material']]['name']
        if mat not in ('JesScale', 'JesMouth', 'JesTooth'): continue
        P, ps = pieces(g, ni)
        sel = [v for pc in ps if lower(mat, P[pc].mean(0)) for v in pc]
        if not sel: continue
        J, W = get_weights(g, ni)
        k = j['skins'][n['skin']]['joints'].index(ji)
        for v in sel:
            J[v] = [k, 0, 0, 0]; W[v] = [1, 0, 0, 0]
        set_weights(g, ni, J, W); moved += len(sel)
        print(n.get('name'), mat, len(sel), 'verts on the jaw')
    g.save(out); print('saved', out, 'verts', moved)

if __name__ == '__main__':
    main(sys.argv[1], sys.argv[2])
