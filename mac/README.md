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

`build.sh` uses the 26.5 SDK when only the Command Line Tools are installed, because version 27.3 of them leaves out
the SwiftUI macros its own SDK needs. For a plain `swift build`, set it yourself:

```bash
export SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk
```

You need either Apple's Command Line Tools (`xcode-select --install`) or Xcode. Xcode is recommended: it adds
the debugger, Instruments and asset catalogs, and it is required for App Store builds.

## What the checks cover

`IgnitrisChecks` runs about 2,000 checks before every build (`--desk-only` runs just the 238 for the six pages):

- **The same numbers as the web demo.** `Tools/make_reference.mjs` runs the demo's own JavaScript
  (`demo/dashboard.js`) on `demo/sample_data.json` and writes `Tests/reference.json`. The Swift engine has to
  match it to within 1e-9: estimates, ranges, fees, the policy simulator, projections, the running series and
  every program variant. If the sample data or the web maths change, run `node mac/Tools/make_reference.mjs`.
- **Wording and formats.** Money, percentages, minus signs and dates must read exactly as intended.
- **Storage.** Round trips, reopening, export and backup. Edits and deletes of the audit trail must be refused,
  and tampering must be detected.
- **Gym setup.** Each step's answers are checked, offers are priced from the gym's own dues and fee, and a
  number with an extra digit (6,405,949 members, $39,000 dues) is caught before it can skew prices.
- **The six pages.** Who counts as inactive, the day's twenty, who is left out at random, what each message says,
  who came back, and that the estimate of what outreach did averages nothing when outreach does nothing. Also that an
  inbox a household shares hears once, that nobody is offered a discount at a location whose state isn't known, that an
  offer saved by an earlier version stays out of emails until someone confirms it, and that every sentence about a
  number reads right with nobody, one person and many. Also that an approval covers only the people who were shown, that
  a hold, a do-not-contact, a pause or a newer list stops an approved message, that the day's list stays the same people
  whatever location is shown, that two people with one name and one phone stay two people, and that the groups a member
  list is made of add up to all of it.
- **Member lists.** Exports from Mindbody, ABC Fitness, Glofox and spreadsheets are read, matched to the right
  columns, and refused when they are empty or unreadable.

## What a person sees

1. **The opening.** The Ignitris character (the blue circle with two eyes) appears, looks around, blinks, looks
   at you, and then flies to the next page as one piece. A click or any key skips it. It respects Reduce Motion.
2. **Sign in.** With a gym set up, Ignitris asks for Touch ID or the Mac's password, so someone else at the front
   desk can't open members' details. There are no Ignitris passwords to forget. It can be turned off in
   Settings, and ⇧⌘L locks Ignitris at any time. The eyes follow the pointer on this page.
3. **The first page.** Drop in the member list the gym's software exports, try a demo, or find a gym's locations. For a
   list of its own there are three short questions a list doesn't answer: the gym's name, its price and its state.
   Before a list is used, a check shows what is on it, what changed since the last one and what is missing or doubled.
4. **Home.** Today's outreach, follow-ups due and people waiting for approval, then inactive, former, contacted and came
   back, the locations with the highest share inactive, and what the newest list changed. Every number opens its people.
5. **Today's outreach.** Up to twenty people a day: the list on the left, the message on the right. Send, Skip, Hold, or
   Send all. Someone with no email gets a phone script instead. "How this list is built" accounts for everyone else.
6. **Members.** Everyone on the list, searchable, by group. One member opens beside it: visits, membership, why they are
   or aren't contacted, history, notes, hold until a day, and never contact. All of it is kept when a newer list comes in.
7. **Playbooks.** Inactive members, new members dropping off, and former members: who each is for, how many match, how many
   are left out and why, and the exact people and message. Nobody is contacted until they are approved here. Approving
   sends nothing, and people who come to match later wait for their own approval.
8. **Locations.** The gym's own locations as a drawing and a table: shares with what they are out of, and who is counted.
9. **Results.** With each newer list: who of the people emailed or called has been in since, by week, next to the 1 in 5
   left out at random. Too few people, or days still running, and it says so. The difference is an estimate, never proof.

**Who is inactive.** An active membership and no visit for 30 days to a year, or for 14 days if they joined in the last 90.
After 365 days someone is "away over a year": counted apart, shown under Members, and never contacted. The share inactive is
out of the members counted, which leaves out frozen memberships and people with no visit date.

**Find locations** opens from the first page, from the top of every screen and from the File menu. Clicking a gym saves
that one and draws its other locations; none of them is added by itself, and the member list and drafts don't change.
In the demo, nothing found is kept. It is off for the few seconds an email can still be cancelled.

The six pages are in `Sources/Ignitris/Desk/`, and what they work out is in `IgnitrisCore`: `Daily.swift` (the day's list, what
may be sent, results), `Playbook.swift` (rules and approvals), `ListRecord.swift` and `ListCheck.swift` (what a list says and
what changed), `Roster.swift` (who is who, and the member list) and `DailyWords.swift` (messages). What they say about their numbers is in `DailySays.swift`. The earlier screens (the
long setup, the sample's Overview, Programs and Approvals, win-backs) are still in the code but nothing in the app opens
them; `Desk/FindPage.swift` shows the gym finder from that setup on its own.

**Offers.** Nothing is offered until the gym ticks it, and an offer saved by an earlier version has to be confirmed first.
A message someone edited is kept when an offer changes, but it is held back, from Send and Send all, until they check it.

**How emails go out.** Through Mail on this Mac, from an address the gym already has there: `Desk/Mailer.swift` asks
Mail to make a message and send it. The sandbox permission covers writing and sending and nothing else in Mail, and
macOS asks the person the first time. Each email waits six seconds and can be cancelled. An email is written down as
sent once Mail has taken it. When Mail doesn't say, it is written down as sent too, and the person can say it didn't go:
better one email too few than the same one twice. Just before each one leaves, `DailyBook.mayEmail` looks once more that
nobody at that address asked to stop or heard from the gym in the last 90 days, that the person is still approved, and that
the newest list, the day and any hold still allow it. A gym that doesn't use Mail can have each message opened in its own email program
instead. The demo gym, `--preview-data` and `--snapshot` never send anything.

A member list can also be opened by dropping a CSV on the Ignitris icon in the Dock, or with Open With in
Finder. If Ignitris is locked, the file waits until someone signs in.

## How it looks

The six pages and the first page are light: a pale ground, white sheets, one blue, Geist in regular and medium,
and big targets. Their colours, buttons and fields are in `Desk/DeskLook.swift`.

The earlier screens look different. The sample workspace and the gym setup workspace share a graphite window, top bar and icon rail. The active destination and decisions waiting for approval use blue. Stage and status colors have text labels.

The app bundles Geist and Geist Mono. Numeric figures lead each results panel, with lighter text for supporting amounts and dates. Compact windows scroll and the larger text settings can stack the Overview panels. The printed report uses two US Letter pages with a white background.

The original blue mark with its large white eyes is in `Resources/Brand/ignitris-mark.png`. The static identity, printed mark and Dock icon use that artwork. The opening character uses the same proportions when its eyes move.

The shared styles live in `Sources/Ignitris/Theme.swift`, `Kit.swift` and `OverviewShell.swift`. Charts and offer diagrams use the underlying workspace records. Inspect `OverviewView.swift`, `ProofChart.swift` and `Iso.swift` for their drawing code.

### Seeing every screen

A debug build can draw each screen into a PNG without anyone clicking through the app:

    swift build --product Ignitris
    .build/debug/Ignitris --snapshot /tmp/ignitris-shots [--only overview,people] [--width 1080 --height 700] [--text 0...3]

It uses its own throwaway data, never real data, and is left out of release builds (`Snapshot.swift`). The six
pages are the scenes that start with `desk-`.

To click through them in the real window, on practice data and with a stand-in for Mail (the release build can do this too):

    .build/debug/Ignitris --preview-data desk --ui-click-test desk [--part practice|own|sending|offers|find|few|workspace|pilot|large] \
        --pictures /tmp/clicks [--pilot "reports/Owner workspace/pilot"]

`pilot` goes from one member list to the next with the two made-up files in `reports/Owner workspace/pilot`, and compares every
number with what `make_pilot.py` counted when it made them. `large` times each page with 45,000 members at 30 locations.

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

Everything is ready except the Apple account. Until then, the app is signed ad hoc, so it only runs on the Mac that
built it, and it never looks for updates.

Once, by hand:

1. **Join the Apple Developer Program** ($99 a year). Then make a **Developer ID Application** certificate (Xcode >
   Settings > Accounts > Manage Certificates, or developer.apple.com) so it is in this Mac's Keychain. Its full name
   is shown by `security find-identity -v -p codesigning`.
2. **Let notarytool send builds to Apple.** Make an app-specific password at appleid.apple.com, then run
   `xcrun notarytool store-credentials ignitris --apple-id <your Apple ID> --team-id <team ID>` and paste it in.
   It is kept in the Keychain under the name `ignitris`.
3. **Make the update key.** Run `.build/artifacts/sparkle/Sparkle/bin/generate_keys`. The private key stays in the
   Keychain; the public key it prints goes in the settings below. Keep a copy of the private key somewhere safe
   (`generate_keys -x <file>`): without it, copies already out there can never be updated again.
4. **Choose where updates are served**: any https folder that can hold a few files, such as a folder on the
   website or a GitHub release.
5. **Write `mac/release.env`** (kept out of git):

   ```
   IGNITRIS_SIGN_ID="Developer ID Application: Your Name (TEAMID)"
   IGNITRIS_NOTARY_PROFILE="ignitris"
   IGNITRIS_UPDATES_URL="https://…/mac/updates"
   IGNITRIS_UPDATE_KEY="<public key from step 3>"
   ```

Each release: bump `VERSION`, commit, run `Tools/release.sh`, and upload everything in `build/updates` to the
updates folder. It builds with the Developer ID, sends the build to Apple and staples Apple's ticket to it, then
writes `appcast.xml`, the signed feed. Each copy built with the feed checks it once a day; Ignitris > Check for
Updates checks straight away. Sparkle verifies every download against the public key before installing it.

Give gyms the zip that `Tools/release.sh` makes: a copy built without the feed never looks for updates.

## macOS 26 notes

These are traps that broke screens during development. Keep them in mind:

- **Wrapped text must not set the window's minimum size.** The detail column has `minWidth: 0` and
  `minHeight: 0` for this reason. Without them, the People and Approvals screens draw blank.
- **Don't read `@Environment(AppModel.self)` inside a `Table` cell.** AppKit can update a row that is
  animating out after its environment is gone, and the app crashes. Pass the model in instead (see
  `DecisionCell`).
- **Don't use `.inspector` on screens with a table.** It mislays the screen. People uses a plain side panel.
