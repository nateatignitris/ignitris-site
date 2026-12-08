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
    static let ground = [Color(hex: 0x18191C), Color(hex: 0x111214), Color(hex: 0x101114)]
    static let rail = Color(hex: 0x101113)
    static let bar = Color(hex: 0x131416)
    static let hair = Color(hex: 0x2E2F32)
    static let text = Color(hex: 0xF3F3F4)
    static let text2 = Color(hex: 0xBEC0C5)
    static let text3 = Color(hex: 0x9599A2)
    static let soft = Color(hex: 0xD7D9DD)
    static let control = Color(hex: 0x1C1D21)
    static let controlHover = Color(hex: 0x222429)
    static let controlEdge = Color(hex: 0x37393E)
    static let controlEdgeHover = Color(hex: 0x474A51)
    /// Where you are, and the one number to act on.
    static let accent = Color(hex: 0x66AEFF)
    /// The logo's blue, for the one button that matters.
    static let blue = Color(hex: 0x2679FC)
    static let panelEdge = [Color(hex: 0x505258), Color(hex: 0x33353A), Color(hex: 0x34373E)]
    static let rule = Color(hex: 0x34363B)
    static let tile = Color(hex: 0x25272D)
    static let tileEdge = Color(hex: 0x40434A)

    static func stage(_ s: Stage) -> Color {
        switch s {
        case .draft: Color(hex: 0xA7ACB8)
        case .pilot: Color(hex: 0xD2BC92)
        case .proven: Color(hex: 0xA6CFBD)
        case .always: Color(hex: 0xB9AED6)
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

    /// A panel: a graphite slab with an edge that catches the light from above.
    func ovPanel(_ colors: [Color], radius: CGFloat = 15) -> some View {
        background(RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)))
        .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
            .strokeBorder(LinearGradient(colors: Ov.panelEdge, startPoint: .top, endPoint: .bottom), lineWidth: 1))
    }

    /// A box inside a panel: a little darker than the panel, with a faint edge. Each part of a panel gets its own.
    func ovBox(radius: CGFloat = 11) -> some View {
        background(Color(hex: 0x0A0C10, opacity: 0.34), in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(.white.opacity(0.07)))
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

    /// Where the pointer is over the rail, for the dock's magnification.
    @State private var pointer: CGFloat?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// How much an icon grows with the pointer near it: most under the pointer, nothing two icons away.
    private func magnify(_ i: Int) -> CGFloat {
        guard let y = pointer, !reduceMotion else { return 1 }
        let s = min(scale, 1.4), pitch = 43 * s + 9
        let center = 84 + CGFloat(i) * pitch + 43 * s / 2
        let d = abs(y - center) / (pitch * 1.6)
        return 1 + 0.2 * max(0, cos(min(d, 1) * .pi / 2))
    }

    var body: some View {
        VStack(spacing: 9) {
            // The window's close, minimise and zoom buttons sit in this strip, level with the top bar.
            Color.clear.frame(height: 66 + 18)
            ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                Button { select(item.id) } label: {
                    RailIcon(symbol: item.icon, on: item.id == selected, count: item.count, magnify: magnify(i), title: item.title, shortcut: item.shortcut)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.count > 0 ? "\(item.title), \(item.count) waiting" : item.title)
                .accessibilityAddTraits(item.id == selected ? .isSelected : [])
            }
            Spacer(minLength: 12)
            SettingsLink { RailIcon(symbol: "slider.horizontal.3", on: false) }
                .buttonStyle(.plain)
                .help("Settings  ⌘,")
                .accessibilityLabel("Settings")
                .padding(.bottom, 18)
        }
        .frame(width: 76 + (min(scale, 1.4) - 1) * 30)
        .frame(maxHeight: .infinity)
        .onContinuousHover(coordinateSpace: .local) { phase in
            switch phase {
            case .active(let p): pointer = p.y
            case .ended: pointer = nil
            }
        }
        .animation(.spring(response: 0.26, dampingFraction: 0.78), value: pointer)
        .background(Ov.rail.ignoresSafeArea())
        .overlay(alignment: .trailing) { Rectangle().fill(Ov.hair).frame(width: 1).ignoresSafeArea() }
    }
}

private struct RailIcon: View {
    @Environment(\.textScale) private var scale
    let symbol: String
    let on: Bool
    var count = 0
    var magnify: CGFloat = 1
    var title: String? = nil
    var shortcut: String? = nil
    @State private var hover = false

    var body: some View {
        let s = min(scale, 1.4)
        Image(systemName: symbol)
            .font(.system(size: 17 * s, weight: .light))
            .scaleEffect(magnify)
            .foregroundStyle(on ? Ov.text : hover ? Color(hex: 0xE3E5E9) : Color(hex: 0x969AA1))
            .frame(width: 47 * s, height: 43 * s)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(on ? Ov.tile : hover ? Color(hex: 0x1B1D21) : .clear))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(on ? Ov.tileEdge : .clear))
            .overlay(alignment: .topTrailing) {
                if count > 0 {
                    // Waiting for a yes: the one place besides the mark that is blue.
                    Text("\(count)").font(.ig(10 * s, .medium)).monospacedDigit().foregroundStyle(Theme.ink)
                        .padding(.horizontal, 5).frame(minWidth: 17 * s, minHeight: 17 * s)
                        .background(Theme.waiting, in: Capsule())
                        .overlay(Capsule().strokeBorder(Ov.rail, lineWidth: 2))
                        .offset(x: 7, y: -6)
                }
            }
            // Where you are: a short bar at the rail's edge.
            .overlay(alignment: .leading) {
                if on { Capsule().fill(Ov.accent).frame(width: 3, height: 22).offset(x: -14.5) }
            }
            // The dock's name label, beside the icon under the pointer.
            .overlay(alignment: .leading) {
                if hover, let title {
                    HStack(spacing: 8) {
                        Text(title).ov(13).foregroundStyle(Ov.text)
                        if let shortcut { Text(shortcut).ov(11, mono: true).foregroundStyle(Ov.text3) }
                    }
                    .padding(.horizontal, 10).frame(height: 28)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color(hex: 0x24262C)))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.white.opacity(0.1)))
                    .shadow(color: .black.opacity(0.4), radius: 10, y: 6)
                    .fixedSize()
                    .offset(x: 47 * s + 14)
                    .transition(.asymmetric(insertion: .opacity.combined(with: .offset(x: -6)), removal: .opacity))
                    .allowsHitTesting(false)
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
                Image(systemName: "building.2").font(.system(size: 15, weight: .light)).foregroundStyle(Ov.text2)
                    .accessibilityHidden(true)
                Text(workspace).ov(15, .regular).foregroundStyle(Ov.soft).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .regular)).foregroundStyle(Ov.text3)
                    .accessibilityHidden(true)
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
                LinearGradient(colors: [Color(hex: 0x55657D), Color(hex: 0x2C3644)], startPoint: .topLeading, endPoint: .bottomTrailing)
                Circle().fill(Color(hex: 0xC9D2E0).opacity(0.85))
                    .frame(width: size * 0.36, height: size * 0.36)
                    .offset(y: -size * 0.1)
                Ellipse().fill(Color(hex: 0xC9D2E0).opacity(0.85))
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
