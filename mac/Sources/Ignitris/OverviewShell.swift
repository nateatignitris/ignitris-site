import SwiftUI
import AppKit
import UniformTypeIdentifiers
import IgnitrisCore
import IgnitrisStore

// The frame of every workspace, in the plain look: a white page, a named menu down the left, search and the person
// across the top, and the screen under it. No card boxes, no gradients: hairlines and space keep things apart, so
// the numbers are what is seen. One blue: the logo's, for the one button that matters, for links and for where you are.

/// The colours of the plain look.
enum Ov {
    /// The page. The menu and the top area are the same paper.
    static let page = Color(dark: 0x101114, light: 0xFFFFFF)
    static let ground = [page, page, page]
    static let rail = page
    static let bar = page
    /// A hairline between parts of a page.
    static let hair = Color(dark: 0x23262C, light: 0xE8EBEF)
    static let rule = hair
    /// The edge of a control, and the foot of a chart: one step stronger than a hairline.
    static let strong = Color(dark: 0x343840, light: 0xD5DAE2)
    /// Titles and figures.
    static let text = Color(dark: 0xF2F3F5, light: 0x1A1F2C)
    /// Sentences.
    static let text2 = Color(dark: 0xD3D7DE, light: 0x353C4E)
    /// Second-level words: what a figure is, when it was counted.
    static let text3 = Color(dark: 0x9AA1AD, light: 0x677084)
    /// Marks on a scale. Still readable: nothing a person needs is fainter than this.
    static let faint = Color(dark: 0x8B929E, light: 0x6F7889)
    static let soft = text2
    /// The fill of a search box, and of a row under the pointer.
    static let field = Color(dark: 0x1A1C21, light: 0xF4F5F7)
    static let control = Color(dark: 0x15171B, light: 0xFFFFFF)
    static let controlHover = Color(dark: 0x1C1F25, light: 0xF6F7F9)
    static let controlEdge = strong
    static let controlEdgeHover = Color(dark: 0x4A505B, light: 0xB9C0CC)
    /// The line of a chart, and a bar filled to a share.
    static let accent = Color(dark: 0x3D94FF, light: 0x0A72F5)
    /// The logo's blue, for the one button that matters. White words sit on it in both looks.
    static let blue = Color(fixed: 0x0A72F5)
    static let blueHover = Color(fixed: 0x0864D9)
    /// A link, and the page you are on.
    static let link = Color(dark: 0x6FB0FF, light: 0x0B62D6)
    static let panelEdge = [hair, hair, hair]
    static let tile = field
    static let tileEdge = hair
    /// What was a card: the page itself.
    static let card = page

    static func stage(_ s: Stage) -> Color {
        switch s {
        case .draft: Color(dark: 0x9AA1AD, light: 0x677084)
        case .pilot: Color(dark: 0x3D94FF, light: 0x0A72F5)
        case .proven: Color(dark: 0x46C087, light: 0x2FA66A)
        case .always: Color(dark: 0xA590F2, light: 0x8B6FD6)
        }
    }

    /// The four places an offer can stand today, in the order they are listed: waiting, scheduled, sent, call list.
    static let waiting = Color(dark: 0xF2B13C, light: 0xF0A020)
    static let scheduled = accent
    static let sent = Color(dark: 0x46C087, light: 0x2FA66A)
    static let calls = Color(dark: 0xA590F2, light: 0x8B6FD6)
    static let kept = Color(dark: 0x5E6470, light: 0xB4BBC7)
}

/// The tone of a small badge: good news, a plain fact, or nothing to say yet.
enum BadgeTone {
    case good, info, quiet

    var fill: Color {
        switch self {
        case .good: Color(dark: 0x16321A, light: 0xDCF5CF)
        case .info: Color(dark: 0x132B4B, light: 0xDBE9FF)
        case .quiet: Color(dark: 0x22252B, light: 0xEEF0F3)
        }
    }
    var ink: Color {
        switch self {
        case .good: Color(dark: 0x8FDC7C, light: 0x1D6A0A)
        case .info: Color(dark: 0x8DBDFF, light: 0x0A54B6)
        case .quiet: Color(dark: 0xAAB1BD, light: 0x555E6E)
        }
    }

    static func stage(_ s: Stage) -> BadgeTone {
        switch s {
        case .draft: .quiet
        case .pilot: .info
        case .proven, .always: .good
        }
    }
}

/// A word or a count in a small tinted box: "Proven", "+$299 this week", "27".
struct PlainBadge: View {
    let text: String
    var tone: BadgeTone = .quiet
    init(_ text: String, tone: BadgeTone = .quiet) { self.text = text; self.tone = tone }
    var body: some View {
        Text(text).ov(12, .medium).foregroundStyle(tone.ink).lineLimit(1)
            .padding(.horizontal, 6).padding(.vertical, 1.5)
            .background(tone.fill, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            .fixedSize()
    }
}

/// A hairline across the page.
struct PlainRule: View {
    var color: Color = Ov.hair
    var body: some View { Rectangle().fill(color).frame(height: 1) }
}

/// Words that lead somewhere, in the link blue. Underlined under the pointer.
struct PlainLink: View {
    let title: String
    let action: () -> Void
    @State private var hover = false
    init(_ title: String, action: @escaping () -> Void) { self.title = title; self.action = action }
    var body: some View {
        Button(action: action) {
            Text(title).ov(14, .medium).foregroundStyle(Ov.link).underline(hover, color: Ov.link.opacity(0.6))
                .lineLimit(1).fixedSize()
                // A few points of air all round, so the words are easy to hit without moving anything.
                .padding(.vertical, 5).contentShape(Rectangle()).padding(.vertical, -5)
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

private struct OvFont: ViewModifier {
    @Environment(\.textScale) private var scale
    let size: CGFloat
    let weight: Font.Weight
    let tracking: CGFloat
    let mono: Bool
    func body(content: Content) -> some View {
        content
            .font(.ig(size * scale, weight, mono: mono))
            .tracking(tracking * scale)
            .monospacedDigit()
    }
}

extension View {
    /// Type in the plain look: one family, normal spacing. Titles are small and semibold, figures regular.
    /// Grows with View › Bigger Text.
    func ov(_ size: CGFloat, _ weight: Font.Weight = .regular, tracking: CGFloat = 0, mono: Bool = false) -> some View {
        modifier(OvFont(size: size, weight: weight, tracking: tracking, mono: mono))
    }

    /// A small control: the page's own colour with a plain edge. A shade darker under the pointer.
    func ovControl(hover: Bool, radius: CGFloat = 7) -> some View {
        background(hover ? Ov.controlHover : Ov.control, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(hover ? Ov.controlEdgeHover : Ov.controlEdge))
    }

    /// A box inside a popover: a faint fill, no edge.
    func ovBox(radius: CGFloat = 9) -> some View {
        background(Ov.field, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

/// The frame for the sample gym and for results: the menu of screens and the top area.
struct OverviewShell<Detail: View>: View {
    @Environment(AppModel.self) private var model
    let ws: Workspace
    @ViewBuilder var detail: Detail

    var body: some View {
        AppFrame(workspace: ws.meta.workspace,
                 items: Screen.allCases.map {
                     NavItem(id: $0.rawValue, title: $0.title, icon: $0.icon,
                             count: $0 == .approvals ? ws.pendingApprovals : 0, shortcut: "⌘\($0.key.character)")
                 },
                 selected: model.screen.rawValue,
                 select: { if let s = Screen(rawValue: $0) { model.go(s) } }) {
            EmptyView()
        } detail: {
            detail
        }
    }
}

/// The one frame every workspace screen sits in, for the sample gym, results and a gym that has just set up: the
/// menu of screens down the left with the gym at its head, and across the top search and the person.
/// `status` is a short reading in the top area, such as how far along a new gym is.
struct AppFrame<Status: View, Detail: View>: View {
    @Environment(AppModel.self) private var model
    let workspace: String
    let items: [NavItem]
    let selected: String
    let select: (String) -> Void
    @ViewBuilder var status: Status
    @ViewBuilder var detail: Detail

    var body: some View {
        HStack(spacing: 0) {
            SideMenu(workspace: workspace, items: items, selected: selected, select: select)
                .zIndex(2)
            VStack(spacing: 0) {
                TopBar { status }
                detail
                    // minWidth/minHeight 0: a screen's wrapped text must never set the window's minimum size. If it
                    // does, the minimum changes with the width, the window re-lays out, and macOS 26 draws it blank.
                    .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                    .overlay(alignment: .bottom) { ToastView(text: model.toast, undo: model.toastUndo == nil ? nil : { model.undoFromToast() }) }
            }
        }
        .overlay {
            if model.searching && model.showsResults { SpotlightOverlay() }
        }
        .background { Ov.page.ignoresSafeArea() }
    }
}

// MARK: The menu

/// The screens by name, down the left: the gym at the head, Settings at the foot. The page you are on is the one
/// in blue. Nothing is an icon alone.
private struct SideMenu: View {
    @Environment(\.textScale) private var scale
    let workspace: String
    let items: [NavItem]
    let selected: String
    let select: (String) -> Void

    var body: some View {
        let s = min(scale, 1.4)
        VStack(alignment: .leading, spacing: 0) {
            // The window's close, minimise and zoom buttons sit in this strip.
            Color.clear.frame(height: 42)
            HStack(spacing: 10) {
                // The mark alone: no wordmark beside it.
                TopBarMark(size: 22)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Ignitris")
                GymMenu(workspace: workspace)
            }
            .padding(.leading, 10)
            .frame(height: 36 * min(s, 1.2))
            VStack(spacing: 2) {
                ForEach(items) { item in
                    Button { select(item.id) } label: {
                        MenuRow(symbol: item.icon, title: item.title, on: item.id == selected, count: item.count)
                    }
                    .buttonStyle(.plain)
                    .help(item.shortcut.map { "\(item.title)  \($0)" } ?? item.title)
                    .accessibilityLabel(item.count > 0 ? "\(item.title), \(item.count) waiting" : item.title)
                    .accessibilityAddTraits(item.id == selected ? .isSelected : [])
                }
            }
            .padding(.top, 14)
            Spacer(minLength: 12)
            SettingsLink { MenuRow(symbol: "slider.horizontal.3", title: "Settings", on: false) }
                .buttonStyle(.plain)
                .help("Settings  ⌘,")
                .accessibilityLabel("Settings")
                .padding(.bottom, 14)
        }
        .padding(.horizontal, 12)
        // Grows with the text, so no page's name is cut short at the largest size.
        .frame(width: 232 + (s - 1) * 110)
        .frame(maxHeight: .infinity)
        .background(Ov.page.ignoresSafeArea())
        .overlay(alignment: .trailing) { Rectangle().fill(Ov.hair).frame(width: 1).ignoresSafeArea() }
    }
}

/// One page in the menu: our icon and the page's name beside it.
private struct MenuRow: View {
    @Environment(\.textScale) private var scale
    let symbol: String
    let title: String
    let on: Bool
    var count = 0
    @State private var hover = false

    var body: some View {
        let s = min(scale, 1.4)
        HStack(spacing: 10) {
            IgIcon(name: IgIcon.replacing[symbol] ?? "overview", size: 20 * s, on: on)
                .foregroundStyle(on ? Ov.link : hover ? Ov.text2 : Ov.text3)
            Text(title).ov(14, on ? .medium : .regular).lineLimit(1)
                .foregroundStyle(on ? Ov.link : hover ? Ov.text : Ov.text2)
            Spacer(minLength: 6)
            // Waiting for a yes: counted, in a plain grey box.
            if count > 0 { PlainBadge("\(count)") }
        }
        .padding(.leading, 10).padding(.trailing, 8)
        .frame(height: 34 * s)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(hover && !on ? Ov.field : .clear))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
    }
}

// MARK: The top area

private struct TopBar<Status: View>: View {
    @Environment(AppModel.self) private var model
    @ViewBuilder var status: Status

    var body: some View {
        HStack(spacing: 16) {
            // Search starts on the page's own left edge.
            if model.showsResults { SpotPill() }
            Spacer(minLength: 12)
            status
            AccountMenu()
        }
        .padding(.horizontal, PageSize.side)
        .frame(height: 64)
    }
}

/// The open gym, at the head of the menu. Click it to switch gym or set one up.
private struct GymMenu: View {
    @Environment(AppModel.self) private var model
    let workspace: String
    @State private var hover = false

    private var choices: [WorkspaceRecord] {
        let all = model.allWorkspaces
        return all.filter { !$0.isSample } + (all.last(where: \.isSample).map { [$0] } ?? [])
    }

    var body: some View {
        Menu {
            ForEach(choices) { r in
                Button { model.switchTo(r) } label: {
                    if r.id == model.record?.id { Label(r.isSample ? "Sample gym" : r.name, systemImage: "checkmark") }
                    else { Text(r.isSample ? "Sample gym" : r.name) }
                }
            }
            Divider()
            Button(model.draftExists ? "Continue Setting Up Your Gym…" : "Set Up a Gym…") { model.startSetup() }
        } label: {
            HStack(spacing: 6) {
                Text(workspace).ov(15, .semibold).foregroundStyle(Ov.text).lineLimit(1)
                Spacer(minLength: 4)
                IgIcon(name: "down", size: 16).foregroundStyle(hover ? Ov.text : Ov.text3)
            }
            .padding(.trailing, 6)
            .frame(maxWidth: .infinity, minHeight: 32)
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .onHover { hover = $0 }
        .help("Switch gym")
        .accessibilityLabel("Gym, \(workspace)")
    }
}

/// The person using Ignitris: their name and picture. Click it for the picture, the team, the audit trail and Lock.
private struct AccountMenu: View {
    @Environment(AppModel.self) private var model
    @State private var hover = false
    @State private var photo: NSImage? = ProfilePhoto.load()
    @State private var showingTeam = false

    var body: some View {
        let team = model.workspace?.team ?? []
        Menu {
            Button("Choose a Photo…") { if let p = ProfilePhoto.choose() { photo = p } }
            if photo != nil { Button("Remove Photo") { ProfilePhoto.remove(); photo = nil } }
            if team.count > 1 {
                Divider()
                Button("Your Team…") { showingTeam = true }
            }
            Divider()
            if let l = model.ledger {
                Text(l.isIntact ? "Audit trail intact · \(Format.plural(l.entries, "change", "changes"))"
                                : "Audit trail broken at change \(l.brokenAt ?? 0)")
                Divider()
            }
            Button("Lock Ignitris") { model.lock() }
        } label: {
            HStack(spacing: 10) {
                Text(model.actor).ov(14).foregroundStyle(hover ? Ov.text : Ov.text2).lineLimit(1)
                Avatar(photo: photo, name: model.actor, size: 28)
            }
            .frame(height: 40)
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .onHover { hover = $0 }
        .help("Your photo, your team, the audit trail and Lock")
        .popover(isPresented: $showingTeam, arrowEdge: .bottom) { TeamCard(team: team) }
    }
}

/// A person's picture. Until they choose a photo it is their initials on a plain grey round.
private struct Avatar: View {
    let photo: NSImage?
    let name: String
    let size: CGFloat
    var body: some View {
        ZStack {
            if let photo {
                Image(nsImage: photo).resizable().scaledToFill()
            } else {
                Ov.field
                Text(initials(name)).font(.ig(size * 0.38, .medium)).foregroundStyle(Ov.text3)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(Color.fg.opacity(0.1)))
        .accessibilityHidden(true)
    }
}

/// The person's chosen photo, kept as a small picture beside the data.
@MainActor
enum ProfilePhoto {
    static var url: URL { AppModel.dataDirectory.appendingPathComponent("Profile photo.png") }

    static func load() -> NSImage? { NSImage(contentsOf: url) }

    static func remove() { try? FileManager.default.removeItem(at: url) }

    /// Asks for a picture, squares it, makes it small and keeps it. Returns nil if none was chosen or it couldn't be read.
    static func choose() -> NSImage? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.message = "Choose a photo of yourself"
        guard panel.runModal() == .OK, let picked = panel.url, let source = NSImage(contentsOf: picked) else { return nil }
        let side: CGFloat = 256
        let w = source.size.width, h = source.size.height
        guard w > 0, h > 0 else { return nil }
        let crop = min(w, h)
        let from = NSRect(x: (w - crop) / 2, y: (h - crop) / 2, width: crop, height: crop)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(side), pixelsHigh: Int(side), bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .high
        source.draw(in: NSRect(x: 0, y: 0, width: side, height: side), from: from, operation: .copy, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        guard let png = rep.representation(using: .png, properties: [:]) else { return nil }
        try? FileManager.default.createDirectory(at: AppModel.dataDirectory, withIntermediateDirectories: true)
        guard (try? png.write(to: url, options: .atomic)) != nil else { return nil }
        return NSImage(data: png)
    }
}
