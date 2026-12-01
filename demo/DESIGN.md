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
- **Palette:** charcoal ground, white text and three greys. The one color is Ignitris ember (`--signal`), and it means one thing: high intent, or ready to buy.
- **Tiers:** high intent is ember, mid is light grey, low is dark grey, and paid is white.
- **Views** are numbered 0.1–0.5 in the index row, the same way Palantir numbers its sections.
- **Every view** opens with a large typed headline, a short paragraph and a spec-sheet row of live facts.
- **Metrics** sit on filled cards with a clipped corner and "01/" indexes. Charts sit in outlined frames.
- **Buttons** are square outlines and invert on hover. Filters are pills.
- **Records** open in a side panel rather than a modal, so the table stays visible.
