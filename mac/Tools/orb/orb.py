"""The orb, drawn with exact geometry.

Every opening (eyes, mouth) is one merged shape: the eye's oval cut by its lids, with rounded corners. Outlines are
grown out of that shape, so they are the same thickness all the way round. Lines taper like a brush stroke. The face
is the disc with the openings removed, so nothing is painted over anything else and nothing leaks through.

Run with the scratch venv that has shapely:  <venv>/bin/python orb.py  -> writes sheet2.html
"""
import math
from shapely.geometry import Polygon, Point, LineString, MultiPolygon, GeometryCollection
from shapely.ops import unary_union
from shapely import affinity

BLUE = "#007BFF"
INK = "#0046B0"      # outlines round openings, closed eyes, mouth lines
CREASE = "#0062D6"   # lid folds
BLUSH = "#3D9AFF"
TONGUE = "#1A66D6"
RIM = "#86C2FF"      # light along the top edge
WHITE = "#EEF3FA"

ROUND = dict(join_style="round", quad_segs=48)
CAP = dict(cap_style="round", join_style="round", quad_segs=48)

CX, CY, R = 80.0, 80.0, 50.0
FACE_IN = 46.6        # openings stop this far from the centre, so a blue rim always remains
FRAME_W = 2.3         # outline thickness round openings
FILLET = 6.0          # corner rounding where a lid meets the oval: soft, never a kink
FEATURE_STRETCH = .5  # how much of the body's squash and stretch the face follows
OPEN = dict(l=-1.5, c=-1.5, r=-1.5)
OPENLO = dict(l=1.5, c=1.5, r=1.5)


# ---------- primitives ----------

def ellipse(cx, cy, rx, ry, n=720):
    return Polygon([(cx + rx * math.cos(2 * math.pi * i / n), cy + ry * math.sin(2 * math.pi * i / n)) for i in range(n)])


def quad(p0, c, p1, n=160):
    pts = []
    for i in range(n + 1):
        t = i / n
        pts.append(((1 - t) ** 2 * p0[0] + 2 * t * (1 - t) * c[0] + t * t * p1[0],
                    (1 - t) ** 2 * p0[1] + 2 * t * (1 - t) * c[1] + t * t * p1[1]))
    return pts


def cubic(p0, c0, c1, p1, n=160):
    pts = []
    for i in range(n + 1):
        t = i / n
        a, b, c, d = (1 - t) ** 3, 3 * t * (1 - t) ** 2, 3 * t * t * (1 - t), t ** 3
        pts.append((a * p0[0] + b * c0[0] + c * c1[0] + d * p1[0], a * p0[1] + b * c0[1] + c * c1[1] + d * p1[1]))
    return pts


def resample(pts, step=0.2):
    """Even spacing along a polyline, so tapers and offsets are smooth."""
    ls = LineString(pts)
    n = max(2, int(ls.length / step))
    return [ls.interpolate(ls.length * i / n).coords[0] for i in range(n + 1)]


def tapered(pts, wmax, wend=0.7, power=0.75):
    """A brush stroke along pts: full width in the middle, narrowing to rounded tips."""
    pts = resample(pts)
    n = len(pts)
    left, right = [], []
    for i, (x, y) in enumerate(pts):
        a = pts[max(0, i - 1)]
        b = pts[min(n - 1, i + 1)]
        dx, dy = b[0] - a[0], b[1] - a[1]
        L = math.hypot(dx, dy) or 1
        nx, ny = -dy / L, dx / L
        t = i / (n - 1)
        w = wend + (wmax - wend) * (math.sin(math.pi * t) ** power)
        left.append((x + nx * w / 2, y + ny * w / 2))
        right.append((x - nx * w / 2, y - ny * w / 2))
    poly = Polygon(left + right[::-1]).buffer(0)
    caps = [Point(pts[0]).buffer(wend / 2, quad_segs=24), Point(pts[-1]).buffer(wend / 2, quad_segs=24)]
    return unary_union([poly] + caps).buffer(0.12, **ROUND).buffer(-0.12, **ROUND)


def stroke(pts, w):
    return LineString(resample(pts)).buffer(w / 2, **CAP)


def fillet(g, r=FILLET):
    if g.is_empty:
        return g
    return g.buffer(-r, **ROUND).buffer(r, **ROUND)


def ring(g, w=FRAME_W):
    if g.is_empty:
        return g
    return g.buffer(w, **ROUND).difference(g)


# ---------- the face ----------

def lid_curve(e, rx, ry, X):
    k = (2 * e["c"] - (e["l"] + e["r"]) / 2) * ry
    return [(-X, e["l"] * ry), (-rx, e["l"] * ry)] + quad((-rx, e["l"] * ry), (0, k), (rx, e["r"] * ry))[1:-1] + \
           [(rx, e["r"] * ry), (X, e["r"] * ry)]


def place(g, e):
    return affinity.translate(affinity.rotate(g, e.get("rot", 0), origin=(0, 0)), e["cx"], e["cy"])


def eye(e):
    """Returns (opening, lines, folds) in face coordinates, before the body moves."""
    rx, ry = e["rx"], e["ry"]
    if e.get("closed"):
        c = e["closed"]
        w = rx * c.get("w", 1)
        y, a = c["y"] * ry, c["arch"]
        line = tapered(quad((-w, y), (0, y + 2 * a), (w, y)), c.get("t", 2.8) * 2.0, wend=1.1)
        folds = []
        if c.get("fold"):
            fw = w * .58
            folds.append(tapered(quad((-fw, y + a - 6.2), (0, y + 2 * a - 9.5), (fw, y + a - 6.2)), 1.7, wend=.5))
        return Polygon(), [place(line, e)], [place(f, e) for f in folds]
    up, lo = e.get("up", OPEN), e.get("lo", OPENLO)
    X = rx + 24
    top = lid_curve(up, rx, ry, X)
    bot = lid_curve(lo, rx, ry, X)
    band = Polygon(top + bot[::-1]).buffer(0)
    opening = fillet(ellipse(0, 0, rx, ry).intersection(band), min(FILLET, .9 * min(rx, ry) ** 2 / max(rx, ry, 1e-6)))
    folds = []
    if up["c"] > -.75:
        k = (2 * up["c"] - (up["l"] + up["r"]) / 2) * ry
        full = quad((-rx, up["l"] * ry), (0, k), (rx, up["r"] * ry), n=400)
        seg = [(x, y - 6.4) for (x, y) in full if abs(x) <= rx * .64]
        folds.append(tapered(seg, 1.8, wend=.5))
    return place(opening, e), [], [place(f, e) for f in folds]


def mouth(m):
    """Returns (opening, solid shapes inside it, lines)."""
    if not m:
        return Polygon(), [], []
    if m["type"] == "line":
        pts = m["pts"]
        return Polygon(), [], [tapered(pts, m.get("w", 3.2), wend=1.0)]
    cx, cy, rx, ry = m["cx"], m["cy"], m["rx"], m["ry"]
    if m.get("shape") == "D":
        top = quad((cx - rx, cy), (cx, cy + 3), (cx + rx, cy))
        b1 = quad((cx + rx, cy), (cx + rx * .92, cy + ry * 1.9), (cx, cy + ry * 1.9))
        b2 = quad((cx, cy + ry * 1.9), (cx - rx * .92, cy + ry * 1.9), (cx - rx, cy))
        hole = fillet(Polygon(top + b1[1:] + b2[1:]).buffer(0), 1.8)
        bottom = cy + ry * 1.9
    else:
        hole = ellipse(cx, cy, rx, ry)
        bottom = cy + ry
    inside = []
    if m.get("tongue"):
        inside.append(ellipse(cx, bottom + 1.2, rx * .74, ry * .6).intersection(hole.buffer(-0.01)))
    return hole, inside, []


def body_transform(g, b):
    if g is None or g.is_empty:
        return g
    oy = 80 if b.get("dir") is not None else 130
    d = b.get("dir", 0) or 0
    g = affinity.rotate(g, -d, origin=(80, oy))
    g = affinity.scale(g, b.get("sx", 1), b.get("sy", 1), origin=(80, oy))
    g = affinity.rotate(g, d, origin=(80, oy))
    g = affinity.rotate(g, b.get("rot", 0), origin=(80, 80))
    return affinity.translate(g, b.get("x", 0), b.get("y", 0))


# ---------- extras round the orb ----------

def sparkle(x, y, s):
    pts = []
    for i in range(4):
        a0 = i * math.pi / 2 - math.pi / 2
        a1 = a0 + math.pi / 2
        p0 = (x + s * math.cos(a0), y + s * math.sin(a0))
        p1 = (x + s * math.cos(a1), y + s * math.sin(a1))
        pts += quad(p0, (x + s * .12 * math.cos((a0 + a1) / 2), y + s * .12 * math.sin((a0 + a1) / 2)), p1, n=40)[:-1]
    return fillet(Polygon(pts).buffer(0), s * .06)


def drop(x, y, r):
    """A water drop with its point up, centre of the round part at (x, y)."""
    tip = (x, y - r * 2.1)
    body = Point(x, y).buffer(r, quad_segs=64)
    shape = unary_union([body, Polygon([tip, (x - r * .86, y - r * .5), (x + r * .86, y - r * .5)])]).convex_hull
    return fillet(shape, .6)


def zed(x, y, s, w):
    return stroke([(x, y), (x + s, y), (x, y + s * 1.08), (x + s, y + s * 1.08)], w)


# ---------- one pose ----------

def svg_path(g):
    polys = []
    if g is None or g.is_empty:
        return ""
    if isinstance(g, Polygon):
        polys = [g]
    elif isinstance(g, (MultiPolygon, GeometryCollection)):
        polys = [p for p in g.geoms if isinstance(p, Polygon)]
    out = []
    for p in polys:
        for r in [p.exterior] + list(p.interiors):
            c = list(r.coords)
            out.append("M" + " L".join(f"{x:.3f} {y:.3f}" for x, y in c[:-1]) + "Z")
    return " ".join(out)


def pose(P, uid):
    b = P.get("body", {})
    eL = dict(cx=57, cy=80, rx=16.75, ry=29.3); eL.update(P.get("L", {}))
    eR = dict(cx=103, cy=80, rx=16.75, ry=29.3); eR.update(P.get("R", {}))
    # The body squashes and stretches fully; the face goes along only half way, so the features stay readable.
    soft_b = dict(b)
    soft_b["sx"] = 1 + (b.get("sx", 1) - 1) * FEATURE_STRETCH
    soft_b["sy"] = 1 + (b.get("sy", 1) - 1) * FEATURE_STRETCH
    full = lambda g: body_transform(g, b)
    soft = lambda g: body_transform(g, soft_b)
    disc = full(Point(CX, CY).buffer(R, quad_segs=256))
    inner = full(Point(CX, CY).buffer(FACE_IN, quad_segs=256))

    oL, linesL, foldsL = eye(eL)
    oR, linesR, foldsR = eye(eR)
    mh, inside, mlines = mouth(P.get("mouth"))
    raw = [g for g in [oL, oR, mh] if not g.is_empty]
    openings = soft(unary_union(raw)).intersection(inner) if raw else Polygon()

    # The face is cut back under the outline, so the outline's own edge is the only one round each opening.
    cut = openings if P.get("plain") else openings.buffer(FRAME_W * .5, **ROUND)
    face = disc.difference(cut) if not openings.is_empty else disc
    layers = []  # (geometry, fill)
    if not P.get("plain"):
        frames = ring(openings).intersection(disc) if not openings.is_empty else Polygon()
        lines = soft(unary_union(linesL + linesR + mlines)) if (linesL or linesR or mlines) else Polygon()
        folds = soft(unary_union(foldsL + foldsR)) if (foldsL or foldsR) else Polygon()
        blush = Polygon()
        if P.get("blush"):
            d = P["blush"]
            blush = soft(unary_union([ellipse(eL["cx"] - 3, eL["cy"] + d, 9, 4.4), ellipse(eR["cx"] + 3, eR["cy"] + d, 9, 4.4)]))
            blush = blush.difference(openings.buffer(FRAME_W + .8)).intersection(disc)
        arc = [(CX + 45.2 * math.cos(math.radians(a)), CY + 45.2 * math.sin(math.radians(a))) for a in [196 + i * .25 for i in range(int(86 / .25))]]
        rim = full(tapered(arc, 2.4, wend=.5))
        if not openings.is_empty:
            rim = rim.difference(openings.buffer(FRAME_W + 1.2, **ROUND))
        inside_g = soft(unary_union(inside)).intersection(openings) if inside else Polygon()
        layers = [(blush, BLUSH), (rim, RIM), (folds.intersection(disc), CREASE), (frames, INK),
                  (inside_g, TONGUE), (lines.intersection(disc), INK)]

    def paths(items):
        return "".join(f'<path d="{svg_path(g)}" fill="{f}" fill-rule="evenodd"/>' for g, f in items if g is not None and not g.is_empty)

    fill = BLUE if P.get("plain") else f"url(#g{uid})"
    grad = f'<radialGradient id="g{uid}" cx="36%" cy="30%" r="78%"><stop offset="0" stop-color="#2E93FF"/><stop offset=".6" stop-color="#007BFF"/><stop offset="1" stop-color="#0062D8"/></radialGradient>'
    behind = paths(P.get("behind", []))
    front = paths(P.get("front", []))
    return (f'<svg viewBox="-10 -10 180 180" width="230" height="230" shape-rendering="geometricPrecision"><defs>{grad}</defs>'
            f'{behind}<path d="{svg_path(face)}" fill="{fill}" fill-rule="evenodd"/>{paths(layers)}{front}</svg>')


# ---------- the sheet ----------

def wavy(x0, x1, y, amp, waves):
    return [(x0 + (x1 - x0) * i / 200, y + amp * math.sin(2 * math.pi * waves * i / 200)) for i in range(201)]


pop = [(tapered([(80, 15), (80, 2)], 2.8, wend=1.2), WHITE), (tapered([(48, 25), (41, 15)], 2.8, wend=1.2), WHITE),
       (tapered([(112, 25), (119, 15)], 2.8, wend=1.2), WHITE)]
sweat = [(ring(drop(136, 44, 7.2), 1.9), INK), (drop(136, 44, 7.2), "#CFE6FF"),
         (tapered(quad((131.6, 45), (131.8, 49.5), (135.4, 50.6)), 1.9, wend=.8), "#FFFFFF")]
zz = [(zed(128, 22, 12, 2.7), WHITE), (zed(146, 6, 8, 2.3), WHITE)]
sparks = [(sparkle(26, 30, 7), WHITE), (sparkle(140, 26, 5), WHITE), (sparkle(150, 58, 4), WHITE)]
speed = [(tapered([(148, 110), (164, 126)], 2.6, wend=1.1), WHITE), (tapered([(134, 130), (148, 144)], 2.6, wend=1.1), WHITE),
         (tapered([(156, 90), (168, 102)], 2.6, wend=1.1), WHITE)]
# sweat: the outline ring must sit under the fill, so order is ring, then fill, then highlight

SQUINT_L = dict(up=dict(l=-.8, c=-.52, r=-.16), lo=dict(l=.42, c=.8, r=.42))
SQUINT_R = dict(up=dict(l=-.16, c=-.52, r=-.8), lo=dict(l=.42, c=.8, r=.42))

POSES = [
    ("1. The logo", "At rest. Every move ends here.", dict(plain=True)),
    ("2. Awake", "Detail switches on when it moves", dict()),
    ("3. Looks left", "Eyes roll round the sphere", dict(L=dict(cx=49, cy=79, rx=11.6, ry=27.6, rot=4), R=dict(cx=90, cy=79, rx=15.4, ry=29), body=dict(rot=-4))),
    ("4. Looks right", "", dict(L=dict(cx=70, cy=79, rx=15.4, ry=29), R=dict(cx=111, cy=79, rx=11.6, ry=27.6, rot=-4), body=dict(rot=4))),
    ("5. Suspicious", "Lids slant in, one lower", dict(L=dict(cx=61, up=dict(l=-.45, c=-.5, r=-.12), lo=dict(l=.42, c=.74, r=.42)),
                                                        R=dict(cx=107, up=dict(l=-.5, c=-.7, r=-.55), lo=dict(l=.5, c=.8, r=.5)))),
    ("6. Surprised", "Eyes grow, a small oh", dict(L=dict(cx=56.5, cy=73, rx=17.4, ry=29.6), R=dict(cx=103.5, cy=73, rx=17.4, ry=29.6),
                                                    mouth=dict(type="hole", cx=80, cy=114.5, rx=5.2, ry=6.6), body=dict(sy=1.05, sx=.97), behind=pop)),
    ("7. Delighted", "Eyes close into arches, open smile", dict(L=dict(cy=70, closed=dict(y=.05, arch=-10, t=3.2, w=.95)),
                                                                 R=dict(cy=70, closed=dict(y=.05, arch=-10, t=3.2, w=.95)), blush=20,
                                                                 mouth=dict(type="hole", shape="D", cx=80, cy=104, rx=13, ry=9, tongue=True),
                                                                 body=dict(sy=1.04, sx=.97), front=sparks)),
    ("8. Pleased", "Lower lids lift, a smile line", dict(L=dict(cy=76, up=dict(l=-.35, c=-1.15, r=-.35), lo=dict(l=.08, c=-.3, r=.08)),
                                                          R=dict(cy=76, up=dict(l=-.35, c=-1.15, r=-.35), lo=dict(l=.08, c=-.3, r=.08)),
                                                          mouth=dict(type="line", pts=quad((68.5, 112.5), (80, 122.5), (91.5, 112.5)), w=3.4, line=dict(mx0=68.5, mx1=91.5, my=112.5, mbend=5, mwave=0, mwaves=1)))),
    ("9. Worried", "Inner lids up, a wobbly mouth", dict(L=dict(cy=76, rx=15.6, ry=27.4, up=dict(l=-.3, c=-.6, r=-.92), lo=dict(l=.6, c=.88, r=.6)),
                                                          R=dict(cy=76, rx=15.6, ry=27.4, up=dict(l=-.92, c=-.6, r=-.3), lo=dict(l=.6, c=.88, r=.6)),
                                                          mouth=dict(type="line", pts=wavy(70, 90, 116.5, 1.7, 1.5), w=2.8, line=dict(mx0=70, mx1=90, my=116.5, mbend=0, mwave=1.7, mwaves=1.5)), front=sweat)),
    ("10. Determined", "Lids angle down and in", dict(L=dict(SQUINT_L), R=dict(SQUINT_R))),
    ("11. Reading", "Narrowed, looking down and left", dict(L=dict(cx=55, cy=85, rx=14.2, ry=24, up=dict(l=-.5, c=-.3, r=-.4)),
                                                             R=dict(cx=97.5, cy=85, rx=15.4, ry=24.8, up=dict(l=-.4, c=-.3, r=-.5)),
                                                             body=dict(rot=-3))),
    ("12. Blink, halfway", "Lids meet below the middle", dict(L=dict(up=dict(l=0, c=-.1, r=0), lo=dict(l=0, c=.3, r=0)),
                                                               R=dict(up=dict(l=0, c=-.1, r=0), lo=dict(l=0, c=.3, r=0)))),
    ("13. Sleepy", "Heavy upper lids", dict(L=dict(cy=84, up=dict(l=.1, c=.16, r=-.06), lo=dict(l=.45, c=.8, r=.45)),
                                            R=dict(cy=84, up=dict(l=-.06, c=.16, r=.1), lo=dict(l=.45, c=.8, r=.45)), body=dict(sy=.97, sx=1.02))),
    ("14. Asleep", "Closed, slightly open mouth", dict(L=dict(cy=86, closed=dict(y=0, arch=6, t=2.6, fold=True)),
                                                        R=dict(cy=86, closed=dict(y=0, arch=6, t=2.6, fold=True)),
                                                        mouth=dict(type="hole", cx=80, cy=117, rx=3.4, ry=3.2), body=dict(sy=.96, sx=1.03), front=zz)),
    ("15. Yawn", "Eyes squeezed, mouth wide", dict(L=dict(cx=58, cy=64, rot=8, closed=dict(y=0, arch=-7, t=3.2, w=.9)),
                                                   R=dict(cx=102, cy=64, rot=-8, closed=dict(y=0, arch=-7, t=3.2, w=.9)),
                                                   mouth=dict(type="hole", cx=80, cy=103, rx=11.5, ry=16.5, tongue=True), body=dict(sy=1.08, sx=.95, rot=-4))),
    ("16. Launch", "Stretched, speed behind it", dict(L=dict(cx=52, cy=76, rx=15, **SQUINT_L), R=dict(cx=97, cy=76, rx=15.8, **SQUINT_R),
                                                      body=dict(sx=.86, sy=1.16, dir=-40, x=-6, y=-4), behind=speed)),
]

CSS = """body{margin:0;background:#0f1012;font-family:-apple-system,"SF Pro Text",Helvetica,sans-serif;color:#e9eaec;-webkit-font-smoothing:antialiased}
.wrap{padding:36px 40px 40px}h1{font-weight:400;font-size:20px;margin:0 0 4px;letter-spacing:-.01em}.sub{font-size:13px;color:#8b8e94;margin:0 0 26px}
.grid{display:grid;grid-template-columns:repeat(4,260px);gap:18px}.cell{border-radius:14px;overflow:hidden;background:#17181b;border:1px solid #26272b}
.stg{position:relative;height:250px;display:flex;align-items:center;justify-content:center;overflow:hidden}
.bg{position:absolute;inset:0;background:radial-gradient(circle at 22% 30%,#3a7a86 0,transparent 40%),radial-gradient(circle at 80% 75%,#6a4f9c 0,transparent 42%),radial-gradient(circle at 72% 16%,#8a6a3e 0,transparent 30%),#151619}
.pane{position:absolute;inset:12px;border-radius:16px;backdrop-filter:blur(14px);background:rgba(255,255,255,.07);border:1px solid rgba(255,255,255,.18)}
svg{position:relative}.cap{padding:10px 14px 12px}.n{font-size:13px}.d{font-size:12px;color:#8b8e94;margin-top:2px}
.big{display:flex;gap:18px;margin-top:28px}.big .cell{width:560px}.big .stg{height:560px}"""

if __name__ == "__main__":
    import sys
    cells = []
    for i, (n, d, p) in enumerate(POSES):
        cells.append(f'<div class="cell"><div class="stg"><div class="bg"></div><div class="pane"></div>{pose(p, i)}</div>'
                     f'<div class="cap"><div class="n">{n}</div><div class="d">{d or "&nbsp;"}</div></div></div>')
    html = (f'<!doctype html><html><head><meta charset="utf-8"><style>{CSS}</style></head><body><div class="wrap">'
            f'<h1>The orb, model sheet</h1><p class="sub">Every opening is one exact shape with rounded corners; every outline is grown from it, '
            f'so it is the same thickness all the way round. Lines taper like a brush.</p><div class="grid">{"".join(cells)}</div></div></body></html>')
    open("sheet2.html", "w").write(html)
    # One pose at a time, large, for close inspection.
    if len(sys.argv) > 1:
        for k in sys.argv[1:]:
            i = int(k) - 1
            n, d, p = POSES[i]
            big = pose(p, 100 + i).replace('width="230" height="230"', 'width="900" height="900"')
            open(f"pose-{k}.html", "w").write(f'<!doctype html><html><head><style>{CSS}</style></head><body style="margin:0">'
                                             f'<div class="stg" style="height:960px;width:960px"><div class="bg"></div><div class="pane"></div>{big}</div></body></html>')
    print("ok")
