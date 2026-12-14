#if DEBUG
import SwiftUI
import AppKit
import IgnitrisCore
import IgnitrisStore

// Debug-only (excluded from release): renders each screen to PNG for visual review without driving the UI.
//
//   swift build && .build/debug/Ignitris --snapshot <folder> [--only overview,people] [--width 1360] [--height 880]
//                                                  [--program <id>] [--text 0…3]
//
// Uses a throwaway data folder, never real data. Scenes: intro, welcome, signin, overview, programs, people,
// person, approvals, data, report, setup1…setup4, places, start, members-empty, members, yoursetup, settings, failure,
// change-offer, reimport, then the win-back sequence: winbacks-empty, winbacks-off, winbacks, winbacks-offers,
// winbacks-desk, winbacks-waiting, winbacks-results, winbacks-next, interleaved with Getting started (start-list,
// start-out). `--page N` opens a setup step or sheet at its Nth question.

@MainActor
enum ScreenShots {
    static let all = ["intro", "welcome", "signin", "overview", "programs", "people", "person", "approvals", "data", "report",
                      "setup1", "setup2", "setup3", "setup4", "places", "start", "members-empty", "members", "yoursetup", "settings", "failure", "orb",
                      "change-offer", "reimport", "overview-popups"] + winbackScenes + driftingScenes + ["own-settings"]

    /// Win-back scenes in lifecycle order. Each advances the sample gym only as far as it needs, so order matters;
    /// the last one shifts the clock a month and must stay last.
    static let winbackScenes = ["winbacks-empty", "own-overview-off", "start-list", "winbacks-off", "winbacks", "own-overview-on",
                                "winbacks-offers", "own-overview-list", "winbacks-desk", "winbacks-waiting", "start-out",
                                "own-overview-waiting", "own-report-waiting", "winbacks-results", "own-overview-early", "own-report-early",
                                "winbacks-next", "own-overview-next", "own-overview-two", "own-report-two"]
    /// Win-back progress per scene. "start" scenes show Getting started; "own" scenes show the gym's Overview and
    /// Report. `--large-gym` uses thousands of former members with a lifted return rate so the result is proven;
    /// `--even` removes the lift.
    private static let winbackStage = ["winbacks-empty": 0, "own-overview-off": 1, "start-list": 1, "winbacks-off": 1, "winbacks": 2,
                                       "own-overview-on": 2, "winbacks-offers": 3, "own-overview-list": 3, "winbacks-desk": 4,
                                       "winbacks-waiting": 5, "start-out": 5, "own-overview-waiting": 5, "own-report-waiting": 5,
                                       "winbacks-results": 6, "own-overview-early": 6, "own-report-early": 6, "winbacks-next": 7,
                                       "own-overview-next": 7, "own-overview-two": 9, "own-report-two": 9]

    /// Drifting-member scenes in lifecycle order; the last shifts the clock two months.
    static let driftingScenes = ["drifting-off", "drifting", "drifting-offers", "drifting-desk", "drifting-waiting", "own-overview-drifting",
                                 "start-drifting", "drifting-results", "own-overview-drifted"]
    private static let driftingStage = ["drifting-off": 1, "drifting": 2, "drifting-offers": 3, "drifting-desk": 4,
                                        "drifting-waiting": 5, "own-overview-drifting": 5, "start-drifting": 5, "drifting-results": 6,
                                        "own-overview-drifted": 6]

    static func argument(_ name: String) -> String? {
        let a = CommandLine.arguments
        guard let i = a.firstIndex(of: name), i + 1 < a.count else { return nil }
        return a[i + 1]
    }

    static func run(into folder: URL) async {
        let only = argument("--only")?.split(separator: ",").map(String.init)
        let scenes = only ?? all
        let width = CGFloat(Double(argument("--width") ?? "") ?? 1360)
        let height = CGFloat(Double(argument("--height") ?? "") ?? 880)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: AppModel.dataDirectory)

        let model = AppModel()
        model.load()
        if let t = argument("--text").flatMap({ Int($0) }).flatMap({ TextSize(rawValue: $0) }) { model.textSize = t }
        if argument("--appearance") == "light" { model.appearance = .light }
        var liveReady = false

        for scene in scenes {
            var size = CGSize(width: width, height: height)
            let view: AnyView
            var wait = 0.9
            switch scene {
            case "intro":
                view = AnyView(IntroView { })
                wait = 1.5
            case "welcome":
                view = AnyView(WelcomeView())
            case "signin":
                sample(model)
                model.signedIn = false
                view = AnyView(SignInView())
            case "overview", "today", "programs", "people", "approvals", "data", "report", "person":
                sample(model)
                model.personID = nil
                model.screen = Screen(rawValue: scene == "person" ? "people" : scene) ?? .overview
                if let p = argument("--program") { model.programID = p }
                if scene == "person" { model.personID = model.workspace?.snapshot.people.first?.id }
                view = AnyView(MainHost())
                wait = 1.4
            case "setup1", "setup2", "setup3", "setup4":
                model.signedIn = true
                var s = filledSetup(owner: model.actor)
                s.step = SetupStep(rawValue: (Int(scene.dropFirst(5)) ?? 1) - 1) ?? .gym
                s.reached = .review
                model.setup = s
                if scene != "setup1", model.setupTable == nil, let url = memberFile() {
                    model.chooseMemberFile(url)
                    await pause(0.8)
                    model.setup?.step = s.step
                }
                view = AnyView(SetupView())
                wait = 1.2
            case "places":
                // Locations step with a partial query and the dropdown open. --typing sets the query ("" for empty),
                // --pick 1…5 selects a place, --count sets how many locations already exist.
                model.signedIn = true
                var s = filledSetup(owner: model.actor)
                s.locations = ["Riverside"]
                s.addPlace(title: "Riverside Strength", address: "2218 NW Mill Pond Rd, Portland, OR")
                for k in 0..<max(0, (Int(argument("--count") ?? "") ?? 2) - 2) { s.addLocation(["Old Mill", "Harbor Point", "Cedar Park", "Oak Hill", "Kingsway", "Brookside", "Lakeview", "Fairview"][k % 8]) }
                if argument("--count") == "0" { s.locations = []; s.places = nil }
                // --twins: a second gym with the same name, disambiguated by street.
                if CommandLine.arguments.contains("--twins") { s.addPlace(title: "Riverside Strength", address: "410 SE Water Ave, Portland, OR") }
                // --law: adds a Washington location, where gym discounts must be offered to everyone, and its notice.
                if CommandLine.arguments.contains("--law") { s.addPlace(title: "Riverside Strength", address: "955 Harbor Way, Vancouver, WA") }
                s.step = .gym
                s.reached = .review
                model.setup = s
                SetupScene.page = 1
                SetupScene.typing = argument("--typing") ?? "River"
                SetupScene.pick = Int(argument("--pick") ?? "")
                view = AnyView(SetupView())
                wait = 1.2
            case "start", "members-empty", "members", "yoursetup":
                if !liveReady {
                    model.discardSetup()
                    model.signedIn = true
                    var s = filledSetup(owner: model.actor)
                    s.reached = .review
                    s.step = .review
                    model.setup = s
                    model.finishSetup()
                    liveReady = true
                }
                if let live = model.newestLive, model.record?.id != live.id { model.switchTo(live) }
                if scene == "members", model.members == nil, let url = memberFile() {
                    model.chooseMemberFile(url, forSetup: false)
                    await pause(1.0)
                    model.confirmReimport()
                    model.toast = nil
                }
                model.liveScreen = scene == "start" ? .start : scene == "yoursetup" ? .setup : .members
                view = AnyView(MainHost())
                wait = 1.2
            case _ where winbackScenes.contains(scene):
                if !liveReady {
                    model.discardSetup()
                    model.signedIn = true
                    var s = filledSetup(owner: model.actor)
                    s.reached = .review
                    s.step = .review
                    model.setup = s
                    model.finishSetup()
                    liveReady = true
                }
                if let live = model.newestLive, model.record?.id != live.id { model.switchTo(live) }
                let at = winbackStage[scene] ?? 0
                // A reimport sheet left open by the previous scene would cover these.
                if model.reimportTable != nil { model.cancelReimport() }
                let big = CommandLine.arguments.contains("--large-gym")
                // Member list that includes former members.
                if at >= 1, (model.winbackPool?.former ?? 0) == 0, let url = memberFile(former: true, big: big) {
                    model.chooseMemberFile(url, forSetup: false)
                    await pause(big ? 3.0 : 1.0)
                    model.confirmReimport()
                }
                if at >= 2, model.winbackProgram == nil { model.turnOnWinbacks() }
                if at >= 3, model.book.rounds.isEmpty { model.makeWinbackList() }
                LiveWinbacksView.opensSaving = at == 4
                if at >= 5, model.book.rounds.count == 1, let r = model.book.waiting, let ws = model.workspace {
                    // One approval, one rejection, the rest left pending.
                    let waiting = r.entries.filter { r.needsYes($0) }.compactMap { ws.people[$0.id] }
                    if let p = waiting.first { model.approve(p) }
                    if waiting.count > 1 { model.decline(waiting[1]) }
                    model.recordHandOver(r, file: Winback.fileName(r, day: model.today))
                }
                if at >= 6, model.book.rounds.count == 1, let r = model.book.rounds.last, model.book.stage(r) == .sent,
                   let url = memberFile(former: true, back: 1, big: big, returning: big ? returners(model) : nil) {
                    // One month later, a newer list in which some have rejoined.
                    AppModel.clockShift = 31 * 86_400
                    model.chooseMemberFile(url, forSetup: false)
                    await pause(big ? 3.0 : 1.0)
                    model.confirmReimport()
                }
                // Next list from people who have since passed the lapse threshold.
                if at >= 7, model.book.waiting == nil, model.book.rounds.count == 1 { model.makeWinbackList() }
                // That list also goes to the front desk; a third member list a month later scores it.
                if at >= 8, model.book.rounds.count == 2, let r = model.book.waiting {
                    model.recordHandOver(r, file: Winback.fileName(r, day: model.today))
                }
                if at >= 9, model.book.rounds.count == 2, let r = model.book.rounds.last, model.book.stage(r) == .sent,
                   let url = memberFile(former: true, back: 2, big: big, returning: big ? returners(model) : nil) {
                    AppModel.clockShift = 62 * 86_400
                    model.chooseMemberFile(url, forSetup: false)
                    await pause(big ? 3.0 : 1.0)
                    model.confirmReimport()
                }
                model.toast = nil
                model.liveScreen = scene.hasPrefix("start") ? .start : scene.hasPrefix("own-overview") ? .overview
                    : scene.hasPrefix("own-report") ? .report : .winbacks
                view = AnyView(MainHost())
                wait = 1.2
            case _ where driftingScenes.contains(scene):
                if !liveReady {
                    model.discardSetup()
                    model.signedIn = true
                    var s = filledSetup(owner: model.actor)
                    s.reached = .review
                    s.step = .review
                    model.setup = s
                    model.finishSetup()
                    liveReady = true
                }
                if let live = model.newestLive, model.record?.id != live.id { model.switchTo(live) }
                let at = driftingStage[scene] ?? 0
                if model.reimportTable != nil { model.cancelReimport() }
                if at >= 1, model.members == nil, let url = memberFile(former: true) {
                    model.chooseMemberFile(url, forSetup: false)
                    await pause(1.0)
                    model.confirmReimport()
                }
                if at >= 2, model.program(.drifting) == nil { model.turnOn(.drifting) }
                if at >= 3, model.book(.drifting).rounds.isEmpty { model.makeList(.drifting) }
                LiveWinbacksView.opensSaving = at == 4
                if at >= 5, model.book(.drifting).sent.isEmpty, let r = model.book(.drifting).waiting {
                    model.recordHandOver(r, file: Winback.fileName(r, day: model.today))
                }
                if at >= 6, let r = model.book(.drifting).rounds.last, model.book(.drifting).stage(r) == .sent,
                   let url = memberFile(former: true, back: 1, drifted: true) {
                    // Two months later, a newer list in which some have cancelled.
                    AppModel.clockShift += 62 * 86_400
                    model.chooseMemberFile(url, forSetup: false)
                    await pause(1.0)
                    model.confirmReimport()
                }
                model.toast = nil
                model.liveScreen = scene.hasPrefix("own-overview") ? .overview : scene.hasPrefix("start") ? .start : .drifting
                view = AnyView(MainHost())
                wait = 1.2
            case "overview-popups":
                // Overview's date popover and the day picker beside today's offers.
                sample(model)
                guard let ws = model.workspace else { continue }
                view = AnyView(OverviewPopups(ws: ws))
                size = CGSize(width: 900, height: 620)
            case "change-offer":
                // Change offer sheet over People. --page 0…2 opens at Offer, Reason or Check.
                sample(model)
                model.personID = nil
                model.screen = .people
                guard let ws = model.workspace, let p = ws.snapshot.people.first(where: { ws.programs[$0.program] != nil }),
                      let prog = ws.programs[p.program] else { continue }
                let at = Int(argument("--page") ?? "") ?? 0
                view = AnyView(OverSheet(sheet: AnyView(ChangeOfferSheet(ws: ws, person: p, prog: prog, startAt: at))))
                wait = 1.4
            case "reimport":
                // Reimport sheet over Members. --page 0…1 opens at Your file or Import.
                if !liveReady {
                    model.discardSetup()
                    model.signedIn = true
                    var s = filledSetup(owner: model.actor)
                    s.reached = .review
                    s.step = .review
                    model.setup = s
                    model.finishSetup()
                    liveReady = true
                }
                if let live = model.newestLive, model.record?.id != live.id { model.switchTo(live) }
                if model.reimportTable == nil, let url = memberFile() {
                    model.chooseMemberFile(url, forSetup: false)
                    await pause(1.0)
                }
                model.liveScreen = .members
                guard let ws = model.workspace else { continue }
                let at = Int(argument("--page") ?? "") ?? 0
                // Attaching the real sheet would grey the capture, so render it inline over the page.
                view = AnyView(OverSheet(sheet: AnyView(ReimportSheet(ws: ws, startAt: at)), page: false))
                wait = 1.4
            case "orb":
                // Every animation's frames on dark and on white (the eyes must read on either), plus live blink and gaze.
                view = AnyView(OrbSheet())
                size = CGSize(width: 1500, height: 1560)
                wait = 2.5
            case "orb-live", "orb-baked":
                view = AnyView(OrbStill(size: 600, clip: scene == "orb-live" ? nil : .lookAround, frame: 0).frame(width: 900, height: 900).background(.black))
                size = CGSize(width: 900, height: 900)
            case "orb-frame":
                // One packed frame at display size: --clip charges --frame 120 --size 148
                let clip = argument("--clip").flatMap(OrbClip.init(rawValue:)) ?? .charges
                let side = CGFloat(Double(argument("--size") ?? "") ?? 148)
                view = AnyView(OrbStill(size: side, clip: clip, frame: Int(argument("--frame") ?? "") ?? 0)
                    .frame(width: side * 2, height: side * 2).background(Color(white: 0.16)))
                size = CGSize(width: side * 2, height: side * 2)
            case "share":
                sample(model)
                // Exactly what the share button renders.
                if let ws = model.workspace, let f = ShareFigures.impact(ws), let img = ShareRender.image(f), let png = ShareRender.png(img) {
                    try? png.write(to: folder.appendingPathComponent("share.png"))
                    print(folder.appendingPathComponent("share.png").path)
                }
                continue
            case "failure":
                view = AnyView(FailureView(message: "The file “Ignitris.sqlite” couldn’t be opened: the disk image is malformed (11)."))
            case "settings":
                sample(model)
                size = CGSize(width: 560, height: 860)
                view = AnyView(SettingsView())
            case "own-settings":
                // Settings for an imported gym with folder watching and the reminder on. Run after a win-back scene, which
                // creates the gym.
                if let live = model.newestLive, model.record?.id != live.id { model.switchTo(live) }
                model.listFolder = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Documents/Member lists", isDirectory: true)
                model.remindWhenDue = true
                size = CGSize(width: 560, height: 1000)
                view = AnyView(SettingsView())
            default:
                FileHandle.standardError.write(Data("Unknown scene \(scene). Scenes: \(all.joined(separator: ", "))\n".utf8))
                continue
            }
            // Toast text to preview.
            model.toast = ProcessInfo.processInfo.environment["IGNITRIS_SNAPSHOT_TOAST"]
            let out = folder.appendingPathComponent("\(scene).png")
            if await draw(view, model: model, size: size, wait: wait, to: out) { print(out.path) }
            else { FileHandle.standardError.write(Data("Couldn’t draw \(scene)\n".utf8)) }
            // `--pdf` also writes the report as Export PDF does (or the nothing-to-export message) for report and own-* scenes.
            if scene == "report" || scene.hasPrefix("own-"), CommandLine.arguments.contains("--pdf") {
                let file = folder.appendingPathComponent("\(scene).pdf")
                if let pdf = Exporter.reportPDF(model) { try? pdf.write(to: file); print(file.path) }
                else { print("\(scene): no report to export yet") }
            }
            if scene.hasPrefix("setup") || scene == "places" {
                model.closeSetup()
                SetupScene.page = nil
                SetupScene.typing = nil
                SetupScene.pick = nil
            }
        }
    }

    /// One clip frame, or the live orb with no clock when `clip` is nil.
    struct OrbStill: View {
        var size: CGFloat
        var clip: OrbClip?
        var frame: Int
        var gaze: CGSize = .zero
        var blink: Double? = nil
        var body: some View {
            Canvas { ctx, canvas in
                var c = ctx
                c.translateBy(x: canvas.width / 2, y: canvas.height / 2)
                c.scaleBy(x: size / 100, y: size / 100)
                c.translateBy(x: -80, y: -80)
                if let clip, OrbLibrary.frames(clip).indices.contains(frame) {
                    Orb.draw(OrbLibrary.frames(clip)[frame], in: c)
                } else {
                    Orb.drawLive(gx: gaze.width, gy: gaze.height, blink: blink, in: c)
                }
            }
            .frame(width: size * 1.8, height: size * 1.8)
            .frame(width: size, height: size)
        }
    }

    /// Sheet over its dimmed parent page, as macOS presents it.
    struct OverSheet: View {
        let sheet: AnyView
        var page = true
        var body: some View {
            ZStack(alignment: .top) {
                if page { MainHost().allowsHitTesting(false) } else { Theme.page }
                Color.black.opacity(0.32)
                sheet
                    .shadow(color: .black.opacity(0.4), radius: 30, y: 16)
                    .padding(.top, 60)
            }
        }
    }

    struct OrbSheet: View {
        var body: some View {
            VStack(alignment: .leading, spacing: 18) {
                ForEach(OrbClip.allCases, id: \.self) { clip in
                    let n = OrbLibrary.frames(clip).count
                    HStack(spacing: 0) {
                        Text("\(clip.rawValue) \(n)").font(.system(size: 12, design: .monospaced)).foregroundStyle(.white).frame(width: 130, alignment: .leading)
                        ForEach(0..<9, id: \.self) { k in
                            OrbStill(size: 72, clip: clip, frame: n == 0 ? 0 : min(n - 1, k * n / 9 + n / 18))
                                .frame(width: 136, height: 150)
                                .background(k % 3 == 2 ? Color.white : Color(white: 0.12))
                        }
                    }
                }
                HStack(spacing: 0) {
                    Text("live").font(.system(size: 12, design: .monospaced)).foregroundStyle(.white).frame(width: 130, alignment: .leading)
                    ForEach(0..<9, id: \.self) { k in
                        let g: [CGSize] = [.zero, CGSize(width: -1, height: 0), CGSize(width: 1, height: 0), CGSize(width: 0, height: -1), CGSize(width: 0.5, height: 0.5)]
                        OrbStill(size: 72, clip: nil, frame: 0, gaze: k < 5 ? g[k] : .zero, blink: k < 5 ? nil : [0.06, 0.11, 0.16, 0.22][k - 5])
                            .frame(width: 136, height: 150)
                            .background(k % 3 == 2 ? Color.white : Color(white: 0.12))
                    }
                }
            }
            .padding(30)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color(white: 0.06))
        }
    }

    private static func sample(_ model: AppModel) {
        if model.setup != nil { model.closeSetup() }
        if model.store == nil { model.load() }
        if !(model.record?.isSample ?? false) || model.workspace == nil { model.openSample() }
        model.signedIn = true
    }

    private static func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }

    /// Workspace host as RootView shows it after sign-in.
    private struct MainHost: View {
        @Environment(AppModel.self) private var model
        var body: some View {
            if let ws = model.workspace {
                if model.showsResults { MainView(ws: ws) } else { LiveMainView(ws: ws) }
            }
        }
    }

    private static func draw(_ view: AnyView, model: AppModel, size: CGSize, wait: Double, to url: URL) async -> Bool {
        let root = view
            .environment(model)
            .environment(\.textScale, model.textSize.scale)
            .frame(width: size.width, height: size.height)
            .tint(Theme.signal)
            .buttonStyle(.secondaryAction)
            .preferredColorScheme(model.appearance == .light ? .light : .dark)
            .background(Theme.page)
            // Snapshots render final state; no animation.
            .transaction { $0.animation = nil }
        let host = NSHostingView(rootView: root)
        host.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: model.appearance == .light ? .aqua : .darkAqua)
        window.isReleasedWhenClosed = false
        window.ignoresMouseEvents = true
        window.contentView = host
        if let screen = NSScreen.main {
            window.setFrameOrigin(CGPoint(x: screen.frame.minX + 40, y: screen.frame.maxY - size.height - 60))
        }
        // Keep the offscreen window behind everything so it never covers the user's work.
        window.orderBack(nil)
        await pause(wait)
        host.layoutSubtreeIfNeeded()
        host.displayIfNeeded()
        CATransaction.flush()
        await pause(0.15)
        let png = argument("--capture") == "view" ? fromView(host) : (fromWindowServer(window) ?? fromView(host))
        window.orderOut(nil)
        window.contentView = nil
        guard let png else { return false }
        do { try png.write(to: url); return true } catch { return false }
    }

    /// Window-server composite of the window; the only capture that includes materials and glows.
    private static func fromWindowServer(_ window: NSWindow) -> Data? {
        typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return nil }
        let capture = unsafeBitCast(symbol, to: Capture.self)
        // .optionIncludingWindow; .boundsIgnoreFraming + .bestResolution
        guard let image = capture(.null, 1 << 3, UInt32(window.windowNumber), 1 | (1 << 3))?.takeRetainedValue(),
              image.width > 8, !isBlank(image) else { return nil }
        return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    }

    private static func fromView(_ view: NSView) -> Data? {
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: rep)
        return rep.representation(using: .png, properties: [:])
    }

    private static func isBlank(_ image: CGImage) -> Bool {
        let w = 32, h = 32
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return true }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        var lo: UInt8 = 255, hi: UInt8 = 0
        for i in stride(from: 0, to: px.count, by: 4) { lo = min(lo, px[i + 2]); hi = max(hi, px[i + 2]) }
        return hi &- lo < 4
    }

    // MARK: Sample data for snapshots

    private static func filledSetup(owner: String) -> GymSetup {
        var s = GymSetup.blank(owner: owner)
        s.business = "Riverside Strength"
        s.locations = places
        // Must match the sample member list below so captures never show two totals.
        s.members = 184
        s.dues = 59
        s.joiningFee = 49
        // --system marianaTek (or any other) renders for that member system.
        s.system = argument("--system").flatMap(MemberSystem.init(rawValue:)) ?? .mindbody
        s.siteID = "482913"
        s.textsConsent = true
        s.easyCancel = true
        return s
    }

    /// Sample locations: two, or `--locations` (max ten) for group captures.
    private static let places: [String] = {
        let all = ["Riverside", "Old Mill", "Eastgate", "Harbor Point", "Cedar Park", "Oak Hill", "Kingsway", "Brookside", "Lakeview", "Fairview"]
        return Array(all.prefix(min(10, max(2, Int(argument("--locations") ?? "") ?? 2))))
    }()

    /// Location for sample person draw `draw` (0, 1 or 2); stable for the two-location default.
    private static func place(_ draw: Int, _ i: Int) -> String {
        places.count == 2 ? (draw == 0 ? "Old Mill" : "Riverside") : places[(draw * 7 + i) % places.count]
    }

    /// Fixed for the run so later lists contain the same people.
    private static let listDay = Date()

    /// Large sample gym: emails on a handed-over list who reappear as members in the next list. About 1 in 16 of the
    /// holdout, more for those offered, scaling with size. `--even` removes the offer effect.
    private static func returners(_ model: AppModel) -> Set<String> {
        let even = CommandLine.arguments.contains("--even")
        var out = Set<String>()
        for r in model.book.rounds where model.book.sent[r.round] != nil {
            for (k, e) in r.entries.enumerated() where !e.email.isEmpty {
                let chance = even || e.control ? 6 : 8 + 5 * model.book.given(e, in: r)
                if (k &* 7919 &+ r.round &* 104_729) % 100 < chance { out.insert(e.email) }
            }
        }
        return out
    }

    /// Deterministic sample member list. `former` includes ex-members with member number and leave date. `back` is
    /// months since export (1 or 2), by which point `returning` (or ~1 in 9) have rejoined. `drifted`: some lapsed
    /// actives have cancelled.
    private static func memberFile(former: Bool = false, back: Int = 0, big: Bool = false, returning: Set<String>? = nil, drifted: Bool = false) -> URL? {
        let first = ["Ava", "Noah", "Mia", "Liam", "Zoe", "Ethan", "Ivy", "Owen", "Nora", "Caleb", "Ruth", "Hugo", "Tess", "Amir", "Lena", "Jude",
                     "Maya", "Reid", "Elsa", "Dean", "Rosa", "Cole", "Faye", "Omar"]
        let last = ["Park", "Murphy", "Silva", "Novak", "Tanaka", "Doyle", "Brennan", "Farah", "Andersen", "Kowalski", "Reyes", "Hale", "Okafor", "Lindgren"]
        var seed: UInt64 = 0x1F7B_FF00_C0FF_EE11
        func next(_ n: Int) -> Int {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Int((seed >> 33) % UInt64(n))
        }
        let day = 86_400.0
        let f = DateFormatter()
        f.dateFormat = "MM/dd/yyyy"
        var lines = ["First Name,Last Name,Email,Mobile Phone,Home Location,Status,Membership,Member Since,Last Visit" + (former ? ",Client ID,End Date" : "")]
        for i in 0..<(big ? 2_400 : 184) {
            let a = first[next(first.count)], b = last[next(last.count)]
            let joined = listDay.addingTimeInterval(-day * Double(40 + next(900)))
            let gap = [1, 2, 3, 5, 8, 13, 21, 34, 55, 90][next(10)]
            let visit = listDay.addingTimeInterval(-day * Double(gap))
            var status = next(12) == 0 ? "Suspended" : "Active"
            // About a third of lapsed members (21+ days since last visit) have cancelled.
            let quit = drifted && status == "Active" && gap >= 21 && i % 3 == 1
            if quit { status = "Expired" }
            lines.append("\(a),\(b),\(a.lowercased()).\(b.lowercased())\(i)@example.com,(415) 555-01\(10 + next(89)),\(place(next(3), i)),\(status),\(next(4) == 0 ? "Annual" : "Monthly"),\(f.string(from: joined)),\(f.string(from: visit))"
                         + (former ? ",1000\(1000 + i),\(quit ? f.string(from: listDay.addingTimeInterval(day * 30)) : "")" : ""))
        }
        if former {
            // 96 former members, left 1 week to 18 months ago. A few are unreachable: no leave date or no contact.
            for i in 0..<(big ? 2_600 : 96) {
                let a = first[next(first.count)], b = last[next(last.count)]
                let gone = 6 + next(540)
                let left = listDay.addingTimeInterval(-day * Double(gone))
                let stayed = [35, 60, 90, 150, 240, 380, 560, 800, 1100][next(9)]
                let joined = left.addingTimeInterval(-day * Double(stayed))
                let idle = [0, 1, 3, 6, 12, 25, 45, 80][next(8)]
                let visit = left.addingTimeInterval(-day * Double(min(idle, stayed)))
                let club = place(next(3), i), plan = next(4) == 0 ? "Annual" : "Monthly"
                // Draw order is fixed so the small gym's people stay stable across runs.
                let hasPhone = next(5) != 0
                let roll = hasPhone ? next(89) : 0
                let phone = !hasPhone ? "" : big ? "(415) 6\(10 + i / 1000)-\(String(format: "%04d", i % 1000 * 7 + roll % 7))" : "(415) 555-02\(10 + roll)"
                let email = i % 31 == 7 ? "" : "\(a.lowercased()).\(b.lowercased())\(200 + i)@example.com"
                // A month later, ~1 in 9 have rejoined.
                let again = back > 0 && (returning.map { $0.contains(email) } ?? (i % 9 == 4 && gone >= 30 && gone <= 365))
                lines.append("\(a),\(b),\(email),\(i % 31 == 7 ? "" : phone),\(club),\(again ? "Active" : "Expired"),\(plan),\(f.string(from: joined)),\(f.string(from: again ? listDay.addingTimeInterval(day * 20) : visit)),2000\(1000 + i),\(again || i % 29 == 11 ? "" : f.string(from: left))")
            }
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(
            back == 2 ? "Riverside members February.csv" : back == 1 ? "Riverside members January.csv" : "Riverside members.csv")
        do { try lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8); return url } catch { return nil }
    }
}
#endif
