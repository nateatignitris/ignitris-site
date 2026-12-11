"""End-to-end consistency checks on the demo data.

Run after changing scripts/demo_data.py:  python3 scripts/check_demo_data.py demo/sample_data.json
Exits non-zero and lists each kind of problem with one example if anything disagrees.
"""
import json, math, sys
from datetime import datetime, timedelta
from collections import Counter

d = json.load(open(sys.argv[1] if len(sys.argv) > 1 else "demo/sample_data.json"))
T = lambda s: datetime.fromisoformat(s)
meta = d["meta"]; AS_OF = T(meta["as_of"])
P = {p["id"]: p for p in d["programs"]}
PEOPLE = {p["id"]: p for p in d["people"]}
APPROVALS_FROM = T(P["intro"]["start"]) + timedelta(days=9)
CLASS_FROM = T(P["intro"]["start"]) + timedelta(days=23)
errs = Counter(); examples = {}
def bad(kind, msg):
    errs[kind] += 1
    examples.setdefault(kind, msg)

for p in d["people"]:
    prog = P[p["program"]]; V = prog["value"]; costs = [r["cost"] for r in prog["rungs"]]
    tl = [T(e[0]) for e in p["timeline"]]
    if tl != sorted(tl): bad("timeline out of order", p["id"])
    if p["last"] != p["timeline"][-1][0]: bad("last != last timeline event", p["id"])
    if any(t > AS_OF for t in tl): bad("timeline event after as_of", p["id"])
    if sum(s[1] for s in p["signals"]) != p["p0"]: bad("signals don't sum to p0", f'{p["id"]} {sum(s[1] for s in p["signals"])} vs {p["p0"]}')
    if abs(p["chances"][0] - p["p0"]) > 0.051: bad("chances[0] != p0", f'{p["id"]} {p["chances"][0]} vs {p["p0"]}')
    if any(b < a - 1e-9 for a, b in zip(p["chances"], p["chances"][1:])): bad("chance falls with a bigger offer", p["id"])
    ev = [p["chances"][k] / 100 * (V - c) for k, c in enumerate(costs)]
    best = max(range(len(ev)), key=lambda k: (round(ev[k], 6), -k))
    if best != p["best"]:
        # rounding of displayed chances can flip near-ties; flag only clear misses
        if ev[best] - ev[p["best"]] > 0.005: bad("best is not the max value after cost", f'{p["id"]} best={p["best"]} calc={best} ev={[round(x,2) for x in ev]}')
    if p["group"] == "control" and p["given"] != prog["current"]: bad("control not given today's rule", p["id"])
    if p["group"] == "ignitris" and p["given"] != p["best"] and not p["approval"]: bad("ignitris given != best without approval", p["id"])
    dec = T(p["decided"]); ent = T(p["entered"])
    if ent > dec: bad("entered after decided", p["id"])
    if p["outcome"] == "waiting" and dec <= AS_OF: bad("waiting but decided in the past", p["id"])
    if p["outcome"] != "waiting" and dec > AS_OF: bad("has outcome but decided in the future", p["id"])
    if p["outcome_t"]:
        ot = T(p["outcome_t"])
        if ot < dec: bad("outcome before decision", f'{p["id"]} {p["outcome_t"]} < {p["decided"]}')
        if ot > T(p["deadline"]): bad("outcome after deadline", p["id"])
        if ot > AS_OF: bad("outcome after as_of", p["id"])
    if p["outcome"] in ("open",) and T(p["deadline"]) <= AS_OF: bad("open but deadline passed", p["id"])
    # A lead can still join until the deadline; a member who turns down the offer and cancels has left at once.
    if p["outcome"] == "lost" and T(p["deadline"]) > AS_OF: bad("lost before deadline", p["id"])
    if p["outcome"] == "left" and not p["outcome_t"]: bad("left without a time", p["id"])
    if p["outcome"] in ("joined", "kept") and not p["outcome_t"]: bad("won without outcome time", p["id"])
    ap = p["approval"]
    if ap:
        # The offer that needed a yes is the one Ignitris chose; a declined one falls back to a smaller offer.
        if costs[p["best"]] <= meta["approval_over"]: bad("approval on a small offer", p["id"])
        if dec < APPROVALS_FROM: bad("approval before approvals began", p["id"])
        if ap["status"] == "pending" and dec.date() != AS_OF.date(): bad("pending approval not from today", p["id"])
    elif p["group"] == "ignitris" and costs[p["given"]] > meta["approval_over"] and APPROVALS_FROM <= dec <= AS_OF:
        bad("big offer after approvals began, no approval", p["id"])
    if any("class" in s[0].lower() for s in p["signals"]) and dec < CLASS_FROM: bad("class signal before it was added", p["id"])
    chose = [e for e in p["timeline"] if e[1] == "Ignitris" and e[2].startswith("Chose")]
    if chose and prog["rungs"][p["best"]]["label"].lower() not in chose[0][2].lower(): bad("timeline 'Chose' != best", f'{p["id"]} {chose[0][2]}')
    if p["program"] == "intro" and p["outcome_t"] and (T(p["outcome_t"]) - ent).days > 14: bad("join later than 14 days", p["id"])

acts = d["actions"]
for a in acts:
    p = PEOPLE.get(a["person"])
    if not p: bad("action for unknown person", a["id"]); continue
    if a["program"] != p["program"]: bad("action program mismatch", a["id"])
    if a["given"] != p["given"]: bad("action offer mismatch", a["id"])
    if a["dest"] != p["channel"]: bad("action channel mismatch", f'{a["id"]} {a["dest"]} vs {p["channel"]}')
    if (a["status"] == "approval") != bool(p["approval"] and p["approval"]["status"] == "pending"): bad("approval status mismatch", a["id"])
    if T(a["t"]).date() != AS_OF.date() or T(a["t"]) > AS_OF: bad("action not from this morning", a["id"])
    if abs((T(a["t"]) - T(p["decided"])).total_seconds()) > 60: bad("action time != decided time", f'{a["id"]} {a["t"]} vs {p["decided"]}')
acted = {a["person"] for a in acts}
for p in d["people"]:
    dec = T(p["decided"])
    if dec.date() == AS_OF.date() and dec <= AS_OF and p["id"] not in acted: bad("decided today but no action", p["id"])
if len(acted) != len(acts): bad("duplicate actions per person", "")

# Program statistics
def reach(people, narrowest_at=2000.0, alpha=0.05):
    """Standard errors the always-valid range reaches either side (anytimeReach in demo/dashboard.js)."""
    tuned = -2 * math.log(alpha) + math.log(1 - 2 * math.log(alpha))
    r = tuned * max(people, 1) / narrowest_at
    return math.sqrt(2 * (1 + 1 / r) * math.log(math.sqrt(1 + r) / alpha))

def est(prog, cutoff=None):
    V = prog["value"]
    rows = [r for r in prog["daily"] if (r["mature"] if cutoff is None else T(r["d"]) + timedelta(days=1 + prog["mature"]) <= cutoff)]
    out = []
    for g in (0, 1):
        n = sum(r["n"][g] for r in rows); S = sum(r["s"][g] for r in rows); C = sum(r["c"][g] for r in rows); C2 = sum(r["c2"][g] for r in rows)
        if not n: return None
        m = (S * V - C) / n; ex2 = (V * V * S - 2 * V * C + C2) / n
        out.append((n, S, C, m, max(0, ex2 - m * m)))
    (nt, St, Ct, mt, vt), (nc, Sc, Cc, mc, vc) = out
    diff = mt - mc; se = math.sqrt(vt / nt + vc / nc); r = reach(nt + nc)
    return dict(nt=nt, nc=nc, St=St, Sc=Sc, Ct=Ct, Cc=Cc, diff=diff, lo=diff - r * se, hi=diff + r * se)

for prog in d["programs"]:
    if "daily" not in prog: continue
    e = est(prog)
    for r in prog["daily"]:
        end = T(r["d"]) + timedelta(days=1 + prog["mature"])
        if r["mature"] != (end <= AS_OF): bad("daily mature flag wrong", f'{prog["id"]} {r["d"]}')
        for g in (0, 1):
            if r["s"][g] > r["n"][g]: bad("more successes than people", prog["id"])
    share = e["nc"] / (e["nt"] + e["nc"])
    print(f'{prog["id"]}: nt={e["nt"]} nc={e["nc"]} control share={share:.3f} diff={e["diff"]:.2f} range=({e["lo"]:.2f}, {e["hi"]:.2f})'
          f' rate t={e["St"]/e["nt"]:.3f} c={e["Sc"]/e["nc"]:.3f} given t={e["Ct"]/e["St"]:.2f} c={e["Cc"]/e["Sc"]:.2f}')
    bc = prog["by_club"]
    for g in (0, 1):
        if sum(c["n"][g] for c in bc) != (e["nt"], e["nc"])[g]: bad("by_club n != total", f'{prog["id"]} g{g} {sum(c["n"][g] for c in bc)}')
        if sum(c["s"][g] for c in bc) != (e["St"], e["Sc"])[g]: bad("by_club s != total", f'{prog["id"]} g{g}')
    rs = prog["rung_stats"]
    if sum(x[0] for x in rs["ignitris"]) != e["nt"]: bad("rung_stats n != ignitris total", f'{prog["id"]} {sum(x[0] for x in rs["ignitris"])} vs {e["nt"]}')
    if sum(x[1] for x in rs["ignitris"]) != e["St"]: bad("rung_stats s != ignitris successes", prog["id"])
    if sum(x[0] for x in rs["control"]) != e["nc"]: bad("rung_stats control n != total", prog["id"])
    nonzero_control = [k for k, x in enumerate(rs["control"]) if x[0]]
    if nonzero_control != [prog["current"]]: bad("control group got offers other than today's rule", f'{prog["id"]} {nonzero_control}')
    cal_n = sum(x[2] for x in prog["calibration"])
    if cal_n != e["nt"]: bad("calibration n != ignitris total", f'{prog["id"]} {cal_n} vs {e["nt"]}')
    # clear_since: from that morning onward the low end must stay above zero
    if prog.get("clear_since"):
        cs = T(prog["clear_since"]); day = cs; prev = est(prog, cs - timedelta(days=1))
        if prev and prev["lo"] > 0: bad("clear_since is not the first clear day", prog["id"])
        while day <= AS_OF:
            x = est(prog, day)
            if not x or x["lo"] <= 0: bad("range dips to zero after clear_since", f'{prog["id"]} {day.date()}')
            day += timedelta(days=1)
        print(f'  clear since {cs.date()}, day {(cs - T(prog["start"])).days} of the pilot')
    else:
        if e["lo"] > 0: bad("program clear but no clear_since", prog["id"])
    if prog["id"] == "intro":
        fee = meta["fee_share"] * e["lo"] * e["nt"]
        print(f'  total gain ${e["diff"]*e["nt"]:,.0f} range ${e["lo"]*e["nt"]:,.0f} to ${e["hi"]*e["nt"]:,.0f} fee ${fee:,.0f}')
    # change log is chronological and before as_of
    ts = [T(c["t"]) for c in prog.get("changes", [])]
    if ts != sorted(ts) or any(t > AS_OF for t in ts): bad("change log out of order or in the future", prog["id"])

# Population rows: chance rises with offer, values per mille
for prog in d["programs"]:
    for row in prog["population"]:
        if len(row) != len(prog["rungs"]) or any(b < a for a, b in zip(row, row[1:])) or not all(0 <= v <= 1000 for v in row):
            bad("population row malformed", prog["id"]); break

# Sources
for s in d["sources"]:
    if T(s["last"]) > AS_OF: bad("source synced in the future", s["id"])
    if len(s["daily"]) != 14: bad("source daily not 14 days", s["id"])

print(f'\npeople={len(d["people"])} actions={len(acts)} statuses={Counter(a["status"] for a in acts)}')
print("outcomes", Counter((p["program"], p["outcome"]) for p in d["people"]))
if errs:
    print("\nPROBLEMS")
    for k, v in errs.most_common(): print(f"  {v:4d}  {k}   e.g. {examples[k]}")
    sys.exit(1)
print("\nALL CHECKS PASS")
