"""The orb, animated frame by frame with the same exact geometry as the model sheet.

Every frame is one full state (body, eyes, lids, mouth, detail). Moves blend states with chosen easing, the face
follows the body on a spring, and each frame is drawn from scratch with shapely and painted with skia.

  <venv>/bin/python anim.py [names...]   -> frames/<name>/NNNN.png, then video/<name>.mp4
"""
import math, os, sys, subprocess
from shapely.geometry import Polygon, Point, MultiPolygon, GeometryCollection
from shapely.ops import unary_union
from shapely import affinity
import orb
from orb import (ellipse, quad, tapered, stroke, fillet, lid_curve, sparkle, drop, zed, CX, CY, R, FACE_IN, FRAME_W,
                 FEATURE_STRETCH, ROUND, BLUE, INK, CREASE, BLUSH, TONGUE, RIM, WHITE, SQUINT_L, SQUINT_R)

FPS = 60
SCALE = 6           # pixels per unit; the view is 180 units, so 1080 px
SIZE = 1080
HERE = os.path.dirname(os.path.abspath(__file__))

# ---------------------------------------------------------------- easing

def clamp(x, a=0.0, b=1.0):
    return a if x < a else b if x > b else x

def smooth(a, b, x):
    t = clamp((x - a) / (b - a)) if b != a else (1.0 if x >= b else 0.0)
    return t * t * (3 - 2 * t)

lin = lambda t: t
inOut = lambda t: 4 * t ** 3 if t < .5 else 1 - (-2 * t + 2) ** 3 / 2
out = lambda t: 1 - (1 - t) ** 3
outQuint = lambda t: 1 - (1 - t) ** 5
in_ = lambda t: t ** 3
inQuad = lambda t: t * t
sineInOut = lambda t: -(math.cos(math.pi * t) - 1) / 2

def outBack(k=1.70158):
    return lambda t: 1 + (k + 1) * (t - 1) ** 3 + k * (t - 1) ** 2

def spring(zeta=.5):
    """Settles by t=1 with a natural overshoot; zeta .4 bouncy, .5 lively, .7 gentle."""
    w = 4.6 / zeta
    wd = w * math.sqrt(1 - zeta * zeta)
    def f(t):
        x = 1 - math.exp(-zeta * w * t) * (math.cos(wd * t) + zeta * w / wd * math.sin(wd * t))
        end = 1 - math.exp(-zeta * w) * (math.cos(wd) + zeta * w / wd * math.sin(wd))
        return x + (1 - end) * t
    return f

# ---------------------------------------------------------------- state

UP0 = dict(l=-.35, c=-1.15, r=-.35)   # lids parked just outside the eye, shaped like the eye's own top, so they come down as an arch
LO0 = dict(l=.35, c=1.15, r=.35)
EYE_KEYS = ["cx", "cy", "rx", "ry", "rot", "ul", "uc", "ur", "ll", "lc", "lr", "wf", "ct", "fold"]
LID_KEYS = ["ul", "uc", "ur", "ll", "lc", "lr", "wf", "ct", "fold"]
MOUTH_GEO = ["mcx", "mcy", "mrx", "mry", "mD", "mt"]
LINE_GEO = ["mx0", "mx1", "my", "mbend", "mwave", "mwaves", "mw", "mtilt"]
BODY_KEYS = ["bx", "by", "bsx", "bsy", "bdir", "brot", "bs", "boy"]

BASE = dict(bx=0, by=0, bsx=1, bsy=1, bdir=0, brot=0, bs=1, boy=130, det=1, blush=0, fx=0, fy=0,
            mh=0, mcx=80, mcy=112, mrx=6, mry=6, mD=0, mt=0,
            ml=0, mx0=70, mx1=90, my=114, mbend=0, mwave=0, mwaves=1.5, mw=3.2, mtilt=0)
for _s, _cx in (("L", 57), ("R", 103)):
    BASE.update({_s + "cx": _cx, _s + "cy": 80, _s + "rx": 16.75, _s + "ry": 29.3, _s + "rot": 0,
                 _s + "ul": UP0["l"], _s + "uc": UP0["c"], _s + "ur": UP0["r"],
                 _s + "ll": LO0["l"], _s + "lc": LO0["c"], _s + "lr": LO0["r"], _s + "wf": .95, _s + "ct": 2.6, _s + "fold": 0})


def eye_state(e, side):
    g = dict(cx=57 if side == "L" else 103, cy=80, rx=16.75, ry=29.3, rot=0)
    g.update({k: e[k] for k in ("cx", "cy", "rx", "ry", "rot") if k in e})
    ry = g["ry"]
    if e.get("closed"):
        c = e["closed"]
        yf, cf = c["y"], (c["y"] * ry + c["arch"]) / ry
        up = lo = dict(l=yf, c=cf, r=yf)
        g.update(wf=c.get("w", 1), ct=c.get("t", 2.8), fold=1.0 if c.get("fold") else 0.0)
    else:
        up = e.get("up") or UP0
        lo = e.get("lo") or LO0
        g.update(wf=.95, ct=2.6, fold=smooth(-.85, -.65, up["c"]))
    g.update(ul=up["l"], uc=up["c"], ur=up["r"], ll=lo["l"], lc=lo["c"], lr=lo["r"])
    return {side + k: v for k, v in g.items()}


def to_state(P):
    """A model-sheet pose -> the flat numbers it sets. Mouth shape is only set when the pose has a mouth."""
    s = {}
    s.update(eye_state(P.get("L", {}), "L"))
    s.update(eye_state(P.get("R", {}), "R"))
    b = P.get("body", {})
    s.update(bx=b.get("x", 0), by=b.get("y", 0), bsx=b.get("sx", 1), bsy=b.get("sy", 1), bdir=b.get("dir", 0) or 0,
             brot=b.get("rot", 0), bs=1, boy=80 if b.get("dir") is not None else 130)
    s["det"] = 0.0 if P.get("plain") else 1.0
    s["blush"] = 1.0 if P.get("blush") else 0.0
    m = P.get("mouth")
    s["mh"], s["ml"] = 0.0, 0.0
    if m and m["type"] == "hole":
        s["mh"] = 1.0
        if m.get("shape") == "D":
            half = m["ry"] * .95
            s.update(mcx=m["cx"], mcy=m["cy"] + half, mrx=m["rx"], mry=half, mD=1.0)
        else:
            s.update(mcx=m["cx"], mcy=m["cy"], mrx=m["rx"], mry=m["ry"], mD=0.0)
        s["mt"] = 1.0 if m.get("tongue") else 0.0
    elif m and m["type"] == "line":
        s["ml"] = 1.0
        s.update(mw=m.get("w", 3.2))
        s.update(m["line"])
    return s


def mix(a, b, t):
    return {k: a[k] + (b[k] - a[k]) * t for k in a if k in b}


def only(s, *groups):
    out = {}
    for k, v in s.items():
        g = ("eyes" if k[0] in "LR" and k[1:] in EYE_KEYS else "mouth" if k in ("mh", "ml") or k in MOUTH_GEO or k in LINE_GEO
             else "body" if k in BODY_KEYS else k)
        if g in groups:
            out[k] = v
    return out


def lids_only(s):
    return {k: v for k, v in s.items() if k[0] in "LR" and k[1:] in LID_KEYS}

# ---------------------------------------------------------------- the face from a state

def lidy(l, c, r, u):
    t = (u + 1) / 2
    k = 2 * c - (l + r) / 2
    return (1 - t) ** 2 * l + 2 * t * (1 - t) * k + t * t * r


G0 = 4.6   # gap (units) below which a closing eye starts handing over from outlined opening to closed line


def eye_geo(s, side, det):
    g = lambda k: s[side + k]
    rx, ry = g("rx"), g("ry")
    ul, uc, ur, ll, lc, lr = g("ul"), g("uc"), g("ur"), g("ll"), g("lc"), g("lr")
    # how open the eye really is: the tallest gap between the lids, inside the oval
    gmax = 0.0
    for i in range(61):
        u = -1 + 2 * i / 60
        e = math.sqrt(max(0.0, 1 - u * u))
        gap = min(lidy(ll, lc, lr, u), e) - max(lidy(ul, uc, ur, u), -e)
        gmax = max(gmax, gap * ry)
    shut = 1 - smooth(0, G0, gmax)
    opening = Polygon()
    if gmax > 0.05:
        X = rx + 24
        top = lid_curve(dict(l=ul, c=uc, r=ur), rx, ry, X)
        bot = lid_curve(dict(l=ll, c=lc, r=lr), rx, ry, X)
        below_top = Polygon(top + [(X, 400), (-X, 400)]).buffer(0)
        above_bot = Polygon(bot + [(X, -400), (-X, -400)]).buffer(0)
        opening = ellipse(0, 0, rx, ry).intersection(below_top).intersection(above_bot)
        # Rounded corners, but never rounder than the oval's own tips, so an eye with its lids clear stays a true oval.
        rf = min(orb.FILLET, gmax * .3, .9 * min(rx, ry) ** 2 / max(rx, ry, 1e-6))
        if rf > .05 and not opening.is_empty:
            f = fillet(opening, rf)
            opening = f if not f.is_empty else opening
    lines, folds = [], []
    if shut > .004:
        w = rx * g("wf")
        ml, mc, mr = (ul + ll) / 2, (uc + lc) / 2, (ur + lr) / 2
        k = 2 * mc - (ml + mr) / 2
        pts = quad((-w, ml * ry), (0, k * ry), (w, mr * ry))
        lines.append(tapered(pts, max(.2, g("ct") * 2.0 * out(shut)), wend=max(.15, 1.1 * shut)))
    fd = g("fold") * det
    if fd > .02:
        k = 2 * uc - (ul + ur) / 2
        full = quad((-rx, ul * ry), (0, k * ry), (rx, ur * ry), n=400)
        seg = [(x, y - 6.4) for (x, y) in full if abs(x) <= rx * .64]
        folds.append(tapered(seg, 1.8 * fd, wend=.5 * min(1, fd * 1.5)))
    place = lambda h: affinity.translate(affinity.rotate(h, g("rot"), origin=(0, 0)), g("cx"), g("cy"))
    ring_w = FRAME_W * det * smooth(0, G0, gmax) ** .6
    return (place(opening) if not opening.is_empty else opening), ring_w, [place(x) for x in lines], [place(x) for x in folds]


def mouth_geo(s):
    hole, inside, lines = Polygon(), [], []
    m = s["mh"]
    if m > .004:
        sz = clamp(m, 0, 2)
        cx, cy, rx, ry, D = s["mcx"], s["mcy"], s["mrx"] * sz, s["mry"] * sz, s["mD"]
        N = 120
        etop = [(cx - rx * math.cos(math.pi * i / N), cy - ry * math.sin(math.pi * i / N)) for i in range(N + 1)]
        ebot = [(cx + rx * math.cos(math.pi * i / N), cy + ry * math.sin(math.pi * i / N)) for i in range(N + 1)]
        top_y, bot_y, sag = cy - ry, cy + ry, .175 * ry * 2
        dtop = quad((cx - rx, top_y), (cx, top_y + 2 * sag * .5), (cx + rx, top_y), n=N)
        b1 = quad((cx + rx, top_y), (cx + rx * .92, bot_y), (cx, bot_y), n=N // 2)
        b2 = quad((cx, bot_y), (cx - rx * .92, bot_y), (cx - rx, top_y), n=N // 2)
        dbot = b1 + b2[1:]
        top = [(a[0] + (b[0] - a[0]) * D, a[1] + (b[1] - a[1]) * D) for a, b in zip(etop, dtop)]
        bot = [(a[0] + (b[0] - a[0]) * D, a[1] + (b[1] - a[1]) * D) for a, b in zip(ebot, dbot)]
        poly = Polygon(top + bot[1:-1]).buffer(0)
        hole = fillet(poly, min(1.8 * D + .01, .25 * min(rx, ry))) if min(rx, ry) > .3 else poly
        if hole.is_empty:
            hole = poly
        t = s["mt"]
        if t > .01 and not hole.is_empty:
            bottom = hole.bounds[3]
            tr = ry * .6
            tongue = ellipse(cx, bottom + 1.2 * sz + (1 - out(t)) * tr * 1.1, rx * .74, tr).intersection(hole.buffer(-0.01))
            if not tongue.is_empty:
                inside.append(tongue)
    L = s["ml"]
    if L > .004:
        c = (s["mx0"] + s["mx1"]) / 2
        half = (s["mx1"] - s["mx0"]) / 2 * clamp(L, 0, 1.5)
        pts = []
        for i in range(201):
            u = i / 200
            x = c - half + 2 * half * u
            y = s["my"] + s["mtilt"] * (u - .5) * clamp(L, 0, 1) + s["mbend"] * 4 * u * (1 - u) * clamp(L, 0, 1.2) + s["mwave"] * math.sin(2 * math.pi * s["mwaves"] * u) * clamp(L, 0, 1)
            pts.append((x, y))
        if half > .15:
            lines.append(tapered(pts, max(.3, s["mw"] * clamp(L, 0, 1.2) ** .7), wend=max(.25, 1.0 * min(1, L))))
        else:
            lines.append(Point(c, s["my"]).buffer(max(.15, s["mw"] * L * .5)))
    return hole, inside, lines


def body_tf(g, s, soft=False):
    if g is None or g.is_empty:
        return g
    sx, sy = s["bsx"], s["bsy"]
    if soft:
        sx, sy = 1 + (sx - 1) * FEATURE_STRETCH, 1 + (sy - 1) * FEATURE_STRETCH
        g = affinity.translate(g, s["fx"], s["fy"])
    oy, d = s["boy"], s["bdir"]
    g = affinity.rotate(g, -d, origin=(80, oy))
    g = affinity.scale(g, sx, sy, origin=(80, oy))
    g = affinity.rotate(g, d, origin=(80, oy))
    g = affinity.rotate(g, s["brot"], origin=(80, 80))
    g = affinity.scale(g, s["bs"], s["bs"], origin=(80, 80))
    return affinity.translate(g, s["bx"], s["by"])


def body_point(s, x, y):
    """Where a point on the body ends up, for things that ride along (sweat, Z's)."""
    p = body_tf(Point(x, y), s)
    return p.x, p.y


def face_layers(s):
    det = clamp(s["det"])
    disc = body_tf(Point(CX, CY).buffer(R, quad_segs=256), s)
    inner = body_tf(Point(CX, CY).buffer(FACE_IN, quad_segs=256), s)
    oL, wL, linesL, foldsL = eye_geo(s, "L", det)
    oR, wR, linesR, foldsR = eye_geo(s, "R", det)
    mh, inside, mlines = mouth_geo(s)
    soft = lambda g: body_tf(g, s, soft=True)
    holes, cuts, frames = [], [], []
    for o, w in ((oL, wL), (oR, wR), (mh, FRAME_W * det)):
        if o.is_empty:
            continue
        ow = soft(o).intersection(inner)
        if ow.is_empty:
            continue
        holes.append(ow)
        if w > .02:
            frames.append(ow.buffer(w, **ROUND).difference(ow))
            # The face is cut back under its outline, so the only edge round the opening is the outline's own:
            # two shapes meeting on one edge let the background show through as a thin light seam.
            cuts.append(ow.buffer(w * .5, **ROUND))
        else:
            cuts.append(ow)
    openings = unary_union(holes) if holes else Polygon()
    face = disc.difference(unary_union(cuts)) if cuts else disc
    frames = unary_union(frames).difference(openings).intersection(disc) if frames else Polygon()
    lines = soft(unary_union(linesL + linesR + mlines)).intersection(disc) if (linesL or linesR or mlines) else Polygon()
    folds = soft(unary_union(foldsL + foldsR)).intersection(disc) if (foldsL or foldsR) else Polygon()
    if not openings.is_empty and not folds.is_empty:
        folds = folds.difference(openings.buffer(.6))
    blush = Polygon()
    if s["blush"] * det > .01:
        blush = soft(unary_union([ellipse(s["Lcx"] - 3, s["Lcy"] + 20, 9, 4.4), ellipse(s["Rcx"] + 3, s["Rcy"] + 20, 9, 4.4)]))
        if not openings.is_empty:
            blush = blush.difference(openings.buffer(FRAME_W + .8))
        blush = blush.intersection(disc)
    rim = Polygon()
    if det > .01:
        arc = [(CX + 45.2 * math.cos(math.radians(a)), CY + 45.2 * math.sin(math.radians(a))) for a in [196 + i * .25 for i in range(int(86 / .25))]]
        rim = body_tf(tapered(arc, 2.4, wend=.5), s)
        if not openings.is_empty:
            rim = rim.difference(openings.buffer(FRAME_W + 1.2, **ROUND))
    tongue = soft(unary_union(inside)).intersection(openings) if inside and not openings.is_empty else Polygon()
    layers = [(blush, BLUSH, s["blush"] * det), (rim, RIM, det), (folds, CREASE, 1), (frames, INK, 1),
              (tongue, TONGUE, 1), (lines, INK, 1)]
    return disc, face, layers

# ---------------------------------------------------------------- timeline

class Timeline:
    def __init__(self, start, n):
        self.start = dict(BASE)
        self.start.update(start)
        self.n = n
        self.segs = {}
        self.adds = []      # f -> dict of extra amounts, added on top (breathing, trembles)
        self.extras = []    # f, state -> [(geometry, colour, alpha, 'behind'|'front')]

    def at(self, key, f):
        v = self.start[key]
        for f0, d, a, b, e in self.segs.get(key, []):
            if f < f0:
                break
            t = 1.0 if d <= 0 else clamp((f - f0) / d)
            v = a + (b - a) * e(t)
        return v

    def state(self, f):
        s = {k: self.at(k, f) for k in self.start}
        for fn in self.adds:
            for k, v in (fn(f) or {}).items():
                s[k] += v
        return s

    def go(self, f0, d, target, ease=inOut, corners=None):
        """corners: a separate easing for the lid ends, so an eye can open as an almond (ends late) or relax from a
        smile (ends first)."""
        # a mouth that is not showing yet takes its new shape on the spot, then grows
        if "mh" in target and target["mh"] > 0 and self.at("mh", f0) < .01:
            for k in MOUTH_GEO:
                if k in target:
                    self.set(f0, {k: target[k]})
        if "ml" in target and target["ml"] > 0 and self.at("ml", f0) < .01:
            for k in LINE_GEO:
                if k in target:
                    self.set(f0, {k: target[k]})
        for k, v in target.items():
            if k in MOUTH_GEO and "mh" in target and target["mh"] > 0 and self.at("mh", f0) < .01:
                continue
            if k in LINE_GEO and "ml" in target and target["ml"] > 0 and self.at("ml", f0) < .01:
                continue
            a = self.at(k, f0)
            e = corners if (corners is not None and k[0] in "LR" and k[1:] in ("ul", "ur", "ll", "lr")) else ease
            self.segs.setdefault(k, []).append((f0, d, a, v, e))
            self.segs[k].sort(key=lambda z: z[0])
        return self

    def set(self, f0, target):
        for k, v in target.items():
            self.segs.setdefault(k, []).append((f0, 0, v, v, lin))
            self.segs[k].sort(key=lambda z: z[0])

    def blink(self, f0, close=6, hold=2, opn=9, to=None, at_y=.1, arch=2.5, ease_open=out):
        """Lids meet a little below the middle, curving gently down, then open to `to` (or to where they were)."""
        before = {k: self.at(k, f0) for k in self.start if k[0] in "LR" and k[1:] in LID_KEYS}
        shut = {}
        for side in "LR":
            ry = self.at(side + "ry", f0)
            y, c = at_y, at_y + arch / ry
            shut.update({side + "ul": y, side + "uc": c, side + "ur": y, side + "ll": y, side + "lc": c, side + "lr": y,
                         side + "wf": .92, side + "ct": 2.5})
        self.go(f0, close, shut, in_)
        self.go(f0 + close + hold, opn, lids_only(to) if to else before, ease_open, corners=late(ease_open))
        return f0 + close + hold + opn

    def blink_to(self, f0, target, close=6, hold=2, opn=10):
        """Change expression behind a blink: close from this one, move while shut, open as the next."""
        geo = {k: v for k, v in target.items() if k[0] in "LR" and k[1:] in ("cx", "cy", "rx", "ry", "rot")}
        self.blink(f0, close, hold, opn, to=target)
        self.go(f0 + 2, close + hold + opn - 2, geo, inOut)
        return f0 + close + hold + opn

    def frames(self, sub=1):
        """Every frame's full state, with the face trailing the body on a spring. `sub` draws that many frames for
        each 1/60 s (2 for 120 a second); timings stay written in sixtieths, so state i is at time i / sub."""
        states = [self.state(i / sub) for i in range(self.n * sub)]
        w, z, dt = 2 * math.pi * 3.2, .42, 1 / FPS / sub
        qx = qy = vx = vy = None
        for s in states:
            px = s["bx"]
            py = s["by"] + (s["boy"] - (s["boy"] - 80) * s["bsy"])
            if qx is None:
                qx, qy, vx, vy = px, py, 0.0, 0.0
            for _ in range(4):
                h = dt / 4
                ax = w * w * (px - qx) - 2 * z * w * vx
                ay = w * w * (py - qy) - 2 * z * w * vy
                vx += ax * h; vy += ay * h
                qx += vx * h; qy += vy * h
            # (q - p) is in the stage's units; divide by the body's size so a small orb's face lags in proportion
            s["fx"] += clamp((qx - px) * .45 / max(s["bs"], .15), -3.0, 3.0)
            s["fy"] += clamp((qy - py) * .45 / max(s["bs"], .15), -3.0, 3.0)
        return states

# ---------------------------------------------------------------- the poses as states

P = {name.split(". ")[1]: to_state(p) for name, _, p in orb.POSES}
LOGO, AWAKE = P["The logo"], P["Awake"]


def breathe(f0, f1, amp=.012, period=72, phase=0.0):
    def fn(f):
        if f < f0 or f > f1:
            return {}
        env = smooth(f0, f0 + 18, f) * (1 - smooth(f1 - 18, f1, f))
        v = math.sin(2 * math.pi * (f - f0) / period + phase) * amp * env
        return {"bsy": v, "bsx": -v * .8}
    return fn


def tremble(f0, f1, deg=1.2, hz=8.0, eyes=.3):
    def fn(f):
        if f < f0 or f > f1:
            return {}
        env = (1 - smooth(f0, f1, f)) * smooth(f0, f0 + 4, f)
        a = math.sin(2 * math.pi * hz * (f - f0) / FPS)
        b = math.sin(2 * math.pi * hz * 1.37 * (f - f0) / FPS + 1.1)
        return {"brot": deg * a * env, "fx": eyes * b * env}
    return fn


def sway(f0, f1, deg=1.0, period=90):
    def fn(f):
        if f < f0 or f > f1:
            return {}
        env = smooth(f0, f0 + 20, f) * (1 - smooth(f1 - 20, f1, f))
        return {"brot": deg * math.sin(2 * math.pi * (f - f0) / period) * env}
    return fn

# ---------------------------------------------------------------- extras

def zed_fx(f0, life=80, start=(116, 40), end=(140, 4), size=11, w=2.6, sway_amp=3.0):
    def fn(f, s, states=None):
        t = (f - f0) / life
        if t < 0 or t > 1:
            return []
        x = start[0] + (end[0] - start[0]) * out(t) + sway_amp * math.sin(t * math.pi * 2)
        y = start[1] + (end[1] - start[1]) * t
        grow = outBack(2.2)(clamp(t / .22))
        sz = size * max(.02, grow) * (1 + .15 * t)
        a = smooth(0, .08, t) * (1 - smooth(.7, 1, t))
        g = zed(x - sz / 2, y - sz / 2, sz, w * max(.1, grow))
        g = affinity.rotate(g, -8 + 14 * t, origin=(x, y))
        return [(g, WHITE, a, "front")]
    return fn


def sparkle_fx(x, y, size, f0, f_out, life_out=16, spin=45):
    def fn(f, s, states=None):
        if f < f0:
            return []
        t = (f - f0)
        grow = outBack(2.6)(clamp(t / 12))
        tw = 1 + .14 * math.sin(2 * math.pi * (f - f0) / 26) * smooth(12, 20, t)
        shrink = 1 - in_(clamp((f - f_out) / life_out))
        sc = size * grow * tw * shrink
        if sc < .05:
            return []
        g = sparkle(x, y, sc)
        g = affinity.rotate(g, spin * (1 - out(clamp(t / 18))) + 30 * clamp((f - f_out) / life_out), origin=(x, y))
        return [(g, WHITE, 1, "front")]
    return fn


def pop_fx(f0, lines, dy=-5):
    def fn(f, s, states=None):
        out_ = []
        for i, (p0, p1) in enumerate(lines):
            t0 = f0 + i * 1.5
            if f < t0:
                continue
            dx, dyy = p1[0] - p0[0], p1[1] - p0[1]
            L = math.hypot(dx, dyy)
            ux, uy = dx / L, dyy / L
            a = (p0[0] - ux * 5, p0[1] - uy * 5 + dy)
            b = (p1[0] + ux * 6, p1[1] + uy * 6 + dy)
            head = out(clamp((f - t0) / 12))
            tail = out(clamp((f - t0 - 7) / 16))
            if head - tail < .02:
                continue
            P0 = (a[0] + (b[0] - a[0]) * tail, a[1] + (b[1] - a[1]) * tail)
            P1 = (a[0] + (b[0] - a[0]) * head, a[1] + (b[1] - a[1]) * head)
            w = 2.8 * (1 - .5 * tail)
            out_.append((tapered([P0, P1], w, wend=min(1.2, w * .5)), WHITE, 1, "behind"))
        return out_
    return fn


def sweat_fx(f0, f_slide, f_end, a0=-47, a1=-4, rr=55.5):
    """A drop forms at the temple, then runs down the side of the head, hugging its curve, and fades."""
    r = 7.2
    at = (0.0, 0.0)
    base = [(orb.ring(drop(0, 0, r), 1.9), INK), (drop(0, 0, r), "#CFE6FF"),
            (tapered(quad((-4.4, 1), (-4.2, 5.5), (-.6, 6.6)), 1.9, wend=.8), "#FFFFFF")]
    def fn(f, s, states=None):
        if f < f0 or f > f_end:
            return []
        grow = outBack(2.0)(clamp((f - f0) / 14))
        slide = inQuad(clamp((f - f_slide) / (f_end - f_slide)))
        ang = math.radians(a0 + (a1 - a0) * slide)
        cx, cy = body_point(s, 80 + rr * math.cos(ang), 80 + rr * math.sin(ang))
        stretch = 1 + .16 * math.sin(math.pi * slide)
        a = 1 - smooth(.72, 1, slide)
        tilt = (a1 - a0) * slide * .5
        res = []
        for g, c in base:
            g = affinity.scale(g, grow / stretch ** .5, grow * stretch, origin=(0, -3))
            g = affinity.rotate(g, tilt, origin=(0, 0))
            res.append((affinity.translate(g, cx, cy), c, a, "front"))
        return res
    return fn


def speed_fx(f0, f1):
    """Three streaks behind the orb, pointing back along its path; their length follows its speed."""
    def centre(st):
        return body_point(st, 80, 80)
    def fn(f, s, states):
        if f < f0 or f > f1 + 16 or f < 2:
            return []
        (x0, y0), (x1, y1) = centre(states[f - 2]), centre(s)
        vx, vy = (x1 - x0) / 2, (y1 - y0) / 2
        v = math.hypot(vx, vy)
        if v < .25:
            return []
        ux, uy = vx / v, vy / v
        nx, ny = -uy, ux
        rad = R * s["bs"]
        env = smooth(f0, f0 + 3, f)
        res = []
        for k, (off, lenk, lag) in enumerate(((-.55, .75, 3.5), (0.0, 1.0, 0.0), (.55, .6, 6.0))):
            L = min(30.0, v * 3.4) * lenk * env
            if L < .6:
                continue
            sx = x1 - ux * (rad * 1.08 + 2.5 + lag * .4) + nx * off * rad
            sy = y1 - uy * (rad * 1.08 + 2.5 + lag * .4) + ny * off * rad
            w = 2.6 * min(1.0, .45 + s["bs"])
            res.append((tapered([(sx - ux * L, sy - uy * L), (sx, sy)], w, wend=min(1.1, w * .45)), WHITE, min(1.0, v / 1.6), "behind"))
        return res
    return fn


def bar_fx(f0, d=18):
    pane = None
    def fn(f, s, states):
        nonlocal pane
        a = smooth(f0, f0 + d, f)
        if a <= 0:
            return []
        if pane is None:
            pane = rounded_rect(-1.7, -1.7, 161.7, 161.7, 11.7)
        bar = Polygon([(-1.7, -1.7), (161.7, -1.7), (161.7, 19.5), (-1.7, 19.5)]).intersection(pane)
        line = Polygon([(-1.7, 19.2), (161.7, 19.2), (161.7, 19.5), (-1.7, 19.5)]).intersection(pane)
        return [(bar, "#FFFFFF", .085 * a, "back"), (line, "#FFFFFF", .16 * a, "back")]
    return fn


def rounded_rect(x0, y0, x1, y1, r):
    return Polygon([(x0 + r, y0), (x1 - r, y0), (x1 - r, y1), (x0 + r, y1)]).union(
        Polygon([(x0, y0 + r), (x1, y0 + r), (x1, y1 - r), (x0, y1 - r)])).union(unary_union(
        [Point(x0 + r, y0 + r).buffer(r, quad_segs=32), Point(x1 - r, y0 + r).buffer(r, quad_segs=32),
         Point(x0 + r, y1 - r).buffer(r, quad_segs=32), Point(x1 - r, y1 - r).buffer(r, quad_segs=32)]))


# ---------------------------------------------------------------- the animations

def late(e, p=1.9):
    """Same easing, but the lid ends trail: the eye opens from its middle, as an almond."""
    return lambda t: e(t ** p)


def early(e, p=.5):
    return lambda t: e(t ** p)


def eyes(name, **shift):
    e = only(P[name], "eyes")
    for k, v in shift.items():   # e.g. dcx=2 moves both eyes
        for side in "LR":
            e[side + k[1:]] += v
    return e


def wake_up():
    tl = Timeline(P["Asleep"], 270)
    tl.adds.append(breathe(0, 64, .012, 72))
    tl.extras += [zed_fx(-52), zed_fx(-8, size=8, w=2.2, start=(120, 44))]
    # stir
    tl.go(36, 12, {"brot": -2}, inOut)
    tl.go(36, 10, {"mh": 0}, in_)
    # breathe in for the yawn: squash, eyes pinch from soft curves into tight arches
    tl.go(48, 18, {"bsy": .9, "bsx": 1.08}, inOut)
    tl.go(48, 14, lids_only(P["Yawn"]), inOut)
    # the yawn
    tl.go(66, 32, {"bsy": 1.1, "bsx": .93, "brot": -4}, out)
    g = {k: v for k, v in eyes("Yawn").items() if k[1:] in ("cx", "cy", "rot")}
    tl.go(68, 30, g, out)
    tl.go(70, 30, only(P["Yawn"], "mouth") | {"mt": 0}, out)
    tl.go(84, 18, {"mt": 1}, out)
    # hold, opening a touch wider at the peak
    tl.go(100, 40, {"brot": -2.5, "bsy": 1.08, "bsx": .94}, sineInOut)
    tl.go(100, 22, {"mry": 17.8, "mrx": 12.1}, sineInOut)
    tl.go(122, 18, {"mry": 16.5, "mrx": 11.5}, sineInOut)
    # snap shut, drop with a bounce
    tl.go(140, 14, {"mh": 0}, in_)
    tl.go(140, 12, {"mt": 0}, in_)
    tl.go(146, 26, {"bsy": 1, "bsx": 1, "brot": 0}, spring(.45))
    # groggy eyes open into heavy lids
    tl.go(162, 30, eyes("Sleepy"), out, corners=late(out))
    tl.adds.append(sway(186, 222, 1.2, 60))
    # one blink, out of it a touch too wide, then settle
    tl.blink(214, 6, 2, 10, to=AWAKE)
    tl.go(222, 10, {k: v for k, v in AWAKE.items() if k[0] in "LR" and k[1:] in ("cx", "cy", "rot")} | {"Lry": 30.6, "Rry": 30.6, "Lrx": 17.3, "Rrx": 17.3}, out)
    tl.go(232, 14, {"Lry": 29.3, "Rry": 29.3, "Lrx": 16.75, "Rrx": 16.75}, inOut)
    # perk up
    tl.go(230, 8, {"bsy": 1.04, "bsx": .97, "by": -1.5}, out)
    tl.go(238, 20, {"bsy": 1, "bsx": 1, "by": 0}, spring(.5))
    tl.go(250, 20, {"det": 0}, inOut)
    return tl


def look_around():
    tl = Timeline(LOGO, 200)
    tl.go(0, 14, {"det": 1}, inOut)
    tl.go(14, 14, eyes("Looks left"), out)
    tl.go(17, 16, {"brot": -4}, out)
    L = eyes("Looks left")
    tl.go(46, 5, {"Lcx": L["Lcx"] - 1.3, "Rcx": L["Rcx"] - 1.3}, out)
    tl.go(62, 20, eyes("Looks right"), inOut)
    tl.go(64, 22, {"brot": 4}, inOut)
    tl.blink(64, 5, 1, 8, to=P["Looks right"])
    tl.adds.append(sway(86, 118, .6, 64))
    tl.go(118, 16, eyes("Awake"), inOut)
    tl.go(120, 24, {"brot": 0}, spring(.55))
    tl.blink(136, 6, 2, 10)
    tl.go(176, 24, {"det": 0}, inOut)
    return tl


def delighted():
    tl = Timeline(LOGO, 206)
    tl.go(0, 12, {"det": 1}, inOut)
    tl.go(12, 14, {"bsy": .88, "bsx": 1.1}, inOut)
    tl.go(12, 14, only(mix(AWAKE, P["Pleased"], .45), "eyes"), inOut)
    tl.go(26, 12, {"bsy": 1.12, "bsx": .92, "by": -8}, out)
    tl.go(27, 8, eyes("Delighted"), out)
    tl.go(28, 14, only(P["Delighted"], "mouth"), outBack(1.6))
    tl.go(30, 16, {"blush": 1}, out)
    tl.go(38, 14, {"bsy": 1.02, "bsx": .99, "by": -10}, out)
    tl.extras += [sparkle_fx(26, 30, 7, 40, 108), sparkle_fx(140, 26, 5, 43, 114), sparkle_fx(150, 58, 4, 46, 120)]
    tl.go(52, 12, {"by": 0, "bsy": 1.06, "bsx": .96}, in_)
    tl.go(64, 8, {"bsy": .9, "bsx": 1.08}, out)
    tl.go(72, 22, {"bsy": 1, "bsx": 1}, spring(.45))
    tl.adds.append(breathe(92, 132, .01, 40))
    tl.go(130, 20, eyes("Pleased"), inOut, corners=late(inOut))
    tl.go(130, 14, {"mh": 0, "mt": 0}, in_)
    tl.go(134, 18, {k: v for k, v in only(P["Pleased"], "mouth").items() if k != "mh"}, out)
    tl.go(130, 20, {"blush": 0}, inOut)
    tl.blink_to(168, AWAKE, 6, 2, 11)
    tl.go(164, 14, {"ml": 0}, in_)
    tl.go(186, 20, {"det": 0}, inOut)
    return tl


def worried():
    tl = Timeline(LOGO, 228)
    tl.go(0, 12, {"det": 1}, inOut)
    tl.go(12, 6, {"bsy": .94, "bsx": 1.04, "by": 2}, out)
    tl.go(12, 6, {"Lry": 31, "Rry": 31, "Lrx": 17.6, "Rrx": 17.6}, out)
    tl.go(20, 18, eyes("Worried"), inOut)
    tl.go(20, 18, {"bsy": 1, "bsx": 1, "by": 0}, spring(.6))
    tl.go(26, 16, only(P["Worried"], "mouth"), out)
    tl.extras.append(sweat_fx(40, 56, 110))
    tl.adds.append(tremble(56, 104, 1.2, 8.0, .3))
    tl.go(110, 18, {"bsy": 1.05, "bsx": .97}, inOut)
    tl.go(110, 12, {"ml": 0}, in_)
    tl.blink_to(126, eyes("Determined"), 6, 2, 10)
    tl.go(128, 12, {"bsy": 1, "bsx": 1}, inOut)
    tl.go(140, 8, {"by": 2.2, "bsy": .975, "bsx": 1.02}, out)
    tl.go(148, 14, {"by": 0, "bsy": 1, "bsx": 1}, spring(.6))
    tl.adds.append(breathe(160, 192, .008, 40))
    tl.blink_to(190, AWAKE, 6, 2, 11)
    tl.go(208, 20, {"det": 0}, inOut)
    return tl


def surprised():
    tl = Timeline(LOGO, 120)
    tl.go(0, 12, {"det": 1}, inOut)
    tl.go(12, 6, {"Lry": 26.5, "Rry": 26.5, "Lrx": 16, "Rrx": 16, "bsy": .96, "bsx": 1.03}, inOut)
    tl.go(18, 26, eyes("Surprised"), spring(.42))
    tl.go(18, 8, {"bsy": 1.08, "bsx": .95, "by": -3}, out)
    tl.go(26, 30, {"bsy": 1.05, "bsx": .97, "by": -2}, inOut)
    tl.extras.append(pop_fx(19, [((80, 15), (80, 2)), ((48, 25), (41, 15)), ((112, 25), (119, 15))], dy=-6))
    tl.go(20, 10, only(P["Surprised"], "mouth"), outBack(2.0))
    tl.adds.append(tremble(30, 70, .25, 11, .18))
    tl.blink(70, 4, 1, 6)
    tl.go(78, 22, eyes("Awake"), inOut)
    tl.go(78, 12, {"mh": 0}, in_)
    tl.go(78, 22, {"bsy": 1, "bsx": 1, "by": 0}, inOut)
    tl.go(100, 20, {"det": 0}, inOut)
    return tl


def falls_asleep():
    tl = Timeline(LOGO, 240)
    tl.go(0, 12, {"det": 1}, inOut)
    tl.go(12, 48, eyes("Sleepy"), inOut)
    tl.go(12, 48, {"bsy": .98, "bsx": 1.015, "by": 1}, inOut)
    tl.go(60, 10, lids_only(mix(P["Sleepy"], P["Asleep"], .6)), in_)
    tl.go(70, 6, lids_only(mix(P["Sleepy"], AWAKE, .45)), out)
    tl.go(70, 6, {"bsy": 1.0, "bsx": 1.0, "by": 0}, out)
    tl.go(82, 50, eyes("Asleep"), inOut)
    tl.go(84, 50, only(P["Asleep"], "body"), inOut)
    tl.go(130, 20, only(P["Asleep"], "mouth"), out)
    tl.adds.append(breathe(136, 300, .012, 72))
    tl.extras += [zed_fx(148), zed_fx(196, size=8, w=2.2, start=(120, 44))]
    return tl


def launch():
    tl = Timeline(LOGO, 110)
    tl.set(0, {"bdir": 30, "boy": 80})
    tl.extras.append(bar_fx(0, 18))
    tl.go(0, 12, {"det": 1}, inOut)
    tl.go(12, 10, eyes("Determined", dcx=2, dcy=-2), out)
    tl.go(12, 16, {"bsy": .86, "bsx": 1.1}, inOut)
    tl.adds.append(tremble(20, 32, .8, 14, .1))
    tl.go(30, 6, {"bsy": 1.24, "bsx": .82}, out)
    tl.go(30, 32, {"bx": 60}, out)
    tl.go(30, 32, {"by": -71.3}, outQuint)
    tl.go(32, 32, {"bs": .15}, out)
    tl.go(36, 24, {"bsy": 1, "bsx": 1}, inOut)
    tl.go(46, 16, eyes("Awake"), inOut)
    tl.extras.append(speed_fx(32, 58))
    tl.set(61, {"bdir": 0})
    tl.go(61, 6, {"bsy": .86, "bsx": 1.12}, out)
    tl.go(67, 22, {"bsy": 1, "bsx": 1}, spring(.45))
    tl.go(88, 20, {"det": 0}, inOut)
    return tl


ANIMS = {"wake-up": ("Wake up", wake_up), "look-around": ("Look around", look_around), "delighted": ("Delighted", delighted),
         "worried": ("Worried, then determined", worried), "surprised": ("Surprised", surprised),
         "falls-asleep": ("Falls asleep", falls_asleep), "launch": ("Launch to the top bar", launch)}

# ---------------------------------------------------------------- painting

_cache = {}


def run(name):
    if name not in _cache:
        tl = ANIMS[name][1]()
        _cache[name] = (tl, tl.frames())
    return _cache[name]


def draw_frame(name, f, path):
    import skia
    tl, states = run(name)
    s = states[f]
    disc, face, layers = face_layers(s)
    extras = []
    for fn in tl.extras:
        extras += fn(f, s, states)
    surf = skia.Surface(SIZE, SIZE)
    c = surf.getCanvas()
    c.clear(skia.Color4f(0, 0, 0, 0))
    c.scale(SCALE, SCALE)
    c.translate(10, 10)

    def colour(h, a):
        return skia.Color4f(int(h[1:3], 16) / 255, int(h[3:5], 16) / 255, int(h[5:7], 16) / 255, clamp(a))

    def path_of(g):
        pth = skia.Path()
        pth.setFillType(skia.PathFillType.kEvenOdd)
        polys = [g] if isinstance(g, Polygon) else [p for p in getattr(g, "geoms", []) if isinstance(p, Polygon)]
        for p in polys:
            for ring_ in [p.exterior] + list(p.interiors):
                pts = list(ring_.coords)[:-1]
                if len(pts) < 3:
                    continue
                pth.moveTo(*pts[0])
                for q in pts[1:]:
                    pth.lineTo(*q)
                pth.close()
        return pth

    def fill(g, h, a=1.0, shader=None):
        if g is None or g.is_empty or a <= .002:
            return
        paint = skia.Paint(AntiAlias=True, Color4f=colour(h, a))
        if shader is not None:
            paint.setShader(shader)
            paint.setAlphaf(clamp(a))
        c.drawPath(path_of(g), paint)

    for layer in ("back", "behind"):
        for g, h, a, where in extras:
            if where == layer:
                fill(g, h, a)
    det = clamp(s["det"])
    fill(face, BLUE)
    if det > .002:
        x0, y0, x1, y1 = disc.bounds
        m = skia.Matrix()
        m.setScaleTranslate(x1 - x0, y1 - y0, x0, y0)
        sh = skia.GradientShader.MakeRadial(skia.Point(.36, .30), .78,
                                            [skia.Color(0x2E, 0x93, 0xFF), skia.Color(0x00, 0x7B, 0xFF), skia.Color(0x00, 0x62, 0xD8)],
                                            [0, .6, 1], skia.TileMode.kClamp, 0, m)
        fill(face, "#FFFFFF", det, shader=sh)
    for g, h, a in layers:
        fill(g, h, a)
    for g, h, a, where in extras:
        if where == "front":
            fill(g, h, a)
    surf.makeImageSnapshot().save(path, skia.kPNG)


def _job(args):
    name, f, path = args
    draw_frame(name, f, path)
    return f


if __name__ == "__main__":
    from multiprocessing import Pool
    names = sys.argv[1:] or list(ANIMS)
    for name in names:
        tl, states = run(name)
        d = os.path.join(HERE, "frames", name)
        os.makedirs(d, exist_ok=True)
        for old in os.listdir(d):
            os.remove(os.path.join(d, old))
        jobs = [(name, f, os.path.join(d, f"{f:04d}.png")) for f in range(tl.n)]
        with Pool(11) as pool:
            for _ in pool.imap_unordered(_job, jobs, chunksize=3):
                pass
        os.makedirs(os.path.join(HERE, "video"), exist_ok=True)
        out_ = os.path.join(HERE, "video", f"{name}.mp4")
        subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-loop", "1", "-framerate", str(FPS), "-i", os.path.join(HERE, "stage.png"),
                        "-framerate", str(FPS), "-i", os.path.join(d, "%04d.png"),
                        "-filter_complex", "[0][1]overlay=shortest=1,format=yuv420p", "-c:v", "libx264", "-crf", "15", "-preset", "slow",
                        "-movflags", "+faststart", out_], check=True)
        print(name, tl.n, "frames ->", out_, flush=True)
