"""The character's new moments, animated from the poses in new_poses.py (A to L). Each starts and ends on the plain
logo and moves in its own way. Packed for the app by bake.py; previewed with

  <venv>/bin/python expressions.py [names...]   -> frames/<name>/NNNN.png, then sheets/<name>.png

  touch-id     A  signing in: leans toward the key and waits for a finger
  reading      B/C opening a member's file: the eyes hop along three lines
  found        D  members imported: eyes lift, a small open smile
  celebrate    E  setup finished: two hops, happy arches, confetti
  got-it       F  an offer approved: a small double nod
  proud        G  approve all, or a report exported: chin up, eyes shut, half smile
  understand   H  an offer declined: softly sympathetic, one slow nod
  noted        I  saved: one firm blink with a dip
  giggle       J  clicked: eyes squeezed, laughing
  suspicious   K  the audit trail doesn't add up: heavy lids, a slow side-eye
  goodbye      L  locking: a wink
"""
import math, os, sys
import anim
import new_poses as NP
from anim import (Timeline, LOGO, AWAKE, eyes, lids_only, only, to_state, inOut, out, in_, sineInOut, outBack, spring,
                  late, smooth, clamp, breathe, sway, sparkle_fx)
from moments import gaze_geo, drift, pulse

FPS = anim.FPS
HERE = anim.HERE
STILL = {"bx": 0, "by": 0, "bsx": 1, "bsy": 1, "brot": 0}


def line(p0, c, p1, w=3.2):
    """A mouth line through p0 and p1, bent toward c (a quadratic), as the app's mouth draws it."""
    mid = (p0[1] + p1[1]) / 2
    return dict(type="line", w=w, line=dict(mx0=p0[0], mx1=p1[0], my=mid, mtilt=p1[1] - p0[1], mbend=(c[1] - mid) / 2,
                                           mwave=0, mwaves=1.5))


def both(L, R, **kw):
    return dict(L=L, R=R, **kw)


TOUCH = to_state(both(NP.tL, NP.tR, body=dict(rot=5, sx=.97, sy=1.03, x=3, y=2)))
READ_S = to_state(both(NP.rsL, NP.rsR, body=dict(rot=-3)))
READ_E = to_state(both(NP.reL, NP.reR, body=dict(rot=3)))
FOUND = to_state(both(NP.fL, NP.fR, mouth=dict(type="hole", shape="D", cx=80, cy=108, rx=7.5, ry=5), body=dict(sy=1.03, sx=.98, y=-2)))
ARCH = dict(cy=68, closed=dict(y=.05, arch=-11, t=3.3, w=.95))
CELEB = to_state(dict(L=dict(ARCH), R=dict(ARCH), blush=20, mouth=dict(type="hole", shape="D", cx=80, cy=102, rx=14, ry=10, tongue=True),
                      body=dict(sy=1.1, sx=.92, y=-8)))
GOT = to_state(both(NP.gL, NP.gR, mouth=line((71, 113), (80, 119), (89, 113), 3.0), body=dict(sy=.96, sx=1.03, y=4)))
PROUD = to_state(dict(L=dict(NP.PROUD_EYE), R=dict(NP.PROUD_EYE), mouth=line((69, 107), (82, 116), (92, 104), 3.2),
                      body=dict(sy=1.03, sx=.98, y=-3, rot=-5)))
UNDER = to_state(both(NP.uL, NP.uR, mouth=line((73, 115), (80, 117.5), (87, 115), 2.8)))
SHUT = dict(cy=82, closed=dict(y=0, arch=1.5, t=2.6, w=.92))
NOTED = to_state(dict(L=dict(SHUT), R=dict(SHUT), body=dict(sy=.96, sx=1.03, y=3)))
GIGGLE = to_state(dict(L=dict(cx=58, cy=72, rot=12, closed=dict(y=0, arch=-8, t=3.2, w=.88)),
                       R=dict(cx=102, cy=72, rot=-12, closed=dict(y=0, arch=-8, t=3.2, w=.88)), blush=18,
                       mouth=dict(type="hole", shape="D", cx=80, cy=103, rx=10.5, ry=7.5, tongue=True), body=dict(sx=1.06, sy=.94, rot=-6)))
SUSP = to_state(both(NP.sL, NP.sR, mouth=line((80, 114), (87, 113), (94, 111), 3.0), body=dict(rot=4)))
BYE = to_state(dict(L=dict(cy=76, closed=dict(y=.05, arch=-8, t=3.1, w=.9)), R=NP.wR, mouth=line((71, 111), (81, 119), (90, 110), 3.2),
                    body=dict(rot=6)))

E = lambda s: only(s, "eyes")
M = lambda s: only(s, "mouth")
B = lambda s: only(s, "body")
GEO = ("cx", "cy", "rx", "ry", "rot")


def geo(s):
    return {k: v for k, v in s.items() if k[0] in "LR" and k[1:] in GEO}


def shift(s, dy=0.0, dx=0.0):
    o = dict(s)
    for side in "LR":
        if side + "cy" in o:
            o[side + "cy"] += dy
            o[side + "cx"] += dx
    return o


def home(tl, f0, d=18, mouth=True, corners=None):
    """Back to the awake face and a still body, ready to fade to the logo."""
    tl.go(f0, d, eyes("Awake"), inOut, corners=corners)
    if mouth:
        tl.go(f0, min(d, 14), {"mh": 0, "mt": 0, "ml": 0}, in_)
    tl.go(f0, d + 6, STILL, spring(.6))


def giggle_fx(f0, f1):
    """Laughing: the head rocks, and the body bounces twice as fast; it builds, then dies away."""
    def fn(f):
        if f < f0 or f > f1:
            return {}
        env = smooth(f0, f0 + 6, f) * (1 - smooth(f1 - 26, f1, f))
        u = f - f0
        return {"brot": 2.6 * env * math.sin(2 * math.pi * u / 12), "bsy": .028 * env * math.sin(2 * math.pi * u / 6),
                "bsx": -.02 * env * math.sin(2 * math.pi * u / 6), "by": -.8 * env * abs(math.sin(2 * math.pi * u / 12))}
    return fn

# ---------------------------------------------------------------- the twelve


def touch_id():
    """Leans toward the key, looks up at you as if to say go on, then back to the key, waiting."""
    tl = Timeline(LOGO, 240)
    tl.go(0, 12, {"det": 1}, inOut)
    tl.go(10, 12, geo(TOUCH), outBack(1.25))
    tl.go(10, 10, lids_only(TOUCH), inOut)
    tl.go(12, 20, B(TOUCH), out)
    tl.adds.append(drift(24, 96, .4))
    tl.blink(60, 5, 2, 9)
    # a glance up at you
    tl.go(96, 8, gaze_geo(-.05, -.15, .04), outBack(1.2))
    tl.go(96, 14, {"brot": 2, "by": 0, "bx": 1.5}, inOut)
    tl.adds.append(pulse(106, -.025, 12))
    tl.go(124, 9, geo(TOUCH) | lids_only(TOUCH), outBack(1.2))
    tl.go(124, 16, B(TOUCH), inOut)
    tl.adds.append(drift(134, 196, .4, 1.7))
    tl.adds.append(breathe(130, 200, .01, 44))
    tl.blink(166, 5, 2, 9)
    home(tl, 196, 18)
    tl.go(220, 20, {"det": 0}, inOut)
    return tl


def reading():
    """Narrowed eyes hop along a line, sweep back, and read the next: three lines, then it looks up."""
    tl = Timeline(LOGO, 236)
    tl.go(0, 12, {"det": 1}, inOut)
    tl.go(10, 14, E(READ_S), inOut)
    tl.go(10, 16, B(READ_S), inOut)
    f = 28
    for n in range(3):
        dy = n * 3.0
        for k in range(1, 4):
            t = k / 3
            tl.go(f, 6, shift(geo(anim.mix(READ_S, READ_E, t)), dy), outBack(1.15))
            f += 10
        tl.go(f - 30, 30, {"brot": 3}, inOut)
        if n < 2:
            # back to the start of the next line: one quick sweep
            tl.go(f + 2, 8, shift(geo(READ_S), dy + 3), out)
            tl.go(f + 2, 14, {"brot": -3}, inOut)
            f += 14
    # done: looks up from the page
    end = f + 6
    tl.blink_to(end, AWAKE, 5, 2, 10)
    tl.go(end, 22, STILL, spring(.6))
    tl.go(end + 28, 20, {"det": 0}, inOut)
    tl.n = end + 48
    return tl


def found():
    """A little gasp of pleasure: a dip, the eyes lift bright, a small open smile, a bounce."""
    tl = Timeline(LOGO, 150)
    tl.go(0, 12, {"det": 1}, inOut)
    tl.go(10, 7, {"bsy": .95, "bsx": 1.03, "by": 1.5}, inOut)
    tl.go(10, 7, shift(geo(AWAKE), 1.5), inOut)
    tl.go(17, 11, E(FOUND), outBack(1.4))
    tl.go(17, 10, B(FOUND), out)
    tl.go(19, 12, M(FOUND), outBack(1.7))
    tl.adds.append(pulse(27, .035, 14))
    tl.extras.append(sparkle_fx(130, 36, 5, 22, 92))
    tl.adds.append(drift(32, 96, .35))
    tl.blink(68, 5, 1, 9)
    home(tl, 98, 18)
    tl.go(130, 20, {"det": 0}, inOut)
    return tl


def celebrate():
    """Gathers, hops high with its eyes in happy arches and a wide smile, lands, hops again, and glows."""
    tl = Timeline(LOGO, 216)
    tl.go(0, 12, {"det": 1}, inOut)
    tl.go(10, 13, {"bsy": .86, "bsx": 1.1, "by": 2}, inOut)
    tl.go(10, 13, shift(lids_only(anim.mix(AWAKE, CELEB, .35)) | geo(AWAKE), 2), inOut)
    # the hop
    tl.go(23, 8, {"bsy": 1.12, "bsx": .91}, out)
    tl.go(23, 13, {"by": -15}, out)
    tl.go(24, 8, E(CELEB), out)
    tl.go(25, 13, M(CELEB), outBack(1.6))
    tl.go(27, 16, {"blush": 1}, out)
    tl.go(31, 8, {"bsy": 1.03, "bsx": .98}, inOut)
    tl.extras += [sparkle_fx(22, 34, 7, 26, 150), sparkle_fx(142, 22, 6, 29, 156), sparkle_fx(152, 64, 4, 33, 160),
                  sparkle_fx(8, 70, 4, 36, 154), sparkle_fx(118, 2, 4.5, 31, 162)]
    tl.go(36, 11, {"by": 0}, in_)
    tl.go(41, 6, {"bsy": 1.07, "bsx": .95}, in_)
    tl.go(47, 6, {"bsy": .9, "bsx": 1.08}, out)
    # a smaller second hop
    tl.go(53, 9, {"by": -7, "bsy": 1.06, "bsx": .96}, out)
    tl.go(62, 9, {"by": 0, "bsy": 1.02, "bsx": .99}, in_)
    tl.go(71, 5, {"bsy": .94, "bsx": 1.05}, out)
    tl.go(76, 24, {"bsy": 1, "bsx": 1}, spring(.45))
    tl.adds.append(breathe(98, 140, .012, 40))
    tl.adds.append(sway(98, 140, 1.5, 42))
    tl.go(140, 20, eyes("Awake"), inOut, corners=late(inOut))
    tl.go(140, 14, {"mh": 0, "mt": 0}, in_)
    tl.go(140, 20, {"blush": 0}, inOut)
    tl.go(140, 24, STILL, spring(.6))
    tl.blink(172, 5, 2, 10)
    tl.go(196, 20, {"det": 0}, inOut)
    return tl


def got_it():
    """The bottom of a nod, content, a small smile; up, a smaller nod, done."""
    tl = Timeline(LOGO, 110)
    tl.go(0, 10, {"det": 1}, inOut)
    tl.go(8, 10, E(GOT), inOut)
    tl.go(8, 10, B(GOT), inOut)
    tl.go(10, 12, M(GOT), out)
    tl.go(18, 10, {"by": -1, "bsy": 1.01, "bsx": .995}, inOut)
    tl.go(18, 10, shift(geo(GOT), -3), inOut)
    tl.go(28, 8, {"by": 2.5, "bsy": .98, "bsx": 1.015}, inOut)
    tl.go(28, 8, geo(GOT), inOut)
    tl.go(36, 22, {"by": 0, "bsy": 1, "bsx": 1}, spring(.55))
    home(tl, 70, 16)
    tl.go(90, 20, {"det": 0}, inOut)
    return tl


def proud():
    """Breathes in, chin up, eyes shut in content arches, a half smile; holds it a moment, then lets it go."""
    tl = Timeline(LOGO, 172)
    tl.go(0, 12, {"det": 1}, inOut)
    tl.go(10, 18, B(PROUD), inOut)
    tl.go(12, 12, E(PROUD), in_)
    tl.go(20, 14, M(PROUD), out)
    tl.adds.append(breathe(30, 112, .016, 48))
    tl.go(112, 18, eyes("Awake"), inOut, corners=late(inOut))
    tl.go(112, 14, {"ml": 0}, in_)
    tl.go(112, 28, STILL, spring(.6))
    tl.blink(140, 5, 2, 9)
    tl.go(152, 20, {"det": 0}, inOut)
    return tl


def understand():
    """Looks down softly, the inner lids rising a little, a gentle mouth, one slow nod: that's fine."""
    tl = Timeline(LOGO, 190)
    tl.go(0, 14, {"det": 1}, inOut)
    tl.go(12, 24, E(UNDER), inOut)
    tl.go(12, 26, {"brot": -2, "by": 1}, inOut)
    tl.go(22, 18, M(UNDER), out)
    tl.go(46, 14, {"by": 3, "bsy": .985, "bsx": 1.01}, inOut)
    tl.go(46, 14, shift(geo(UNDER), 1.5), inOut)
    tl.go(60, 18, {"by": 1, "bsy": 1, "bsx": 1}, inOut)
    tl.go(60, 18, geo(UNDER), inOut)
    tl.adds.append(drift(70, 126, .3, .8))
    tl.blink(92, 7, 3, 12)
    home(tl, 128, 22)
    tl.go(170, 20, {"det": 0}, inOut)
    return tl


def noted():
    """One firm blink, with a dip: got it, saved."""
    tl = Timeline(LOGO, 66)
    tl.go(0, 8, {"det": 1}, inOut)
    tl.go(6, 5, E(NOTED), in_)
    tl.go(6, 6, B(NOTED), out)
    tl.go(17, 10, eyes("Awake"), out, corners=late(out))
    tl.go(17, 22, STILL, spring(.5))
    tl.go(46, 20, {"det": 0}, inOut)
    return tl


def giggle():
    """Squeezes its eyes shut and laughs, rocking, then gets its breath back."""
    tl = Timeline(LOGO, 150)
    tl.go(0, 10, {"det": 1}, inOut)
    tl.go(8, 7, E(GIGGLE), in_)
    tl.go(8, 8, B(GIGGLE), out)
    tl.go(10, 10, M(GIGGLE), outBack(1.8))
    tl.go(10, 12, {"blush": 1}, out)
    tl.adds.append(giggle_fx(16, 100))
    tl.go(100, 16, eyes("Awake"), inOut, corners=late(inOut))
    tl.go(100, 12, {"mh": 0, "mt": 0}, in_)
    tl.go(100, 18, {"blush": 0}, inOut)
    tl.go(100, 24, STILL, spring(.55))
    tl.go(130, 20, {"det": 0}, inOut)
    return tl


def suspicious():
    """Lids come down heavy, the eyes slide slowly aside, a crooked mouth; a glance back at you, then aside again."""
    tl = Timeline(LOGO, 232)
    tl.go(0, 12, {"det": 1}, inOut)
    tl.go(10, 14, lids_only(SUSP), inOut)
    tl.go(24, 28, geo(SUSP), sineInOut)
    tl.go(24, 30, B(SUSP), inOut)
    tl.go(34, 16, M(SUSP), out)
    heavier = {k: v + .1 for k, v in lids_only(SUSP).items() if k[1:] in ("ul", "uc", "ur")}
    tl.go(64, 10, heavier, inOut)
    # a look back at you, lids still heavy
    front = {k: v for k, v in gaze_geo(0, 0, lids=False).items()}
    tl.go(100, 8, front, outBack(1.2))
    tl.go(100, 12, {"brot": 1}, inOut)
    tl.go(122, 16, geo(SUSP), sineInOut)
    tl.go(122, 18, {"brot": 4}, inOut)
    tl.adds.append(drift(140, 170, .25, 2.2))
    home(tl, 172, 20)
    tl.go(212, 20, {"det": 0}, inOut)
    return tl


def goodbye():
    """Tilts its head, smiles, and winks."""
    tl = Timeline(LOGO, 118)
    tl.go(0, 10, {"det": 1}, inOut)
    tl.go(8, 16, B(BYE), out)
    tl.go(8, 10, {k: v for k, v in E(BYE).items() if k[0] == "R"}, inOut)
    tl.go(12, 12, M(BYE), out)
    tl.go(14, 6, {k: v for k, v in E(BYE).items() if k[0] == "L"}, in_)
    tl.extras.append(sparkle_fx(140, 30, 5.5, 19, 52))
    tl.go(52, 12, eyes("Awake"), out, corners=late(out))
    tl.go(52, 12, {"ml": 0}, in_)
    tl.go(52, 26, STILL, spring(.55))
    tl.go(98, 20, {"det": 0}, inOut)
    return tl


CLIPS = {"touch-id": ("A. Touch ID", touch_id), "reading": ("B/C. Reading", reading), "found": ("D. Found them", found),
         "celebrate": ("E. Celebrate", celebrate), "got-it": ("F. Got it", got_it), "proud": ("G. Proud", proud),
         "understand": ("H. Understanding", understand), "noted": ("I. Noted", noted), "giggle": ("J. Giggle", giggle),
         "suspicious": ("K. Suspicious", suspicious), "goodbye": ("L. Goodbye", goodbye)}
anim.ANIMS.update(CLIPS)


def _job(args):
    name, f, path = args
    anim.draw_frame(name, f, path)
    return f


if __name__ == "__main__":
    from multiprocessing import Pool
    names = sys.argv[1:] or list(CLIPS)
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
        print(name, tl.n, "frames", flush=True)
