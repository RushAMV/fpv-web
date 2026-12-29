"""Sculpts the soldier of scripts/people.gd. Run with Blender, then tools/soldier_mesh.gd:
   blender -b --factory-startup --python tools/make_soldier.py -- out.bin [preview.png]
Units are metres, Y up, facing -Z, arms held a little out."""
import sys, struct
import numpy as np, bpy, bmesh, openvdb
from mathutils import Matrix, Vector

args = sys.argv[sys.argv.index("--") + 1:]
V = lambda *a: np.array(a, float)
PELVIS, CHEST, HEAD, THIGH, SHIN, FOOT, UPPER, FORE, RIFLE = 0, 1, 2, 3, 5, 7, 9, 11, 13
SIDES = [(0, -1.0), (1, 1.0)]
HIP = lambda s: V(.10 * s, .96, 0)
KNEE = lambda s: V(.115 * s, .51, -.005)
ANKLE = lambda s: V(.125 * s, .08, .01)
SHOULDER = lambda s: V(.19 * s, 1.45, 0)
ELBOW = lambda s: V(.356 * s, 1.212, 0)
WRIST = lambda s: V(.511 * s, .991, 0)


def ln(p): return np.sqrt((p * p).sum(-1))
def smin(a, b, k):
    h = np.clip(.5 + .5 * (b - a) / k, 0, 1)
    return b + (a - b) * h - k * h * (1 - h)
def cap(p, a, b, ra, rb, flat=1.0):
    ab = b - a
    t = np.clip(((p - a) @ ab) / (ab @ ab), 0, 1)
    q = p - (a + t[:, None] * ab)
    if flat != 1.0: q = q * V(1, 1, flat)
    return ln(q) - (ra + (rb - ra) * t)
def box(p, c, half, r, rot=None):
    q = p - c
    if rot is not None: q = q @ rot
    q = np.abs(q) - (V(*half) - r)
    return ln(np.maximum(q, 0)) + np.minimum(q.max(-1), 0) - r
def ell(p, c, r):
    q = p - c; r = V(*r)
    k0 = ln(q / r); k1 = ln(q / (r * r)) + 1e-9
    return k0 * (k0 - 1) / k1
def rx(a): c, s = np.cos(a), np.sin(a); return np.array([[1, 0, 0], [0, c, -s], [0, s, c]])
def ry(a): c, s = np.cos(a), np.sin(a); return np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]])
def rz(a): c, s = np.cos(a), np.sin(a); return np.array([[c, -s, 0], [s, c, 0], [0, 0, 1]])
def near(x, at, wide): return np.exp(-((x - at) / wide) ** 2)
def folds(p, scale=1.0):
    x, y, z = p.T
    w = np.sin(y * 78 + 5 * np.sin(x * 21 + z * 13)) * .6 + np.sin(y * 47 - x * 60 + z * 35) * .4 + np.sin(x * 90 + y * 25 - z * 70) * .25
    return w * scale


def trousers(p):
    d = box(p, V(0, .985, .005), (.158, .10, .112), .085)
    for _, s in SIDES:
        h, k, a = HIP(s), KNEE(s), ANKLE(s)
        leg = cap(p, h + V(.004 * s, -.03, .004), k, .096, .073)
        leg = smin(leg, cap(p, k, a + V(0, .10, .004), .073, .066), .03)
        leg = smin(leg, ell(p, a + V(0, .125, .004), (.072, .045, .074)), .03)  # bloused over the boots
        amount = .0022 + .0045 * near(p[:, 1], .52, .07) + .005 * near(p[:, 1], .22, .07) + .003 * near(p[:, 1], .90, .06)
        leg = leg + folds(p) * amount
        d = smin(d, leg, .035)
        d = smin(d, box(p, V(.200 * s, .72, .005), (.017, .085, .062), .012, rz(.03 * s)), .008)
        d = np.minimum(d, box(p, V(.209 * s, .785, .005), (.016, .022, .066), .008, rz(.03 * s)))
    return d
def sweater(p):
    d = box(p, V(0, 1.27, .005), (.160, .21, .105), .09)
    d = smin(d, cap(p, V(-.14, 1.445, .01), V(.14, 1.445, .01), .075, .075), .06)
    d = smin(d, cap(p, V(0, 1.45, .012), V(0, 1.54, 0), .075, .06), .05)
    for _, s in SIDES:
        a, e, w = SHOULDER(s), ELBOW(s), WRIST(s)
        arm = smin(ell(p, a + V(.004 * s, -.012, 0), (.074, .078, .074)), cap(p, a, e, .064, .053), .04)
        arm = smin(arm, cap(p, e, w, .053, .038), .03)
        along = (p - a) @ ((w - a) / np.linalg.norm(w - a))
        arm = arm + folds(p[:, [1, 0, 2]]) * (.0016 + .0042 * near(along, .29, .06) + .003 * near(along, .50, .04) + .002 * near(along, .06, .06))
        d = smin(d, arm, .045)
    return d
def vest(p):
    x, y, z = p.T
    d = box(p, V(0, 1.285, .002), (.163, .155, .136), .05)
    d = np.maximum(d, -box(p, V(0, 1.46, -.10), (.062, .055, .2), .03))
    # Webbing: rows of raised tape on front and back.
    tape = np.clip(np.sin((y - 1.16) * 2 * np.pi / .036) * 3, -1, 1)
    d = d - .0028 * tape * (np.abs(x) < .125) * (np.abs(z) > .09)
    for _, s in SIDES:
        strap = np.minimum(cap(p, V(.092 * s, 1.40, -.118), V(.105 * s, 1.515, -.045), .030, .030, 1.0), cap(p, V(.105 * s, 1.515, -.045), V(.105 * s, 1.515, .05), .030, .030))
        strap = np.minimum(strap, cap(p, V(.105 * s, 1.515, .05), V(.095 * s, 1.40, .125), .030, .030))
        d = smin(d, strap, .012)
    return d
def pouches(p):
    d = np.full(len(p), 9.0)
    for x in (-.088, 0, .088):
        d = np.minimum(d, box(p, V(x, 1.185, -.158), (.038, .066, .026), .010))
        d = np.minimum(d, box(p, V(x, 1.238, -.163), (.040, .020, .028), .007))
    for _, s in SIDES:
        d = np.minimum(d, box(p, V(.178 * s, 1.075, -.035), (.036, .062, .056), .016, ry(.25 * s)))
        d = np.minimum(d, box(p, V(.181 * s, 1.120, -.035), (.040, .018, .060), .008, ry(.25 * s)))
        d = np.minimum(d, box(p, V(.105 * s, 1.07, .125), (.050, .060, .036), .016))
    d = np.minimum(d, box(p, V(0, 1.31, .158), (.105, .115, .030), .018))
    d = np.minimum(d, box(p, V(.10, 1.365, -.150), (.028, .040, .018), .008))
    return d
def belt(p):
    return box(p, V(0, 1.045, .003), (.170, .024, .128), .022) + .001 * np.sin(p[:, 0] * 200)
def scarf(p):
    q = (p - V(0, 1.548, -.008)) @ rx(.20)
    ring = np.sqrt((np.hypot(q[:, 0], q[:, 2] * .92) - .080) ** 2 + (q[:, 1] * .82) ** 2) - .043
    ring = ring + .006 * np.sin(np.arctan2(q[:, 0], q[:, 2]) * 3 + q[:, 1] * 110) + .003 * np.sin(q[:, 1] * 190 + q[:, 0] * 40)
    return smin(ring, ell(p, V(0, 1.505, -.105), (.075, .045, .035)), .03)
def face(p):
    d = smin(ell(p, V(0, 1.712, .004), (.076, .100, .094)), ell(p, V(0, 1.652, -.026), (.058, .062, .066)), .03)
    d = smin(d, cap(p, V(0, 1.55, .012), V(0, 1.66, .01), .056, .056), .02)
    d = smin(d, cap(p, V(0, 1.700, -.090), V(0, 1.672, -.106), .008, .013), .014)
    for s in (-1, 1): d = -smin(-d, ell(p, V(.031 * s, 1.704, -.098), (.017, .010, .014)), .010)
    return d
def cap_hat(p):
    x, y, z = p.T
    d = np.maximum(ell(p, V(0, 1.735, .004), (.091, .086, .108)), 1.728 - y)
    d = smin(d, box(p, V(0, 1.742, .004), (.090, .018, .106), .017), .008)
    q = p + np.stack([x * 0, x * x * 5.5 + (z + .1) * -.30, x * 0], -1)
    brim = np.maximum(box(q, V(0, 1.738, -.125), (.072, .0055, .062), .005), np.hypot(x, z + .055) - .128)
    return smin(d, brim, .008)
def headset(p):
    d = np.full(len(p), 9.0)
    for s in (-1, 1):
        d = np.minimum(d, box(p, V(.093 * s, 1.692, .012), (.022, .040, .032), .016))
        d = np.minimum(d, box(p, V(.106 * s, 1.692, .012), (.016, .028, .021), .010))
    q = p - V(0, 1.715, .016)
    band = np.maximum(np.maximum(np.abs(np.hypot(q[:, 0], q[:, 1]) - .104) - .006, np.abs(q[:, 2]) - .014), -q[:, 1])
    d = np.minimum(d, band)
    return np.minimum(d, np.minimum(cap(p, V(-.10, 1.672, -.01), V(-.075, 1.640, -.085), .006, .006), ell(p, V(-.062, 1.638, -.098), (.017, .011, .011))))
def gloves(p):
    d = np.full(len(p), 9.0)
    for _, s in SIDES:
        w = WRIST(s); u = (w - ELBOW(s)) / np.linalg.norm(w - ELBOW(s))
        turn = np.stack([np.cross(u, V(0, 0, 1)), u, V(0, 0, 1)], 1)
        q = (p - w) @ turn
        h = smin(cap(p, w - u * .03, w + u * .02, .043, .038), box(q, V(0, .055, 0), (.024, .044, .042), .020), .015)
        for k in range(4):
            z = -.031 + .021 * k
            h = smin(h, cap(q, V(0, .085, z), V(-.030 * s, .098, z), .0125, .0115), .006)
            h = smin(h, cap(q, V(-.030 * s, .098, z), V(-.045 * s, .072, z), .0115, .0105), .005)
        h = smin(h, cap(q, V(-.008 * s, .025, -.038), V(-.036 * s, .058, -.046), .014, .011), .010)
        d = np.minimum(d, h)
    return d
def boots(p):
    d = np.full(len(p), 9.0)
    for _, s in SIDES:
        a = ANKLE(s)
        b = smin(cap(p, a + V(0, -.01, .012), a + V(0, .10, .006), .050, .053), ell(p, V(a[0], .050, -.095), (.047, .046, .080)), .05)
        b = smin(b, box(p, V(a[0], .045, -.005), (.043, .036, .080), .032), .03)
        lace = near(p[:, 2], -.055, .035) * (np.abs(p[:, 0] - a[0]) < .026)
        b = b - .0025 * lace * np.sin((p[:, 1] - p[:, 2]) * 330)
        d = np.minimum(d, np.maximum(b, .018 - p[:, 1]))
    return d
def soles(p):
    d = np.full(len(p), 9.0)
    for _, s in SIDES:
        x = ANKLE(s)[0]
        d = np.minimum(d, np.maximum(np.minimum(cap(p, V(x, .012, -.115), V(x, .012, .042), .052, .045), 9), np.maximum(p[:, 1] - .024, -p[:, 1])))
    return d


TAN, KHAKI, GREY, BLACK = V(.56, .47, .32), V(.43, .39, .32), V(.27, .28, .31), V(.055, .055, .062)
def paint_face(p):
    x, y, z = p.T
    c = np.tile(BLACK * 1.15, (len(p), 1))
    skin = (y > 1.678) & (z < -.02)
    c[skin] = V(.64, .47, .37)
    eye = np.hypot((np.abs(x) - .031) / .015, (y - 1.703) / .0065) < 1
    c[eye & (z < -.05)] = V(.07, .05, .045)
    return c
def flat(c): return lambda p: np.tile(c, (len(p), 1))
def paint_vest(p):
    dark = np.sin((p[:, 1] - 1.16) * 2 * np.pi / .036) < -.35
    return np.where((dark & (np.abs(p[:, 2]) > .09))[:, None], TAN * .78, TAN)
# name, shape, colour, triangles, voxel, heat in a thermal camera
GROUPS = [
    ("trousers", trousers, flat(KHAKI), 1900, .006, .80), ("sweater", sweater, flat(GREY), 1700, .006, .84),
    ("vest", vest, paint_vest, 1300, .005, .62), ("pouches", pouches, flat(TAN * V(1.08, 1.08, 1.12)), 1100, .005, .52),
    ("belt", belt, flat(V(.20, .17, .12)), 200, .006, .55), ("scarf", scarf, flat(BLACK * 1.5), 500, .005, .78),
    ("face", face, paint_face, 1100, .004, 1.0), ("cap", cap_hat, flat(V(.60, .53, .42)), 520, .004, .74),
    ("headset", headset, flat(V(.10, .10, .105)), 460, .004, .60), ("gloves", gloves, flat(BLACK * 1.2), 1100, .004, .92),
    ("boots", boots, flat(V(.37, .30, .22)), 700, .005, .66), ("soles", soles, flat(V(.09, .08, .075)), 160, .005, .60),
]
BOX = (V(-.70, -.02, -.24), V(.70, 1.86, .24))


def everything(p, skip=None):
    return np.min([g[1](p) for g in GROUPS if g[0] != skip], axis=0)


def surface(shape, voxel):
    # Coarse pass first: only the part of space near the surface is worth sampling.
    axes = [np.arange(a, b, .02) for a, b in zip(*BOX)]
    pts = np.stack(np.meshgrid(*axes, indexing="ij"), -1).reshape(-1, 3)
    hit = pts[shape(pts) < .03]
    lo, hi = hit.min(0) - .025, hit.max(0) + .025
    axes = [np.arange(a, b, voxel) for a, b in zip(lo, hi)]
    pts = np.stack(np.meshgrid(*axes, indexing="ij"), -1)
    d = np.concatenate([shape(c) for c in np.array_split(pts.reshape(-1, 3), 24)]).reshape(pts.shape[:3])
    band = voxel * 3
    grid = openvdb.FloatGrid(band)
    grid.copyFromArray(np.clip(d, -band, band).astype(np.float32))
    v, quads = grid.convertToQuads(0.0)
    return v * voxel + lo, quads


def reduce(v, quads, count):
    me = bpy.data.meshes.new("m"); me.from_pydata(v.tolist(), [], quads.tolist())
    ob = bpy.data.objects.new("m", me); bpy.context.collection.objects.link(ob)
    mod = ob.modifiers.new("d", "DECIMATE"); mod.ratio = min(1.0, count / (len(quads) * 2)); mod.use_collapse_triangulate = True
    done = ob.evaluated_get(bpy.context.evaluated_depsgraph_get()).to_mesh()
    done.calc_loop_triangles()
    out = np.array([x.co[:] for x in done.vertices]), np.array([t.vertices[:] for t in done.loop_triangles])
    bpy.data.objects.remove(ob)
    return out


def slope(shape, p, e=.003):
    g = np.stack([shape(p + V(*(e * (np.arange(3) == k)))) - shape(p - V(*(e * (np.arange(3) == k)))) for k in range(3)], -1)
    return g / (ln(g)[:, None] + 1e-9)


def ramp(x, a, b):
    t = np.clip((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t)


def bones(name, p):
    """Two bones and the share of the second for every point."""
    x, y, z = p.T
    right = (x > 0).astype(int); s = np.where(x > 0, 1.0, -1.0)
    a = np.zeros(len(p), int); b = np.zeros(len(p), int); w = np.zeros(len(p))
    torso = ramp(y, 1.03, 1.22)
    if name in ("face", "cap", "headset"):
        a[:] = CHEST; b[:] = HEAD; w = ramp(y, 1.55, 1.62) if name == "face" else np.ones(len(p))
    elif name == "scarf":
        a[:] = CHEST; b[:] = HEAD; w = .55 * ramp(y, 1.53, 1.60)
    elif name in ("vest", "pouches", "belt"):
        a[:] = PELVIS; b[:] = CHEST; w = torso
    elif name in ("boots", "soles"):
        a = SHIN + right; b = FOOT + right; w = 1 - ramp(y, .07, .13)
    elif name == "gloves":
        a = FORE + right; b = a
    elif name == "trousers":
        knee = ramp(y, .57, .45); hip = ramp(y, 1.0, .87)
        low = y < .72
        a = np.where(low, THIGH + right, PELVIS); b = np.where(low, SHIN + right, THIGH + right); w = np.where(low, knee, hip)
    elif name == "sweater":
        d = V(.572, -.82, 0); d /= np.linalg.norm(d)
        t = (np.abs(x) - .19) * d[0] + (y - 1.45) * d[1]
        arm = ramp(t, -.035, .055); fore = ramp(t, .245, .335)
        inside = (np.abs(x) < .165) & (y < 1.40)
        arm[inside] = 0
        a = np.where(arm > 0, np.where(fore > 0, UPPER + right, CHEST), PELVIS)
        b = np.where(arm > 0, np.where(fore > 0, FORE + right, UPPER + right), CHEST)
        w = np.where(arm > 0, np.where(fore > 0, fore, arm), torso)
    return a, b, w


def rifle(simple):
    """Origin at the grip, muzzle along -Z."""
    v, n, c, t = [], [], [], []
    tan, dark = V(.50, .39, .25), V(.075, .075, .08)
    def add(at, size, color, rot=np.eye(3)):
        for ax in range(3):
            for s in (-1, 1):
                nn = np.zeros(3); nn[ax] = s
                u, w = np.eye(3)[(ax + 1) % 3], np.eye(3)[(ax + 2) % 3]
                i = len(v)
                for k, l in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
                    v.append(rot @ ((nn + u * k + w * l) * V(*size) / 2) + V(*at)); n.append(rot @ nn); c.append(color * (1.0 if ax != 1 or s > 0 else .8))
                t.extend([(i, i + 1, i + 2), (i, i + 2, i + 3)])
    def rod(z0, z1, y, r, color, sides=8):
        i = len(v)
        for k in range(sides):
            for z in (z0, z1):
                a = 2 * np.pi * k / sides; d = V(np.cos(a), np.sin(a), 0)
                v.append(d * r + V(0, y, z)); n.append(d); c.append(color)
        for k in range(sides):
            a, b, e, f = i + 2 * k, i + 2 * k + 1, i + 2 * ((k + 1) % sides), i + 2 * ((k + 1) % sides) + 1
            t.extend([(a, b, f), (a, f, e)])
    add((0, .062, -.075), (.044, .058, .31), tan); add((0, .068, -.315), (.046, .052, .20), tan)
    add((0, .058, .165), (.036, .040, .19), tan * .92); add((0, .036, .275), (.040, .115, .065), tan)
    add((0, .036, .314), (.038, .125, .014), dark); add((0, -.010, .012), (.030, .095, .042), dark, rx(.30))
    add((0, -.045, -.105), (.026, .155, .062), dark, rx(-.16)); rod(-.415, -.60, .066, .0095, dark); rod(-.60, -.665, .066, .015, dark)
    if not simple:
        for k in range(26): add((0, .0985, .060 - k * .0182), (.022, .008, .0095), dark)
        add((0, .092, -.17), (.026, .007, .47), dark)
        for s in (-1, 1): add((.025 * s, .068, -.32), (.006, .018, .16), dark)
        add((0, .106, -.045), (.030, .022, .060), dark); add((0, .133, -.045), (.040, .040, .052), dark); add((0, .135, -.045), (.026, .024, .056), V(.18, .10, .09))
        add((0, .010, -.355), (.026, .070, .028), dark, rx(-.10)); add((.026, .062, -.02), (.008, .020, .075), dark * .7)
        add((0, .012, -.030), (.012, .006, .058), dark); add((0, .116, -.385), (.010, .030, .010), dark)
        for s in (-1, 1): add((0, .066, -.632 + .016 * s), (.034, .010, .010), dark)
    return np.array(v), np.array(n), np.array(c), np.array(t)


def build(scale, simple):
    out = [[], [], [], [], []]; base = 0
    def push(v, n, c, k, t):
        nonlocal base
        # Godot draws clockwise faces.
        f = np.cross(v[t[:, 1]] - v[t[:, 0]], v[t[:, 2]] - v[t[:, 0]]); back = (f * n[t].sum(1)).sum(-1) > 0
        t = t.copy(); t[back] = t[back][:, ::-1]
        for o, x in zip(out, (v, n, c, k, t + base)): o.append(x)
        base += len(v)
    for name, shape, paint, count, voxel, heat in GROUPS:
        if simple and name in ("belt", "soles"): continue
        v, q = CACHE[name]
        v, t = reduce(v, q, count * scale)
        hidden = everything(v, name) < (-.045 if simple else -.012)
        t = t[~hidden[t].all(1)]
        used, t = np.unique(t, return_inverse=True); t = t.reshape(-1, 3); v = v[used]
        n = slope(shape, v, .003 if not simple else .012)
        shade = np.ones(len(v))
        for h, w in ((.015, .30), (.04, .32), (.09, .30)):
            shade -= w * np.clip(1 - everything(v + n * h) / h, 0, 1)
        c = paint(v) * np.clip(shade, .25, 1)[:, None]
        a, b, w = bones(name, v)
        warm = np.full(len(v), heat)
        if name == "face": warm = np.where((v[:, 1] > 1.678) & (v[:, 2] < -.02), 1.0, .86)
        push(v, n, c, np.stack([a, b, w, warm], -1), t)
    v, n, c, t = rifle(simple)
    push(v, n, c, np.tile(V(RIFLE, RIFLE, 0, .40), (len(v), 1)), t)
    return [np.concatenate(o) for o in out]


CACHE = {g[0]: surface(g[1], g[4]) for g in GROUPS}
meshes = [build(1.0, False), build(.13, True)]
with open(args[0], "wb") as f:
    for v, n, c, k, t in meshes:
        f.write(struct.pack("<II", len(v), len(t)))
        for x in (v, n, c, k): f.write(x.astype("<f4").tobytes())
        f.write(t.astype("<i4").tobytes())
        print("SOLDIER", len(v), "points", len(t), "triangles")

if len(args) > 1:
    scene = bpy.context.scene
    for ob in list(bpy.data.objects): bpy.data.objects.remove(ob)
    def show(m, dx, turn):
        v, n, c, k, t = m; v = v.copy()
        gun = k[:, 0] == RIFLE; v[gun] = v[gun] + V(.0, 1.15, -.45)
        me = bpy.data.meshes.new("s"); me.from_pydata([(x, -z, y) for x, y, z in v], [], t[:, ::-1].tolist())
        me.normals_split_custom_set_from_vertices([(x, -z, y) for x, y, z in n])
        col = me.color_attributes.new("c", "FLOAT_COLOR", "POINT")
        col.data.foreach_set("color", np.concatenate([c ** 2.2, np.ones((len(c), 1))], 1).astype(np.float32).ravel())
        mat = bpy.data.materials.new("m"); mat.use_nodes = True
        a = mat.node_tree.nodes.new("ShaderNodeVertexColor"); a.layer_name = "c"
        mat.node_tree.links.new(a.outputs[0], mat.node_tree.nodes["Principled BSDF"].inputs["Base Color"])
        mat.node_tree.nodes["Principled BSDF"].inputs["Roughness"].default_value = .85
        me.materials.append(mat)
        ob = bpy.data.objects.new("s", me); ob.location.x = dx; ob.rotation_euler.z = turn; bpy.context.collection.objects.link(ob)
    show(meshes[0], -1.5, np.pi - .5); show(meshes[0], 0, .6); show(meshes[1], 1.4, np.pi - .5)
    cam = bpy.data.objects.new("c", bpy.data.cameras.new("c")); cam.location = (0, -6.2, 1.25); cam.rotation_euler = (np.pi / 2 - .05, 0, 0); cam.data.lens = 48
    bpy.context.collection.objects.link(cam); scene.camera = cam
    sun = bpy.data.objects.new("l", bpy.data.lights.new("l", "SUN")); sun.data.energy = 3.5; sun.rotation_euler = (.8, .3, .4); bpy.context.collection.objects.link(sun)
    scene.world = bpy.data.worlds.new("w"); scene.world.use_nodes = True; scene.world.node_tree.nodes["Background"].inputs[0].default_value = (.35, .42, .5, 1)
    scene.render.engine = "CYCLES"; scene.cycles.samples = 24; scene.cycles.use_denoising = True
    scene.render.resolution_x, scene.render.resolution_y = 1500, 800; scene.render.filepath = args[1]
    bpy.ops.render.render(write_still=True)
