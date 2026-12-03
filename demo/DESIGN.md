# Ignitris demo: design language

The demo dashboard borrows the visual language of palantir.com (studied on the
Construction, Home and AIP pages, December 2026). It takes the style, not the brand:
no Palantir logo, name, imagery or fonts.

## What palantir.com does

| Area | What they do | Measured on their site |
| --- | --- | --- |
| Type | One family at one weight. Hierarchy comes from size alone, never bold. | Alliance No.1 / No.2, weight 400 everywhere |
| Display | Huge, tightly tracked headlines | 72–140px, letter-spacing −1.5% to −3% |
| Body | Plain, mid-size running text | 16–20px, normal tracking |
| Labels | Tiny uppercase captions | 10px, uppercase, +0.5px tracking, grey #B9B9B9 |
| Mono | Rare, for technical details | Apercu Mono |
| Ground | Near-black charcoal, white text | #1E2124 background, #FFFFFF text, #9B9B9B secondary |
| Light sections | Alternate pages use a pale grey ground | #EFEFEF with ink #1E1F2B |
| Lines | Hairline dividers, white outlines | 1px, rgba(255,255,255,0.33) |
| Color | Almost none. Color lives in photos and product shots | Accent red #FF4136, used sparingly |
| Buttons | Square outlined rectangles | 1px white border, 0 radius ("Get Started") |
| Filters | Outlined pills; the selected one is filled white | 48px radius, 10px × 30px padding |
| Cards | Outlined boxes, or filled cards with one clipped corner | 1px white border, 10px radius, 40px padding |
| Structure | Index markers and numbered items | "[0.1] —— 0.2 — 0.3", "01/", "02/" |
| Metadata | Spec-sheet columns of tiny uppercase text with arrows | "BUILT ON: → ONTOLOGY → AIP" |
| Layout | Big headline on the left, short paragraph on the right | Content max-width 1440px |
| Motion | Headlines type themselves in, one letter at a time | — |

## How the demo applies it

- **Fonts:** Geist (sans) and Geist Mono, from Google Fonts, stand in for Alliance and Apercu, which are paid fonts. Weight 400 throughout. Weight 500 appears only in tiny labels.
- **Palette:** charcoal ground, white text and three greys. The one color is Ignitris ember (`--signal`). It means
  "needs attention or just changed": a proven result, an offer waiting for approval, a call to make, your own edits
  in a change log.
- **States:** program status is a dot (hollow = draft, grey = pilot, ember = proven, white ringed = always on). A
  person's status is a smaller dot (hollow = not decided yet, grey = in progress, white = joined or stayed, dark =
  didn't join or left).
- **Views** are numbered 0.1–0.6 in the index row, the same way Palantir numbers its sections.
- **Every view** opens with a large typed headline, a short paragraph and a spec-sheet row of live facts.
- **Metrics** sit on filled cards with a clipped corner and "01/" indexes. Charts sit in outlined frames.
- **Buttons** are square outlines and invert on hover. Filters are pills.
- **Records** (people and sources) open in a side panel rather than a modal, so the table stays visible.
- **The report** is the one light surface: a printable sheet (#EFEFEF paper, #1E1F2B ink). Print CSS prints only it.
- **Status** reads "Sample data" with a hollow dot. A filled, pulsing dot would claim a live connection.

## Sample data

The page reads `sample_data.json`, made by `scripts/demo_data.py` with a fixed seed (14). To change the story, edit
the constants at the top of the script and run `python3 scripts/demo_data.py`.

- **The story:** Larkhill Fitness, a fictional chain of 14 clubs, uses Ignitris for three programs. **Intro offers**
  (new leads on a 7-day pass) has been in pilot since early September and is proven. **Cancel saves** (members who
  ask to cancel) started at the end of October and is not clear yet. **Win-backs** (former members, quarterly email)
  is a draft with a projection only.
- **Every program has a control group:** a random 20% of people keep today's rule (the offer every person got
  before). Results compare the two groups on net value per person: the value of a success minus the offer given,
  and the offer costs only when someone says yes.
- **Time is real time:** the page moves every date forward by whole days, so the file's last moment is always today
  at the same clock time. A demo clock runs on from there, so your own actions are stamped "Today 09:14" and so on.
- **Numbers agree with each other:** results count only days whose 14 days are up; the by-club, offer-mix and
  calibration tables use exactly the same people as the headline. Each person's reasons add up to their starting
  chance, their chance under every offer is shown, and Ignitris's pick is the offer with the most value after cost.
  After any change to the generator, run `python3 scripts/check_demo_data.py`: it checks timeline order,
  decisions before outcomes, approvals only after approvals began, actions matching people and more.
- **The saves program is realistic, not flattering:** fewer requests, a smaller effect and a wide range. The page
  says when it is likely to clear (about nine months) instead of pretending it already has.
- **Everything in the demo works on the page:** approvals, declines, offer changes, settings with a live
  projection, the switch to always on, CSV exports and the file check. Changes live in this browser tab only
  (sessionStorage) and "Reset demo" in the footer clears them.
- **People are fictional:** generated names and masked contact details only. The sample CSV uses example.com
  addresses and 555 phone numbers.
