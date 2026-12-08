"""Poses for the new moments, drawn for approval before any of them is animated.

Run with the orb venv: python new_poses.py  ->  new-poses.html (the sheet) and new-pose-N.html (one large).
Gaze is any direction: look(x, y) rolls the eyes round the sphere the same way the app's live eyes do.
"""
import sys
from orb import (POSES, CSS, pose, quad, sparkle, tapered, WHITE)

REST_L = dict(cx=57, cy=80, rx=16.75, ry=29.3, rot=0)
REST_R = dict(cx=103, cy=80, rx=16.75, ry=29.3, rot=0)
# Fully left and fully right, as on the model sheet (3 and 4).
LEFT_L, LEFT_R = dict(cx=49, cy=79, rx=11.6, ry=27.6, rot=4), dict(cx=90, cy=79, rx=15.4, ry=29, rot=0)
RIGHT_L, RIGHT_R = dict(cx=70, cy=79, rx=15.4, ry=29, rot=0), dict(cx=111, cy=79, rx=11.6, ry=27.6, rot=-4)


def mix(a, b, t):
    return {k: a[k] + (b[k] - a[k]) * t for k in a}


def look(x, y, **extra):
    """Both eyes looking at x, y (each -1..1; +y is down). Returns (L, R) for a pose."""
    t = abs(x)
    L = mix(REST_L, LEFT_L if x < 0 else RIGHT_L, t)
    R = mix(REST_R, LEFT_R if x < 0 else RIGHT_R, t)
    for e in (L, R):
        e["cy"] += y * 8
        e["ry"] *= 1 - abs(y) * .08
    for k, v in extra.items():
        L[k] = v
        R[k] = v
    return L, R


def both(L, R, **kw):
    return dict(L=L, R=R, **kw)


def line(p0, c, p1, w=3.2):
    return dict(type="line", pts=quad(p0, c, p1), w=w)


confetti = [(sparkle(22, 34, 7), WHITE), (sparkle(142, 22, 6), WHITE), (sparkle(152, 64, 4), WHITE),
            (sparkle(8, 70, 4), WHITE), (sparkle(118, 2, 4.5), WHITE)]
glint = [(sparkle(140, 30, 5.5), WHITE)]

# Touch ID: down and to the right, where the key is on a MacBook keyboard. Eyes a touch bigger: waiting for you.
tL, tR = look(.72, .75)
for e in (tL, tR):
    e["rx"] *= 1.05
    e["ry"] *= 1.03

# Reading: narrowed upper lids, the eyes travelling along a line.
READ_UP = dict(l=-.5, c=-.32, r=-.42)
rsL, rsR = look(-.72, .55)
reL, reR = look(.72, .55)
for e in (rsL, rsR, reL, reR):
    e["ry"] *= .9
    e["up"] = dict(READ_UP)

# Found them: eyes lifted and bright, lower lids just rising into a smile.
fL, fR = look(0, -.45)
for e in (fL, fR):
    e["rx"] *= 1.03
    e["lo"] = dict(l=.22, c=-.1, r=.22)

# Got it: the bottom of a nod. Looking down a little, content, a small smile.
gL, gR = look(0, .5)
for e in (gL, gR):
    e["lo"] = dict(l=.3, c=-.02, r=.3)

# Proud: chin up, eyes shut in content arches (calmer than delighted: no blush, no open mouth), a half smile.
PROUD_EYE = dict(cy=72, closed=dict(y=.05, arch=-6, t=3.0, w=.9))

# Understanding: the inner ends of the lids rise a little (a softer worried), looking down, a gentle mouth.
uL, uR = look(0, .45)
uL["up"] = dict(l=-.62, c=-.82, r=-1.02)
uR["up"] = dict(l=-1.02, c=-.82, r=-.62)

# Suspicious, side-eye: looking right with level, heavy lids; the mouth pushed to the side.
sL, sR = look(.8, 0)
for e in (sL, sR):
    e["up"] = dict(l=-.32, c=-.36, r=-.32)
sR["up"] = dict(l=-.22, c=-.26, r=-.22)

# Goodbye: a wink with the left eye, the right one smiling.
wR = dict(REST_R, cy=78)

NEW = [
    ("A. Touch ID", "Signing in. Leans toward the key and waits for your finger",
     both(tL, tR, body=dict(rot=5, sx=.97, sy=1.03, x=3, y=2))),
    ("B. Reading, start of a line", "Opening a member's file. Narrowed, at the left",
     both(rsL, rsR, body=dict(rot=-3))),
    ("C. Reading, end of the line", "Then it sweeps right, line after line",
     both(reL, reR, body=dict(rot=3))),
    ("D. Found them", "Members imported. Eyes lift, a small open smile",
     both(fL, fR, mouth=dict(type="hole", shape="D", cx=80, cy=108, rx=7.5, ry=5), body=dict(sy=1.03, sx=.98, y=-2))),
    ("E. Celebrate", "Setup finished. A hop, happy arches, wide smile",
     dict(L=dict(cy=68, closed=dict(y=.05, arch=-11, t=3.3, w=.95)), R=dict(cy=68, closed=dict(y=.05, arch=-11, t=3.3, w=.95)),
          blush=20, mouth=dict(type="hole", shape="D", cx=80, cy=102, rx=14, ry=10, tongue=True),
          body=dict(sy=1.1, sx=.92, y=-8), front=confetti)),
    ("F. Got it", "An offer approved. The bottom of a small nod",
     both(gL, gR, mouth=line((71, 113), (80, 119), (89, 113), 3.0), body=dict(sy=.96, sx=1.03, y=4))),
    ("G. Proud", "Approve all, or the report exported. Chin up, eyes shut, a half smile",
     dict(L=dict(PROUD_EYE), R=dict(PROUD_EYE), mouth=line((69, 107), (82, 116), (92, 104), 3.2),
          body=dict(sy=1.03, sx=.98, y=-3, rot=-5))),
    ("H. Understanding", "An offer declined. Softly sympathetic, no fuss",
     both(uL, uR, mouth=line((73, 115), (80, 117.5), (87, 115), 2.8))),
    ("I. Noted", "Saved. One firm blink with a dip",
     dict(L=dict(cy=82, closed=dict(y=0, arch=1.5, t=2.6, w=.92)), R=dict(cy=82, closed=dict(y=0, arch=1.5, t=2.6, w=.92)),
          body=dict(sy=.96, sx=1.03, y=3))),
    ("J. Giggle", "You clicked it. Eyes squeezed, laughing",
     dict(L=dict(cx=58, cy=72, rot=12, closed=dict(y=0, arch=-8, t=3.2, w=.88)),
          R=dict(cx=102, cy=72, rot=-12, closed=dict(y=0, arch=-8, t=3.2, w=.88)), blush=18,
          mouth=dict(type="hole", shape="D", cx=80, cy=103, rx=10.5, ry=7.5, tongue=True),
          body=dict(sx=1.06, sy=.94, rot=-6))),
    ("K. Suspicious, side-eye", "The audit trail doesn't add up. Heavy lids, looking aside",
     both(sL, sR, mouth=line((80, 114), (87, 113), (94, 111), 3.0), body=dict(rot=4))),
    ("L. Goodbye", "Locking Ignitris. A wink",
     dict(L=dict(cy=76, closed=dict(y=.05, arch=-8, t=3.1, w=.9)), R=wR,
          mouth=line((71, 111), (81, 119), (90, 110), 3.2), body=dict(rot=6), front=glint)),
]

if __name__ == "__main__":
    cells = []
    for i, (n, d, p) in enumerate(NEW):
        cells.append(f'<div class="cell"><div class="stg"><div class="bg"></div><div class="pane"></div>{pose(p, 200 + i)}</div>'
                     f'<div class="cap"><div class="n">{n}</div><div class="d">{d}</div></div></div>')
    html = (f'<!doctype html><html><head><meta charset="utf-8"><style>{CSS}</style></head><body><div class="wrap">'
            f'<h1>The orb, new moments</h1><p class="sub">Poses for approval. Once approved, each becomes a full animation '
            f'like the others.</p><div class="grid">{"".join(cells)}</div></div></body></html>')
    open("new-poses.html", "w").write(html)
    for k in sys.argv[1:]:
        i = ord(k.upper()) - ord("A")
        n, d, p = NEW[i]
        big = pose(p, 300 + i).replace('width="230" height="230"', 'width="900" height="900"')
        open(f"new-pose-{k.upper()}.html", "w").write(f'<!doctype html><html><head><style>{CSS}</style></head><body style="margin:0">'
                                                     f'<div class="stg" style="height:960px;width:960px"><div class="bg"></div><div class="pane"></div>{big}</div></body></html>')
    print("ok")
