# Ignitris for Mac

The Ignitris platform as a native macOS app (SwiftUI, macOS 14 or later). It isn't a wrapper around the web demo:
everything is native, including the statistics, the storage and the audit trail.

## Build and run

```bash
cd mac
./build.sh          # runs every check, then builds, signs and assembles build/Ignitris.app
open build/Ignitris.app
```

To try the first-launch screens without touching real data, open it with a throwaway data folder:

```bash
open build/Ignitris.app --args --preview-data trial1   # any name; each name is its own empty folder
```

`./build.sh --debug` builds a debug copy. The build stops if any check fails, so a version with wrong numbers or
a broken ledger can never be packaged.

You need either Apple's Command Line Tools (`xcode-select --install`) or Xcode. Xcode is recommended: it adds
the debugger, Instruments and asset catalogs, and it is required for App Store builds.

## What the checks cover

`IgnitrisChecks` runs 716 checks before every build:

- **The same numbers as the web demo.** `Tools/make_reference.mjs` runs the demo's own JavaScript
  (`demo/dashboard.js`) on `demo/sample_data.json` and writes `Tests/reference.json`. The Swift engine has to
  match it to within 1e-9: estimates, ranges, fees, the policy simulator, projections, the running series and
  every program variant. If the sample data or the web maths change, run `node mac/Tools/make_reference.mjs`.
- **Wording and formats.** Money, percentages, minus signs and dates must read exactly as intended.
- **Storage.** Round trips, reopening, export and backup. Edits and deletes of the audit trail must be refused,
  and tampering must be detected.
- **Gym setup.** Each step's answers are checked, offers are priced from the gym's own dues and fee, and a
  number with an extra digit (6,405,949 members, $39,000 dues) is caught before it can skew prices.
- **Member lists.** Exports from Mindbody, ABC Fitness, Glofox and spreadsheets are read, matched to the right
  columns, and refused when they are empty or unreadable.

## What a person sees

1. **The opening.** The Ignitris character (the blue circle with two eyes) appears, looks around, blinks, looks
   at you, and then flies to the next page as one piece. A click or any key skips it. It respects Reduce Motion.
2. **Sign in.** With a gym set up, Ignitris asks for Touch ID or the Mac's password, so someone else at the front
   desk can't open members' details. There are no Ignitris passwords to forget. It can be turned off in
   Settings, and ⇧⌘L locks Ignitris at any time. The eyes follow the pointer on this page.
3. **Welcome** (first launch only). What Ignitris does in three lines, then "Set Up Your Gym" or "Look Around a
   Sample Gym First".
4. **Gym setup.** Four short steps, saved as you go: the gym, where member records live (and the member list if
   it's to hand), offers and limits, then check and start.
5. **The workspace.** Getting started, Members and Your setup for a real gym; Overview, Programs, People,
   Approvals, Data and Report for the sample. A gym with results opens on the Overview: a slim rail of icons, a
   top bar with the gym and your photo, what intro offers have earned over a range you choose, the day's offer
   decisions on any day you pick, and the programs.

A member list can also be opened by dropping a CSV on the Ignitris icon in the Dock, or with Open With in
Finder. If Ignitris is locked, the file waits until someone signs in.

## How it looks

Graphite glass. The window is dark glass all the way through, with the desktop glowing behind it: the sidebar is
the clearest pane, the work surface a darker pane set into it, and cards are lighter panes on top (`Theme.pane`,
`.panel()`). Light comes from above. The rules:

- **Neutral graphite, never navy.** Blue belongs to the character (the eyes) and to nothing else.
- **One thing is lit.** The sheen (`Theme.sheen`, `SheenBar`, `IsoLook.lit`) is on one slab per screen, the thing
  Ignitris chose, and on the bar beside its caption. Anything a person merely selected gets a plain white hairline
  (`.litEdge`).
- **Numbers lead.** The figures that matter are set large and light, with the sign, currency and cents dimmed
  (`Numeral`). At most four per screen sit on solid colour tiles in black ink (`StatTile`), and the numbers of a
  row of tiles share one line. Chips are neutral glass with only a coloured dot.
- **Pictures are drawn from the data.** Locations, offers and the three steps are opaque isometric slabs in
  hairlines (`Iso.swift`: `ClubField`, `OfferSteps`, `IsoStack`); results are charts, gauges and plots. Name plates
  never lie on a slab: they stand off it on a leader with a small square (`SlabPlate`, `Iso.leader`). No stock art.
- **Small labels are wide capitals**, never under 11pt. Text that carries information is never the faint grey.
- **One white button per screen** for the thing to do next. Every button is in Title Case.
- **Every size.** Each screen holds from 1080 x 700 to a large window and at all four text sizes: rows wrap
  (`ChipFlow`), notes fold to one line (`FeedLine`), nothing is cut with an ellipsis.
- Motion that earns its place: large numbers roll up like a counter (`Numeral`), a ticked ruler shows where a
  figure sits in its likely range (`RangeRule`), and a long page gets a small map of its sections down the right
  edge that grows near the pointer and jumps on click (`SectionRail`; a section names itself with `.railMark`).
  `CheckRing` traces a tick for a finished step and in the toast, whose foot line runs down while it is up; on
  Welcome the lit step’s bar fills until the next step lights.
  All of it is still under Reduce Motion and in snapshots.
- **One vocabulary.** "Today's offer" and "comparison group"; "proven" and "not proven yet"; "likely between X and
  Y"; "locations"; "audit trail". Times always come from `Format.clock`, `Format.when` and `Format.sendTime`.

The opening, sign in, welcome and the data-problem screen share the scope around the eyes (`ScopeRing`), so the way
in reads as one piece. Lists share one component (`ConsoleList.swift`).

The rules live in `Sources/Ignitris/Theme.swift`, the pieces in `Kit.swift` and `Iso.swift`, and the character
in `Brand.swift`. The app icon is drawn by `Tools/make_icon.swift`; delete `Resources/AppIcon.icns` and
`./build.sh` draws it again.

The printed report stays black on white, with a flat-colour logo, so it prints cleanly.

### Seeing every screen

A debug build can draw each screen into a PNG without anyone clicking through the app:

    swift build --product Ignitris
    .build/debug/Ignitris --snapshot /tmp/ignitris-shots [--only overview,people] [--width 1080 --height 700] [--text 0...3]

It uses its own throwaway data, never real data, and is left out of release builds (`Snapshot.swift`).

## How it is built

```
Sources/
  IgnitrisCore/    Pure Swift, no UI: models, statistics, policy simulator, workspace rules, formatting
  IgnitrisStore/   SQLite storage: workspaces, the append-only audit trail, backups
  Ignitris/        The app: SwiftUI screens, charts, report, exports
  IgnitrisChecks/  The checks above
```

**Event sourced.** A workspace is a fixed data snapshot plus the list of everything people did (approvals,
offer changes, stage changes, settings). What you see is rebuilt by replaying that list, so the screen can
never disagree with the audit trail.

**Tamper-evident audit trail.** Each entry stores the SHA-256 of the one before it. SQLite triggers refuse
updates and deletes, and the snapshot can't be changed once written. Data read from a gym (a member list, say)
is kept whole in the `reads` table with its own fingerprint, and can't be changed or deleted either. The chain is verified every time the app
opens, and the sidebar shows whether it is intact.

**Hard to lose data.**
- SQLite runs with WAL and `synchronous=FULL`, and the database is checked on open.
- A backup is taken each day and the last 14 are kept.
- If the data can't be opened, the app says so plainly, changes nothing, and points to the backups.

**Sandboxed.** The app runs in Apple's App Sandbox. It can read and write only its own data and the files a
person picks in a save panel. Its data lives in `~/Library/Containers/com.ignitris.mac/Data/Library/Application Support/Ignitris/`.

**Built for owners, not analysts.**
- Plain words and large controls.
- Text size can be changed with ⌘+ and ⌘−, or in Settings.
- Every number says what it means and how sure it is.

Wording for each kind of business lives in `IgnitrisCore/Vertical.swift`. Today that is "fitness": clubs and
members.

## Shipping updates ("push live")

Today the app is signed ad hoc, so it only runs on the Mac that built it. Putting updates on customers' Macs
needs three things:

1. **Apple Developer Program** ($99 a year). This gives you a "Developer ID Application" certificate. Build
   with it like this: `IGNITRIS_SIGN_ID="Developer ID Application: …" ./build.sh`.
2. **Notarization.** Send each build to Apple with `xcrun notarytool submit … --wait`, then run
   `xcrun stapler staple`, so macOS opens it without warnings.
3. **An update feed.** Sparkle checks a signed feed (`appcast.xml`), then downloads, verifies and installs
   new versions. From then on, pushing live means: bump `VERSION`, build, notarize, and publish to the feed.

## macOS 26 notes

These are traps that broke screens during development. Keep them in mind:

- **Wrapped text must not set the window's minimum size.** The detail column has `minWidth: 0` and
  `minHeight: 0` for this reason. Without them, the People and Approvals screens draw blank.
- **Don't read `@Environment(AppModel.self)` inside a `Table` cell.** AppKit can update a row that is
  animating out after its environment is gone, and the app crashes. Pass the model in instead (see
  `DecisionCell`).
- **Don't use `.inspector` on screens with a table.** It mislays the screen. People uses a plain side panel.
