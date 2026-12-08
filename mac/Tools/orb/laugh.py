"""Clicked, round 2: a real laugh instead of the old shake.

The old giggle rocked the head ±2.6° five times a second with a bounce twice as fast: at that speed the eye reads
it as stutter, not laughing. This one:
  1. the poke: a quick squash and widened eyes ("oh!")
  2. the pop: it springs up, the eyes squeeze into happy crescents, the mouth opens, cheeks flush
  3. four "ha"s, slowing and fading (3.3 a second, each a smooth dip with the mouth opening on it), while the head
     leans once to the side instead of rocking
  4. a breath out, the eyes open behind the last squeeze, and it settles to the plain logo.
Drawn at 120 a second.

  <venv>/bin/python laugh.py   -> frames/laugh/NNNN.png (120 fps)
"""
import math, os, sys
import anim
import expressions as X
from anim import Timeline, LOGO, eyes, inOut, out, in_, outBack, spring, late, smooth

NAME = "laugh"
SUB = 2

SQUEEZE = X.E(X.GIGGLE)
DEEPER = {k: (v + (-2.5 if k.endswith("arch") else 0)) for k, v in SQUEEZE.items()}
MOUTH = X.M(X.GIGGLE)


def beats(f0, period=18, amps=(1.0, .82, .62, .4)):
    """The "ha"s: each a smooth dip (sin² so it starts and ends at rest), the mouth opening on the dip."""
    f1 = f0 + period * len(amps)

    def fn(f):
        if f < f0 or f >= f1:
            return {}
        k = int((f - f0) // period)
        u = (f - f0) / period - k
        a = amps[k] * (smooth(f0, f0 + 4, f))
        d = a * math.sin(math.pi * u) ** 2
        return {"by": 3.2 * d, "bsy": -.045 * d, "bsx": .034 * d, "mry": 2.6 * d, "mcy": .8 * d,
                "Lcy": .7 * d, "Rcy": .7 * d}
    return fn


def laugh(drawn=True):
    """drawn: extras are asked for by drawing (120 a second, as draw_frame does); False for bake.py, which asks in
    sixtieths."""
    tl = Timeline(LOGO, 136)
    tl.go(0, 8, {"det": 1}, inOut)
    # 1. the poke
    tl.go(0, 6, {"by": 3, "bsy": .93, "bsx": 1.05}, out)
    tl.go(0, 6, {"Lry": tl.at("Lry", 0) + 2, "Rry": tl.at("Rry", 0) + 2}, out)
    # 2. the pop
    tl.go(6, 10, {"by": -4, "bsy": 1.06, "bsx": .96}, outBack(1.4))
    tl.go(7, 7, SQUEEZE, in_)
    tl.go(9, 10, MOUTH, outBack(1.6))
    tl.go(9, 14, {"blush": 1}, out)
    # two little sparkles as it pops (timed in sixtieths; the frames are drawn at 120)
    for fx in (anim.sparkle_fx(30, 34, 6, 12, 60), anim.sparkle_fx(136, 30, 4.5, 15, 64)):
        tl.extras.append((lambda f, st, states, fx=fx: fx(f / SUB, st, states)) if drawn else fx)
    tl.go(16, 14, {"by": 0, "bsy": 1, "bsx": 1}, inOut)
    # 3. the laugh: four "ha"s and one slow lean
    tl.adds.append(beats(22))
    tl.go(18, 40, {"brot": -6, "bx": -1.5}, inOut)
    tl.go(40, 12, DEEPER, inOut)
    tl.go(70, 20, SQUEEZE, inOut)
    tl.go(70, 30, {"brot": -1, "bx": 0}, inOut)
    # 4. a breath out, then open
    tl.go(92, 8, {"by": 1.5, "bsy": .97, "bsx": 1.02}, inOut)
    tl.go(100, 14, {"mh": 0, "mt": 0}, in_)
    tl.go(96, 7, X.E(X.NOTED), in_)          # the squeeze relaxes to a closed line
    # Open by growing a thin slit into the oval, lids parked clear: round the whole way, never boxy.
    awake = eyes("Awake")
    slit = {k: v for k, v in awake.items() if k[1:] in anim.LID_KEYS}
    slit.update({"Lry": 1.0, "Rry": 1.0, "Lcy": 82, "Rcy": 82})
    tl.set(104, slit)
    tl.go(104, 16, {"Lry": awake["Lry"], "Rry": awake["Rry"], "Lcy": awake["Lcy"], "Rcy": awake["Rcy"]}, outBack(1.25))
    tl.go(100, 22, {"blush": 0}, inOut)
    tl.go(100, 26, X.STILL, spring(.6))
    tl.go(116, 20, {"det": 0}, inOut)
    return tl


anim.ANIMS[NAME] = ("J2. Laugh", laugh)


def _job(args):
    f, path = args
    if NAME not in anim._cache:
        tl = laugh()
        anim._cache[NAME] = (tl, tl.frames(SUB))
    anim.draw_frame(NAME, f, path)
    return f


if __name__ == "__main__":
    from multiprocessing import Pool
    tl = laugh()
    anim._cache[NAME] = (tl, tl.frames(SUB))
    d = os.path.join(anim.HERE, "frames", NAME)
    os.makedirs(d, exist_ok=True)
    for old in os.listdir(d):
        os.remove(os.path.join(d, old))
    jobs = [(f, os.path.join(d, f"{f:04d}.png")) for f in range(tl.n * SUB)]
    with Pool(11) as pool:
        for _ in pool.imap_unordered(_job, jobs, chunksize=4):
            pass
    print(NAME, len(jobs), "frames at", 60 * SUB, "fps")
