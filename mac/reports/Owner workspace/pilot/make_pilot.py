#!/usr/bin/env python3
"""Makes two member lists for a made-up gym, four weeks apart, and the numbers Ignitris should show for them.

Every person is given a story ("stopped coming in", "froze", ...). The rows are written from the story, and the expected
numbers are counted from the story too, never from Ignitris and never from the rows. Nobody in here is real.

    python3 make_pilot.py <day of the second list, YYYY-MM-DD> <folder>
"""
import csv, json, sys, os, random
from collections import Counter, defaultdict
from datetime import date, timedelta

D2 = date.fromisoformat(sys.argv[1]); D1 = D2 - timedelta(days=28); out = sys.argv[2]
rnd = random.Random(20261224)
CLUBS = {"Alder": 1.0, "Birch": 0.85, "Cedar": 0.7, "Dogwood": 0.6, "Elm": 0.45, "Fir": 0.3}
# How many of each story at a club of size 1.
STORIES = {"steady": 190, "still quiet": 34, "quiet, then back": 10, "quiet, then canceled": 5, "quiet, then froze": 3, "stopped coming in": 16,
           "new, dropped off": 6, "joined since": 9, "still gone": 24, "gone, then rejoined": 4, "no visit date": 4, "missing since": 3, "over a year": 5, "gone long ago": 7}
FIRST = "Abel Bea Carl Dora Earl Faye Glen Hope Ivor Jill Kurt Lois Milo Nell Otto Pam Ray Sue Tim Una Vic Willa Xena Yves Zack Ada Bram Cleo Drew Edie Finn Gwen Hank Ines Jack Kate Lyle Mina Ned Opal Pete Rita Saul Tara Uma Vince Wade Yara Zeke Alba".split()
LAST = "Aldous Bright Calder Dray Easton Finch Garner Holt Irons Jessup Kemp Lowry Marsh Norris Odell Penn Quill Rusk Stroud Tilley Upton Voss Wick Yule Ziegler Ashby Boone Clegg Dunmore Estes Fuller Gage Hobbs Ingle Judd Knox Landry Mott Neal Orr".split()
names = [f"{f} {l}" for f in FIRST for l in LAST]; rnd.shuffle(names)

people, n = [], 0
def person(club, story, name=None, **kw):
    global n
    n += 1
    name = name or names.pop()
    p = dict(id=f"N{10000 + n}", name=name, email=f"{name.lower().replace(' ', '.')}@example.com", phone=f"503-555-{n % 10000:04d}", club=club, story=story)
    p.update(kw); people.append(p); return p
for club, size in CLUBS.items():
    for story, k in STORIES.items():
        for _ in range(max(1, round(k * size))): person(club, story)

# The people an owner would trip over.
person("Alder", "quiet, then back", "Sam Carter", email="sam.carter.one@example.com", phone="503-555-9001")          # two different people:
person("Alder", "still quiet", "Sam Carter", email="sam.carter.two@example.com", phone="503-555-9001")               # one name, one phone
person("Alder", "still quiet", "Rosa Lane", email="lane.family@example.com", phone="503-555-9002")                   # one household inbox,
person("Birch", "still quiet", "Theo Lane", email="lane.family@example.com", phone="503-555-9002")                   # two locations
person("Cedar", "still quiet", "Gail Winter", email="gail.winter@example.com", phone="503-555-9003")                 # on vacation
person("Cedar", "still quiet", "Noel Stopp", email="noel.stopp@example.com", phone="503-555-9004")                   # asks not to be contacted
person("Birch", "steady, new surname", "Dana Price", email="dana.price@example.com", phone="503-555-9005")           # same number and email, other name
twice = [person("Elm", "steady") for _ in range(3)]                                                                  # on the second list twice

def day(base, lo, hi): return (base - timedelta(days=rnd.randint(lo, hi))).isoformat()
def rows(p):
    """The person's row on the first and on the second list: (status, joined, last visit, canceled), or None."""
    old, s = day(D1, 420, 1500), p["story"]
    if s.startswith("steady"): return ("Active", old, day(D1, 0, 6), ""), ("Active", old, day(D2, 0, 6), "")
    if s == "still quiet": v = day(D1, 45, 200); return ("Active", old, v, ""), ("Active", old, v, "")
    if s == "quiet, then back": return ("Active", old, day(D1, 40, 150), ""), ("Active", old, day(D2, 1, 5), "")
    if s == "quiet, then canceled": v = day(D1, 45, 150); return ("Active", old, v, ""), ("Cancelled", old, v, day(D2, 8, 20))
    if s == "quiet, then froze": v = day(D1, 45, 150); return ("Active", old, v, ""), ("Frozen", old, v, "")
    if s == "stopped coming in": v = day(D1, 4, 9); return ("Active", old, v, ""), ("Active", old, v, "")
    if s == "new, dropped off": j, v = day(D1, 38, 44), day(D1, 18, 24); return ("Active", j, v, ""), ("Active", j, v, "")
    if s == "joined since": return None, ("Active", day(D2, 9, 20), day(D2, 1, 5), "")
    if s == "still gone": v = day(D1, 60, 210); e = (date.fromisoformat(v) + timedelta(days=20)).isoformat(); return ("Cancelled", old, v, e), ("Cancelled", old, v, e)
    if s == "gone, then rejoined":
        v = day(D1, 80, 200); e = (date.fromisoformat(v) + timedelta(days=20)).isoformat()
        return ("Cancelled", old, v, e), ("Active", day(D2, 8, 12), day(D2, 1, 5), "")
    if s == "no visit date": return ("Active", old, "", ""), ("Active", old, "", "")
    if s == "missing since": return ("Active", old, day(D1, 0, 6), ""), None
    if s == "over a year": v = day(D1, 380, 414); return ("Active", old, v, ""), ("Active", old, v, "")
    if s == "gone long ago": v = day(D1, 395, 415); return ("Cancelled", old, v, v), ("Cancelled", old, v, v)
    raise SystemExit(s)

HEAD = ["Member ID", "Full Name", "Email", "Phone", "Home Location", "Status", "Join Date", "Last Visit", "Cancel Date"]
one, two = [], []
for p in people:
    a, b = rows(p)
    def row(r, name): return [p["id"], name, p["email"], p["phone"], p["club"], r[0], r[1], r[2], r[3]]
    if a: one.append(row(a, p["name"]))
    if b: two.append(row(b, "Dana Moore" if p["story"].endswith("surname") else p["name"]))
    if p in twice: two.append(list(two[-1]))
rnd.shuffle(one); rnd.shuffle(two)
for name, r in (("Northside members, first list.csv", one), ("Northside members, four weeks later.csv", two)):
    with open(os.path.join(out, name), "w", newline="") as f: w = csv.writer(f); w.writerow(HEAD); w.writerows(r)

QUIET1 = {"still quiet", "quiet, then back", "quiet, then canceled", "quiet, then froze", "new, dropped off"}
QUIET2 = {"still quiet", "stopped coming in", "new, dropped off"}
FORMER1 = {"still gone", "gone, then rejoined"}; FORMER2 = {"still gone", "quiet, then canceled"}
NOT1 = {"joined since", "still gone", "gone, then rejoined", "gone long ago"}; NOT2 = {"still gone", "quiet, then canceled", "gone long ago", "missing since"}
KIND = {"stopped coming in": "nowInactive", "quiet, then back": "backIn", "quiet, then canceled": "canceled", "gone, then rejoined": "rejoined",
        "quiet, then froze": "froze", "joined since": "joined", "missing since": "missing", "steady, new surname": "unclear"}
def tally(inside, club=None): return sum(1 for p in people if (club is None or p["club"] == club) and inside(p["story"]))
def listed(not_, quiet, former, frozen):
    # Counted is everyone whose visits say something: members less the frozen and those with no visit date.
    f = lambda c: dict(members=tally(lambda s: s not in not_, c), frozen=tally(lambda s: s in frozen, c), overAYear=tally(lambda s: s == "over a year", c),
                       counted=tally(lambda s: s not in not_ and s not in frozen and s != "no visit date", c),
                       visiting=tally(lambda s: s not in not_ and s not in frozen and s not in quiet and s not in ("no visit date", "over a year"), c), inactive=tally(lambda s: s in quiet, c), newInactive=tally(lambda s: s == "new, dropped off", c),
                       former=tally(lambda s: s in former, c), noVisitDate=tally(lambda s: s == "no visit date", c))
    return dict(all=f(None), clubs={c: f(c) for c in CLUBS})
changes = {k: dict(all=tally(lambda s: KIND.get(s) == k), clubs={c: tally(lambda s: KIND.get(s) == k, c) for c in CLUBS}) for k in sorted(set(KIND.values()))}
back = sorted(p["email"] for p in people if p["story"] in ("quiet, then back", "gone, then rejoined"))
json.dump(dict(gym="Northside Fitness Group", first=D1.isoformat(), second=D2.isoformat(), rows=[len(one), len(two)], duplicateRows=len(twice),
               firstList=listed(NOT1, QUIET1, FORMER1, set()), secondList=listed(NOT2, QUIET2, FORMER2, {"quiet, then froze"}), changes=changes, backEmails=back), open(os.path.join(out, "expected.json"), "w"), indent=1)
e = json.load(open(os.path.join(out, "expected.json")))
print(e["rows"], e["firstList"]["all"], e["secondList"]["all"], {k: v["all"] for k, v in e["changes"].items()}, len(back))
