"""The newer animations: the opening (Charges up, chosen from three ideas: waits, gathers, charges) and the quick
bright wake-up for coming back to the Mac. Packed for the app by bake.py; previewed with

  <venv>/bin/python moments.py [names...]   -> frames/<name>/NNNN.png, then video/<name>.mp4

The eyes look anywhere, not between four poses: gaze(x, y) rolls both eyes round the sphere for any direction (the
eye on the far side narrows and tilts), the lids follow the look (looking down drops the upper lids), and saccades
dart with a small overshoot, then drift a little while they hold, as real eyes do.
"""
import math, os, sys, subprocess
from shapely.geometry import Point, LineString
from shapely import affinity
import anim
from anim import (Timeline, P, LOGO, AWAKE, eyes, lids_only, only, inOut, out, in_, inQuad, sineInOut, outBack, spring,
                  late, smooth, clamp, tremble, sway, UP0, LO0, WHITE, tapered, R)

FPS = anim.FPS
HERE = anim.HERE
RING = "#8FC3FF"


def mixf(a, b, t):
    return a + (b - a) * t


def gaze_geo(x, y, wide=0.0, lids=True):
    """Both eyes looking at (x, y), each −1…1 (y down). Built from the approved side-glance poses, for any angle."""
    m = math.hypot(x, y)
    if m > 1:
        x, y = x / m, y / m
    t = abs(x)
    if x <= 0:
        L = dict(cx=57 - 8 * t, rx=16.75 - 5.15 * t, ry=29.3 - 1.7 * t, rot=4 * t)
        Rr = dict(cx=103 - 13 * t, rx=16.75 - 1.35 * t, ry=29.3 - .3 * t, rot=0.0)
    else:
        L = dict(cx=57 + 13 * t, rx=16.75 - 1.35 * t, ry=29.3 - .3 * t, rot=0.0)
        Rr = dict(cx=103 + 8 * t, rx=16.75 - 5.15 * t, ry=29.3 - 1.7 * t, rot=-4 * t)
    out_ = {}
    for side, e in (("L", L), ("R", Rr)):
        cy = 80 - 1 * t + 9 * y
        ry = e["ry"] * (1 - .12 * abs(y)) * (1 + wide)
        rx = e["rx"] * (1 + wide * .7)
        out_.update({side + "cx": e["cx"], side + "cy": cy, side + "rx": rx, side + "ry": ry, side + "rot": e["rot"]})
        if lids:
            down = max(0.0, y)
            up = max(0.0, -y)
            # looking down, the upper lid follows the eye down; looking up, the lower lid lifts a touch
            out_.update({side + "ul": UP0["l"] - .1 * down, side + "uc": UP0["c"] + .42 * down, side + "ur": UP0["r"] - .1 * down,
                         side + "ll": LO0["l"], side + "lc": LO0["c"] - .2 * up, side + "lr": LO0["r"]})
    return out_


PLEASED_LO = dict(l=.3, c=-.05, r=.3)   # an arch over the lower part: a quick happy squint


def squint(v):
    """Lower lids part way to the pleased crescent (v 0…1), so they stay arched, never a flat shelf."""
    return {side + k: LO0[e] + (PLEASED_LO[e] - LO0[e]) * v for side in "LR" for k, e in (("ll", "l"), ("lc", "c"), ("lr", "r"))}


def look(tl, f0, d, x, y, ease=inOut, wide=0.0, lids=True, corners=None):
    tl.go(f0, d, gaze_geo(x, y, wide, lids), ease, corners=corners)


def dart(tl, f0, x, y, wide=0.0, lids=True, d=8):
    """A saccade: quick, a small overshoot, settled."""
    tl.go(f0, d, gaze_geo(x, y, wide, lids), outBack(1.25))


def drift(f0, f1, amp=.45, seed=0.0):
    """While the eyes hold, they never quite stop: a slow wander of a fraction of a unit."""
    def fn(f):
        if f < f0 or f > f1:
            return {}
        env = smooth(f0, f0 + 10, f) * (1 - smooth(f1 - 10, f1, f))
        u = (f - f0) / FPS
        dx = amp * env * (math.sin(2.1 * u + seed) * .6 + math.sin(3.7 * u + 1.3 + seed) * .4)
        dy = amp * env * .7 * (math.sin(1.7 * u + .5 + seed) * .6 + math.sin(4.3 * u + seed) * .4)
        return {"Lcx": dx, "Rcx": dx, "Lcy": dy, "Rcy": dy}
    return fn


def pulse(f0, amp, period, k="bsy", other="bsx"):
    """A small damped bounce from f0 (an impulse that rings out)."""
    def fn(f):
        if f < f0 or f > f0 + period * 2.2:
            return {}
        t = (f - f0) / period
        v = amp * math.sin(2 * math.pi * t) * math.exp(-2.4 * t)
        return {k: v, other: -v * .7}
    return fn

# ---------------------------------------------------------------- A. waits for you


def waits():
    """Patient and a little playful: thinks, looks round the room, checks the time, then pops ready."""
    tl = Timeline(LOGO, 252)
    tl.go(0, 14, {"det": 1}, inOut)
    # a slow tap of the foot all through: a tiny dip every 36 frames
    for f in range(18, 190, 36):
        tl.adds.append(pulse(f, -.018, 22))
    # thinks: up and right, lower lids lift a touch
    dart(tl, 14, .55, -.55)
    tl.go(16, 12, squint(.18), inOut)
    tl.adds.append(drift(22, 60, .5, 0.0))
    # one lid lowers a little: pondering
    tl.go(32, 16, {"Rul": -.12, "Ruc": -.62, "Rur": -.28}, inOut)
    tl.go(30, 20, {"brot": 2.5}, inOut)
    # up and across the ceiling, taking its time
    tl.go(60, 12, {"Rul": UP0["l"], "Ruc": UP0["c"], "Rur": UP0["r"]}, inOut)
    dart(tl, 60, -.35, -.7)
    tl.go(60, 22, {"brot": -2}, inOut)
    look(tl, 82, 40, .5, -.62, sineInOut)
    tl.go(82, 40, {"brot": 2}, sineInOut)
    # back to you, eyes a touch wide: "nearly?"
    tl.blink(122, 5, 1, 9, to=None)
    look(tl, 124, 14, 0, 0, out, wide=.05, lids=False)
    tl.go(124, 20, {"brot": 0}, spring(.5))
    tl.adds.append(drift(138, 172, .35, 2.0))
    # two little hums: hop, cheeks lift
    for f in (142, 160):
        tl.go(f, 6, {"by": -2.2} | squint(.5), out)
        tl.go(f + 6, 10, {"by": 0} | squint(0), inOut)
    # checks the time: down and left, lids follow
    dart(tl, 176, -.55, .55)
    tl.go(176, 14, {"brot": -3}, inOut)
    tl.adds.append(drift(184, 198, .25, 4.0))
    # ready: snaps to you, gathers, springs up
    dart(tl, 198, 0, 0, wide=.08, d=7)
    tl.go(198, 10, {"brot": 0}, out)
    tl.go(198, 8, {"bsy": .9, "bsx": 1.08, "by": 2}, out)
    tl.go(206, 8, {"bsy": 1.1, "bsx": .93, "by": -6}, out)
    tl.go(214, 18, {"bsy": 1, "bsx": 1, "by": 0}, spring(.45))
    look(tl, 214, 16, 0, 0, inOut, wide=0)
    tl.go(232, 20, {"det": 0}, inOut)
    return tl

# ---------------------------------------------------------------- B. gathers your data


def gathers():
    """Little lights fly in from all round (your data arriving). It watches each one in, each eye on its own, and
    takes it in with a small gulp. A last rush, then a pleased squint."""
    n = 262
    tl = Timeline(LOGO, n)
    tl.go(0, 14, {"det": 1}, inOut)
    # (start frame, angle in degrees, flight frames, size)
    dots = [(10, 205, 46, 2.6), (48, 340, 40, 2.4), (80, 262, 38, 2.8), (108, 150, 34, 2.2), (128, 312, 30, 2.5),
            (144, 186, 28, 2.3), (158, 40, 24, 2.1), (163, 120, 24, 2.4), (168, 232, 22, 2.2), (172, 290, 22, 2.6)]

    def pos(dot, f):
        f0, ang, life, sz = dot
        t = clamp((f - f0) / life)
        a = math.radians(ang + 26 * (1 - t))           # each one curves in
        r = 84 - (84 - 47) * inQuad(t)
        return 80 + r * math.cos(a), 80 + r * math.sin(a), t

    # where the eyes look each frame: the light that lands next, smoothed like a real eye (fast but not instant)
    gx = gy = 0.0
    vx = vy = 0.0
    track = []
    for f in range(n):
        live = [d for d in dots if d[0] - 4 <= f <= d[0] + d[2]]
        if live and f < 194:
            d = min(live, key=lambda d: d[0] + d[2])
            x, y, t = pos(d, max(f, d[0]))
            tx, ty = (x - 80) / 62, (y - 80) / 62
        else:
            tx, ty = 0.0, 0.0
        w, z = 2 * math.pi * 4.2, .78
        for _ in range(4):
            h = 1 / FPS / 4
            ax = w * w * (tx - gx) - 2 * z * w * vx
            ay = w * w * (ty - gy) - 2 * z * w * vy
            vx += ax * h; vy += ay * h
            gx += vx * h; gy += vy * h
        # how close the light is: the eyes turn in on it a little
        near = 0.0
        if live and f < 194:
            x, y, t = pos(d, max(f, d[0]))
            near = smooth(.55, 1, t)
        track.append((gx, gy, near))

    base = gaze_geo(0, 0)

    def eyes_fn(f):
        if f < 12 or f >= 200:
            return {}
        env = smooth(12, 22, f) * (1 - smooth(188, 199, f))
        x, y, near = track[f]
        g = gaze_geo(x, y)
        out_ = {k: (g[k] - base[k]) * env for k in g}
        out_["Lcx"] += 2.4 * near * env
        out_["Rcx"] -= 2.4 * near * env
        out_["Lrot"] += -3 * near * env
        out_["Rrot"] += 3 * near * env
        return out_
    tl.adds.append(eyes_fn)

    # each landing: a gulp (squash towards it) and a quick happy squint. Squints that overlap take the strongest,
    # never the sum, so the lids can't overshoot.
    lands = [d[0] + d[2] for d in dots]
    for d, land in zip(dots, lands):
        tl.adds.append(pulse(land, -.035 * (d[3] / 2.4), 16))

    def happy(f):
        v = 0.0
        for land in lands:
            t = f - land
            if 0 <= t <= 16:
                v = max(v, out(t / 4) if t < 4 else 1.0 if t < 7 else 1 - inOut((t - 7) / 9))
        if v <= 0:
            return {}
        return {k: squint(v)[k] - squint(0)[k] for k in squint(0)}
    tl.adds.append(happy)

    def lights(f, s, states=None):
        out_ = []
        for d in dots:
            if f < d[0] or f > d[0] + d[2]:
                continue
            x, y, t = pos(d, f)
            a = smooth(0, .15, t)
            sz = d[3] * (1 - .25 * t)
            out_.append((Point(x, y).buffer(sz, quad_segs=24), WHITE, a, "behind"))
            # a short trail
            pts = [pos(d, f - k)[:2] for k in (6, 3, 0)] if f - 6 >= d[0] else None
            if pts:
                out_.append((tapered(pts, sz * 1.2, wend=.3), RING, .45 * a, "behind"))
        return out_
    tl.extras.append(lights)
    # done: pleased, a nod
    tl.go(202, 16, eyes("Pleased"), inOut, corners=late(inOut))
    tl.go(200, 8, {"by": 2.2, "bsy": .97, "bsx": 1.02}, out)
    tl.go(208, 16, {"by": 0, "bsy": 1, "bsx": 1}, spring(.55))
    tl.blink_to(222, AWAKE, 6, 2, 10)
    tl.go(242, 20, {"det": 0}, inOut)
    return tl

# ---------------------------------------------------------------- C. charges up


def charges():
    """A single clean ring fills round it as the app loads. It focuses, follows the ring's head with its eyes, pushes
    when it stalls, and lights up when it closes."""
    n = 262
    tl = Timeline(LOGO, n)
    tl.go(0, 14, {"det": 1}, inOut)
    rad = 63.0
    FOCUS = lids_only(anim.mix(AWAKE, P["Determined"], .62))

    def prog(f):
        # quick, a stall at 62%, a push, then home
        if f < 20:
            return 0.0
        if f < 92:
            return .62 * out(clamp((f - 20) / 72))
        if f < 120:
            return .62 + .02 * smooth(92, 120, f)
        return .64 + .36 * inOut(clamp((f - 120) / 54))

    # focus: lids narrow and angle in
    tl.go(14, 16, FOCUS, inOut)
    # eyes ride round with the ring's head
    base = gaze_geo(0, 0, lids=False)

    def follow(f):
        if f < 18 or f > 182:
            return {}
        env = smooth(18, 30, f) * (1 - smooth(172, 182, f))
        a = -math.pi / 2 + 2 * math.pi * prog(f)
        g = gaze_geo(.62 * math.cos(a), .55 * math.sin(a), lids=False)
        return {k: (g[k] - base[k]) * env for k in g}
    tl.adds.append(follow)
    tl.adds.append(tremble(30, 92, .35, 9, .12))
    # the stall: eyes open up, "come on", then a push
    tl.go(96, 10, {k: v for k, v in lids_only(AWAKE).items()} | {"Lry": 30.4, "Rry": 30.4}, out)
    tl.go(108, 6, {"bsy": .9, "bsx": 1.07}, out)
    tl.go(110, 10, FOCUS | {"Lry": 29.3, "Rry": 29.3}, inOut)
    tl.go(114, 14, {"bsy": 1.03, "bsx": .98}, out)
    tl.adds.append(tremble(120, 172, .55, 11, .15))
    tl.go(128, 20, {"bsy": 1, "bsx": 1}, inOut)
    # closed: wide, a hop, then a pleased squint
    tl.go(176, 8, lids_only(AWAKE) | {"Lry": 31.5, "Rry": 31.5, "Lrx": 17.6, "Rrx": 17.6}, out)
    tl.go(176, 6, {"bsy": .9, "bsx": 1.08}, out)
    tl.go(182, 10, {"bsy": 1.1, "bsx": .93, "by": -7}, out)
    tl.go(192, 20, {"bsy": 1, "bsx": 1, "by": 0}, spring(.45))
    tl.go(194, 14, eyes("Pleased"), inOut, corners=late(inOut))
    tl.blink_to(222, AWAKE, 6, 2, 10)
    tl.go(242, 20, {"det": 0}, inOut)

    def ring(f, s, states=None):
        out_ = []
        if f < 8 or f > 214:
            return out_
        show = smooth(8, 20, f)
        cx, cy = 80 + s["bx"], 80 + s["by"]
        if f < 176:
            track = Point(cx, cy).buffer(rad + .7, quad_segs=96).difference(Point(cx, cy).buffer(rad - .7, quad_segs=96))
            out_.append((track, WHITE, .1 * show, "back"))
            p = prog(f)
            if p > .002:
                k = max(2, int(240 * p))
                pts = [(cx + rad * math.cos(-math.pi / 2 + 2 * math.pi * p * i / k), cy + rad * math.sin(-math.pi / 2 + 2 * math.pi * p * i / k))
                       for i in range(k + 1)]
                out_.append((LineString(pts).buffer(1.3, cap_style="round", join_style="round", quad_segs=16), WHITE, .9 * show, "back"))
        else:
            # it closes, flashes and spreads out
            t = clamp((f - 176) / 34)
            r = rad + 18 * out(t)
            w = 1.3 + 1.4 * (1 - t)
            g = Point(cx, cy).buffer(r + w, quad_segs=96).difference(Point(cx, cy).buffer(r - w, quad_segs=96))
            out_.append((g, WHITE, .95 * (1 - smooth(.1, 1, t)), "back"))
        return out_
    tl.extras.append(ring)
    return tl


# ---------------------------------------------------------------- waking, quick and bright


def shake(f0, f1, deg=5.0, period=9.0):
    """A shake of the head, dying away."""
    def fn(f):
        if f < f0 or f > f1:
            return {}
        t = (f - f0) / (f1 - f0)
        v = math.sin(2 * math.pi * (f - f0) / period) * math.exp(-3.2 * t) * smooth(f0, f0 + 2, f)
        return {"brot": deg * v, "fx": -.5 * v}
    return fn


def wake():
    """From asleep: a stir, the eyes pop open a touch too wide, a quick shake of the head, a blink, and it's back.
    No yawn, no heavy lids."""
    tl = Timeline(P["Asleep"], 96)
    tl.go(0, 6, {"bsy": .95, "bsx": 1.04, "by": 1}, out)
    tl.go(0, 6, {"mh": 0}, in_)
    tl.go(6, 10, eyes("Awake") | {"Lry": 31, "Rry": 31, "Lrx": 17.6, "Rrx": 17.6}, out, corners=late(out))
    tl.go(6, 9, {"bsy": 1.08, "bsx": .94, "by": -4}, out)
    tl.adds.append(shake(15, 42, 5.0, 9.0))
    tl.go(15, 24, {"bsy": 1, "bsx": 1, "by": 0}, spring(.5))
    tl.go(30, 16, {"Lry": 29.3, "Rry": 29.3, "Lrx": 16.75, "Rrx": 16.75}, inOut)
    tl.blink(52, 5, 1, 8)
    tl.go(72, 24, {"det": 0}, inOut)
    return tl


IDEAS = {"wake": ("Wakes up", wake), "wait-a-waits": ("A. Waits for you", waits), "wait-b-gathers": ("B. Gathers your data", gathers),
         "wait-c-charges": ("C. Charges up", charges)}
anim.ANIMS.update(IDEAS)


def _job(args):
    name, f, path = args
    anim.draw_frame(name, f, path)
    return f


if __name__ == "__main__":
    from multiprocessing import Pool
    names = sys.argv[1:] or list(IDEAS)
    for name in names:
        tl, states = anim.run(name)
        d = os.path.join(HERE, "frames", name)
        os.makedirs(d, exist_ok=True)
        for old in os.listdir(d):
            os.remove(os.path.join(d, old))
        jobs = [(name, f, os.path.join(d, f"{f:04d}.png")) for f in range(tl.n)]
        with Pool(11) as pool:
            for _ in pool.imap_unordered(_job, jobs, chunksize=3):
                pass
        out_ = os.path.join(HERE, "video", f"{name}.mp4")
        subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-loop", "1", "-framerate", str(FPS), "-i", os.path.join(HERE, "stage.png"),
                        "-framerate", str(FPS), "-i", os.path.join(d, "%04d.png"),
                        "-filter_complex", "[0][1]overlay=shortest=1,format=yuv420p", "-c:v", "libx264", "-crf", "15", "-preset", "slow",
                        "-movflags", "+faststart", out_], check=True)
        print(name, tl.n, "frames ->", out_, flush=True)
