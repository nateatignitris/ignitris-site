# Ignitris for Mac

The Ignitris platform as a native macOS app (SwiftUI, macOS 14 or later). It isn't a wrapper around the web demo:
everything is native, including the statistics, the storage and the audit trail.

## Build and run

```bash
cd mac
./build.sh          # runs every check, then builds, signs and assembles build/Ignitris.app
open build/Ignitris.app
```

`./build.sh --debug` builds a debug copy. The build stops if any check fails, so a version with wrong numbers or
a broken ledger can never be packaged.

You need either Apple's Command Line Tools (`xcode-select --install`) or Xcode. Xcode is recommended: it adds
the debugger, Instruments and asset catalogs, and it is required for App Store builds.

## What the checks cover

`IgnitrisChecks` runs 653 checks before every build:

- **The same numbers as the web demo.** `Tools/make_reference.mjs` runs the demo's own JavaScript
  (`demo/dashboard.js`) on `demo/sample_data.json` and writes `Tests/reference.json`. The Swift engine has to
  match it to within 1e-9: estimates, ranges, fees, the policy simulator, projections, the running series and
  every program variant. If the sample data or the web maths change, run `node mac/Tools/make_reference.mjs`.
- **Wording and formats.** Money, percentages, minus signs and dates must read exactly as intended.
- **Storage.** Round trips, reopening, export and backup. Edits and deletes of the audit trail must be refused,
  and tampering must be detected.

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
updates and deletes, and the snapshot can't be changed once written. The chain is verified every time the app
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
