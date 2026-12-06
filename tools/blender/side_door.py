"""Boční dveře transportérů (Čáp, Kondor) - 2026-12-06, Ari: „boční východ vedle rampy“.
Otvor ve stěně kabiny vpředu na obou bocích (y Y0..Y1, podlaha Z0 až Z1), kolem něj rám, práh se
žlutočernými pruhy, kolejnice, sklopný schůdek, madla a kontrolka. Samotné dveře jsou zvláštní objekt
(SideDoorL / SideDoorR, počátek ve středu dveří); hra je posouvá po kolejnici dopředu (Game.ship_ramp:
zavřené za letu, v přípravě a v hangáru, otevřou se s rampou). Kolize otvoru dělá map_gen._skyranger
(stěny kabiny s mezerou), v přípravě dveře drží mission._build_door.
Souřadnice jako v props.py/heli.py: Blender Z nahoru, nos +Y (Godot -Z), x > 0 = pravý bok (Godot +x)."""
import math
from kit import *

Y0, Y1 = 2.42, 3.42          # otvor podél trupu (stejné pro oba transportéry, map_gen s tím počítá)
Z0, Z1 = 0.2, 2.15           # od podlahy po nadpraží
SLIDE = 1.0                  # o kolik dveře odjedou dopředu (Game.SIDE_DOOR_SLIDE)
DX = 1.905                   # střed dveří (vně stěny, ta končí na 1,845)
RAIL_END = 4.5

def gap(y0, y1):
    """Úseky (y0..y1) bez otvoru dveří: [(start, konec), ...]."""
    out = []
    if Y0 > y0:
        out.append((y0, min(Y0, y1)))
    if Y1 < y1:
        out.append((max(Y1, y0), y1))
    return out

def in_door(y, pad=0.06):
    return Y0 - pad <= y <= Y1 + pad

def wall(m, x, xc, w, z0, z1, y0=-4.0, y1=4.0, b=0.03):
    """Stěna (deska tloušťky w) s otvorem pro dveře: díly před, za a nad otvorem."""
    p = []
    for a, c in gap(y0, y1):
        p.append(bx(m, (xc * x, (a + c) / 2, (z0 + z1) / 2), (w, c - a, z1 - z0), b))
    if z1 > Z1:
        zb = max(Z1, z0)
        p.append(bx(m, (xc * x, (Y0 + Y1) / 2, (zb + z1) / 2), (w, Y1 - Y0, z1 - zb), b))
    return p

def frame(x, M):
    """Rám otvoru, práh, kolejnice, schůdek, madla a kontrolka (patří k trupu)."""
    hull2, steel, warn, black, inner = M["dark"], M["steel"], M["warn"], M["black"], M["inner"]
    p = []
    mid = (Y0 + Y1) / 2
    w = Y1 - Y0
    # rám kolem otvoru: zárubně a nadpraží s oblým lemem
    for y in (Y0 - 0.035, Y1 + 0.035):
        p.append(bx(hull2, (1.865 * x, y, (Z0 + Z1) / 2 + 0.03), (0.05, 0.07, Z1 - Z0 + 0.12), 0.012))
        for k in range(7):
            p.append(screw(steel, (1.893 * x, y, Z0 + 0.15 + k * 0.29), 0.01))
    p.append(bx(hull2, (1.865 * x, mid, Z1 + 0.05), (0.05, w + 0.14, 0.08), 0.012))
    # ostění: vnitřní líc tloušťky stěny (otvor není „papírový“)
    for y in (Y0 + 0.004, Y1 - 0.004):
        p.append(box(inner, (1.72 * x, y, (Z0 + Z1) / 2), (0.25, 0.008, Z1 - Z0)))
    p.append(box(inner, (1.72 * x, mid, Z1 - 0.004), (0.25, w, 0.008)))
    # práh přes okraj podlahy: ocelový plech s rýhami a pruhy na vnější hraně, výplň pod ním
    p.append(bx(hull2, (1.72 * x, mid, 0.1), (0.28, w, 0.2), 0.01))
    p.append(bx(steel, (1.7 * x, mid, Z0 + 0.008), (0.34, w - 0.01, 0.018), 0.004))
    for k in range(6):
        p.append(box(black, (1.66 * x, Y0 + 0.12 + k * 0.155, Z0 + 0.018), (0.2, 0.025, 0.004)))
    n = 8
    for k in range(n):
        p.append(box(warn if k % 2 == 0 else black, (1.85 * x, Y0 + (k + 0.5) * w / n, Z0 + 0.02), (0.06, w / n, 0.006)))
    # horní a dolní kolejnice, po které dveře jedou dopředu (koncové dorazy)
    for z, r in ((Z1 + 0.115, 0.028), (Z0 - 0.04, 0.022)):
        p.append(bx(steel, (1.885 * x, (Y0 - 0.1 + RAIL_END) / 2, z), (0.05, RAIL_END - Y0 + 0.1, r * 2), 0.006))
        for y in (Y0 - 0.12, RAIL_END + 0.02):
            p.append(bx(hull2, (1.9 * x, y, z), (0.07, 0.05, r * 2 + 0.03), 0.008))
        for k in range(5):
            p.append(bx(hull2, (1.862 * x, Y0 + k * (RAIL_END - Y0) / 4, z), (0.035, 0.06, r * 2 + 0.02), 0.006))
    # sklopný schůdek pod prahem: rošt na dvou ramenech
    sy = mid - 0.08
    p.append(bx(steel, (2.06 * x, sy, 0.1), (0.26, 0.62, 0.025), 0.006))
    for k in range(5):
        p.append(box(black, (2.06 * x, sy - 0.24 + k * 0.12, 0.113), (0.2, 0.05, 0.004)))
    p.append(box(warn, (2.185 * x, sy, 0.112), (0.012, 0.6, 0.012)))
    for y in (sy - 0.27, sy + 0.27):
        p.append(tb(steel, (1.86 * x, y, 0.18), (2.0 * x, y, 0.1), 0.014, 6))
    # madla: venku za otvorem (svislé, na distančních patkách) a uvnitř u zárubně
    for xo, yy in ((1.9, Y0 - 0.17), (1.5, Y0 - 0.1)):
        p.append(tb(steel, (xo * x, yy, 0.85), (xo * x, yy, 1.75), 0.016, 8))
        for z in (0.88, 1.72):
            p.append(tb(steel, (xo * x, yy, z), ((xo - 0.05) * x if xo > 1.7 else (xo + 0.06) * x, yy, z), 0.012, 6))
    # kontrolka nad otvorem uvnitř (pouzdro + červené sklíčko) a výstražný pruh nad ním venku
    p.append(bx(hull2, (1.565 * x, mid, Z1 + 0.22), (0.03, 0.24, 0.09), 0.008))
    p.append(box(M["redl"], (1.548 * x, mid, Z1 + 0.22), (0.006, 0.18, 0.05)))
    for k in range(9):
        p.append(box(warn if k % 2 == 0 else black, (1.848 * x, Y0 + 0.04 + k * 0.105, Z1 + 0.2), (0.006, 0.105, 0.05)))
    p.append(box(M["stencil"], (1.848 * x, mid, Z1 + 0.3), (0.006, 0.5, 0.05)))
    return p

def door(x, M, name):
    """Posuvné dveře (zavřené), počátek ve středu; vnější plech, vnitřní obložení, okénko, madla, vozíky."""
    hull, hull2, steel, warn, black = M["hull"], M["dark"], M["steel"], M["warn"], M["black"]
    p = []
    mid = (Y0 + Y1) / 2
    zc = (Z0 + Z1) / 2 + 0.02
    W, H = Y1 - Y0 + 0.07, Z1 - Z0 + 0.07
    p.append(bx(hull, (DX * x, mid, zc), (0.045, W, H), 0.014, seg=2))
    p.append(bx(M["inner"], ((DX - 0.03) * x, mid, zc), (0.02, W - 0.1, H - 0.12), 0.006))      # vnitřní obložení
    # lisované žebro (vnější), švy panelu, nýty po obvodu
    p.append(bx(hull, ((DX + 0.026) * x, mid, zc - 0.25), (0.012, W - 0.22, 0.9), 0.004))
    for z in (zc - 0.72, zc + 0.28):
        p.append(box(hull2, ((DX + 0.023) * x, mid, z), (0.006, W - 0.06, 0.016)))
    for k in range(9):
        y = Y0 - 0.02 + k * (W - 0.06) / 8
        for z in (Z0 + 0.03, Z1 + 0.05):
            p.append(screw(M["steel"], ((DX + 0.024) * x, y, z), 0.008))
    # okénko se zaobleným rámem a pryží
    wz = zc + 0.55
    p.append(bx(black, ((DX + 0.012) * x, mid, wz), (0.03, 0.42, 0.36), 0.03))
    p.append(bx(M["glass"], ((DX + 0.022) * x, mid, wz), (0.02, 0.34, 0.28), 0.02))
    p.append(bx(hull2, ((DX + 0.027) * x, mid, wz), (0.008, 0.46, 0.4), 0.004))
    p.append(bx(M["glass"], ((DX - 0.04) * x, mid, wz), (0.01, 0.34, 0.28), 0.02))           # zevnitř
    # vnější madlo v prohlubni, zámek; vnitřní páka
    hy = Y1 - 0.14
    p.append(bx(black, ((DX + 0.02) * x, hy, zc - 0.02), (0.012, 0.09, 0.3), 0.01))
    p.append(tb(steel, ((DX + 0.035) * x, hy, zc - 0.13), ((DX + 0.035) * x, hy, zc + 0.09), 0.014, 8))
    p.append(disc(steel, ((DX + 0.026) * x, hy, zc + 0.2), 0.025, 0.012, 'x', verts=10))
    p.append(bx(steel, ((DX - 0.055) * x, hy, zc), (0.025, 0.04, 0.2), 0.006))
    p.append(bx(steel, ((DX - 0.07) * x, hy - 0.06, zc + 0.08), (0.02, 0.14, 0.035), 0.006))
    # žlutočerný pruh na náběžné hraně (dopředu) a šipka „posunout“ nad madlem
    for k in range(8):
        p.append(box(warn if k % 2 == 0 else black, ((DX + 0.024) * x, Y1 + 0.005, Z0 + 0.12 + k * 0.24), (0.006, 0.05, 0.24)))
    for k in range(3):
        p.append(box(M["stencil"], ((DX + 0.024) * x, hy - 0.2 + k * 0.05, zc + 0.36 - abs(k - 1) * 0.02), (0.005, 0.04, 0.02)))
    p.append(box(M["stencil"], ((DX + 0.024) * x, hy - 0.26, zc + 0.36), (0.005, 0.14, 0.012)))
    # vozíky nahoře (kladky do horní kolejnice) a vodítko dole
    for y in (Y0 + 0.14, Y1 - 0.14):
        p.append(bx(hull2, ((DX - 0.005) * x, y, Z1 + 0.075), (0.03, 0.14, 0.06), 0.008))
        p.append(disc(steel, ((DX - 0.02) * x, y, Z1 + 0.115), 0.03, 0.025, 'x', verts=10))
    p.append(bx(steel, ((DX - 0.02) * x, mid, Z0 - 0.025), (0.02, W - 0.3, 0.03), 0.005))
    o = join(p, name)
    origin_at(o, (DX * x, mid, zc))
    return o
