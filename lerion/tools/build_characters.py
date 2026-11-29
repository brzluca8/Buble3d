"""Original low-poly characters and props for Etapa 4.2, built with the in-house GLB pipeline.

Every part is its own node so the game can pivot it about a joint (rigid-part rig).
There is no skeleton: Godot animates the parts procedurally and through keyframe clips
(see scripts/board/lerik_animator.gd). A skinned model can replace these files later as long
as it keeps the node names.

    python3 tools/build_characters.py
"""
import math
import random
from pathlib import Path
import build_art as art
from build_art import Mesh, box, lathe, pebble, profile_solid

art.OUT = Path(__file__).resolve().parents[1] / 'assets' / 'board'


def slab(m, outline, z, depth, color):
    """Extruded flat shape visible from both sides (ears, wings, scarf ends)."""
    profile_solid(m, outline, z, depth, color)
    m.face([(x, y, z) for x, y in outline][::-1], color)
    m.face([(x, y, z - depth) for x, y in outline], color)
    m.face([(x, y, z - depth) for x, y in outline][::-1], color)


def quad2(m, points, color):
    """A quad visible from both sides."""
    m.face(points, color)
    m.face(points[::-1], color)


# ---- Etapa 4.7.1A primitives: smooth-ish low-poly volumes painted per face -------------------

def ellipsoid(m, c, r, paint, seg=16, rings=10, deform=None):
    """Ellipsoid centred at c with radii r=(rx, ry, rz). `paint(point, normal)` returns the colour of
    each face from its centre, so markings (cream muzzle, spots) follow the surface exactly.
    `deform(x, y, z)` may push the unit-sphere point before scaling (cheeks, flat top)."""
    cx, cy, cz = c
    rx, ry, rz = r
    grid = []
    for i in range(rings + 1):
        v = math.pi*i/rings
        row = []
        for j in range(seg):
            u = 2*math.pi*j/seg
            x, y, z = math.sin(v)*math.sin(u), math.cos(v), math.sin(v)*math.cos(u)
            if deform:
                x, y, z = deform(x, y, z)
            row.append((cx + rx*x, cy + ry*y, cz + rz*z))
        grid.append(row)
    for i in range(rings):
        for j in range(seg):
            k = (j + 1) % seg
            a, b, cc, d = grid[i][j], grid[i][k], grid[i+1][k], grid[i+1][j]
            pts = [a, d, cc, b] if i not in (0, rings - 1) else ([a, d, cc] if i == 0 else [a, d, b])
            mid = tuple(sum(q[n] for q in pts)/len(pts) for n in range(3))
            nrm = ((mid[0]-cx)/rx, (mid[1]-cy)/ry, (mid[2]-cz)/rz)
            m.face(pts, paint(mid, nrm))


def solid(color):
    return lambda p, n: color


def tube(m, path, radii, colors, sides=8):
    """Rings along a polyline (tail, limbs). One colour per segment."""
    def frame(i):
        a = path[max(0, i-1)]
        b = path[min(len(path)-1, i+1)]
        t = [b[k]-a[k] for k in range(3)]
        ln = math.sqrt(sum(x*x for x in t)) or 1
        t = [x/ln for x in t]
        up = (1, 0, 0) if abs(t[0]) < .9 else (0, 1, 0)
        u = [up[1]*t[2]-up[2]*t[1], up[2]*t[0]-up[0]*t[2], up[0]*t[1]-up[1]*t[0]]
        lu = math.sqrt(sum(x*x for x in u))
        u = [x/lu for x in u]
        w = [t[1]*u[2]-t[2]*u[1], t[2]*u[0]-t[0]*u[2], t[0]*u[1]-t[1]*u[0]]
        return u, w
    rings = []
    for i, p in enumerate(path):
        u, w = frame(i)
        r = radii[i]
        rings.append([tuple(p[k] + r*(math.cos(a)*u[k] + math.sin(a)*w[k]) for k in range(3))
                      for a in [2*math.pi*j/sides for j in range(sides)]])
    for i in range(len(rings)-1):
        for j in range(sides):
            k = (j+1) % sides
            m.face([rings[i][j], rings[i][k], rings[i+1][k], rings[i+1][j]], colors[i])
    m.face(rings[0], colors[0])
    m.face(rings[-1][::-1], colors[-1])


def disc(m, c, r, color, normal=(0, 0, 1), sides=12, ry=None):
    """Flat round disc facing `normal` (+Z or a tilted direction in the YZ plane)."""
    cx, cy, cz = c
    ny, nz = normal[1], normal[2]
    ry = ry or r
    pts = []
    for j in range(sides):
        a = 2*math.pi*j/sides
        x, y = r*math.cos(a), ry*math.sin(a)
        # rotate (x, y, 0) so that +Z maps to (0, ny, nz)
        pts.append((cx + x, cy + y*nz, cz - y*ny))
    m.face(pts, color)


def band(m, cy, rx, rz, height, color, cz=0.0, seg=22, out=.0):
    """Elliptic strap hugging a head (goggles strap): outer wall, inner wall, top and bottom rims."""
    rings = []
    for k, (y, grow) in enumerate([(cy, out), (cy + height, out), (cy + height, out - .018), (cy, out - .018)]):
        rings.append([((rx + grow)*math.sin(2*math.pi*j/seg), y, cz + (rz + grow)*math.cos(2*math.pi*j/seg)) for j in range(seg)])
    # The inner wall lies inside the head and is never seen, so it is not built.
    for a, b in [(0, 1), (1, 2), (3, 0)]:
        for j in range(seg):
            k = (j + 1) % seg
            quad = [rings[a][j], rings[a][k], rings[b][k], rings[b][j]]
            m.face(quad, color)
            m.face(quad[::-1], color)


def decal(m, point, normal, w, h, color, sides=7, lift=.004, spin=0.0):
    """A small flat patch lying on a surface (spots, marks): follows the surface, never floats."""
    nl = math.sqrt(sum(v*v for v in normal))
    n = [v/nl for v in normal]
    up = (0, 1, 0) if abs(n[1]) < .9 else (0, 0, 1)
    u = [up[1]*n[2]-up[2]*n[1], up[2]*n[0]-up[0]*n[2], up[0]*n[1]-up[1]*n[0]]
    ul = math.sqrt(sum(v*v for v in u))
    u = [v/ul for v in u]
    v = [n[1]*u[2]-n[2]*u[1], n[2]*u[0]-n[0]*u[2], n[0]*u[1]-n[1]*u[0]]
    c = [point[k] + n[k]*lift for k in range(3)]
    pts = []
    for j in range(sides):
        a = spin + 2*math.pi*j/sides
        wob = 1 + .18*math.sin(3*a + spin*2)
        x, y = math.cos(a)*w*wob, math.sin(a)*h*wob
        pts.append(tuple(c[k] + x*u[k] + y*v[k] for k in range(3)))
    m.face(pts, color)


def lerik():
    """Lerik, Etapa 4.7.1A: rebuilt after the six-view reference sheet (no backpack).
    Big expressive head (wide top, cream cheek ruffs and muzzle, painted spots), aviator goggles on
    the forehead, red bandana, cream shirt with a brown vest and gold paw badge, blue shorts, belt with
    a gold buckle, brown gloves and boots, a striped tail curling up, and an optional lantern.
    Model space: feet at y = 0, facing +Z, about 1.62 tall before the board's 1.2 scale."""
    art.rng = random.Random(9101)
    # Polish 4.7.1A: the static bandana ring is part of the torso and the smile line part of the head
    # (two draw calls fewer); only parts that move on their own are separate nodes.
    names = ['Trunchi', 'CapatEsarfa', 'Cap', 'Ochi', 'Pupile', 'Pleoape', 'SprancenaStanga', 'SprancenaDreapta', 'GuraDeschisa',
             'Ochelari', 'CureaOchelari', 'UrecheStanga', 'UrecheDreapta', 'Coada', 'PiciorStang', 'PiciorDrept', 'BratStang', 'BratDrept', 'ManaStanga', 'ManaDreapta', 'Felinar']
    parts = {name: Mesh() for name in names}
    parts['Esarfa'] = parts['Trunchi']
    parts['Gura'] = parts['Cap']
    FUR, FUR_D, CREAM, SPOT, DARK = 'f08a2a', 'd9741e', 'fbe9d2', '8a4a22', '4a2a1c'
    PINK, SHIRT, VEST, VEST_D = 'f2b2a8', 'f1dcc0', '7a4a2a', '5c3620'
    RED, RED_D, BLUE, BLUE_D, GOLD = 'd8332a', 'b02620', '3d679a', '2f527c', 'f1b52c'
    BOOT, BOOT_D, GLOVE, METAL, LENS = '7a4a2c', '553220', '6e4128', '9aa3ab', '58c8f0'

    # ---- Legs: boots, a little orange shin, blue shorts leg ----------------------------------
    for side, name in [(-1, 'PiciorStang'), (1, 'PiciorDrept')]:
        leg = parts[name]
        x = side*.115
        ellipsoid(leg, (x, .055, .045), (.095, .06, .13), lambda p, n: BOOT_D if p[1] < .03 else BOOT, 10, 6)
        tube(leg, [(x, .05, 0), (x, .17, 0)], [.085, .09], [BOOT], 10)
        tube(leg, [(x, .17, 0), (x, .19, 0)], [.098, .098], [BOOT_D], 10)               # boot cuff
        tube(leg, [(x, .185, 0), (x, .235, 0)], [.065, .07], [FUR], 8)                 # shin
        tube(leg, [(x, .225, 0), (x, .34, 0)], [.095, .105], [BLUE], 10)              # shorts leg
        tube(leg, [(x, .225, 0), (x, .24, 0)], [.1, .1], [BLUE_D], 10)                # hem
    # ---- Body: shorts, shirt, vest, belt, badge ------------------------------------------------
    body = parts['Trunchi']
    ellipsoid(body, (0, .36, 0), (.2, .09, .16), solid(BLUE), 12, 6)                   # seat
    def torso_paint(p, n):
        ang = math.degrees(math.atan2(p[0], p[2]))
        if p[1] < .41:
            return BLUE
        if abs(ang) < 24 and n[2] > 0:
            return SHIRT
        return VEST if p[1] > .44 else VEST_D
    ellipsoid(body, (0, .56, 0), (.21, .22, .165), torso_paint, 14, 8,
              deform=lambda x, y, z: (x*(1 + .08*y), y, z*(1 - .05*y)))
    tube(body, [(0, .4, 0), (0, .45, 0)], [.205, .205], [VEST_D], 14)                   # belt
    box(body, 0, .395, .19, .09, .065, .03, GOLD, bevel=.012)                           # buckle
    box(body, 0, .41, .2, .045, .03, .02, VEST_D, bevel=.006)
    # vest edges (darker lapels) and the shirt buttons
    for side in (-1, 1):
        box(body, side*.07, .47, .14, .025, .24, .03, VEST_D, yaw=side*.35, bevel=.008)
    for y in (.5, .58):
        box(body, 0, y, .17, .022, .022, .02, VEST_D, bevel=.006)
    # gold paw badge on the left chest
    ellipsoid(body, (.1, .62, .15), (.04, .04, .02), solid(GOLD), 10, 5)
    ellipsoid(body, (.1, .612, .168), (.014, .012, .006), solid(SPOT), 6, 3)
    for dx, dy in [(-.016, .015), (0, .022), (.016, .015)]:
        ellipsoid(body, (.1+dx, .612+dy, .166), (.006, .007, .004), solid(SPOT), 5, 3)
    # ---- Bandana: a ring at the neck and the hanging point (animated) --------------------------
    tube(parts['Esarfa'], [(0, .71, -.005), (0, .79, 0)], [.17, .15], [RED], 14)
    ellipsoid(parts['Esarfa'], (0, .72, .12), (.075, .05, .05), solid(RED_D), 8, 4)    # knot
    point = parts['CapatEsarfa']
    slab(point, [(-.13, .74), (.13, .74), (0, .55)], .2, .035, RED)
    slab(point, [(-.08, .73), (.08, .73), (0, .62)], .205, .006, RED_D)
    # ---- Arms: short cream sleeve, orange arm, big brown glove -------------------------------------
    # Upper arm (BratX, can stretch for cartoon reaches) and hand (ManaX: forearm, cuff, glove).
    # The round short sleeve sits on the torso around the shoulder joint, so it fits every pose.
    for side, name, hand in [(-1, 'BratStang', 'ManaStanga'), (1, 'BratDrept', 'ManaDreapta')]:
        sx = side*.25
        ellipsoid(body, (sx, .66, 0), (.088, .078, .088), solid(SHIRT), 10, 5)            # sleeve
        # Polish: arms 3.5 cm longer (the gloves reach below the belt, as in the reference sheet).
        dy = -.035
        tube(parts[name], [(sx, .66, 0), (sx + side*.02, .53 + dy, .006)], [.062, .06], [FUR], 9)
        mano = parts[hand]
        tube(mano, [(sx + side*.018, .545 + dy, .006), (sx + side*.035, .48 + dy, .01)], [.06, .058], [FUR], 9)
        tube(mano, [(sx + side*.035, .495 + dy, .01), (sx + side*.038, .455 + dy, .012)], [.072, .075], [BOOT_D], 9)  # cuff
        ellipsoid(mano, (sx + side*.042, .405 + dy, .022), (.082, .076, .08), solid(GLOVE), 12, 6)          # glove
        ellipsoid(mano, (sx + side*.0, .43 + dy, .075), (.03, .034, .03), solid(GLOVE), 8, 4)             # thumb
    # ---- Head ---------------------------------------------------------------------------------
    head = parts['Cap']
    HC = (0, 1.06, 0)
    spots = [(.0, 1.33, -.05), (.1, 1.31, .05), (-.1, 1.31, .06), (.16, 1.27, -.1), (-.17, 1.26, -.12), (.05, 1.3, -.17),
             (-.06, 1.28, -.2), (.2, 1.17, -.18), (-.21, 1.16, -.17), (.1, 1.15, -.26), (-.11, 1.14, -.27),
             (.25, 1.07, .12), (-.25, 1.07, .12), (.27, 1.02, .02), (-.27, 1.01, .0),
             (0, 1.12, -.29), (.15, 1.05, -.25), (-.15, 1.04, -.25)]
    def head_paint(p, n):
        x, y, z = p
        # cream lower face: muzzle, chin and cheeks (front, below the eyes)
        if z > .05 and y < 1.0 - .55*max(0, abs(x) - .1) and n[2] > -.1:
            return CREAM
        if y < .88 and z > -.05:
            return CREAM
        return FUR if n[1] > -.55 else FUR_D
    def head_shape(x, y, z):
        # wider at the top and the cheeks, flatter at the back, a fuller jaw
        k = 1 + .1*max(0, y) + .14*max(0, -y)*(1 - abs(z))
        return x*k, y*(.97 if y > 0 else 1), z*(1.04 if z > 0 else .9)
    HR = (.32, .27, .285)
    ellipsoid(head, HC, HR, head_paint, 20, 12, deform=head_shape)
    def on_head(d):
        """Surface point and normal of the head for a direction d (same deform as the mesh)."""
        l = math.sqrt(sum(q*q for q in d))
        x, y, z = head_shape(*(q/l for q in d))
        p = (HC[0] + HR[0]*x, HC[1] + HR[1]*y, HC[2] + HR[2]*z)
        return p, ((p[0]-HC[0])/HR[0]**2, (p[1]-HC[1])/HR[1]**2, (p[2]-HC[2])/HR[2]**2)
    rs = random.Random(47)
    for d in spots:
        dd = (d[0]-HC[0], d[1]-HC[1], d[2]-HC[2])
        pt, nn = on_head(dd)
        size = .018 + rs.random()*.012
        decal(head, pt, nn, size, size*(.7 + rs.random()*.5), SPOT, 7, .004, rs.random()*3)
    for dx, dy, w in [(-.05, .25, .011), (0, .262, .013), (.05, .25, .011)]:
        pt, nn = on_head((dx, dy, .17))
        decal(head, pt, nn, w, .026, SPOT, 6, .004, 0.0)
    # muzzle (cream), chin, nose and the little forehead marks
    MUZZLE = 'fff7ec'
    ellipsoid(head, (0, .952, .215), (.13, .088, .105), solid(MUZZLE), 12, 6)
    ellipsoid(head, (0, .9, .18), (.08, .05, .07), solid(MUZZLE), 10, 5)
    ellipsoid(head, (0, .995, .305), (.042, .028, .026), solid(PINK), 10, 5)         # nose
    ellipsoid(head, (0, 1.004, .318), (.018, .008, .01), solid('ffd9d2'), 6, 3)       # nose shine
    # lynx sideburns: layered cream tufts that hang down and out from the jaw (the lynx's "beard"),
    # one orange tuft behind them, and a dark cheek line; they widen the jaw in every view.
    for side in (-1, 1):
        for k, (y0, z0, ln, drop, color) in enumerate([(.99, -.02, .11, .07, FUR), (.95, .06, .15, .1, CREAM),
                                                      (.89, .07, .14, .13, CREAM), (.84, .05, .1, .12, CREAM)]):
            x0 = side*.27
            tip = (x0 + side*ln, y0 - drop)
            outline = [(x0, y0 + .045), (x0, y0 - .05), tip] if side > 0 else [(x0, y0 - .05), (x0, y0 + .045), tip]
            slab(head, outline, z0 + .045, .09, color)
        pt, nn = on_head((side*.29, -.02, .17))
        decal(head, pt, nn, .045, .011, SPOT, 6, .004, side*.35)
    # ---- Eyes: white, iris, pupil, shine; lids and brows for expressions ------------------------
    for side in (-1, 1):
        ex = side*.125
        ey = 1.055
        ellipsoid(parts['Ochi'], (ex, ey, .238), (.092, .104, .078), solid('ffffff'), 12, 7)
        ellipsoid(parts['Ochi'], (ex, ey, .232), (.099, .111, .074), solid(DARK), 12, 6)          # thin outline
        ellipsoid(parts['Pupile'], (ex + side*.004, ey - .004, .3), (.06, .07, .02), solid('8a5328'), 12, 5)
        ellipsoid(parts['Pupile'], (ex + side*.004, ey - .004, .313), (.034, .042, .012), solid('140c08'), 8, 4)
        ellipsoid(parts['Pupile'], (ex - .02, ey + .028, .322), (.017, .019, .006), solid('ffffff'), 6, 3)
        ellipsoid(parts['Pupile'], (ex + .022, ey - .03, .32), (.009, .009, .004), solid('ffffff'), 5, 3)
        # upper lid: fur-coloured shell with a dark lash rim; the rig scales it down from the brow
        ellipsoid(parts['Pleoape'], (ex, ey, .238), (.108, .12, .102), lambda p, n: DARK if p[1] < ey - .075 else FUR, 12, 7)
        # brows: short dark arcs above the eyes
        box(parts['SprancenaStanga' if side < 0 else 'SprancenaDreapta'], ex + side*.008, 1.168, .266, .1, .028, .034, DARK, yaw=0, bevel=.011)
    # ---- Mouth: smile line (closed) and the open mouth with tongue --------------------------------
    smile = parts['Gura']
    pts = [(-.075, .93), (-.04, .905), (0, .925), (.04, .905), (.075, .93)]
    for a, b in zip(pts, pts[1:]):
        mx, my = (a[0] + b[0])/2, (a[1] + b[1])/2
        ang = math.atan2(b[1] - a[1], b[0] - a[0])
        ln = math.hypot(b[0] - a[0], b[1] - a[1]) + .012
        cx, cy = math.cos(ang)*ln/2, math.sin(ang)*ln/2
        nx, ny = -math.sin(ang)*.007, math.cos(ang)*.007
        quad = [(mx - cx - nx, my - cy - ny, .296), (mx + cx - nx, my + cy - ny, .296),
                (mx + cx + nx, my + cy + ny, .296), (mx - cx + nx, my - cy + ny, .296)]
        smile.face(quad, DARK)
    box(smile, 0, .93, .292, .012, .045, .01, DARK, bevel=.003)                         # philtrum
    opened = parts['GuraDeschisa']
    ellipsoid(opened, (0, .895, .262), (.06, .045, .04), solid('5b1d22'), 10, 6)
    ellipsoid(opened, (0, .872, .284), (.035, .018, .016), solid('ef7d8a'), 8, 4)       # tongue
    box(opened, -.018, .918, .292, .018, .02, .01, 'ffffff', bevel=.004)                # little tooth
    # ---- Aviator goggles resting on the forehead -------------------------------------------------
    gog = parts['Ochelari']
    band(parts['CureaOchelari'], 1.255, .272, .232, .056, '6b3f22', cz=-.012, seg=18, out=.012)              # strap
    for side in (-1, 1):
        gx = side*.115
        n = (0, .5, .866)
        # brown leather cup, grey rim, blue lens with a shine (tilted up, resting on the forehead)
        tube(gog, [(gx, 1.29, .175), (gx, 1.314, .221)], [.078, .08], ['6b3f22'], 12)
        tube(gog, [(gx, 1.312, .217), (gx, 1.322, .233)], [.082, .075], [METAL], 12)
        disc(gog, (gx, 1.323, .234), .063, LENS, n, 12)
        disc(gog, (gx - .02, 1.339, .232), .018, 'dff6ff', n, 6, .012)
    box(gog, 0, 1.302, .225, .05, .025, .03, METAL, bevel=.008)                           # bridge
    # ---- Ears: tall triangles, cream-pink inside, dark tips and tufts ----------------------------
    for side, name in [(-1, 'UrecheStanga'), (1, 'UrecheDreapta')]:
        ear = parts[name]
        bx = side*.19
        top = (bx + side*.07, 1.58)
        slab(ear, [(bx - .13, 1.24), (bx + .13, 1.24), top], .025, .075, FUR)
        slab(ear, [(bx - .08, 1.28), (bx + .08, 1.28), (bx + side*.05, 1.5)], .036, .014, PINK)
        # dark tip: the upper third, wrapped over both faces
        t = .34
        lx, rx_ = bx - .13 + (top[0] - (bx - .13))*(1 - t), bx + .13 + (top[0] - (bx + .13))*(1 - t)
        ty = 1.24 + (1.58 - 1.24)*(1 - t)
        slab(ear, [(lx - .006, ty), (rx_ + .006, ty), (top[0], top[1] + .006)], .033, .091, DARK)
        slab(ear, [(top[0] - .032, 1.54), (top[0] + .032, 1.54), (top[0] + side*.015, 1.655)], .006, .045, DARK)   # tuft
    # ---- Tail: curls up behind, orange with brown stripes and a dark tip --------------------------
    path = [(0, .33, -.14), (.01, .29, -.25), (.03, .3, -.35), (.06, .36, -.42), (.08, .44, -.46), (.09, .52, -.46), (.09, .58, -.43)]
    tube(parts['Coada'], path, [.06, .07, .072, .068, .062, .054, .04], [FUR, SPOT, FUR, SPOT, FUR, DARK], 10)
    # ---- Optional lantern (hidden in normal play), hangs from the right glove ----------------------
    lamp = parts['Felinar']
    lx, ly, lz = .3, .265, .06
    box(lamp, lx, ly - .02, lz, .1, .02, .1, '3b3b40', bevel=.006)
    box(lamp, lx, ly, lz, .08, .1, .08, 'ffd35a', bevel=.01)
    for dx in (-.042, .042):
        for dz in (-.042, .042):
            box(lamp, lx + dx, ly, lz + dz, .014, .1, .014, '3b3b40', bevel=.003)
    box(lamp, lx, ly + .1, lz, .1, .025, .1, '3b3b40', bevel=.006)
    ellipsoid(lamp, (lx, ly + .14, lz), (.03, .018, .006), solid('3b3b40'), 8, 4)
    tube(lamp, [(lx, ly + .15, lz), (lx + .01, ly + .1 + .07, lz)], [.006, .006], ['3b3b40'], 5)
    art.write_glb('lerik', {name: parts[name] for name in names})


def pongo():
    """Pongo, the green builder: round body, yellow helmet with a gear, blue overalls, big hammer."""
    art.rng = random.Random(9202)
    parts = {name: Mesh() for name in ['Trunchi', 'Cap', 'Casca', 'Ochi', 'UrecheStanga', 'UrecheDreapta',
                                        'BratStang', 'BratDrept', 'Ciocan', 'PiciorStang', 'PiciorDrept']}
    body = parts['Trunchi']
    for x, name in [(-.15, 'PiciorStang'), (.15, 'PiciorDrept')]:
        pebble(parts[name], x, 0, .05, .14, .16, '5b3b2a', 8, 1.25)
        box(parts[name], x, .1, 0, .16, .16, .18, '3e63a8')
    lathe(body, 0, .22, 0, [(0, .22, '3e63a8'), (.12, .3, '4a74bd'), (.32, .27, '7fc35a'), (.42, .17, '7fc35a')], 12)
    box(body, 0, .3, .23, .26, .16, .06, '3e63a8', bevel=.02)            # bib
    box(body, 0, .2, .26, .42, .07, .08, '8a5a32', bevel=.02)            # tool belt
    box(body, .12, .18, .3, .07, .1, .05, 'c9cfd6', bevel=.01)
    for x, name in [(-.3, 'BratStang'), (.3, 'BratDrept')]:
        pebble(parts[name], x, .3, .04, .11, .25, '7fc35a', 8)
    head = parts['Cap']
    pebble(head, 0, .6, 0, .33, .46, '86cc5f', 12, .9)
    pebble(head, 0, .73, .27, .09, .1, '9bd876', 8)                       # round nose
    box(head, 0, .66, .29, .16, .04, .03, '5a2f2f', bevel=.012)          # grin
    box(head, 0, .645, .305, .06, .035, .02, 'e56b7a', bevel=.008)        # tongue
    for sign, ear in [(-1, 'UrecheStanga'), (1, 'UrecheDreapta')]:
        slab(parts[ear], [(sign*.3, .76), (sign*.3, .92), (sign*.58, .86)], .03, .06, '7fc35a')
        box(parts['Ochi'], sign*.12, .83, .27, .085, .095, .04, '2f2b30', bevel=.02)
        box(parts['Ochi'], sign*.105, .87, .29, .025, .025, .01, 'ffffff', bevel=.006)
    lathe(parts['Casca'], 0, .9, 0, [(0, .36, 'f3c33b'), (.05, .35, 'f3c33b'), (.18, .3, 'ffd65a'), (.27, .18, 'ffd65a'), (.31, 0, 'ffe07a')], 12)
    box(parts['Casca'], 0, .9, .27, .5, .04, .16, 'e7b22c', bevel=.015)   # brim
    lathe(parts['Casca'], 0, 1.04, .26, [(0, .07, 'ffffff'), (.03, .07, 'ffffff')], 8)  # gear badge
    ham = parts['Ciocan']
    box(ham, .42, .18, .06, .05, .55, .05, '8b5a33', bevel=.015)         # handle
    box(ham, .42, .7, .06, .26, .14, .16, '8e98a5', bevel=.035)          # head
    art.write_glb('pongo', parts)


def pufi():
    """Pufi, the small purple dragon: round belly, little wings, horns, curled tail."""
    art.rng = random.Random(9303)
    parts = {name: Mesh() for name in ['Trunchi', 'Cap', 'Ochi', 'AripaStanga', 'AripaDreapta', 'Coada',
                                        'BratStang', 'BratDrept', 'PiciorStang', 'PiciorDrept']}
    body = parts['Trunchi']
    lathe(body, 0, .12, 0, [(0, .2, 'a76bd6'), (.12, .3, 'b47de0'), (.32, .26, 'b47de0'), (.44, .14, 'a76bd6')], 12)
    lathe(body, 0, .16, .17, [(0, .12, 'ffe2b0'), (.16, .16, 'ffe8bf'), (.28, .09, 'ffe2b0')], 10, 0, .55)
    for x, name in [(-.15, 'PiciorStang'), (.15, 'PiciorDrept')]:
        pebble(parts[name], x, 0, .05, .11, .16, '9a5fca', 8, 1.2)
    for x, name in [(-.26, 'BratStang'), (.26, 'BratDrept')]:
        pebble(parts[name], x, .3, .1, .07, .15, 'b47de0', 7)
    head = parts['Cap']
    pebble(head, 0, .52, .02, .3, .4, 'b985e4', 12, .95)
    pebble(head, 0, .62, .25, .14, .12, 'c99af0', 10, .7)               # snout
    for sign in (-1, 1):
        pebble(head, sign*.05, .69, .33, .022, .03, '5a3478', 5)          # nostrils
        lathe(head, sign*.13, .86, -.03, [(0, .055, 'fff0c8'), (.16, 0, 'ffe39a')], 6)  # horns
        box(parts['Ochi'], sign*.12, .73, .23, .085, .1, .04, '2d2333', bevel=.02)
        box(parts['Ochi'], sign*.105, .77, .25, .025, .025, .01, 'ffffff', bevel=.006)
    for sign, wing in [(-1, 'AripaStanga'), (1, 'AripaDreapta')]:
        outline = [(sign*.2, .24), (sign*.62, .3), (sign*.5, .4), (sign*.66, .56), (sign*.4, .52), (sign*.24, .42)]
        slab(parts[wing], outline, -.1, .025, 'f39ac6')
        slab(parts[wing], [(sign*.24, .4), (sign*.62, .54), (sign*.6, .58), (sign*.22, .44)], -.08, .02, 'c26aa0')
    tail = parts['Coada']
    for i in range(5):
        a = i*.5
        pebble(tail, math.sin(a)*.12, .12+i*.03, -.24-i*.07, .08-i*.012, .12, 'a76bd6', 6)
    lathe(tail, math.sin(2.5)*.12, .27, -.6, [(0, .06, 'f0a0c8'), (.1, 0, 'f0a0c8')], 4)
    art.write_glb('pufi', parts)


def chest(kind):
    """A stylised 3D chest for the opening screen. Parts: Corp, Capac (lid, hinged at the back),
    Lacat, Interior (glow surface), and tier decorations on the lid so they move with it."""
    art.rng = random.Random({'wood': 9401, 'silver': 9402, 'gold': 9403, 'legendary': 9404, 'money': 9405}[kind])
    tone = {
        'wood':   dict(base='b5733a', light='d69455', dark='6a3a16', metal='7f8791', trim='8b919b'),
        'silver': dict(base='c8d7e6', light='f1f7ff', dark='5f7690', metal='5fe0cf', trim='9db1c6'),
        'gold':   dict(base='f4b52f', light='ffe08a', dark='a8690c', metal='d88a12', trim='fff0a8'),
        # Etapa 4.6: same body and lid as the others, new finishes only.
        'legendary': dict(base='7a3fc4', light='b48cf0', dark='3d1c6e', metal='f2c14e', trim='ffe7a3'),
        'money':  dict(base='8a5a2e', light='b07b45', dark='4e2f14', metal='3f9a5a', trim='ffd35a'),
    }[kind]
    parts = {name: Mesh() for name in ['Corp', 'Capac', 'Lacat', 'Interior']}
    body, lid = parts['Corp'], parts['Capac']
    W, D, H = 1.3, .86, .6
    box(body, 0, 0, 0, W, H, D, tone['base'], bevel=.07)
    box(body, 0, -.02, 0, W+.06, .09, D+.06, tone['dark'], bevel=.03)     # plinth
    for x in (-.43, .43):
        box(body, x, -.01, 0, .14, H+.02, D+.04, tone['metal'], bevel=.025)  # vertical bands
    if kind in ('wood', 'money'):
        for y in (.17, .34, .5):
            box(body, 0, y, D/2-.02, W-.08, .02, .04, tone['dark'], bevel=.006)   # plank seams
    else:
        box(body, 0, .44, D/2-.01, W-.12, .05, .04, tone['light'], bevel=.012)    # bevel highlight
    box(parts['Interior'], 0, H-.06, 0, W-.14, .05, D-.14, 'ffe9a8', bevel=.02)
    # Arched lid: hinge line at the back top edge (z = -D/2, y = H). Built as stacked slabs.
    steps = 7
    for i in range(steps):
        a0, a1 = math.pi*i/steps, math.pi*(i+1)/steps
        z0, z1 = -math.cos(a0)*D/2, -math.cos(a1)*D/2
        y0, y1 = H + math.sin(a0)*.32, H + math.sin(a1)*.32
        color = tone['light'] if i in (2, 3, 4) else tone['base']
        quad2(lid, [(-W/2, y0, z0), (-W/2, y1, z1), (W/2, y1, z1), (W/2, y0, z0)], color)
        quad2(lid, [(-W/2, H, z0), (-W/2, y0, z0), (-W/2, y1, z1), (-W/2, H, z1)], tone['dark'])
        quad2(lid, [(W/2, H, z0), (W/2, y0, z0), (W/2, y1, z1), (W/2, H, z1)], tone['dark'])
    for x in (-.43, .43):
        for i in range(steps):
            a0, a1 = math.pi*i/steps, math.pi*(i+1)/steps
            z0, z1 = -math.cos(a0)*(D/2+.025), -math.cos(a1)*(D/2+.025)
            y0, y1 = H + math.sin(a0)*.345, H + math.sin(a1)*.345
            quad2(lid, [(x-.07, y0, z0), (x-.07, y1, z1), (x+.07, y1, z1), (x+.07, y0, z0)], tone['metal'])
    box(lid, 0, H-.03, D/2-.02, W+.02, .07, .06, tone['dark'], bevel=.02)  # lid rim
    lock = parts['Lacat']
    box(lock, 0, .25, D/2+.02, .24, .3, .07, tone['trim'], bevel=.04)
    box(lock, 0, .3, D/2+.06, .07, .1, .03, tone['dark'], bevel=.01)
    if kind == 'silver':
        for x in (-.2, .2):
            box(lid, x, H+.27, .05, .08, .08, .08, tone['metal'], bevel=.03)      # turquoise studs
        box(lid, 0, H+.31, 0, .22, .05, .22, tone['metal'], bevel=.02)
    if kind == 'gold':
        for x, c in [(-.25, 'ff4d6d'), (0, '4dd0ff'), (.25, '6bf08f')]:
            box(lid, x, H+.3, .02, .13, .09, .13, c, bevel=.04)                    # gems
        lathe(lid, 0, H+.34, -.02, [(0, .09, 'fff0a8'), (.08, .11, 'ffd65a'), (.16, .0, 'ffe07a')], 5)  # crown spike
        for x in (-.55, .55):
            box(body, x, .2, .3, .1, .1, .1, 'ff4d6d', bevel=.04)
    if kind == 'legendary':
        for x, c in [(-.3, 'ff5fd2'), (-.1, '7fe8ff'), (.1, 'ffe07a'), (.3, '9cff8a')]:
            box(lid, x, H+.3, .02, .11, .09, .11, c, bevel=.035)                   # four gems
        lathe(lid, 0, H+.34, -.02, [(0, .1, 'ffe7a3'), (.1, .12, 'f2c14e'), (.2, .0, 'fff2c0')], 6)  # tall crown spike
        for x in (-.55, .55):
            box(body, x, .2, .3, .1, .1, .1, 'ff5fd2', bevel=.04)
            box(body, x, .42, .3, .08, .08, .08, 'f2c14e', bevel=.03)
    if kind == 'money':
        for x in (-.28, 0, .28):                                                    # coin stack on the lid
            lathe(lid, x, H+.29, .04, [(0, .1, 'ffd35a'), (.035, .1, 'f2b33a'), (.07, .0, 'ffe58a')], 8)
        box(body, 0, .25, D/2+.03, .3, .14, .03, '3f9a5a', bevel=.01)             # green money band
    art.write_glb('chest_' + kind, parts)


if __name__ == '__main__':
    import sys
    lerik()
    if 'lerik' in sys.argv[1:]:
        raise SystemExit
    pongo()
    pufi()
    for k in ('wood', 'silver', 'gold', 'legendary', 'money'):
        chest(k)
