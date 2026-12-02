#!/usr/bin/env python3
"""Generate demo/sample_data.json for the Ignitris demo console.

The data describes a fictional AI app ("Sample AI app") during a 30-day pilot.
Every new user is scored for intent from what they do. 80% of signups get free
credits from Ignitris; a random 20% holdout keeps the app's old rule (500 free
credits at signup), so the two groups can be compared fairly.

Everything is simulated hour by hour, so numbers agree with each other: a user's
sessions, credits and score only count what has happened by "now", and each
decision records the score the user had at that moment.

Nothing here is real. The page moves every date forward by whole days so the
last moment in the file reads as today (see computeShift in demo/dashboard.js).

Run:  python3 scripts/demo_data.py          (DEMO_SEED=n to try another draw)
"""
import json
import math
import os
import random
from datetime import datetime, timedelta
from pathlib import Path

SEED = int(os.environ.get("DEMO_SEED", 6))
OUT = Path(__file__).resolve().parent.parent / "demo" / "sample_data.json"

DAYS = 30                                  # complete days in the pilot
AS_OF = datetime(2026, 12, 1, 9, 12)       # "now" in the file: the morning after the pilot's last day
START = AS_OF.replace(hour=0, minute=0) - timedelta(days=DAYS)
SIGNUPS_PER_DAY = 1000
GROWTH_PER_DAY = 0.004
CONTROL_SHARE = 0.20
MATURE_DAYS = 14                           # conversion is judged 14 days after signup

PLAN = {"name": "Pro", "price": 20}
CREDIT_COST = 0.004                        # model cost of one credit, in dollars
OLD_RULE = 500                             # control group: flat grant at signup
STARTER, MID_TOPUP, HIGH_TOPUP, USER_CAP = 150, 100, 300, 1000
LOW_MAX, HIGH_MIN = 39, 70
BASELINE = 20
RECHECKS = 3                               # after "no top-up", look again on up to 3 later days

# Hidden user types. The engine never sees these; it only sees behaviour.
#            share  demand   span (days)    days active  sessions   pay% control  pay% Ignitris  decay (days)
TYPES = {
    "browser":  (0.55, 80,   (0.02, 1.5),   (1, 2),      (1, 3),    0.005,        0.005,         0.6),
    "explorer": (0.25, 380,  (3, 14),       (2, 8),      (3, 14),   0.030,        0.042,         3.0),
    "serious":  (0.08, 1100, (10, 26),      (6, 20),     (10, 45),  0.160,        0.235,         7.0),
    "repeat":   (0.12, 650,  (0.5, 4),      (1, 3),      (2, 6),    0.001,        0.001,         1.5),
}
HOUR_WEIGHTS = [3, 2, 1.5, 1, 1, 1.5, 2.5, 4, 5, 6, 6.5, 7, 7, 7, 7, 7, 7, 7.5, 8, 8.5, 8.5, 7.5, 6, 4.5]

FIRST = ("Maya Liam Priya Diego Hana Omar Chloe Mateo Aisha Noah Sofia Kenji Amara Lucas Zoe Ravi Elena Kofi "
         "Ines Theo Leila Arjun Nadia Felix Yara Samuel Mei Jonah Freya Tariq Lena Malik Clara Rohan Ada Hugo "
         "Imani Oscar Sana Elias Nora Kai Rosa Dev Lucia Emeka Ingrid Yusuf Camila Ben Anya Luca Tess Idris "
         "Paula Nils Asha Marco Wen Jade").split()
LAST = ("Chen Okafor Patel Garcia Kim Haddad Martin Rossi Mensah Novak Silva Tanaka Adeyemi Moreau Fischer "
        "Iyer Petrov Nakamura Costa Lindqvist Ahmed Brennan Kowalski Duarte Osei Yilmaz Laurent Sato Reyes "
        "Bauer Nguyen Hughes Andersen Romero Mwangi Kaur Weber Park Ortiz Dubois Hassan Becker Santos Ito "
        "Walsh Varga Bianchi Owusu Lund Farah Torres Klein Rao Morales Jensen Abbas Lopez Muller Ng Quinn").split()
DOMAINS = [("gmail.com", 52), ("outlook.com", 14), ("icloud.com", 14), ("yahoo.com", 7), ("proton.me", 7), ("hotmail.com", 6)]
DAY = 86400.0


def pick(rng, weighted):
    total = sum(w for _, w in weighted)
    r = rng.random() * total
    for item, w in weighted:
        r -= w
        if r <= 0:
            return item
    return weighted[-1][0]


def tier_of(score):
    return "high" if score >= HIGH_MIN else "mid" if score > LOW_MAX else "low"


def at(sec):
    """Seconds since START → datetime."""
    return START + timedelta(seconds=sec)


def new_user(rng, uid, t_sec):
    kind = pick(rng, [(k, v[0]) for k, v in TYPES.items()])
    _, demand_mean, span_r, days_r, sess_r, pay_c, pay_t, decay = TYPES[kind]
    span = rng.uniform(*span_r)
    n = min(rng.randint(*days_r), max(1, int(span) + 1))
    sessions = max(n, rng.randint(*sess_r))
    serious, explorer = kind == "serious", kind == "explorer"
    teammates = (rng.choice([1, 1, 2, 3]) if serious and rng.random() < 0.5
                 else 1 if explorer and rng.random() < 0.1 else 0)
    api = (serious and rng.random() < 0.35) or (explorer and rng.random() < 0.08)

    # Visits: the user comes back n times over `span` days. All use happens inside a visit.
    gap = span * DAY / n
    visits = []
    for k in range(n):
        start = t_sec if k == 0 else t_sec + (k + rng.uniform(-0.15, 0.15)) * gap
        hours = rng.uniform(0.05, 0.6) if kind == "browser" else rng.uniform(0.3, 2.5)
        dur = min(hours * 3600, 0.5 * gap if n > 1 else span * DAY)
        visits.append([start, max(120.0, dur), 1])
    for _ in range(sessions - n):
        visits[rng.randrange(n)][2] += 1

    return {
        "uid": uid, "kind": kind, "t": t_sec, "visits": visits,
        "group": "control" if rng.random() < CONTROL_SHARE else "ignitris",
        "demand": demand_mean * rng.lognormvariate(-0.18, 0.6), "decay": decay, "span": span,
        "teammates": teammates, "tm_at": rng.uniform(0.15, 0.5),
        "api": api, "api_at": rng.uniform(0.1, 0.5),
        "pricing": (serious or explorer) and rng.random() < 0.45, "pricing_at": rng.uniform(0.1, 0.6),
        "project": (serious and rng.random() < 0.6) or (explorer and rng.random() < 0.3), "project_at": rng.uniform(0.05, 0.4),
        "deep": (serious and rng.random() < 0.7) or (explorer and rng.random() < 0.35),
        "devices": rng.choice([2, 3, 3, 4, 6]) if kind == "repeat" else 0,
        "other": int(round(rng.gauss(0, 4))),
        "pay_p": pay_c, "pay_p_t": pay_t,
    }


def activity_at(u, sec):
    """Days active and sessions from visits that have started by `sec`."""
    e = max(0.0, (sec - u["t"]) / DAY)
    f = min(1.0, e / u["span"])
    started = [v for v in u["visits"] if v[0] <= sec] or u["visits"][:1]
    da = len({int(v[0] // DAY) for v in started})
    se = sum(v[2] for v in started)
    return e, f, da, se


def score_at(u, sec, ran_out, day1_used):
    """Observable behaviour at `sec` → (score, signals). Baseline + every signal = the score."""
    e, f, da, se = activity_at(u, sec)
    sig = []
    if u["deep"]:
        sig.append(("40+ minutes on day one", 10))
    if day1_used >= 100:
        sig.append((f"Used {int(day1_used)} credits on day one", 12))
    if da >= 2:
        sig.append((f"Came back on {da} separate days", min(18, 4 * (da - 1))))
    if se >= 8:
        sig.append((f"{se} sessions in total", min(8, se // 4)))
    if u["teammates"] and f >= u["tm_at"]:
        n = u["teammates"]
        sig.append((f"Invited {n} teammate{'s' if n > 1 else ''}", 12 * min(n, 2)))
    if u["api"] and f >= u["api_at"]:
        sig.append(("Connected the API", 12))
    if u["project"] and f >= u["project_at"]:
        sig.append(("Saved work to a project", 6))
    if u["pricing"] and f >= u["pricing_at"]:
        sig.append(("Opened the pricing page twice", 6))
    if ran_out:
        sig.append(("Used all of their credits", 8))
    if u["devices"]:
        sig.append((f"Same device as {u['devices']} other accounts", -25))
    if se == 1 and e >= 1 and u["visits"][0][1] < 600:
        sig.append(("One session, under 10 minutes", -8))
    other = u["other"]
    raw = BASELINE + sum(p for _, p in sig) + other
    score = max(1, min(99, raw))
    other += score - raw                   # keep the breakdown exact when the score is clamped
    sig.sort(key=lambda s: -abs(s[1]))
    if other:
        sig.append(("Other signals", other))
    return score, sig


def simulate(u, rng, end_sec):
    """Visit-by-visit credit use and decisions until now, or until the user pays."""
    group, visits = u["group"], u["visits"]
    weights = [math.exp(-((v[0] - u["t"]) / DAY) / u["decay"]) for v in visits]
    wsum = sum(weights)

    # Paying happens during a visit within 14 days of signup.
    u["paid_at"] = None
    pay_p = u["pay_p"] if group == "control" else u["pay_p_t"]
    if rng.random() < pay_p:
        target = u["t"] + min(13, int(rng.expovariate(1 / 3.5))) * DAY
        early = [v for v in visits if v[0] - u["t"] < (MATURE_DAYS - 0.5) * DAY]
        v = next((v for v in early if v[0] >= target), early[-1])
        when = v[0] + rng.uniform(0.2, 0.9) * v[1]
        if when < end_sec:
            u["paid_at"] = when
    stop = min(end_sec, u["paid_at"]) if u["paid_at"] else end_sec

    allowance = OLD_RULE if group == "control" else STARTER
    grants = [("control_grant" if group == "control" else "starter", allowance, u["t"] + 4, None, None)]
    used = day1 = 0.0
    ran_out = stopped = pending = False
    mid_topups = rechecks = 0
    daily = {}

    def decide(sec):
        sc, sig = score_at(u, sec, ran_out, day1)
        tier = tier_of(sc)
        if tier == "high" and allowance < USER_CAP:
            return sc, sig, "topup_high", min(HIGH_TOPUP, USER_CAP - allowance)
        if tier == "mid" and mid_topups < 2 and allowance < USER_CAP:
            return sc, sig, "topup_mid", min(MID_TOPUP, USER_CAP - allowance)
        return sc, sig, None, 0

    def consume(amount, at_sec, start):
        nonlocal used, day1
        daily[int(at_sec // DAY)] = daily.get(int(at_sec // DAY), 0) + amount
        used += amount
        if start - u["t"] < DAY:
            day1 += amount

    for (start, dur, _), wk in zip(visits, weights):
        if start >= stop or stopped:
            break
        if pending:                                  # they ran out last time; look again now they're back
            sc, sig, action, add = decide(start + 1)
            if not action:
                rechecks += 1
                stopped = rechecks >= RECHECKS
                continue
            grants.append((action, add, start + 1, sc, sig))
            allowance += add
            mid_topups += action == "topup_mid"
            pending, rechecks = False, 0
        end = min(start + dur, stop)
        want = u["demand"] * wk / wsum * (end - start) / dur
        pos = start
        while want > 1e-9:
            room = allowance - used
            if want <= room:
                consume(want, (pos + end) / 2, start)
                break
            hit = pos + (end - pos) * (room / want)
            if room > 0:
                consume(room, (pos + hit) / 2, start)
            want -= room
            pos = hit
            ran_out = True
            if group == "control":
                stopped = True
                break
            if u["devices"]:
                sc, sig = score_at(u, hit, ran_out, day1)
                grants.append(("held", 0, hit, sc, sig))
                stopped = True
                break
            sc, sig, action, add = decide(hit)
            if action:
                grants.append((action, add, hit, sc, sig))
                allowance += add
                mid_topups += action == "topup_mid"
            else:
                grants.append(("skipped", 0, hit, sc, sig))
                pending = True
                break

    u.update(allowance=allowance, grants=grants, used=used, day1=day1, ran_out=ran_out, daily=daily)
    u["score"], u["reasons"] = score_at(u, end_sec, ran_out, day1)
    _, _, u["days_active"], u["sessions"] = activity_at(u, end_sec)
    last = max(v for v in visits if v[0] < end_sec)
    u["last_active"] = max(min(end_sec - 5, last[0] + last[1]), grants[-1][2] + 5)


def reason_for(action, sc, sig, allowance_at):
    if action in ("control_grant", "starter"):
        return {"control_grant": "Control group · old rule", "starter": "New signup"}[action]
    top = next((r for r, p in sig if p > 0 and r != "Other signals"), "")
    if action in ("topup_high", "topup_mid"):
        return f"Score {sc} · {top[0].lower() + top[1:] if top else 'intent rising'}"
    if action == "skipped":
        if tier_of(sc) == "low":
            return f"Score {sc} · below {LOW_MAX + 1}"
        if allowance_at >= USER_CAP:
            return f"Score {sc} · reached the {USER_CAP:,}-credit limit"
        return f"Score {sc} · two mid-intent top-ups already given"
    if action == "held":
        return next((r for r, p in sig if r.startswith("Same device")), "Repeat account")
    return {"control_grant": "Control group · old rule", "starter": "New signup"}[action]


def main():
    rng = random.Random(SEED)
    end_sec = (AS_OF - START).total_seconds()
    users = []
    uid = 0
    for d in range(DAYS + 1):
        expected = SIGNUPS_PER_DAY * (1 + GROWTH_PER_DAY) ** d * rng.uniform(0.92, 1.08)
        for _ in range(int(expected)):
            hour = pick(rng, list(enumerate(HOUR_WEIGHTS)))
            t_sec = d * DAY + hour * 3600 + rng.randrange(3600)
            if t_sec >= end_sec - 60:
                continue
            uid += 1
            u = new_user(rng, uid, t_sec)
            simulate(u, rng, end_sec)
            users.append(u)

    period_end = DAYS * DAY
    in_period = [u for u in users if u["t"] < period_end]
    mature_cut = end_sec - MATURE_DAYS * DAY

    # Daily series for the 30 complete days. Index 0 = Ignitris, 1 = control.
    daily = [{"signups": [0, 0], "credits": [0.0, 0.0], "paid": [0, 0], "held": 0} for _ in range(DAYS)]
    for u in users:
        g = 0 if u["group"] == "ignitris" else 1
        d = int(u["t"] // DAY)
        if d < DAYS:
            daily[d]["signups"][g] += 1
        for dd, amt in u["daily"].items():
            if 0 <= dd < DAYS:
                daily[dd]["credits"][g] += amt
        for action, _, sec, _, _ in u["grants"]:
            if action == "held" and int(sec // DAY) < DAYS:
                daily[int(sec // DAY)]["held"] += 1
        if u["paid_at"] and int(u["paid_at"] // DAY) < DAYS:
            daily[int(u["paid_at"] // DAY)]["paid"][g] += 1
    for row in daily:
        row["credits"] = [round(x) for x in row["credits"]]

    # Score buckets per group: users, matured, paid within 14 days (matured), credits used, repeat accounts.
    buckets = {g: [[0, 0, 0, 0, 0] for _ in range(101)] for g in ("ignitris", "control")}
    curve = {g: [0] * (MATURE_DAYS + 1) for g in ("ignitris", "control")}
    for u in in_period:
        b = buckets[u["group"]][u["score"]]
        b[0] += 1
        b[3] += round(u["used"])
        b[4] += 1 if u["devices"] else 0
        if u["t"] <= mature_cut:
            b[1] += 1
            if u["paid_at"] and u["paid_at"] - u["t"] < MATURE_DAYS * DAY:
                b[2] += 1
                k = int((u["paid_at"] - u["t"]) // DAY)
                for j in range(k, MATURE_DAYS + 1):
                    curve[u["group"]][j] += 1

    # The feed shows the latest 150 decisions across every user. The table shows those users
    # plus the most recently active, 250 in all.
    latest = []
    for u in users:
        for g in u["grants"]:
            latest.append((g[2], u["uid"]))
        if u["paid_at"]:
            latest.append((u["paid_at"], u["uid"]))
    latest.sort(reverse=True)
    feed_cut = latest[149][0]
    feed_ids = {i for _, i in latest[:150]}
    picked = [u for u in users if u["uid"] in feed_ids]
    for u in sorted(users, key=lambda u: u["last_active"], reverse=True):
        if len(picked) >= 250:
            break
        if u["uid"] not in feed_ids:
            picked.append(u)
    picked.sort(key=lambda u: u["last_active"], reverse=True)

    name_rng = random.Random(SEED + 1)
    taken = set()
    sample, events = [], []
    for u in picked:
        first, last = name_rng.choice(FIRST), name_rng.choice(LAST)
        while (first, last) in taken:
            first, last = name_rng.choice(FIRST), name_rng.choice(LAST)
        taken.add((first, last))
        uid_hex = f"{(u['uid'] * 2654435761) & 0xFFFFFFFF:08x}"
        decisions = []
        allowance_at = 0
        for action, amount, sec, sc, sig in u["grants"]:
            decisions.append({"t": at(sec), "action": action, "amount": amount,
                              "tier": tier_of(sc) if sc is not None else None,
                              "reason": reason_for(action, sc, sig, allowance_at)})
            allowance_at += amount
        if u["paid_at"]:
            decisions.append({"t": at(u["paid_at"]), "action": "upgraded", "amount": PLAN["price"], "tier": None,
                              "reason": f"{PLAN['name']} plan · ${PLAN['price']}/mo"})
        decisions.sort(key=lambda e: e["t"])
        for e in decisions:
            if e["t"] >= at(feed_cut):
                events.append({**e, "user": uid_hex})
        sample.append({
            "id": uid_hex,
            "name": f"{first} {last}",
            "email": f"{first[0].lower()}•••@{pick(name_rng, DOMAINS)}",
            "group": u["group"],
            "score": u["score"],
            "reasons": [[r, p] for r, p in u["reasons"]],
            "status": "paid" if u["paid_at"] else "free",
            "paid_at": at(u["paid_at"]) if u["paid_at"] else None,
            "signed_up": at(u["t"]),
            "last_active": at(u["last_active"]),
            "sessions": u["sessions"],
            "days_active": u["days_active"],
            "teammates": u["teammates"] if u["teammates"] and (end_sec - u["t"]) / DAY / u["span"] >= u["tm_at"] else 0,
            "api": bool(u["api"] and (end_sec - u["t"]) / DAY / u["span"] >= u["api_at"]),
            "repeat": bool(u["devices"]),
            "credits_used": round(u["used"]),
            "credits_left": None if u["paid_at"] else max(0, round(u["allowance"] - u["used"])),
            "decisions": [{"t": e["t"], "action": e["action"], "amount": e["amount"]} for e in decisions],
        })
    events.sort(key=lambda e: e["t"], reverse=True)

    out = {
        "meta": {
            "workspace": "Sample AI app",
            "as_of": AS_OF,
            "start": START,
            "days": DAYS,
            "plan": PLAN,
            "credit_cost": CREDIT_COST,
            "control_share": CONTROL_SHARE,
            "old_rule": OLD_RULE,
            "mature_days": MATURE_DAYS,
            "baseline": BASELINE,
            "total_users": len(in_period),
            "policy": {"low_max": LOW_MAX, "high_min": HIGH_MIN, "starter": STARTER,
                       "mid_topup": MID_TOPUP, "high_topup": HIGH_TOPUP, "user_cap": USER_CAP},
        },
        "daily": daily,
        "buckets": buckets,
        "curve": curve,
        "users": sample,
        "events": events,
    }

    def enc(o):
        if isinstance(o, datetime):
            return o.strftime("%Y-%m-%dT%H:%M:%S")
        raise TypeError(o)

    OUT.write_text(json.dumps(out, default=enc, separators=(",", ":"), ensure_ascii=False))

    # Headline numbers, so a bad draw is obvious.
    def agg(g):
        return sum(b[1] for b in buckets[g]), sum(b[2] for b in buckets[g])
    nt, pt = agg("ignitris")
    nc, pc = agg("control")
    rt, rc = pt / nt, pc / nc
    se = math.sqrt(rt * (1 - rt) / nt + rc * (1 - rc) / nc)
    print(f"users {len(in_period)}  matured ignitris {nt} ({rt:.2%})  control {nc} ({rc:.2%})  "
          f"lift {rt / rc - 1:+.1%}  z {(rt - rc) / se:.2f}  file {OUT.stat().st_size / 1024:.0f} KB")


if __name__ == "__main__":
    main()
