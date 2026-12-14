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

`IgnitrisChecks` runs about 1,500 checks before every build, and CI runs them on every pull request:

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

The sample workspace and the gym setup workspace share a graphite window, top bar and icon rail. The active destination and decisions waiting for approval use blue. Stage and status colors have text labels.

The app bundles Geist and Geist Mono. Numeric figures lead each results panel, with lighter text for supporting amounts and dates. Compact windows scroll and the larger text settings can stack the Overview panels. The printed report uses two US Letter pages with a white background.

The original blue mark with its large white eyes is in `Resources/Brand/ignitris-mark.png`. The static identity, printed mark and Dock icon use that artwork. The opening character uses the same proportions when its eyes move.

The shared styles live in `Sources/Ignitris/Theme.swift`, `Kit.swift` and `OverviewShell.swift`. Charts and offer diagrams use the underlying workspace records. Inspect `OverviewView.swift`, `ProofChart.swift` and `Iso.swift` for their drawing code.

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
