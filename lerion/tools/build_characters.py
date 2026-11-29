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


# ---- Etapa 4.7.1 primitives: smooth-ish low-poly volumes painted per face -------------------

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


def pyramid(m, base, apex, color):
    """Small faceted spike (fangs, nose tip): a polygon base and one apex."""
    for i in range(len(base)):
        m.face([base[i], base[(i + 1) % len(base)], apex], color)
    m.face(base[::-1], color)


def merge_turned(dst, src, angle, pivot):
    """Copies the triangles of `src` into `dst`, turned by `angle` about a vertical axis through `pivot`
    (used to angle the ears outwards so they read as triangles in profile too)."""
    c, s_ = math.cos(angle), math.sin(angle)
    def turn(v, about):
        x, y, z = v[0] - about[0], v[1], v[2] - about[2]
        return (about[0] + c*x + s_*z, y, about[2] - s_*x + c*z)
    for i in range(0, len(src.indices), 3):
        ids = []
        for k in src.indices[i:i + 3]:
            pos, nrm, col = src.points[k]
            key = (tuple(round(q, 5) for q in turn(pos, pivot)), tuple(round(q, 5) for q in turn(nrm, (0, 0, 0))), col)
            if key not in dst.lookup:
                dst.lookup[key] = len(dst.points)
                dst.points.append(key)
            ids.append(dst.lookup[key])
        dst.indices.extend(ids)


def tilted(m, angle, pivot):
    """Turns every vertex of a finished mesh by `angle` about the X axis through `pivot` (normals too)."""
    c, s_ = math.cos(angle), math.sin(angle)
    def turn(v, about):
        y, z = v[1] - about[1], v[2] - about[2]
        return (v[0], round(about[1] + c*y - s_*z, 5), round(about[2] + s_*y + c*z, 5))
    m.points = [(turn(p, pivot), turn(n, (0, 0, 0)), col) for p, n, col in m.points]
    m.lookup = {key: i for i, key in enumerate(m.points)}


def shifted(m, dy):
    """Moves every vertex of a finished mesh vertically (normals unchanged)."""
    m.points = [((p[0], round(p[1] + dy, 5), p[2]), n, c) for p, n, c in m.points]
    m.lookup = {key: i for i, key in enumerate(m.points)}


def lerik():
    """Lerik, Etapa 4.7.1: rebuilt to match the reference sheet "Lerik — Râsul aventurier" (Față, 3/4
    Față, Profil, Spate, 3/4 Spate) and the user's reference model (assets_src/lerik/lerik_source.glb,
    used for proportions only). Faceted low-poly cartoon: few segments, flat faces, flat colours.
    Big round orange head with a cream lower face and cream cheek tufts, dark brow strokes and forehead
    stripes, big eyes (white, brown iris, black pupil, shine), pink nose, open smile with tongue and two
    fangs, tall ears with cream insides and dark brown tips, gold-rimmed blue goggles in brown leather on
    the forehead with a brown strap, red bandana with a white paw, cream shirt with puffy short sleeves,
    blue vest with lapels and buttons, brown belt with a gold buckle, blue shorts, orange shins, brown
    boots with a lighter cuff, big brown gloves, a striped tail with a dark tip. No backpack.
    Feet at y = 0, facing +Z, ~1.64 m before the board's 1.2 scale. Every part that moves on its own
    is a separate node (rigid-part rig, see scripts/board/lerik_pose.gd)."""
    art.rng = random.Random(4711)
    names = ['Trunchi', 'CapatEsarfa', 'Cap', 'Ochi', 'Pupile', 'PleoapaStanga', 'PleoapaDreapta', 'SprancenaStanga',
             'SprancenaDreapta', 'GuraDeschisa', 'Ochelari', 'CureaOchelari', 'UrecheStanga', 'UrecheDreapta', 'Coada',
             'PiciorStang', 'PiciorDrept', 'BratStang', 'BratDrept', 'ManaStanga', 'ManaDreapta']
    parts = {name: Mesh() for name in names}
    FUR, FUR_D, CREAM, CREAM_L, DARK = 'ef8a26', 'd2701a', 'efcf9f', 'f8e2bf', '3b2216'
    BROWN, BROWN_L, BROWN_D = '7a4424', '9b5c32', '512c16'
    RED, RED_D, BLUE, BLUE_D = 'd8302a', 'a9231d', '2f66ad', '234e88'
    GOLD, GOLD_D, LENS, LENS_L, SHIRT = 'f5b92e', 'cf8f17', '3aaae9', 'cdeffd', 'f6e2c2'
    IRIS, PUPIL, PINK, MOUTH, TONGUE = '6b3a1c', '120a06', 'e46a74', '6a1c24', 'ef7486'

    # ---- Legs: brown boots with a lighter cuff, orange shins, blue shorts ---------------------------
    for side, name in [(-1, 'PiciorStang'), (1, 'PiciorDrept')]:
        leg = parts[name]
        x = side*.115
        ellipsoid(leg, (x, .055, .045), (.1, .065, .145), lambda p, n: BROWN_D if p[1] < .03 else BROWN, 8, 4)
        tube(leg, [(x, .045, 0), (x, .175, 0)], [.096, .094], [BROWN], 8)
        tube(leg, [(x, .16, 0), (x, .205, 0)], [.108, .106], [BROWN_L], 8)            # boot cuff
        tube(leg, [(x, .2, 0), (x, .29, 0)], [.068, .074], [FUR], 7)                  # shin
        tube(leg, [(x, .275, 0), (x, .43, 0)], [.112, .118], [BLUE], 8)               # shorts leg
        tube(leg, [(x, .273, 0), (x, .29, 0)], [.115, .115], [BLUE_D], 8)             # hem
    # ---- Body: hips, cream shirt under a blue vest with lapels and buttons, belt, buckle ------------
    body = parts['Trunchi']
    ellipsoid(body, (0, .43, 0), (.205, .075, .155), solid(BLUE), 8, 4)
    ellipsoid(body, (0, .585, 0), (.2, .185, .152), lambda p, n: BLUE if n[1] > -.4 else BLUE_D, 8, 6,
              deform=lambda x, y, z: (x*(1 + .05*y), y, z))
    slab(body, [(-.05, .485), (.05, .485), (.07, .7), (-.07, .7)], .158, .04, SHIRT)            # open vest: shirt
    for side in (-1, 1):
        box(body, side*.072, .565, .148, .03, .17, .03, BLUE_D, yaw=side*.3, bevel=.009)         # vest edge
        for y in (.53, .6):
            ellipsoid(body, (side*.115, y, .145), (.016, .016, .011), solid(BROWN_L), 6, 3)      # buttons
    tube(body, [(0, .43, 0), (0, .485, 0)], [.198, .198], [BROWN], 8)                           # belt
    box(body, 0, .42, .19, .11, .08, .03, GOLD, bevel=.01)                                      # buckle
    box(body, 0, .438, .205, .056, .044, .02, BROWN_D, bevel=.005)
    for side in (-1, 1):
        ellipsoid(body, (side*.235, .7, 0), (.098, .088, .098), solid(SHIRT), 8, 4)             # puffy sleeve
    # ---- Bandana: neck ring and knot flaps; the front point (with a white paw) hangs and swings -------
    tube(body, [(0, .72, -.005), (0, .79, 0)], [.185, .158], [RED], 8)
    for side in (-1, 1):
        slab(body, [(side*.14, .78), (side*.25, .74), (side*.16, .69)] if side > 0 else [(side*.16, .69), (side*.25, .74), (side*.14, .78)], .02, .06, RED_D)
    slab(body, [(.15, .78), (-.15, .78), (0, .63)], -.165, .03, RED)                           # back point
    point = parts['CapatEsarfa']
    slab(point, [(-.19, .79), (.19, .79), (0, .57)], .2, .045, RED)
    for (cx, cy), (rx, ry) in [((0, .675), (.034, .028)), ((-.042, .714), (.013, .016)), ((-.015, .732), (.013, .016)),
                               ((.015, .732), (.013, .016)), ((.042, .714), (.013, .016))]:
        decal(point, (cx, cy, .2), (0, 0, 1), rx, ry, 'fffbf2', 8, .002, 0.0)
    # ---- Arms: orange arm (upper part stretchable), big brown gloves with a cuff ----------------------
    for side, name, hand in [(-1, 'BratStang', 'ManaStanga'), (1, 'BratDrept', 'ManaDreapta')]:
        sx = side*.24
        tube(parts[name], [(sx, .7, 0), (sx + side*.02, .55, .005)], [.068, .066], [FUR], 7)
        mano = parts[hand]
        tube(mano, [(sx + side*.018, .57, .005), (sx + side*.03, .51, .01)], [.066, .064], [FUR], 7)
        tube(mano, [(sx + side*.03, .52, .01), (sx + side*.034, .48, .012)], [.072, .076], [BROWN_D], 8)   # cuff
        ellipsoid(mano, (sx + side*.038, .43, .02), (.084, .086, .084), solid(BROWN), 8, 5)            # glove
        ellipsoid(mano, (sx - side*.014, .46, .072), (.032, .036, .032), solid(BROWN), 6, 3)          # thumb
    # ---- Head: round faceted head, cream lower face and cheeks, nose, forehead stripes ---------------
    head = parts['Cap']
    HC, HR = (0, 1.1, 0), (.37, .29, .3)
    def head_shape(x, y, z):
        f = lambda q, e: math.copysign(abs(q)**e, q)
        x, y, z = f(x, .86), f(y, .88), f(z, .9)
        return x*(1 + .12*max(0, -y)*max(0, z + .3)), y, z*(1.08 if z > 0 else .86)
    EYES = [(-.13, 1.08), (.13, 1.08)]
    def head_paint(p, n):
        x, y, z = p
        # cream lower face: cheeks and chin below the eyes, as in the sheet
        if z > -.02 and y < .99 - .5*max(0, abs(x) - .22):
            return CREAM
        return FUR if n[1] > -.5 else FUR_D
    ellipsoid(head, HC, HR, head_paint, 12, 8, deform=head_shape)
    def on_head(d):
        l = math.sqrt(sum(q*q for q in d))
        x, y, z = head_shape(*(q/l for q in d))
        pnt = (HC[0] + HR[0]*x, HC[1] + HR[1]*y, HC[2] + HR[2]*z)
        return pnt, ((pnt[0]-HC[0])/HR[0]**2, (pnt[1]-HC[1])/HR[1]**2, (pnt[2]-HC[2])/HR[2]**2)
    ellipsoid(head, (0, .955, .21), (.24, .115, .17), solid(CREAM), 10, 5)                     # cream jaw
    ellipsoid(head, (0, .99, .3), (.15, .085, .11), solid(CREAM_L), 8, 5)                     # muzzle
    pyramid(head, [(-.045, 1.055, .375), (.045, 1.055, .375), (.03, 1.038, .397), (-.03, 1.038, .397)], (0, 1.012, .395), PINK)  # nose
    for dx, dy, w, h in [(-.05, .24, .014, .04), (0, .255, .016, .045), (.05, .24, .014, .04)]:
        pnt, nn = on_head((dx, dy, .2))
        decal(head, pnt, nn, w, h, DARK, 5, .004, 0.0)                                      # forehead stripes
    # cheeks: a wide cream jaw that ends in a pointed tuft per side (orange above, cream below)
    for side in (-1, 1):
        ellipsoid(head, (side*.25, .965, .1), (.14, .1, .14), solid(CREAM), 8, 4)
        for (y0, y1, ax, ay, col) in [(1.04, .97, .47, .955, FUR), (.97, .9, .44, .875, CREAM)]:
            bx = side*.3
            base = [(bx, y0, .14), (bx, y1, .14), (bx, y1, -.02), (bx, y0, -.02)]
            if side > 0:
                base = base[::-1]
            pyramid(head, base, (side*ax, ay, .04), col)
    # ---- Eyes: white, brown iris, pupil, shine; orange lids; thick dark brows ----------------------------
    for side, (ex, ey) in zip((-1, 1), EYES):
        ellipsoid(parts['Ochi'], (ex, ey, .25), (.085, .1, .062), solid('fffbf2'), 10, 6)
        ellipsoid(parts['Ochi'], (ex, ey + .002, .232), (.097, .113, .062), solid(DARK), 10, 6)  # outline
        ellipsoid(parts['Pupile'], (ex + side*.006, ey - .008, .3), (.064, .078, .016), solid(IRIS), 10, 5)
        ellipsoid(parts['Pupile'], (ex + side*.006, ey - .01, .312), (.034, .042, .01), solid(PUPIL), 8, 4)
        ellipsoid(parts['Pupile'], (ex - .022, ey + .03, .32), (.022, .025, .006), solid('ffffff'), 6, 3)
        ellipsoid(parts['Pupile'], (ex + .024, ey - .034, .318), (.01, .01, .004), solid('ffffff'), 5, 3)
        lid = parts['PleoapaStanga' if side < 0 else 'PleoapaDreapta']
        ellipsoid(lid, (ex, ey, .252), (.098, .113, .09), lambda p, n, ey=ey: DARK if p[1] < ey - .07 else FUR, 10, 5)
        b = parts['SprancenaStanga' if side < 0 else 'SprancenaDreapta']
        box(b, ex + side*.01, 1.198, .27, .11, .04, .034, DARK, yaw=-side*.18, bevel=.012)
    # ---- Open mouth: dark inside, tongue, two small fangs (scaled by the rig) -------------------------
    opened = parts['GuraDeschisa']
    ellipsoid(opened, (0, .935, .362), (.085, .05, .035), solid(MOUTH), 8, 4)
    ellipsoid(opened, (0, .918, .382), (.05, .022, .016), solid(TONGUE), 6, 3)
    for side in (-1, 1):
        fx = side*.034
        pyramid(opened, [(fx - .012, .975, .388), (fx + .012, .975, .388), (fx, .975, .376)], (fx, .952, .39), 'ffffff')
    # ---- Goggles on the forehead: brown leather cups, gold rims, blue lenses; brown strap -------------
    gog = parts['Ochelari']
    for side in (-1, 1):
        gx = side*.14
        n = (0, .5, .866)
        c0, c1 = (gx, 1.3, .16), (gx, 1.33, .212)
        tube(gog, [c0, c1], [.108, .11], [BROWN], 8)                                             # leather cup
        tube(gog, [(gx, 1.327, .207), (gx, 1.338, .228)], [.108, .09], [GOLD], 8)                # gold rim
        disc(gog, (gx, 1.339, .229), .079, LENS, n, 8)
        disc(gog, (gx - .03, 1.36, .222), .025, LENS_L, n, 6, .018)
    box(gog, 0, 1.31, .222, .06, .028, .03, GOLD_D, bevel=.007)                                    # bridge
    # the strap runs from the goggles on the forehead down round the back of the head, as in the sheet
    band(parts['CureaOchelari'], 1.19, .335, .26, .07, BROWN, cz=.025, seg=12, out=.03)
    tilted(parts['CureaOchelari'], -.35, HC)
    # ---- Ears: tall triangles, cream inside, dark brown tips with a small tuft ----------------------------
    for side, name in [(-1, 'UrecheStanga'), (1, 'UrecheDreapta')]:
        ear = Mesh()
        inner, outer = side*.05, side*.39
        top = (side*.29, 1.6)
        base = [(min(inner, outer), 1.25), (max(inner, outer), 1.25)]
        slab(ear, [base[0], base[1], top], .03, .09, FUR)
        slab(ear, [(min(side*.12, side*.32), 1.29), (max(side*.12, side*.32), 1.29), (side*.27, 1.49)], .042, .012, CREAM)
        t = .27
        lx = base[0][0] + (top[0] - base[0][0])*(1 - t)
        rx = base[1][0] + (top[0] - base[1][0])*(1 - t)
        ty = 1.25 + (top[1] - 1.25)*(1 - t)
        slab(ear, [(lx - .006, ty), (rx + .006, ty), (top[0], top[1] + .008)], .036, .102, DARK)
        slab(ear, [(top[0] - .02, top[1] - .02), (top[0] + .02, top[1] - .02), (top[0] + side*.015, top[1] + .045)], .01, .04, DARK)   # tuft
        merge_turned(parts[name], ear, side*.3, (side*.2, 0, .0))
    # ---- Tail: thick, orange with brown stripes and a dark tip, curving up behind ---------------------
    path = [(0, .43, -.13), (-.04, .4, -.24), (-.1, .39, -.35), (-.17, .42, -.44), (-.22, .48, -.5), (-.25, .55, -.52)]
    tube(parts['Coada'], path, [.07, .1, .115, .115, .1, .055], [FUR, BROWN, FUR, BROWN, DARK], 8)
    art.write_glb('lerik', parts)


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
        raise SystemExit  # Etapa 4.7.1: only Lerik; Pongo, Pufi and the chests stay byte-identical
    pongo()
    pufi()
    for k in ('wood', 'silver', 'gold', 'legendary', 'money'):
        chest(k)
