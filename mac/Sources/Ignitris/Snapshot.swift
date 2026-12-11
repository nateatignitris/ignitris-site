#if DEBUG
import SwiftUI
import AppKit
import IgnitrisCore
import IgnitrisStore

// Development only (never in the release build): draws each screen of Ignitris into a PNG without anyone
// clicking through the app, so a change to the look can be checked screen by screen.
//
//   swift build && .build/debug/Ignitris --snapshot <folder> [--only overview,people] [--width 1360] [--height 880]
//                                                  [--program <id>] [--text 0…3]
//
// It uses its own throwaway data folder, never real data. Scenes: intro, welcome, signin, overview, programs, people,
// person, approvals, data, report, setup1…setup4, places, start, members-empty, members, yoursetup, settings, failure,
// change-offer and reimport, then a gym's win-backs as they go: winbacks-empty, winbacks-off, winbacks, winbacks-offers,
// winbacks-desk, winbacks-waiting, winbacks-results and winbacks-next, with Getting started along the way (start-list,
// start-out). `--page N` opens a setup step or a sheet at its Nth question.

@MainActor
enum ScreenShots {
    static let all = ["intro", "welcome", "signin", "overview", "programs", "people", "person", "approvals", "data", "report",
                      "setup1", "setup2", "setup3", "setup4", "places", "start", "members-empty", "members", "yoursetup", "settings", "failure", "orb",
                      "change-offer", "reimport", "overview-popups"] + winbackScenes + driftingScenes + ["own-settings"]

    /// A gym's win-backs, in the order they happen. Each scene takes the made-up gym as far as it needs and no
    /// further, so they are drawn in this order. The last one moves the clock on a month: keep them at the end.
    static let winbackScenes = ["winbacks-empty", "own-overview-off", "start-list", "winbacks-off", "winbacks", "own-overview-on",
                                "winbacks-offers", "own-overview-list", "winbacks-desk", "winbacks-waiting", "start-out",
                                "own-overview-waiting", "own-report-waiting", "winbacks-results", "own-overview-early", "own-report-early",
                                "winbacks-next", "own-overview-next", "own-overview-two", "own-report-two"]
    /// How far along its win-backs the gym is in each of those scenes. The two "start" scenes show Getting started,
    /// and the "own" ones the gym's own Overview and Report. With `--large-gym` the gym has thousands of former members
    /// and the people given an offer come back more often, so its result is proven; add `--even` and they come
    /// back no more often than the rest.
    private static let winbackStage = ["winbacks-empty": 0, "own-overview-off": 1, "start-list": 1, "winbacks-off": 1, "winbacks": 2,
                                       "own-overview-on": 2, "winbacks-offers": 3, "own-overview-list": 3, "winbacks-desk": 4,
                                       "winbacks-waiting": 5, "start-out": 5, "own-overview-waiting": 5, "own-report-waiting": 5,
                                       "winbacks-results": 6, "own-overview-early": 6, "own-report-early": 6, "winbacks-next": 7,
                                       "own-overview-next": 7, "own-overview-two": 9, "own-report-two": 9]

    /// A gym's drifting members, in the order they happen, as for win-backs. The last moves the clock on two months.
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
        // --text 0…3: Standard, Large, Larger, Largest.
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
                // The locations question with a name half typed and the list of places out under its box. --typing
                // changes what is typed, --pick 1…5 draws it with that place chosen, --count how many are there already,
                // and --typing "" draws the question with nothing typed.
                model.signedIn = true
                var s = filledSetup(owner: model.actor)
                s.locations = ["Riverside"]
                s.addPlace(title: "Riverside Strength", address: "2218 NW Mill Pond Rd, Portland, OR")
                for k in 0..<max(0, (Int(argument("--count") ?? "") ?? 2) - 2) { s.addLocation(["Old Mill", "Harbor Point", "Cedar Park", "Oak Hill", "Kingsway", "Brookside", "Lakeview", "Fairview"][k % 8]) }
                if argument("--count") == "0" { s.locations = []; s.places = nil }
                // --twins: a second gym of the same name, so both are told apart by their streets.
                if CommandLine.arguments.contains("--twins") { s.addPlace(title: "Riverside Strength", address: "410 SE Water Ave, Portland, OR") }
                // --law: one more in Washington, where a gym's discounts must be open to everyone, and the note it brings.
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
                // A newer-list sheet left open by the scene before would sit over these.
                if model.reimportTable != nil { model.cancelReimport() }
                let big = CommandLine.arguments.contains("--large-gym")
                // A member list with people who left in it.
                if at >= 1, (model.winbackPool?.former ?? 0) == 0, let url = memberFile(former: true, big: big) {
                    model.chooseMemberFile(url, forSetup: false)
                    await pause(big ? 3.0 : 1.0)
                    model.confirmReimport()
                }
                if at >= 2, model.winbackProgram == nil { model.turnOnWinbacks() }
                if at >= 3, model.book.rounds.isEmpty { model.makeWinbackList() }
                LiveWinbacksView.opensSaving = at == 4
                if at >= 5, model.book.rounds.count == 1, let r = model.book.waiting, let ws = model.workspace {
                    // One yes, one no, and the rest left for nobody to decide.
                    let waiting = r.entries.filter { r.needsYes($0) }.compactMap { ws.people[$0.id] }
                    if let p = waiting.first { model.approve(p) }
                    if waiting.count > 1 { model.decline(waiting[1]) }
                    model.recordHandOver(r, file: Winback.fileName(r, day: model.today))
                }
                if at >= 6, model.book.rounds.count == 1, let r = model.book.rounds.last, model.book.stage(r) == .sent,
                   let url = memberFile(former: true, back: 1, big: big, returning: big ? returners(model) : nil) {
                    // A month on, a newer member list: some of them are members again.
                    AppModel.clockShift = 31 * 86_400
                    model.chooseMemberFile(url, forSetup: false)
                    await pause(big ? 3.0 : 1.0)
                    model.confirmReimport()
                }
                // The next list, from the people who have since been gone long enough.
                if at >= 7, model.book.waiting == nil, model.book.rounds.count == 1 { model.makeWinbackList() }
                // That list goes to the front desk too, and a month later a third member list counts it.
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
                    // Two months on, a newer member list: some of them have cancelled.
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
                // The calendar behind Overview's dates, and the day chooser beside today's offers.
                sample(model)
                guard let ws = model.workspace else { continue }
                view = AnyView(OverviewPopups(ws: ws))
                size = CGSize(width: 900, height: 620)
            case "change-offer":
                // The Change offer sheet over the People page. --page 0…2 opens it at Offer, Reason or Check.
                sample(model)
                model.personID = nil
                model.screen = .people
                guard let ws = model.workspace, let p = ws.snapshot.people.first(where: { ws.programs[$0.program] != nil }),
                      let prog = ws.programs[p.program] else { continue }
                let at = Int(argument("--page") ?? "") ?? 0
                view = AnyView(OverSheet(sheet: AnyView(ChangeOfferSheet(ws: ws, person: p, prog: prog, startAt: at))))
                wait = 1.4
            case "reimport":
                // The newer member list sheet over Members. --page 0…1 opens it at Your file or Import.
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
                // On the bare page: the page itself would attach the real sheet, which greys the picture.
                view = AnyView(OverSheet(sheet: AnyView(ReimportSheet(ws: ws, startAt: at)), page: false))
                wait = 1.4
            case "orb":
                // Frames from every animation, as the app draws them, on dark and on white (the eyes must show
                // whatever is behind), plus the live blink and gaze.
                view = AnyView(OrbSheet())
                size = CGSize(width: 1500, height: 1560)
                wait = 2.5
            case "orb-live", "orb-baked":
                view = AnyView(OrbStill(size: 600, clip: scene == "orb-live" ? nil : .lookAround, frame: 0).frame(width: 900, height: 900).background(.black))
                size = CGSize(width: 900, height: 900)
            case "orb-frame":
                // One packed frame at the size the app shows it: --clip charges --frame 120 --size 148
                let clip = argument("--clip").flatMap(OrbClip.init(rawValue:)) ?? .charges
                let side = CGFloat(Double(argument("--size") ?? "") ?? 148)
                view = AnyView(OrbStill(size: side, clip: clip, frame: Int(argument("--frame") ?? "") ?? 0)
                    .frame(width: side * 2, height: side * 2).background(Color(white: 0.16)))
                size = CGSize(width: side * 2, height: side * 2)
            case "share":
                sample(model)
                // The picture exactly as the share button makes it.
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
                // Settings for a gym of its own, watching a folder for new member lists, with the reminder on.
                // Draw it after a win-back scene, which makes the gym.
                if let live = model.newestLive, model.record?.id != live.id { model.switchTo(live) }
                model.listFolder = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Documents/Member lists", isDirectory: true)
                model.remindWhenDue = true
                size = CGSize(width: 560, height: 1000)
                view = AnyView(SettingsView())
            default:
                FileHandle.standardError.write(Data("Unknown scene \(scene). Scenes: \(all.joined(separator: ", "))\n".utf8))
                continue
            }
            // A word to show at the foot of the screen, for checking how it looks.
            model.toast = ProcessInfo.processInfo.environment["IGNITRIS_SNAPSHOT_TOAST"]
            let out = folder.appendingPathComponent("\(scene).png")
            if await draw(view, model: model, size: size, wait: wait, to: out) { print(out.path) }
            else { FileHandle.standardError.write(Data("Couldn’t draw \(scene)\n".utf8)) }
            // With `--pdf`, the sample's report and any of a gym's own pages also save the report exactly as
            // Export PDF writes it, or say that there is nothing to export yet.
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

    /// One frame of a clip, or the live logo when `clip` is nil, with no clock.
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

    /// A sheet as the Mac shows it: over the page it belongs to, which is dimmed behind it.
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

    /// The workspace as RootView shows it once someone is in.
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
            // Nothing eases in a snapshot: every screen is drawn as it ends up.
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
        // Behind every other window, so it never covers what the person is doing.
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

    /// What the window server has composited for the window: the truest picture, glass and glows included.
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

    // MARK: Made-up answers and members for the pictures

    private static func filledSetup(owner: String) -> GymSetup {
        var s = GymSetup.blank(owner: owner)
        s.business = "Riverside Strength"
        s.locations = places
        // The same count as the made-up member list below, so the pictures never show two totals.
        s.members = 184
        s.dues = 59
        s.joiningFee = 49
        // --system marianaTek (or any other) draws the pictures for that system.
        s.system = argument("--system").flatMap(MemberSystem.init(rawValue:)) ?? .mindbody
        s.siteID = "482913"
        s.textsConsent = true
        s.easyCancel = true
        return s
    }

    /// The made-up gym's locations: two, or as many as `--locations` asks for (up to ten), for a group's pictures.
    private static let places: [String] = {
        let all = ["Riverside", "Old Mill", "Eastgate", "Harbor Point", "Cedar Park", "Oak Hill", "Kingsway", "Brookside", "Lakeview", "Fairview"]
        return Array(all.prefix(min(10, max(2, Int(argument("--locations") ?? "") ?? 2))))
    }()

    /// A location for the made-up person drawn `draw` (0, 1 or 2), the same as ever for two locations.
    private static func place(_ draw: Int, _ i: Int) -> String {
        places.count == 2 ? (draw == 0 ? "Old Mill" : "Riverside") : places[(draw * 7 + i) % places.count]
    }

    /// The day the made-up lists are written from: fixed for a run, so a later list has the same people in it.
    private static let listDay = Date()

    /// A made-up member list, the same every time. With `former`, people who left are in it too, each with a
    /// member number and the day they left; with `back`, some of them are members again.
    /// For the big made-up gym: who on a handed-over list is a member again in the next member list, by email.
    /// About one in sixteen of the people kept on today's offer, and more of the people given an offer, the more
    /// the bigger it is. With `--even` an offer makes no difference.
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

    /// A made-up member list. `back` is how many months on it was exported (1 or 2): by then some of the people
    /// who had left are members again — the ones in `returning`, or about one in nine if none are named.
    /// `drifted`: a later list in which some members who had stopped coming in have cancelled.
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
            // Of those who had stopped coming in, about one in three has since cancelled.
            let quit = drifted && status == "Active" && gap >= 21 && i % 3 == 1
            if quit { status = "Expired" }
            lines.append("\(a),\(b),\(a.lowercased()).\(b.lowercased())\(i)@example.com,(415) 555-01\(10 + next(89)),\(place(next(3), i)),\(status),\(next(4) == 0 ? "Annual" : "Monthly"),\(f.string(from: joined)),\(f.string(from: visit))"
                         + (former ? ",1000\(1000 + i),\(quit ? f.string(from: listDay.addingTimeInterval(day * 30)) : "")" : ""))
        }
        if former {
            // 96 people who left, from a week ago to a year and a half ago. A few can't be asked: no leaving date, or
            // nothing to reach them by.
            for i in 0..<(big ? 2_600 : 96) {
                let a = first[next(first.count)], b = last[next(last.count)]
                let gone = 6 + next(540)
                let left = listDay.addingTimeInterval(-day * Double(gone))
                let stayed = [35, 60, 90, 150, 240, 380, 560, 800, 1100][next(9)]
                let joined = left.addingTimeInterval(-day * Double(stayed))
                let idle = [0, 1, 3, 6, 12, 25, 45, 80][next(8)]
                let visit = left.addingTimeInterval(-day * Double(min(idle, stayed)))
                let club = place(next(3), i), plan = next(4) == 0 ? "Annual" : "Monthly"
                // Drawn in the order they always were, so the small gym's people stay who they are.
                let hasPhone = next(5) != 0
                let roll = hasPhone ? next(89) : 0
                let phone = !hasPhone ? "" : big ? "(415) 6\(10 + i / 1000)-\(String(format: "%04d", i % 1000 * 7 + roll % 7))" : "(415) 555-02\(10 + roll)"
                let email = i % 31 == 7 ? "" : "\(a.lowercased()).\(b.lowercased())\(200 + i)@example.com"
                // A month on, about one in nine of them has joined again.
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
