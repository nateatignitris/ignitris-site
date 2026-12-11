#!/usr/bin/env python3
"""Generate demo/sample_data.json for the Ignitris demo workspace.

The data describes a fictional chain of 14 gyms, Larkhill Fitness, that uses Ignitris to decide
who gets which offer. There are three programs:

  Intro offers   New leads on a free 7-day pass. The chain's current rule offers every lead
                 "joining fee waived + first month free". Ignitris picks one of four offers for
                 each lead. Running for 24 weeks: a gain this size usually takes about 20 to
                 prove with a range that stays right however often it is checked (see reach).
  Cancel saves   Members who ask to cancel. The current rule offers everyone two months at half
                 price. Running for 32 days, so the result is not clear yet.
  Win-backs      Former members. A draft: projected from history, not running.

How a decision is made (the page repeats this for its live projection, see dashboard.js):
  1. Estimate the chance of success with no offer, p0, as a sum of points from signals. The
     points are shown on the page, so they add up to p0 exactly.
  2. Each offer k shifts the log-odds of success by B[k] * m, where m is the person's price
     sensitivity, read from signals. That gives a chance p_k for every offer.
  3. Pick the offer with the highest expected value p_k * (V - cost_k), where V is what a success
     is worth to the business. Offer costs are only paid when the person says yes.

A random 20% of each program's people (the control group) get the current offer instead.
Outcomes are drawn from "true" chances that differ from the estimates by noise, so the model is
good but not perfect, and the comparison with the control group is honest.

Nothing here is real. The page moves every date forward by whole days so the last moment in
the file reads as today (see computeShift in demo/dashboard.js). There is no weekly seasonality,
so the shift never misplaces a weekend.

Run:  python3 scripts/demo_data.py          (DEMO_SEED=n to try another draw)
"""
import json
import math
import os
import random
from datetime import datetime, timedelta
from pathlib import Path

SEED = int(os.environ.get("DEMO_SEED", 14))
OUT = Path(__file__).resolve().parent.parent / "demo" / "sample_data.json"

AS_OF = datetime(2026, 12, 1, 9, 12)       # "now" in the file
TODAY = AS_OF.replace(hour=0, minute=0)
WORKSPACE = "Larkhill Fitness"
DUES, JOIN_FEE = 39, 49
CONTROL_SHARE = 0.20
DIRECTOR = "Jordan Pike"                   # Larkhill's operations director
ANALYST = "Maya Okafor"                    # the Ignitris analyst on the account
APPROVAL_OVER = 100                        # offers that cost more than this need a manager's yes

#        name           share  local points
CLUBS = [("Eastgate", 1.2, 2), ("Riverside", 1.1, 1), ("Northpark", 1.0, 0), ("Mill Creek", 0.9, -1),
         ("Westfield", 1.0, 0), ("Southport", 0.8, -2), ("Oak Hill", 1.0, 3), ("Lakeview", 0.9, 1),
         ("Cedar Park", 0.8, -1), ("Harbor Point", 0.7, -3), ("Fairview", 0.9, 0), ("Brookside", 1.0, 2),
         ("Kingsway", 0.8, -1), ("Downtown", 1.3, -2)]
STAFF = "Priya Marcus Jen Tom Aaliyah Ben Carla Dev Erin Femi Gabe Holly Isaac Jo Kara Leo Nina Omar".split()
CLASSES = ["Spin", "HIIT", "Yoga", "Pilates", "Strength 101", "Boxfit", "Aqua", "Core"]
AGE_BANDS = ["18–24", "25–34", "35–44", "45–54", "55+"]

FIRST = ("Maya Liam Priya Diego Hana Omar Chloe Mateo Aisha Noah Sofia Kenji Amara Lucas Zoe Ravi Elena Kofi "
         "Ines Theo Leila Arjun Nadia Felix Yara Samuel Mei Jonah Freya Tariq Lena Malik Clara Rohan Ada Hugo "
         "Imani Oscar Sana Elias Nora Kai Rosa Dev Lucia Emeka Ingrid Yusuf Camila Ben Anya Luca Tess Idris "
         "Paula Nils Asha Marco Wen Jade Grace Henry Ruby Owen Alice Caleb Iris Miles Dana Reggie Paige Vince").split()
LAST = ("Chen Okafor Patel Garcia Kim Haddad Martin Rossi Mensah Novak Silva Tanaka Adeyemi Moreau Fischer "
        "Iyer Petrov Nakamura Costa Lindqvist Ahmed Brennan Kowalski Duarte Osei Yilmaz Laurent Sato Reyes "
        "Bauer Nguyen Hughes Andersen Romero Mwangi Kaur Weber Park Ortiz Dubois Hassan Becker Santos Ito "
        "Walsh Varga Bianchi Owusu Lund Farah Torres Klein Rao Morales Jensen Abbas Lopez Muller Ng Quinn "
        "Carter Brooks Shaw Ellis Murphy Doyle Grant Hale Foster").split()
DOMAINS = [("gmail.com", 52), ("outlook.com", 14), ("icloud.com", 14), ("yahoo.com", 9), ("hotmail.com", 6), ("aol.com", 5)]

# When people do things. In the club: early mornings and evenings. Online: evenings.
CLUB_HOURS = [0, 0, 0, 0, 0, 0, 3, 6, 5, 3, 2.5, 3, 3.5, 3, 2.5, 3, 4.5, 6.5, 7, 6, 4, 2, 0, 0]
ONLINE_HOURS = [1, .6, .4, .3, .3, .6, 1.5, 3, 3.5, 3.5, 3.5, 4, 4.5, 4, 3.5, 3.5, 4, 4.5, 5, 5.5, 6, 5.5, 4, 2.5]
PHONE_HOURS = [0] * 8 + [3] * 11 + [0] * 5

# ── Programs ──────────────────────────────────────────────────────────────
# Each rung: (label, cost, note). B: log-odds shift of each rung for an average person.
INTRO = {
    "id": "intro", "name": "Intro offers", "status": "proven",
    "start": TODAY - timedelta(days=168), "mature": 14, "per_day": 172,
    "value": 420, "current": 2, "B": [0, 0.30, 0.44, 0.58],
    "rungs": [("No offer", 0, "Pays the $49 joining fee and the first month"),
              ("Joining fee waived", 49, "Pays the first month"),
              ("Fee waived + first month free", 88, "The current offer to every lead"),
              ("Fee waived + two months free", 127, "For leads who are shopping on price")],
}
SAVES = {
    "id": "saves", "name": "Cancel saves", "status": "running",
    "start": TODAY - timedelta(days=32), "mature": 14, "per_day": 41,
    "value": 234, "current": 2, "B": [0, 0.30, 0.55, 0.75],
    "rungs": [("No offer", 0, "The cancellation goes ahead"),
              ("One month at half price", 19.5, "$19.50 off"),
              ("Two months at half price", 39, "The current offer to everyone who asks to cancel"),
              ("Three months at half price", 58.5, "$58.50 off")],
}
WINBACK = {
    "id": "winback", "name": "Win-backs", "status": "draft",
    "value": 420, "current": 1, "B": [0, 0.30, 0.50],
    "rungs": [("No offer", 0, "Newsletter only"),
              ("Joining fee waived", 49, "The current come-back email"),
              ("Fee waived + first month free", 88, "For people who left over price")],
}


def sig(x):
    return 1 / (1 + math.exp(-x))


def logit(p):
    p = min(max(p, 1e-4), 1 - 1e-4)
    return math.log(p / (1 - p))


def pick(rng, weighted):
    total = sum(w for _, w in weighted)
    r = rng.random() * total
    for item, w in weighted:
        r -= w
        if r <= 0:
            return item
    return weighted[-1][0]


def hour_in(rng, day, weights):
    """A random time on `day`, drawn from an hourly weight table."""
    h = pick(rng, [(i, w) for i, w in enumerate(weights) if w > 0])
    return day.replace(hour=0, minute=0, second=0) + timedelta(hours=h, minutes=rng.randint(0, 59), seconds=rng.randint(0, 59))


def club_time_after(rng, t, min_gap_h=0.5, max_days=3.0):
    """The next plausible in-club moment after t."""
    for _ in range(40):
        day = t + timedelta(days=rng.uniform(0, max_days))
        c = hour_in(rng, day, CLUB_HOURS)
        if c > t + timedelta(hours=min_gap_h):
            return c
    return t + timedelta(hours=min_gap_h + 1)


def iso(t):
    return t.strftime("%Y-%m-%dT%H:%M:%S")


def poisson(rng, lam):
    if lam > 40:
        return max(0, int(round(rng.gauss(lam, math.sqrt(lam)))))
    L, k, p = math.exp(-lam), 0, 1.0
    while True:
        k += 1
        p *= rng.random()
        if p <= L:
            return k - 1


def chances(p0, m, B):
    return [sig(logit(p0) + b * m) for b in B]


def best_rung(p, V, costs, max_rung=None):
    """Highest expected value p_k * (V - cost_k); ties go to the cheaper offer."""
    top = len(costs) - 1 if max_rung is None else max_rung
    ev = [p[k] * (V - costs[k]) for k in range(top + 1)]
    return max(range(top + 1), key=lambda k: (round(ev[k], 6), -k))


def finish_points(points, lo, hi):
    """Clamp the summed points into the model's range, adding a visible row if needed."""
    s = sum(v for _, v in points)
    if s < lo:
        points.append(("Lowest chance the model gives", lo - s))
    elif s > hi:
        points.append(("Highest chance the model gives", hi - s))
    return points, sum(v for _, v in points)


def sens_level(m):
    return "High" if m >= 1.4 else "Low" if m <= 0.75 else "Medium"


class Names:
    """Unique names, handed out only to the people the page shows (there are more people than name pairs)."""
    def __init__(self, rng):
        self.rng, self.used = rng, set()

    def new(self, contact):
        while True:
            first, last = self.rng.choice(FIRST), self.rng.choice(LAST)
            if (first, last) not in self.used:
                self.used.add((first, last))
                break
        if "@" in contact:
            contact = f"{first[0].lower()}{contact[1:]}"
        return f"{first} {last}", contact


def new_contact(rng):
    if rng.random() < 0.8:
        return f"(•••) •••-{rng.randint(0, 9999):04d}"
    return f"x•••@{pick(rng, DOMAINS)}"


# ── Intro offers ──────────────────────────────────────────────────────────
SOURCES = {  # label, share, base points, chance of a tour
    "walkin":   ("Walked in", 24, 12, 0.80),
    "website":  ("Free pass form on the website", 30, 8, 0.35),
    "referral": ("Referred by a member", 12, 21, 0.60),
    "ad":       ("Social media ad", 17, 4, 0.20),
    "promo":    ("November promo page", 11, 6, 0.30),
    "phone":    ("Called the club", 6, 10, 0.45),
}
SOURCE_SHORT = {"walkin": "walk-in", "website": "website", "referral": "referral", "ad": "social ad", "promo": "promo page", "phone": "phone call"}
CLASS_SIGNAL_FROM = INTRO["start"] + timedelta(days=23)   # see the change history
APPROVALS_FROM = INTRO["start"] + timedelta(days=9)


def intro_lead(rng, lid, t, src):
    club = pick(rng, [(c, w) for c, w, _ in CLUBS])
    offset = next(o for c, _, o in CLUBS if c == club)
    label, _, base, tour_p = SOURCES[src]
    contact = new_contact(rng)
    has_phone = contact.startswith("(")
    age = AGE_BANDS[min(4, int(rng.random() ** 1.15 * 5))]
    engagement = min(0.98, max(0.02, rng.betavariate(2, 3) + (0.12 if src in ("walkin", "referral") else 0)))
    dist = pick(rng, [("near", 45), ("mid", 35), ("far", 20)])
    former = rng.random() < 0.09
    asks_price = rng.random() < 0.16 + (0.14 if src in ("promo", "ad") else 0) + (0.08 if age == "18–24" else 0)
    group = "control" if rng.random() < CONTROL_SHARE else "ignitris"

    # Visits during the 7-day pass. A walk-in's first visit is the moment they walked in.
    visits = [t] if src == "walkin" else []
    for _ in range(poisson(rng, 0.25 + 4.2 * engagement)):
        visits.append(club_time_after(rng, t, 0.6, 7.0))
    visits = sorted(v for v in visits if v <= t + timedelta(days=7))
    tour_t = None
    if rng.random() < tour_p:
        tour_t = t + timedelta(minutes=rng.randint(8, 35)) if src == "walkin" else club_time_after(rng, t, 2, 2.5)
        if src == "walkin":
            visits = [v for v in visits if v != t]
        visits = sorted(set(visits + [tour_t]))
    class_t = club_time_after(rng, t, 1, 3.0) if rng.random() < 0.12 + 0.45 * engagement else None

    batch = datetime.combine((t + timedelta(days=2)).date(), datetime.min.time()) + timedelta(hours=6)
    if tour_t and tour_t < batch:
        decided, channel = tour_t + timedelta(minutes=rng.randint(3, 9)), "desk"
    else:
        decided, channel = batch, ("text" if has_phone else "email")

    return dict(id=lid, contact=contact, club=club, offset=offset, src=src, src_label=label, t=t,
                group=group, age=age, dist=dist, former=former, asks_price=asks_price,
                visits=visits, tour_t=tour_t, tour_staff=rng.choice(STAFF), class_t=class_t,
                class_name=rng.choice(CLASSES), first_in_person=visits[0] if visits else None,
                decided=decided, channel=channel, has_phone=has_phone)


def intro_signals(L):
    """Points for the chance to join with no offer, and price sensitivity, as known at the decision."""
    d = L["decided"]
    seen = [v for v in L["visits"] if v < d]
    toured = L["tour_t"] is not None and L["tour_t"] < d
    asked = L["asks_price"] and L["first_in_person"] is not None and L["first_in_person"] < d
    booked = L["class_t"] is not None and L["class_t"] < d and d >= CLASS_SIGNAL_FROM
    pts = [(f"Typical {SOURCE_SHORT[L['src']]} lead", SOURCES[L["src"]][2])]
    if L["offset"]:
        pts.append((f"{L['club']} club", L["offset"]))
    if toured:
        pts.append(("Toured the club with staff", 17))
    n = len(seen)
    if n == 1:
        pts.append(("Visited once during the pass", 3))
    elif n == 2:
        pts.append(("Visited twice during the pass", 10))
    elif n >= 3:
        pts.append((f"Visited {n} times during the pass", 21))
    if booked:
        pts.append(("Booked a class", 5))
    pts.append({"near": ("Lives within 2 miles", 6), "mid": ("Lives 2 to 5 miles away", 1), "far": ("Lives over 5 miles away", -4)}[L["dist"]])
    if L["former"]:
        pts.append(("Former member", 8))
    if n == 0 and L["channel"] != "desk":
        pts.append(("No visit yet", -4))
    if asked:
        pts.append(("Asked about price at the desk", -3))
    pts, p0 = finish_points(pts, 2, 88)

    m, why = 1.0, []
    if asked:
        m *= 2.2; why.append("Asked about price at the desk")
    if L["src"] == "promo":
        m *= 1.8; why.append("Came from the promo page")
    if L["src"] == "ad":
        m *= 1.4; why.append("Came from a social media ad")
    if L["src"] == "referral":
        m *= 0.6; why.append("A member brought them in")
    if toured:
        m *= 0.5; why.append("Took a tour: already interested")
    if n >= 3:
        m *= 0.5; why.append("Already comes in often")
    if L["former"]:
        m *= 0.8; why.append("Former member: already knows the club")
    if p0 >= 35:
        m *= 0.25; why.append("Very likely to join anyway")
    if L["dist"] == "far":
        m *= 0.8; why.append("Lives over 5 miles away")
    if n == 0 and L["channel"] != "desk":
        m *= 0.7; why.append("Hasn't visited yet")
    return pts, p0, m, why


def simulate_intro(rng):
    P = INTRO
    costs = [r[1] for r in P["rungs"]]
    leads, lid = [], 10000
    days = (TODAY - P["start"]).days + 1
    for di in range(days):
        day = P["start"] + timedelta(days=di)
        for _ in range(poisson(rng, P["per_day"] * math.exp(rng.gauss(0, 0.06)))):
            lid += 1
            src = pick(rng, [(k, v[1]) for k, v in SOURCES.items()])
            hours = CLUB_HOURS if src == "walkin" else PHONE_HOURS if src == "phone" else ONLINE_HOURS
            t = hour_in(rng, day, hours)
            if t > AS_OF - timedelta(minutes=2):
                continue
            L = intro_lead(rng, lid, t, src)
            L["day"] = di
            leads.append(L)

    for L in leads:
        pts, p0, m, why = intro_signals(L)
        p = chances(p0 / 100, m, P["B"])
        L.update(points=pts, p0=p0, m=m, why=why, p=p, best=best_rung(p, P["value"], costs), approval=None)
        given = P["current"] if L["group"] == "control" else L["best"]
        if given == 3 and L["group"] == "ignitris" and L["decided"] >= APPROVALS_FROM and L["decided"] <= AS_OF:
            if L["channel"] == "desk":
                ok = rng.random() < 0.93
                L["approval"] = {"status": "approved" if ok else "declined", "by": f"{L['club']} manager",
                                 "t": L["decided"] + timedelta(minutes=rng.randint(1, 4))}
            else:
                at = L["decided"].replace(hour=9) + timedelta(minutes=rng.randint(25, 150))
                if at > AS_OF:
                    L["approval"] = {"status": "pending"}
                else:
                    ok = rng.random() < 0.9
                    L["approval"] = {"status": "approved" if ok else "declined",
                                     "by": DIRECTOR if rng.random() < 0.4 else f"{L['club']} manager", "t": at}
            if L["approval"]["status"] == "declined":
                given = P["current"]
        L["given"] = given

        # The truth differs from the estimate: a person-level error and a noisy offer effect.
        lp = logit(p0 / 100) + rng.gauss(0, 0.28)
        L["p_true"] = sig(lp + P["B"][given] * m * math.exp(rng.gauss(0, 0.2)))
        deadline = L["t"] + timedelta(days=14)
        L["deadline"], L["join_t"], L["online_join"] = deadline, None, False
        if rng.random() < L["p_true"]:
            start = L["decided"]
            if L["approval"] and L["approval"].get("t"):
                start = max(start, L["approval"]["t"])
            if L["channel"] != "desk":
                start = max(start, L["decided"].replace(hour=10))   # offers by text or email go out at 10:00
            room = (deadline - start).total_seconds() / 86400
            if L["channel"] == "desk" and rng.random() < 0.45:
                jt, online = start + timedelta(minutes=rng.randint(6, 40)), False
            elif rng.random() < 0.7:
                jt, online = club_time_after(rng, start, 0.3, max(0.2, min(6.0, room - 0.3))), False
            else:
                jt, online = hour_in(rng, start + timedelta(days=min(room - 0.5, rng.expovariate(1 / 2.2))), ONLINE_HOURS), True
            if jt <= start:
                jt = start + timedelta(minutes=rng.randint(20, 300))
            if jt >= deadline:
                jt = max(start + timedelta(minutes=30), deadline - timedelta(hours=rng.uniform(2, 30)))
            L["join_t"], L["online_join"] = jt, online
        if L["decided"] > AS_OF:
            L["outcome"] = "waiting"
        elif L["join_t"] and L["join_t"] <= AS_OF:
            L["outcome"] = "joined"
        elif deadline <= AS_OF:
            L["outcome"] = "lost"
        else:
            L["outcome"] = "open"
        # Counted once the whole day's 14 days are up, the same rule as the daily sums.
        L["matured"] = P["start"] + timedelta(days=L["day"] + 1 + P["mature"]) <= AS_OF
    return leads


# ── Cancel saves ──────────────────────────────────────────────────────────
REASONS = [("expensive", "Too expensive", 30), ("unused", "Not using it", 24), ("moving", "Moving away", 12),
           ("schedule", "Schedule changed", 22), ("other", "Other", 12)]
REQUEST_HOW = {"desk": "Asked at the front desk", "phone": "Called the club", "online": "Online cancel form"}


def saves_signals(M):
    pts = [("Typical member who asks to cancel", 11)]
    ten = M["tenure"]
    if ten >= 24:
        pts.append((f"Member for {ten // 12} years", 6))
    elif ten >= 12:
        pts.append(("Member for over a year", 3))
    elif ten < 3:
        pts.append(("Joined under 3 months ago", -3))
    v = M["visits30"]
    if v >= 8:
        pts.append((f"Visited {v} times in the last 30 days", 10))
    elif v >= 3:
        pts.append((f"Visited {v} times in the last 30 days", 4))
    elif v == 0:
        pts.append(("No visits in the last 30 days", -5))
    r = M["reason"]
    if r == "unused":
        pts.append(("Reason given: not using it", -3))
    elif r == "moving":
        pts.append(("Reason given: moving away", -8))
    elif r == "schedule":
        pts.append(("Reason given: schedule changed", 20))
    if M["classes"]:
        pts.append(("Takes a class most weeks", 5))
    if M["family"]:
        pts.append(("On a family plan", 8))
    pts, p0 = finish_points(pts, 2, 85)
    m, why = 1.0, []
    if r == "expensive":
        m *= 2.2; why.append("Said it's too expensive")
    if r == "unused":
        m *= 0.4; why.append("Not using it: a discount rarely changes that")
    if r == "moving":
        m *= 0.1; why.append("Moving away: no offer fixes that")
    if r == "schedule":
        m *= 0.15; why.append("Schedule changed: a freeze keeps them more often than a discount")
    if r == "other":
        m *= 0.6; why.append("No clear reason given")
    if M["family"]:
        m *= 0.6; why.append("On a family plan: the cost is shared")
    if v >= 8:
        m *= 1.15; why.append("Still visits often")
    return pts, p0, m, why


def simulate_saves(rng):
    P = SAVES
    costs = [r[1] for r in P["rungs"]]
    out, mid = [], 50000
    days = (TODAY - P["start"]).days + 1
    for di in range(days):
        day = P["start"] + timedelta(days=di)
        for _ in range(poisson(rng, P["per_day"] * math.exp(rng.gauss(0, 0.08)))):
            mid += 1
            how = pick(rng, [("desk", 50), ("phone", 20), ("online", 30)])
            t = hour_in(rng, day, CLUB_HOURS if how == "desk" else PHONE_HOURS if how == "phone" else ONLINE_HOURS)
            if t > AS_OF - timedelta(minutes=2):
                continue
            reason = pick(rng, [(k, w) for k, _, w in REASONS])
            contact = new_contact(rng)
            visits30 = poisson(rng, {"expensive": 5, "unused": 0.8, "moving": 4, "schedule": 2.5, "other": 3}[reason])
            M = dict(id=mid, contact=contact, t=t, day=di, how=how, reason=reason,
                     club=pick(rng, [(c, w) for c, w, _ in CLUBS]),
                     tenure=max(1, int(rng.lognormvariate(2.6, 0.8))), visits30=visits30,
                     classes=rng.random() < (0.35 if visits30 >= 6 else 0.08), family=rng.random() < 0.15,
                     group="control" if rng.random() < CONTROL_SHARE else "ignitris")
            M["joined_t"] = hour_in(rng, t - timedelta(days=int(M["tenure"] * 30.4) + rng.randint(0, 20)), CLUB_HOURS)
            if how == "online":
                d0 = datetime.combine(t.date(), datetime.min.time()) + timedelta(hours=6)
                M["decided"] = d0 if t < d0 else d0 + timedelta(days=1)
                M["channel"] = "call"
                M["talk_t"] = M["decided"].replace(hour=9) + timedelta(minutes=rng.randint(0, 175))
            else:
                M["decided"] = t + timedelta(minutes=1)
                M["channel"] = "desk" if how == "desk" else "phone"
                M["talk_t"] = t + timedelta(minutes=rng.randint(3, 11))
            pts, p0, m, why = saves_signals(M)
            p = chances(p0 / 100, m, P["B"])
            best = best_rung(p, P["value"], costs)
            given = P["current"] if M["group"] == "control" else best
            lp = logit(p0 / 100) + rng.gauss(0, 0.35)
            p_true = sig(lp + P["B"][given] * m * math.exp(rng.gauss(0, 0.25)))
            M.update(points=pts, p0=p0, m=m, why=why, p=p, best=best, given=given, approval=None, p_true=p_true,
                     stays=rng.random() < p_true, deadline=t + timedelta(days=14))
            # Visits in the 30 days before asking, for the timeline.
            M["visits"] = sorted(v for v in (club_time_after(rng, t - timedelta(days=30), 0, 29.5) for _ in range(visits30)) if v < t)
            if M["decided"] > AS_OF:
                M["outcome"] = "waiting"
            elif M["talk_t"] > AS_OF:
                M["outcome"] = "open"
            elif not M["stays"]:
                M["outcome"] = "left"
            elif M["deadline"] <= AS_OF:
                M["outcome"] = "kept"
            else:
                M["outcome"] = "open"
            M["matured"] = P["start"] + timedelta(days=M["day"] + 1 + P["mature"]) <= AS_OF
            out.append(M)
    return out


# ── Win-backs (draft): a population of former members, for the projection ──
def simulate_winback(rng, n=1500):
    P = WINBACK
    rows = []
    for _ in range(n):
        months = rng.randint(1, 12)
        tenure = max(1, int(rng.lognormvariate(2.3, 0.8)))
        reason = pick(rng, [(k, w) for k, _, w in REASONS])
        near = rng.random() < 0.5
        p0 = 2.0 + (3 if months <= 3 else 1.5 if months <= 6 else 0) + (1.5 if tenure >= 12 else 0) \
            + (1 if near else 0) + {"moving": -1.5, "expensive": 0.5}.get(reason, 0)
        p0 = max(0.3, p0 + rng.gauss(0, 0.6))
        m = {"expensive": 1.8, "moving": 0.1, "unused": 0.7}.get(reason, 1.0)
        rows.append([round(x * 1000) for x in chances(p0 / 100, m, P["B"])])
    return rows


# ── Aggregation ───────────────────────────────────────────────────────────
def daily_aggregates(people, program, success):
    costs = [r[1] for r in program["rungs"]]
    days = (TODAY - program["start"]).days + 1
    rows = [{"d": iso(program["start"] + timedelta(days=di))[:10], "n": [0, 0], "s": [0, 0], "c": [0.0, 0.0],
             "c2": [0.0, 0.0]} for di in range(days)]
    for x in people:
        if x["outcome"] == "waiting":
            continue
        r = rows[x["day"]]
        g = 0 if x["group"] == "ignitris" else 1
        r["n"][g] += 1
        if success(x):
            c = costs[x["given"]]
            r["s"][g] += 1
            r["c"][g] += c
            r["c2"][g] += c * c
    for di, r in enumerate(rows):
        end = program["start"] + timedelta(days=di + 1)
        r["mature"] = end + timedelta(days=program["mature"]) <= AS_OF
        r["c"] = [round(v, 2) for v in r["c"]]
        r["c2"] = [round(v, 2) for v in r["c2"]]
    return rows


def reach(people, narrowest_at=2000.0, alpha=0.05):
    """Standard errors a range must reach either side of the estimate to stay right however often it is
    checked: the always-valid range of Waudby-Smith et al. (2021), the same as anytimeReach in dashboard.js."""
    tuned = -2 * math.log(alpha) + math.log(1 - 2 * math.log(alpha))
    r = tuned * max(people, 1) / narrowest_at
    return math.sqrt(2 * (1 + 1 / r) * math.log(math.sqrt(1 + r) / alpha))


def estimate(rows, V):
    """Gain per person (Ignitris minus control) with its always-valid 95% range, from daily sums."""
    sel = [r for r in rows if r["mature"]]
    out = []
    for g in (0, 1):
        n = sum(r["n"][g] for r in sel)
        S = sum(r["s"][g] for r in sel)
        C = sum(r["c"][g] for r in sel)
        C2 = sum(r["c2"][g] for r in sel)
        mean = (S * V - C) / n
        ex2 = (V * V * S - 2 * V * C + C2) / n
        out.append((n, mean, ex2 - mean * mean, S))
    (nt, mt, vt, st), (nc, mc, vc, sc) = out
    diff = mt - mc
    se = math.sqrt(vt / nt + vc / nc)
    r = reach(nt + nc)
    return dict(nt=nt, nc=nc, mt=mt, mc=mc, diff=diff, lo=diff - r * se, hi=diff + r * se, z=diff / se,
                rt=st / nt, rc=sc / nc)


def program_summary(P, people, success):
    costs = [r[1] for r in P["rungs"]]
    k = len(costs)
    decided = [x for x in people if x["outcome"] != "waiting"]
    mix = {"ignitris": [0] * k, "control": [0] * k}
    best_mix = {"ignitris": [0] * k, "control": [0] * k}
    for x in decided:
        mix[x["group"]][x["given"]] += 1
        best_mix[x["group"]][x["best"]] += 1
    matured = [x for x in decided if x["matured"]]
    rung_stats = {"ignitris": [[0, 0] for _ in range(k)], "control": [[0, 0] for _ in range(k)]}
    for x in matured:
        rs = rung_stats[x["group"]][x["given"]]
        rs[0] += 1
        rs[1] += 1 if success(x) else 0
    # Calibration: Ignitris group, the predicted chance of the offer they got vs what happened.
    cal_src = sorted((x["p"][x["given"]], 1 if success(x) else 0) for x in matured if x["group"] == "ignitris")
    cal = []
    for b in range(10):
        chunk = cal_src[b * len(cal_src) // 10:(b + 1) * len(cal_src) // 10]
        if chunk:
            cal.append([round(sum(c[0] for c in chunk) / len(chunk) * 100, 1),
                        round(sum(c[1] for c in chunk) / len(chunk) * 100, 1), len(chunk)])
    clubs = {}
    for x in matured:
        c = clubs.setdefault(x["club"], {"club": x["club"], "n": [0, 0], "s": [0, 0], "c": [0.0, 0.0], "c2": [0.0, 0.0]})
        g = 0 if x["group"] == "ignitris" else 1
        c["n"][g] += 1
        if success(x):
            c["s"][g] += 1
            c["c"][g] += costs[x["given"]]
            c["c2"][g] += costs[x["given"]] ** 2
    by_club = [clubs[c] for c, _, _ in CLUBS if c in clubs]
    for c in by_club:
        c["c"] = [round(v, 2) for v in c["c"]]
        c["c2"] = [round(v, 2) for v in c["c2"]]
    recent = [x for x in decided if x["t"] >= AS_OF - timedelta(days=30)]
    return mix, best_mix, rung_stats, cal, by_club, recent


def population(rng, recent, n=2000):
    rows = [[round(v * 1000) for v in x["p"]] for x in recent]
    rng.shuffle(rows)
    return rows[:n]


# ── People records for the page ───────────────────────────────────────────
def person_base(x, program, names):
    name, contact = names.new(x["contact"])
    return {
        "id": f"p{x['id']}", "name": name, "contact": contact, "club": x["club"], "program": program,
        "group": x["group"], "entered": iso(x["t"]), "decided": iso(x["decided"]), "channel": x["channel"],
        "p0": x["p0"], "chances": [round(v * 100, 2) for v in x["p"]], "best": x["best"], "given": x["given"],
        "approval": ({"status": x["approval"]["status"], "by": x["approval"].get("by"),
                      "t": iso(x["approval"]["t"]) if x["approval"].get("t") else None} if x["approval"] else None),
        "outcome": x["outcome"], "deadline": iso(x["deadline"]),
    }


def intro_person(L, rng, names):
    P = INTRO
    tl = []
    src = L["src"]
    if src == "walkin":
        tl.append((L["t"], "Membership system", f"Walked in at {L['club']} and took a 7-day pass"))
    elif src == "phone":
        tl.append((L["t"], "Membership system", f"Called {L['club']} and took a 7-day pass"))
    elif src == "referral":
        tl.append((L["t"], "Website", f"Free pass form for {L['club']}, referred by a member"))
    elif src == "ad":
        tl.append((L["t"] - timedelta(minutes=rng.randint(1, 6)), "Website & ads", "Clicked a social media ad"))
        tl.append((L["t"], "Website & ads", f"Free pass form for {L['club']}"))
    elif src == "promo":
        tl.append((L["t"] - timedelta(minutes=rng.randint(1, 9)), "Website & ads", "Viewed the November promo page"))
        tl.append((L["t"], "Website & ads", f"Free pass form for {L['club']}"))
    else:
        tl.append((L["t"], "Website & ads", f"Free pass form for {L['club']}"))
    tl = [(t, "Website & ads" if s == "Website" else s, x) for t, s, x in tl]
    for v in L["visits"]:
        if v == L["t"] and src == "walkin":
            continue
        if L["tour_t"] and v == L["tour_t"]:
            tl.append((v, "Membership system", f"Toured {L['club']} with {L['tour_staff']}"))
        else:
            tl.append((v, "Door check-ins", f"Checked in at {L['club']}"))
        if L["asks_price"] and L["first_in_person"] == v:
            tl.append((v + timedelta(minutes=2), "Membership system", "Desk checklist: asked about price"))
    if L["class_t"]:
        day = (L["class_t"] + timedelta(days=1)).strftime("%a")
        tl.append((L["class_t"], "Membership system", f"Booked {L['class_name']} for {day} {rng.choice(['06:30', '07:00', '12:15', '18:00', '19:00'])}"))
    rung = P["rungs"][L["given"]][0]
    ap = L["approval"]
    if L["outcome"] != "waiting":
        if L["group"] == "control":
            tl.append((L["decided"], "Ignitris", "Control group: given the current offer"))
        else:
            tl.append((L["decided"], "Ignitris", f"Chose: {P['rungs'][L['best']][0].lower()}"))
        if ap and ap["status"] == "pending":
            tl.append((L["decided"] + timedelta(seconds=30), "Ignitris", "Waiting for a manager's approval"))
        elif ap:
            tl.append((ap["t"], "Ignitris", f"Approved by {ap['by']}" if ap["status"] == "approved"
                       else f"Declined by {ap['by']}: current offer instead"))
        if L["channel"] == "desk":
            shown = ap["t"] + timedelta(minutes=1) if ap and ap.get("t") else L["decided"] + timedelta(minutes=1)
            tl.append((shown, "Membership system", f"Offer shown at the desk: {rung.lower()}"))
        elif not (ap and ap["status"] == "pending"):
            sent = L["decided"].replace(hour=10)
            if ap and ap.get("t"):
                sent = max(sent, ap["t"] + timedelta(minutes=5))
            if sent <= AS_OF:
                what = "text" if L["channel"] == "text" else "email"
                tl.append((sent, "Email & text", f"Sent the offer by {what}" if L["given"] else f"Sent a reminder by {what}, no offer"))
                op = sent + timedelta(minutes=rng.randint(2, 400))
                if rng.random() < 0.62 and op <= AS_OF and (not L["join_t"] or op < L["join_t"]):
                    tl.append((op, "Email & text", "Opened it"))
    if L["outcome"] == "joined":
        jt = L["join_t"]
        how = "online" if L["online_join"] else f"at {L['club']}"
        tl.append((jt, "Membership system", f"Joined {how}, monthly ${DUES}"))
        charge = ["$88 (joining fee and first month)", "$39 (first month)", "$0 today, card saved", "$0 today, card saved"][L["given"]]
        tl.append((jt + timedelta(seconds=40), "Payments", f"Charged {charge}"))
        t = jt
        for _ in range(8):
            t = club_time_after(rng, t, 6, 3.5)
            if t > AS_OF:
                break
            tl.append((t, "Door check-ins", f"Checked in at {L['club']}"))
    elif L["outcome"] == "lost":
        tl.append((L["deadline"], "Ignitris", "14 days passed without joining: counted as not joined"))
    tl = sorted((x for x in tl if x[0] <= AS_OF), key=lambda x: x[0])
    rec = person_base(L, "intro", names)
    rec.update(source=L["src_label"], signals=[[k, v] for k, v in L["points"]],
               sens={"level": sens_level(L["m"]), "why": L["why"]},
               outcome_t=iso(L["join_t"]) if L["outcome"] == "joined" else None,
               timeline=[[iso(t), s, txt] for t, s, txt in tl])
    rec["last"] = rec["timeline"][-1][0]
    return rec


def saves_person(M, rng, names):
    P = SAVES
    tl = [(M["joined_t"], "Membership system", f"Joined {M['club']}, monthly ${DUES}" + (", family plan" if M["family"] else ""))]
    for v in M["visits"]:
        tl.append((v, "Door check-ins", f"Checked in at {M['club']}"))
    reason = next(lbl for k, lbl, _ in REASONS if k == M["reason"]).lower()
    how = {"desk": f"Asked to cancel at the {M['club']} desk", "phone": f"Called {M['club']} to cancel", "online": "Sent the online cancel form"}[M["how"]]
    tl.append((M["t"], "Membership system", f"{how}: {reason}"))
    rung = P["rungs"][M["given"]][0]
    if M["outcome"] != "waiting":
        tl.append((M["decided"], "Ignitris", "Control group: given the current offer" if M["group"] == "control" else f"Chose: {rung.lower()}"))
        if M["channel"] == "call":
            tl.append((M["decided"] + timedelta(seconds=20), "Membership system", f"Added to the {M['club']} call list"))
        if M["talk_t"] <= AS_OF:
            where = {"desk": "at the desk", "phone": "on the phone", "call": "on a call from staff"}[M["channel"]]
            tl.append((M["talk_t"], "Membership system", f"Offered {where}: {rung.lower()}" if M["given"] else f"Spoke {where}, no offer made"))
            if M["stays"]:
                tl.append((M["talk_t"] + timedelta(minutes=1), "Membership system",
                           "Accepted the offer and stayed" if M["given"] else "Decided to stay"))
                if M["given"]:
                    nxt = (M["talk_t"] + timedelta(days=rng.randint(3, 27))).date()
                    tl.append((M["talk_t"] + timedelta(minutes=2), "Payments", f"Next charge: ${DUES / 2:.2f} on {nxt.strftime('%b')} {nxt.day}"))
                t = M["talk_t"]
                for _ in range(5):
                    t = club_time_after(rng, t, 6, 4)
                    if t > AS_OF:
                        break
                    tl.append((t, "Door check-ins", f"Checked in at {M['club']}"))
            else:
                end = (M["talk_t"] + timedelta(days=30)).date()
                tl.append((M["talk_t"] + timedelta(minutes=1), "Membership system", f"Cancelled: membership ends {end.strftime('%b')} {end.day}"))
    tl = sorted((x for x in tl if x[0] <= AS_OF), key=lambda x: x[0])
    rec = person_base(M, "saves", names)
    rec.update(source=REQUEST_HOW[M["how"]], reason=next(lbl for k, lbl, _ in REASONS if k == M["reason"]),
               signals=[[k, v] for k, v in M["points"]], sens={"level": sens_level(M["m"]), "why": M["why"]},
               outcome_t=iso(M["talk_t"]) if M["outcome"] in ("kept", "left") else None,
               member_since=iso(M["joined_t"]), timeline=[[iso(t), s, txt] for t, s, txt in tl])
    rec["last"] = rec["timeline"][-1][0]
    return rec


# ── Main ──────────────────────────────────────────────────────────────────
def main():
    rng = random.Random(SEED)
    names = Names(random.Random(SEED + 1))
    leads = simulate_intro(rng)
    members = simulate_saves(rng)
    wb_pop = simulate_winback(random.Random(SEED + 2))

    joined = lambda x: x["outcome"] == "joined"
    kept = lambda x: x["outcome"] == "kept"
    intro_daily = daily_aggregates(leads, INTRO, joined)
    saves_daily = daily_aggregates(members, SAVES, kept)
    ie = estimate(intro_daily, INTRO["value"])
    se = estimate(saves_daily, SAVES["value"])

    # When did the intro result become clear? The first day from which the 95% range stays above zero.
    clear_day = None
    for di in range(len(intro_daily)):
        cutoff = INTRO["start"] + timedelta(days=di + 1)
        rows = [dict(r, mature=datetime.fromisoformat(r["d"]) + timedelta(days=1 + INTRO["mature"]) <= cutoff) for r in intro_daily]
        if sum(r["n"][1] for r in rows if r["mature"]) < 200:
            continue
        e = estimate(rows, INTRO["value"])
        if e["lo"] > 0 and clear_day is None:
            clear_day = cutoff
        elif e["lo"] <= 0:
            clear_day = None

    i_mix, i_best, i_rs, i_cal, i_club, i_recent = program_summary(INTRO, leads, joined)
    s_mix, s_best, s_rs, s_cal, s_club, s_recent = program_summary(SAVES, members, kept)

    # Fairness: the model never sees age. Check how offers land across age bands anyway.
    fair = []
    for band in AGE_BANDS:
        xs = [x for x in leads if x["group"] == "ignitris" and x["outcome"] != "waiting" and x["age"] == band]
        fair.append([band, len(xs), round(sum(INTRO["rungs"][x["given"]][1] for x in xs) / len(xs), 2),
                     round(sum(1 for x in xs if x["given"] == 0) / len(xs), 3)])

    # People shown on the page: everyone decided today, the latest others, and some finished ones.
    today_intro = [x for x in leads if x["decided"].date() == AS_OF.date() and x["decided"] <= AS_OF]
    today_saves = [x for x in members if x["decided"].date() == AS_OF.date() and x["decided"] <= AS_OF]
    prng = random.Random(SEED + 3)
    pick_ids = set(x["id"] for x in today_intro + today_saves)
    pick_ids.update(x["id"] for x in sorted(leads, key=lambda x: x["t"], reverse=True)[:70])
    pick_ids.update(x["id"] for x in prng.sample([x for x in leads if x["matured"]], 26))
    pick_ids.update(x["id"] for x in sorted(members, key=lambda x: x["t"], reverse=True)[:30])
    pick_ids.update(x["id"] for x in prng.sample([x for x in members if x["matured"]], 12))
    people = [intro_person(x, prng, names) for x in leads if x["id"] in pick_ids] + \
             [saves_person(x, prng, names) for x in members if x["id"] in pick_ids]

    # Today's actions: what the engine sent to staff and tools this morning.
    actions = []
    for x in today_intro:
        if x["channel"] == "desk":
            status = "delivered"
        elif x["approval"] and x["approval"]["status"] == "pending":
            status = "approval"
        else:
            status = "scheduled"
        actions.append({"id": f"a{x['id']}", "t": iso(x["decided"]), "person": f"p{x['id']}", "program": "intro",
                        "given": x["given"], "dest": x["channel"], "status": status})
    for x in today_saves:
        actions.append({"id": f"a{x['id']}", "t": iso(x["decided"]), "person": f"p{x['id']}", "program": "saves",
                        "given": x["given"], "dest": x["channel"],
                        "status": "call" if x["channel"] == "call" and x["talk_t"] > AS_OF else "delivered"})
    actions.sort(key=lambda a: a["t"], reverse=True)

    # Data sources: sync health and daily volumes for the last 14 days (today is partial).
    def per_day(xs, key):
        out = []
        for d in range(13, -1, -1):
            day = (AS_OF - timedelta(days=d)).date()
            out.append(sum(1 for x in xs if key(x).date() == day and key(x) <= AS_OF))
        return out
    srng = random.Random(SEED + 4)
    day_share = (AS_OF.hour * 60 + AS_OF.minute) / 1440

    def wobble(base, sd, today_share):
        vals = [max(0, int(srng.gauss(base, sd))) for _ in range(14)]
        vals[-1] = int(vals[-1] * today_share)
        return vals
    web_leads = [x for x in leads if x["src"] in ("website", "ad", "promo", "referral")]
    sends = [x for x in leads if x["channel"] in ("text", "email") and x["decided"] <= AS_OF and x["decided"].replace(hour=10) <= AS_OF]
    no_phone = sum(1 for x in leads if not x["has_phone"]) / len(leads)
    sources = [
        {"id": "membership", "name": "Membership system", "role": "People, memberships, tours, class bookings and cancel requests",
         "access": "Read, plus one field", "write": "Writes the “Ignitris offer” field on a person’s record, so staff see the offer at the desk.",
         "sync": "Every 15 minutes", "last": iso(AS_OF.replace(minute=0)), "records": 96412, "unit": "people",
         "daily": wobble(3150, 180, day_share * 1.3),
         "reads": ["Member and lead records", "Membership type and dues", "Tours and who gave them", "Class bookings",
                   "Desk checklist answers", "Cancel requests and the reason chosen", "Home club",
                   "Age band, for the fairness check only (never used to decide)"],
         "never": ["Card or bank details", "Free-text staff notes", "Health and injury forms", "Photos and ID scans", "Full date of birth"],
         "checks": [["People matched across systems", "98.4%"], ["Duplicate people merged", "1,207"],
                    ["Leads without a phone number", f"{no_phone:.1%}"], ["Gaps in the last 30 days", "None"]],
         "mapping": [["MemberID", "Person ID", "M-204417"], ["FirstName, LastName", "Name", "Shown to your staff only"],
                     ["HomeClub", "Club", "Eastgate"], ["Status", "Stage", "Prospect, Active, Cancelled"],
                     ["TourDate, TourStaff", "Tour", "Nov 28, Priya"], ["CancelReason", "Cancel reason", "Too expensive"],
                     ["PostalCode", "Distance band", "Within 2 miles; the code isn't kept"],
                     ["DateOfBirth", "Age band (fairness check only)", "35–44; the date isn't kept"], ["IgnitrisOffer", "Offer (written back)", "Joining fee waived"]]},
        {"id": "checkins", "name": "Door check-ins", "role": "Every scan at the door of all 14 clubs",
         "access": "Read only", "write": None, "sync": "Every 5 minutes", "last": iso(AS_OF - timedelta(minutes=AS_OF.minute % 5)),
         "records": 5812306, "unit": "check-ins", "daily": wobble(14600, 600, day_share * 1.25),
         "reads": ["Who checked in", "Club", "Date and time"], "never": ["Door camera footage", "Guest names"],
         "checks": [["Check-ins matched to a person", "98.8%"], ["Clubs reporting today", "14 of 14"], ["Gaps in the last 30 days", "None"]],
         "mapping": [["CardNumber", "Person ID", "Matched through the membership system"], ["ClubCode", "Club", "EG01 → Eastgate"],
                     ["ScanTime", "Time", "2026-11-30 18:42"]]},
        {"id": "payments", "name": "Payments", "role": "Dues, joining fees, discounts and failed charges",
         "access": "Read only", "write": None, "sync": "Nightly at 02:00", "last": iso(AS_OF.replace(hour=2, minute=0)),
         "records": 1204883, "unit": "charges", "daily": wobble(1450, 90, 1.0),
         "reads": ["Amount and date of each charge", "Discounts applied", "Failed and refunded charges"],
         "never": ["Card numbers", "Bank account numbers", "Billing addresses"],
         "checks": [["Charges matched to a person", "99.7%"], ["Discounts matched to an offer", "99.1%"], ["Gaps in the last 30 days", "None"]],
         "mapping": [["MemberID", "Person ID", "M-204417"], ["Amount", "Amount", "$39.00"], ["DiscountCode", "Offer", "FEEWAIVE → Joining fee waived"],
                     ["ChargeDate", "Date", "2026-11-01"]]},
        {"id": "web", "name": "Website & ads", "role": "Free pass forms, the promo page and ad clicks",
         "access": "Read only", "write": None, "sync": "Every hour", "last": iso(AS_OF.replace(minute=0)),
         "records": 71530, "unit": "form fills", "daily": per_day(web_leads, lambda x: x["t"]),
         "reads": ["Form fills and the club chosen", "Which page or ad they came from"], "never": ["Browsing on other sites", "Precise location"],
         "checks": [["Form fills matched to a lead", "97.2%"], ["Forms with a known source", "93.5%"], ["Gaps in the last 30 days", "None"]],
         "mapping": [["email, phone", "Person ID", "Used to match, then dropped"], ["club", "Club", "Riverside"], ["utm_source", "Source", "promo → Promo page"]]},
        {"id": "messaging", "name": "Email & text", "role": "Offer messages, opens and unsubscribes",
         "access": "Read, plus sending lists", "write": "Adds people to the offer list for the 10:00 send.",
         "sync": "Every 15 minutes", "last": iso(AS_OF.replace(minute=0)), "records": 388104, "unit": "messages",
         "daily": per_day(sends, lambda x: x["decided"]),
         "reads": ["Messages sent, opened and clicked", "Unsubscribes"], "never": ["The text of replies"],
         "checks": [["Sends matched to a person", "99.9%"], ["Unsubscribed people skipped", "Yes"], ["Gaps in the last 30 days", "None"]],
         "mapping": [["contact_id", "Person ID", "Matched through phone or email"], ["list", "Offer", "Ignitris · Joining fee waived"],
                     ["opened_at", "Opened", "2026-11-30 10:14"]]},
    ]

    def ch(t, who, what):
        return {"t": iso(t), "who": who, "what": what}
    s_i = INTRO["start"]
    intro_changes = [
        ch(s_i - timedelta(days=18) + timedelta(hours=11), f"{ANALYST}, Ignitris", "Connected 5 sources. 98.4% of people matched across systems."),
        ch(s_i - timedelta(days=6) + timedelta(hours=15), f"{ANALYST}, Ignitris", "Back-tested on 12 months of leads and shared the projection."),
        ch(s_i - timedelta(days=2) + timedelta(hours=10), f"{DIRECTOR}, Larkhill", f"Approved the pilot. A new member is worth ${INTRO['value']} in the first year."),
        ch(s_i + timedelta(hours=6), "Ignitris", "Pilot started: 80% of leads decided by Ignitris, 20% kept on the current offer."),
        ch(APPROVALS_FROM - timedelta(hours=10), f"{DIRECTOR}, Larkhill", "Offers over $100 now need a manager's approval."),
        ch(CLASS_SIGNAL_FROM - timedelta(hours=13), f"{ANALYST}, Ignitris", "Added class bookings as a signal (+5 points)."),
    ]
    if clear_day:
        intro_changes.append(ch(clear_day + timedelta(hours=6), "Ignitris", "Result clear: the 95% range for gain per lead is above zero."))
    s_s = SAVES["start"]
    saves_changes = [
        ch(s_s - timedelta(days=3) + timedelta(hours=16), f"{DIRECTOR}, Larkhill", f"Approved the pilot. A saved member is worth ${SAVES['value']} (six more months of dues)."),
        ch(s_s + timedelta(hours=6), "Ignitris", "Pilot started: 80% of cancel requests decided by Ignitris, 20% kept on the current offer."),
    ]
    wb_changes = [
        ch(TODAY - timedelta(days=5) + timedelta(hours=14), f"{ANALYST}, Ignitris", "Draft built from 12 months of former members and the last four come-back emails."),
        ch(TODAY - timedelta(days=1) + timedelta(hours=16), f"{ANALYST}, Ignitris", "Projection updated with November's cancellations."),
    ]

    def per_month(xs):
        recent = [x for x in xs if x["t"] >= AS_OF - timedelta(days=28)]
        return round(len(recent) / 28 * 30)

    def prog(P, extra):
        base = {k: P[k] for k in ("id", "name", "status", "value", "current", "B")}
        base["rungs"] = [{"label": l, "cost": c, "note": n} for l, c, n in P["rungs"]]
        base.update(extra)
        return base

    programs = [
        prog(INTRO, {
            "start": iso(INTRO["start"]), "mature": INTRO["mature"], "control_share": CONTROL_SHARE,
            "who": "New leads on a free 7-day pass", "success": "Joined within 14 days", "success_noun": "new member",
            "success_plural": "new members", "success_verb": "joined", "person": "lead", "people": "leads",
            "value_label": "Value of a new member",
            "value_note": "The joining fee plus about 9.5 months of dues: your first-year average.",
            "decides": "Two days into the pass, or at the desk right after a tour",
            "volume": per_month(leads), "volume_label": "next 30 days",
            "daily": intro_daily, "mix": i_mix, "best_mix": i_best, "rung_stats": i_rs, "calibration": i_cal,
            "by_club": i_club, "fairness": fair, "population": population(rng, i_recent), "changes": intro_changes,
            "clear_since": iso(clear_day) if clear_day else None,
        }),
        prog(SAVES, {
            "start": iso(SAVES["start"]), "mature": SAVES["mature"], "control_share": CONTROL_SHARE,
            "who": "Members who ask to cancel", "success": "Still a member 14 days later", "success_noun": "saved member",
            "success_plural": "saved members", "success_verb": "stayed", "person": "request", "people": "requests",
            "value_label": "Value of a saved member",
            "value_note": "About six more months of dues, from members who stayed after an offer before.",
            "decides": "At the desk or on the phone; online requests go on the next morning's call list",
            "volume": per_month(members), "volume_label": "next 30 days",
            "daily": saves_daily, "mix": s_mix, "best_mix": s_best, "rung_stats": s_rs, "calibration": s_cal,
            "by_club": s_club, "population": population(rng, s_recent, 1200), "changes": saves_changes,
        }),
        prog(WINBACK, {
            "who": "People who left in the last 12 months", "success": "Rejoined within 30 days", "success_noun": "returning member",
            "success_plural": "returning members", "success_verb": "rejoined", "person": "former member", "people": "former members",
            "value_label": "Value of a returning member", "value_note": "The same first-year value as a new member.",
            "decides": "Before each quarterly come-back email",
            "volume": 11804, "volume_label": "next quarterly email", "control_share": CONTROL_SHARE,
            "population": wb_pop, "changes": wb_changes,
        }),
    ]

    data = {
        "meta": {"workspace": WORKSPACE, "clubs": [c for c, _, _ in CLUBS], "as_of": iso(AS_OF), "dues": DUES,
                 "joining_fee": JOIN_FEE, "members": 41230, "director": DIRECTOR, "analyst": ANALYST,
                 "approval_over": APPROVAL_OVER, "fee_share": 0.2},
        "programs": programs,
        "people": sorted(people, key=lambda p: p["last"], reverse=True),
        "actions": actions,
        "sources": sources,
    }

    def enc(o):
        if isinstance(o, float):
            return round(o, 4)
        if isinstance(o, dict):
            return {k: enc(v) for k, v in o.items()}
        if isinstance(o, list):
            return [enc(v) for v in o]
        return o
    OUT.write_text(json.dumps(enc(data), separators=(",", ":"), ensure_ascii=False))

    print(f"seed {SEED}  leads {len(leads)}  requests {len(members)}  people {len(people)}  actions {len(actions)}  "
          f"size {OUT.stat().st_size / 1024:.0f} KB")
    for label, e in (("intro", ie), ("saves", se)):
        print(f"  {label}: n {e['nt']}/{e['nc']}  rate {e['rt']:.1%} vs {e['rc']:.1%}  value/person ${e['mt']:.2f} vs ${e['mc']:.2f}  "
              f"gain ${e['diff']:.2f} [{e['lo']:.2f}, {e['hi']:.2f}]  z {e['z']:.2f}")
    print("  intro mix ignitris", i_mix["ignitris"], " control", i_mix["control"], " clear", clear_day)
    print("  saves mix ignitris", s_mix["ignitris"], " control", s_mix["control"])
    for label, rows in (("intro", intro_daily), ("saves", saves_daily)):
        print(f"  {label} given per success", [round(sum(r["c"][g] for r in rows if r["mature"]) / max(1, sum(r["s"][g] for r in rows if r["mature"])), 2) for g in (0, 1)])
    print("  calibration", i_cal)
    print("  fairness", fair)
    print("  actions", {s: sum(1 for a in actions if a["status"] == s) for s in ("approval", "scheduled", "delivered", "call")})


if __name__ == "__main__":
    main()
