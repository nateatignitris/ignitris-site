import SwiftUI
import AppKit
import UniformTypeIdentifiers
import IgnitrisCore
import IgnitrisStore

// The frame of a gym with results, in the new look: a slim rail of icons down the left, a bar across the top with
// the gym and the person, and the screen under it. Plain graphite, hairline edges, light type, and one blue: the
// logo's, for the one button that matters and for where you are.

/// The colours of the new look.
enum Ov {
    // Zinc: the page, the rail and the top bar are one ground; cards sit on it with a hairline edge.
    static let ground = [Color(dark: 0x09090B, light: 0xFAFAFA), Color(dark: 0x09090B, light: 0xFAFAFA), Color(dark: 0x09090B, light: 0xFAFAFA)]
    static let rail = Color(dark: 0x09090B, light: 0xFAFAFA)
    static let bar = Color(dark: 0x09090B, light: 0xFAFAFA)
    static let hair = Color(dark: 0x1F1F23, light: 0xE4E4E7)
    static let text = Color(dark: 0xFAFAFA, light: 0x09090B)
    static let text2 = Color(dark: 0xD4D4D8, light: 0x3F3F46)
    static let text3 = Color(dark: 0xA1A1AA, light: 0x71717A)
    static let soft = Color(dark: 0xE4E4E7, light: 0x27272A)
    static let control = Color(dark: 0x111113, light: 0xFFFFFF)
    static let controlHover = Color(dark: 0x1A1A1D, light: 0xF4F4F5)
    static let controlEdge = Color(dark: 0x27272A, light: 0xE4E4E7)
    static let controlEdgeHover = Color(dark: 0x3F3F46, light: 0xD4D4D8)
    /// Where you are, and the one number to act on.
    static let accent = Color(dark: 0x60A5FA, light: 0x2563EB)
    /// The logo's blue, for the one button that matters.
    static let blue = Color(dark: 0x3B82F6, light: 0x2563EB)
    static let panelEdge = [Color(dark: 0x222226, light: 0xE4E4E7), Color(dark: 0x222226, light: 0xE4E4E7), Color(dark: 0x222226, light: 0xE4E4E7)]
    static let rule = Color(dark: 0x222226, light: 0xE4E4E7)
    static let tile = Color(dark: 0x1C1C1F, light: 0xFFFFFF)
    static let tileEdge = Color(dark: 0x2E2E33, light: 0xE4E4E7)
    /// A card on the ground.
    static let card = Color(dark: 0x111113, light: 0xFFFFFF)

    static func stage(_ s: Stage) -> Color {
        switch s {
        case .draft: Color(dark: 0xA1A1AA, light: 0x71717A)
        case .pilot: Color(dark: 0x60A5FA, light: 0x2563EB)
        case .proven: Color(dark: 0x4ADE80, light: 0x16A34A)
        case .always: Color(dark: 0xA78BFA, light: 0x7C3AED)
        }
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
    /// Type in the new look: one family, light and regular weights, normal spacing. Grows with View › Bigger Text.
    func ov(_ size: CGFloat, _ weight: Font.Weight = .regular, tracking: CGFloat = 0, mono: Bool = false) -> some View {
        modifier(OvFont(size: size, weight: weight, tracking: tracking, mono: mono))
    }

    /// A small control: charcoal, a hairline edge, 8 pt corners. Lighter under the pointer.
    func ovControl(hover: Bool, radius: CGFloat = 8) -> some View {
        background(hover ? Ov.controlHover : Ov.control, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(hover ? Ov.controlEdgeHover : Ov.controlEdge))
    }

    /// A panel: a zinc card with a hairline edge.
    func ovPanel(_ colors: [Color], radius: CGFloat = 15) -> some View {
        background(RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)))
        .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
            .strokeBorder(LinearGradient(colors: Ov.panelEdge, startPoint: .top, endPoint: .bottom), lineWidth: 1))
    }

    /// A box inside a panel: a little darker than the panel, with a faint edge. Each part of a panel gets its own.
    func ovBox(radius: CGFloat = 11) -> some View {
        background(Color(dark: 0x0C0C0E, light: 0xFAFAFA), in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Color.fg.opacity(0.07)))
    }
}

/// The frame for the sample gym and for results: the rail of screens and the top bar.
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

/// The one frame every workspace screen sits in, for the sample gym, results and a gym that has just set up: a
/// narrow rail of screens on the left, and across the top the mark, the name, the open gym and the person.
/// `status` is a short reading in the top bar, such as how far along a new gym is.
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
            SideRail(items: items, selected: selected, select: select)
                .zIndex(2)
            VStack(spacing: 0) {
                TopBar(workspace: workspace) { status }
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
        .background {
            LinearGradient(colors: Ov.ground, startPoint: UnitPoint(x: 0.15, y: 0), endPoint: UnitPoint(x: 0.85, y: 1))
                .ignoresSafeArea()
        }
    }
}

// MARK: The rail

private struct SideRail: View {
    @Environment(\.textScale) private var scale
    let items: [NavItem]
    let selected: String
    let select: (String) -> Void

    var body: some View {
        let s = min(scale, 1.4)
        VStack(spacing: 4) {
            // The window's close, minimise and zoom buttons sit in this strip, level with the top bar.
            Color.clear.frame(height: 66 + 12)
            ForEach(items) { item in
                Button { select(item.id) } label: {
                    RailIcon(symbol: item.icon, title: item.title, on: item.id == selected, count: item.count)
                }
                .buttonStyle(.plain)
                .help(item.shortcut.map { "\(item.title)  \($0)" } ?? item.title)
                .accessibilityLabel(item.count > 0 ? "\(item.title), \(item.count) waiting" : item.title)
                .accessibilityAddTraits(item.id == selected ? .isSelected : [])
            }
            Spacer(minLength: 12)
            SettingsLink { RailIcon(symbol: "slider.horizontal.3", title: "Settings", on: false) }
                .buttonStyle(.plain)
                .help("Settings  ⌘,")
                .accessibilityLabel("Settings")
                .padding(.bottom, 14)
        }
        // Grows with the text by as much as its longest label does ("Getting started"), so no page's name is cut
        // short at the largest size.
        .frame(width: 92 + (s - 1) * 80)
        .frame(maxHeight: .infinity)
        .background(Ov.rail.ignoresSafeArea())
        .overlay(alignment: .trailing) { Rectangle().fill(Ov.hair).frame(width: 1).ignoresSafeArea() }
    }
}

/// One page in the menu: our icon with the page's name under it, so nobody has to guess what an icon means.
private struct RailIcon: View {
    @Environment(\.textScale) private var scale
    let symbol: String
    let title: String
    let on: Bool
    var count = 0
    @State private var hover = false

    var body: some View {
        let s = min(scale, 1.4)
        VStack(spacing: 5 * s) {
            IgIcon(name: IgIcon.replacing[symbol] ?? "overview", size: 22 * s, on: on)
            Text(title).ov(11.5, .medium).lineLimit(1).minimumScaleFactor(0.8)
        }
        .foregroundStyle(on ? Ov.text : hover ? Ov.text2 : Ov.text3)
        .frame(width: 76 + (s - 1) * 80, height: 58 * s)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(on ? Ov.tile : hover ? Ov.controlHover : .clear))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(on ? Ov.tileEdge : .clear))
        .overlay(alignment: .topTrailing) {
            if count > 0 {
                // Waiting for a yes: the one place besides the mark that is blue.
                Text("\(count)").font(.ig(10 * s, .semibold)).monospacedDigit().foregroundStyle(.white)
                    .padding(.horizontal, 5).frame(minWidth: 18 * s, minHeight: 16 * s)
                    .background(Ov.blue, in: Capsule())
                    .overlay(Capsule().strokeBorder(Ov.rail, lineWidth: 2))
                    .offset(x: -10, y: 2)
            }
        }
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.12), value: hover)
    }
}

// MARK: The top bar

private struct TopBar<Status: View>: View {
    @Environment(AppModel.self) private var model
    let workspace: String
    @ViewBuilder var status: Status

    var body: some View {
        HStack(spacing: 0) {
            // The mark alone: no wordmark beside it.
            TopBarMark(size: 28)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Ignitris")
            Rectangle().fill(Ov.hair).frame(width: 1, height: 26).padding(.leading, 22).padding(.trailing, 12)
            GymMenu(workspace: workspace)
            Spacer(minLength: 12)
            if model.showsResults { SpotPill().padding(.trailing, 14) }
            if let team = model.workspace?.team, team.count > 1 {
                TeamStack(team: team)
                Rectangle().fill(Ov.hair).frame(width: 1, height: 26).padding(.horizontal, 10)
            }
            status
            AccountMenu().padding(.leading, 10)
        }
        .padding(.leading, 26).padding(.trailing, 32)
        .frame(height: 66)
        .background(Ov.bar)
        .overlay(alignment: .bottom) { Rectangle().fill(Ov.hair).frame(height: 1) }
    }
}

/// The open gym. Click it to switch gym or set one up.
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
            HStack(spacing: 11) {
                IgIcon(name: "club", size: 22).foregroundStyle(Ov.text3)
                Text(workspace).ov(15, .regular).foregroundStyle(Ov.soft).lineLimit(1)
                IgIcon(name: "down", size: 14).foregroundStyle(Ov.text3)
            }
            .padding(.horizontal, 12).frame(height: 40)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(hover ? Ov.control : .clear))
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .onHover { hover = $0 }
        .help("Switch gym")
        .accessibilityLabel("Gym, \(workspace)")
    }
}

/// The person using Ignitris: their name and picture. Click it to change the picture or lock Ignitris.
private struct AccountMenu: View {
    @Environment(AppModel.self) private var model
    @State private var hover = false
    @State private var photo: NSImage? = ProfilePhoto.load()

    var body: some View {
        Menu {
            Button("Choose a Photo…") { if let p = ProfilePhoto.choose() { photo = p } }
            if photo != nil { Button("Remove Photo") { ProfilePhoto.remove(); photo = nil } }
            Divider()
            if let l = model.ledger {
                Text(l.isIntact ? "Audit trail intact · \(Format.plural(l.entries, "change", "changes"))"
                                : "Audit trail broken at change \(l.brokenAt ?? 0)")
                Divider()
            }
            Button("Lock Ignitris") { model.lock() }
        } label: {
            HStack(spacing: 11) {
                Text(model.actor).ov(14).foregroundStyle(Ov.soft).lineLimit(1)
                Avatar(photo: photo, size: 34)
            }
            .padding(.leading, 14).padding(.trailing, 4).frame(height: 44)
            .background(Capsule().fill(hover ? Ov.control : .clear))
            .contentShape(Capsule())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .onHover { hover = $0 }
        .help("Your photo, the audit trail and Lock")
    }
}

/// A person's picture. Until they choose a photo it is a plain head and shoulders.
private struct Avatar: View {
    let photo: NSImage?
    let size: CGFloat
    var body: some View {
        ZStack {
            if let photo {
                Image(nsImage: photo).resizable().scaledToFill()
            } else {
                // In the light look the plate is pale and the figure white, as the other faces are pale there.
                LinearGradient(colors: [Color(dark: 0x55657D, light: 0xDCE3EC), Color(dark: 0x2C3644, light: 0xBFCAD9)], startPoint: .topLeading, endPoint: .bottomTrailing)
                Circle().fill(Color(dark: 0xC9D2E0, light: 0xFFFFFF).opacity(0.85))
                    .frame(width: size * 0.36, height: size * 0.36)
                    .offset(y: -size * 0.1)
                Ellipse().fill(Color(dark: 0xC9D2E0, light: 0xFFFFFF).opacity(0.85))
                    .frame(width: size * 0.72, height: size * 0.5)
                    .offset(y: size * 0.4)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(Color(hex: 0x45484F)))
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
