"""Packs the approved orb animations into mac/Resources/Brand/orb.bin for the app.

Every frame is the exact geometry from anim.py (the same frames as the approved videos), simplified to within
1/60 of a unit and stored as shapes to fill, in drawing order. The app draws them at any size.

  python3 -m venv v && v/bin/pip install shapely && v/bin/python mac/Tools/orb/bake.py

Every clip is drawn at 120 frames a second (SUB drawings for each sixtieth the timings are written in), one for
each refresh of a ProMotion screen.

Format (little-endian, then raw DEFLATE):
  "ORB2", u8 frames a second, u16 clips
  clip:  u8 name length, name, u16 frames
  frame: u8 detail 0–255, i16×4 disc bounds, u8 layers
  layer: u8 r, g, b, alpha, u8 kind (0 the face: blue, then the shading by detail; 1 a flat colour), u16 polygons
  polygon: u8 rings; ring: u16 points, then i16 x, y steps from the point before (the first from 0, 0). Units ×64; the disc is centred at 80, 80, radius 50.
"""
import os, struct, sys, zlib, math
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from shapely.geometry import Polygon
import anim
import moments
import expressions
import laugh
from anim import face_layers, body_point, tapered, smooth, R, WHITE, BLUE

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "Resources", "Brand", "orb.bin")
Q = 64.0
SUB = 2                 # drawings per sixtieth of a second: 120 a second
TOL = 1 / 60


def hexrgb(h):
    return int(h[1:3], 16), int(h[3:5], 16), int(h[5:7], 16)


def polys(g):
    if g is None or g.is_empty:
        return []
    if isinstance(g, Polygon):
        return [g]
    return [p for p in getattr(g, "geoms", []) if isinstance(p, Polygon) and not p.is_empty]


def ring_bytes(r):
    pts = list(r.coords)[:-1]
    if len(pts) < 3:
        return None
    b = struct.pack("<H", len(pts))
    px = py = 0
    for x, y in pts:
        qx, qy = int(round(x * Q)), int(round(y * Q))
        b += struct.pack("<hh", qx - px, qy - py)
        px, py = qx, qy
    return b


def layer_bytes(g, colour, alpha, kind):
    ps = []
    for p in polys(g.simplify(TOL, preserve_topology=True)):
        rings = [ring_bytes(r) for r in [p.exterior] + list(p.interiors)]
        rings = [r for r in rings if r]
        if rings and rings[0] is not None:
            ps.append(struct.pack("<B", len(rings)) + b"".join(rings))
    if not ps or alpha <= .004:
        return None
    r, gg, b = hexrgb(colour)
    return struct.pack("<BBBBBH", r, gg, b, int(round(255 * min(1, alpha))), kind, len(ps)) + b"".join(ps)


def launch_in_place():
    """The launch as the app plays it: the body stays put (the app flies the view itself), leaning up and left,
    towards the top bar. Speed lines still trail, worked out from the path it would have flown."""
    tl = anim.launch()
    tl.extras = []
    tl.set(0, {"bdir": -30, "boy": 80})
    flight = anim.Timeline(anim.LOGO, tl.n)
    flight.go(30, 32, {"bx": -60}, anim.out)
    flight.go(30, 32, {"by": -71.3}, anim.outQuint)
    for k in ("bx", "by", "bs"):
        tl.segs.pop(k, None)
    for k in ("bdir",):
        tl.segs[k] = [z for z in tl.segs[k] if z[0] == 0]
    def path(f):
        return flight.at("bx", f), flight.at("by", f)

    def speed(f, s, states):
        if f < 32 or f > 70 or f < 2:
            return []
        (x0, y0), (x1, y1) = path(f - 2), path(f)
        vx, vy = (x1 - x0) / 2, (y1 - y0) / 2
        v = math.hypot(vx, vy)
        if v < .25:
            return []
        ux, uy = vx / v, vy / v
        nx, ny = -uy, ux
        cx, cy = body_point(s, 80, 80)
        out = []
        for off, lenk, lag in ((-.55, .75, 3.5), (0.0, 1.0, 0.0), (.55, .6, 6.0)):
            L = min(30.0, v * 3.4) * lenk * smooth(32, 35, f)
            if L < .6:
                continue
            sx = cx - ux * (R * 1.08 + 2.5 + lag * .4) + nx * off * R
            sy = cy - uy * (R * 1.08 + 2.5 + lag * .4) + ny * off * R
            out.append((tapered([(sx - ux * L, sy - uy * L), (sx, sy)], 2.6, wend=1.1), WHITE, min(1.0, v / 1.6), "behind"))
        return out
    tl.extras.append(speed)
    return tl


def sleeping():
    """Falls asleep, then keeps sleeping: one Z every 72 frames, a big one then a small one, and a breath every 72,
    so frames 240–383 repeat without a seam (frame 384 is frame 240 again)."""
    tl = anim.falls_asleep()
    tl.n = 384
    tl.adds = []
    tl.adds.append(anim.breathe(136, 10 ** 6, .012, 72))
    tl.extras = [anim.zed_fx(148 + 72 * i, **({} if i % 2 == 0 else dict(size=8, w=2.2, start=(120, 44)))) for i in range(5)]
    return tl


def clips():
    """(name, timeline, first frame, frames)"""
    out = []
    for name, make in (("charges", moments.charges), ("wake", moments.wake)):
        tl = make()
        out.append((name, tl, 0, tl.n))
    for name in ["look-around", "delighted", "worried", "surprised"]:
        tl = anim.ANIMS[name][1]()
        out.append((name, tl, 0, tl.n))
    sl = sleeping()
    out.append(("falls-asleep", sl, 0, 240))
    out.append(("asleep", sl, 240, 144))
    tl = launch_in_place()
    out.append(("launch", tl, 0, tl.n))
    for name, (_, make) in expressions.CLIPS.items():
        tl = make()
        out.append((name, tl, 0, tl.n))
    # Clicked, round 2: a real laugh in place of the old shake (laugh.py).
    tl = laugh.laugh(drawn=False)
    out.append(("laugh", tl, 0, tl.n))
    return out


def frame_bytes(tl, states, i):
    """Drawing i, at time i / SUB sixtieths."""
    s = states[i]
    f = i / SUB
    disc, face, layers = face_layers(s)
    extras = []
    for fn in tl.extras:
        extras += fn(f, s, states)
    ls = []
    for where in ("back", "behind"):
        ls += [layer_bytes(g, c, a, 1) for g, c, a, w in extras if w == where]
    ls.append(layer_bytes(face, BLUE, 1, 0))
    ls += [layer_bytes(g, c, a, 1) for g, c, a in layers]
    ls += [layer_bytes(g, c, a, 1) for g, c, a, w in extras if w == "front"]
    ls = [x for x in ls if x]
    x0, y0, x1, y1 = disc.bounds
    det = int(round(255 * max(0, min(1, s["det"]))))
    return struct.pack("<Bhhhh B", det, *(int(round(v * Q)) for v in (x0, y0, x1, y1)), len(ls)) + b"".join(ls)


if __name__ == "__main__":
    body = b"ORB2" + struct.pack("<B", anim.FPS * SUB)
    cs = clips()
    body += struct.pack("<H", len(cs))
    cache = {}
    for name, tl, f0, n in cs:
        if id(tl) not in cache:
            cache[id(tl)] = tl.frames(SUB)
        states = cache[id(tl)]
        nb = name.encode()
        body += struct.pack("<B", len(nb)) + nb + struct.pack("<H", n * SUB)
        for i in range(f0 * SUB, (f0 + n) * SUB):
            body += frame_bytes(tl, states, i)
        print(name, n * SUB, "frames", flush=True)
    c = zlib.compressobj(9, zlib.DEFLATED, -15)
    packed = c.compress(body) + c.flush()
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    open(OUT, "wb").write(packed)
    print(f"{len(body) // 1024} KB raw, {len(packed) // 1024} KB packed -> {os.path.normpath(OUT)}")
