import SwiftUI
import IgnitrisCore
import IgnitrisStore

/// The Settings window: a 560 pt column of glass panes on the same dark glass as the rest of Ignitris. Each section
/// has a caption in wide capitals and one pane under it. Nothing here is a default Mac form.
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var confirmReset = false
    /// How tall the panes are, measured, so the window can be exactly as tall as what is in it.
    @State private var fitted: CGFloat = 0
    /// Where each pane ends, measured from the top of the column, so a window too tall for the screen can stop
    /// between two panes.
    @State private var ends: [String: CGFloat] = [:]
    @State private var menuHover = false
    private static let column = "settings.column"
    @AppStorage("signInOnOpen") private var signInOnOpen = true
    @Environment(\.textScale) private var scale

    /// The person's own gyms, newest last, and the newest sample.
    private var workspaceChoices: [WorkspaceRecord] {
        let all = model.allWorkspaces
        return all.filter { !$0.isSample } + (all.last(where: \.isSample).map { [$0] } ?? [])
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                section("Display") { display }
                // The lock is the one lit thing in the window, and only while Ignitris is guarding the door.
                section("Signing in", lit: signInOnOpen) { signingIn }
                section("Your gym") { gym }
                    .disabled(model.locked)
                if model.record?.isSample == false {
                    section("New member lists", lit: model.listFolder != nil || model.remindWhenDue) { memberLists }
                        .disabled(model.locked)
                }
                section("Your data") { yourData }
            }
            .padding(.horizontal, 24).padding(.top, 16).padding(.bottom, 20)
            .coordinateSpace(name: Self.column)
            .background {
                GeometryReader { g in
                    Color.clear.onChange(of: g.size.height, initial: true) { _, h in fitted = h }
                }
            }
        }
        .scrollContentBackground(.hidden)
        // Whenever the window is shorter than the panes, the last of what shows fades out instead of being cut
        // straight across. With everything in view, only the empty foot of the column is under the fade.
        .footFade(20)
        .background { ConsoleGround(kind: .glass, grid: 80) }
        // The Settings window is its own scene, so it does not get the main window's button style.
        .buttonStyle(.secondaryAction)
        .frame(width: 560)
        // As tall as what is in it, up to the height of the screen. Past that it scrolls.
        .frame(minHeight: 320, idealHeight: idealHeight, maxHeight: .infinity)
        .confirmationDialog("Start the sample gym over?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Start Over") { model.resetSample() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Approvals and changes you made to the sample are set aside and it goes back to its first day. Nothing is deleted.")
        }
    }

    /// The height the window asks for: what its panes need, once they have been measured, and never more than fits
    /// on the screen under the title bar.
    private var idealHeight: CGFloat {
        let room = (NSScreen.main?.visibleFrame.height ?? 900) - 44
        // Before the first measure: what the panes come to at this text size.
        let rows = (workspaceChoices.count > 1 ? 1 : 0) - (model.isSample ? 0 : 1)
        let guess = 480 + 380 * scale + CGFloat(rows) * (36 + 10 * scale)
        let whole = fitted > 0 ? fitted : guess
        guard whole > room else { return max(360, whole) }
        // Too tall for this screen: the window stops in the gap under the last pane that fits whole, so its edge
        // never runs through a caption or half a line. The rest scrolls.
        let stop = ends.values.map { $0 + 8 }.filter { $0 <= room }.max()
        return max(360, stop ?? room)
    }

    /// A section: its caption in wide capitals on the glass, and its pane below. The caption of the lit thing
    /// carries the sheen bar; every other caption has the plain tick.
    private func section<Content: View>(_ title: String, lit: Bool = false, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 9) {
                if lit { SheenBar(height: 11) } else { EyebrowTick() }
                Text(title).eyebrow(Theme.text).fixedSize()
                    .accessibilityAddTraits(.isHeader)
            }
            // On the line every pane's own words start on: 16 in from the pane's edge.
            .padding(.leading, 16)
            content()
        }
        .background {
            GeometryReader { g in
                Color.clear.onChange(of: g.frame(in: .named(Self.column)).maxY, initial: true) { _, y in ends[title] = y }
            }
        }
    }

    // MARK: Display

    private var display: some View {
        @Bindable var model = model
        return VStack(alignment: .leading, spacing: 10) {
            // What is being set and how large it is now.
            HStack(alignment: .center, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Text size").textStyle(.bodyStrong).foregroundStyle(Theme.text)
                    Text("⌘+ and ⌘− change it too, anywhere in Ignitris.")
                        .textStyle(.label).foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Numeral(Format.pct(Double(model.textSize.scale), 0), style: .bigMetric, tone: Theme.text, rigid: true)
                    .accessibilityHidden(true)
            }
            // The four steps in four equal columns, and under each one its "Aa" at that size.
            ChoicePills(options: TextSize.allCases, label: \.label, name: "Text size", selection: $model.textSize)
            TypeSpecimen(selection: $model.textSize)
                .frame(height: Specimen.height)
                .padding(.horizontal, Specimen.inset)
                .well(radius: 14)
            // Dark or light: Zinc either way.
            HStack(alignment: .center, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Appearance").textStyle(.bodyStrong).foregroundStyle(Theme.text)
                    Text("Dark, light, or the same as your Mac.")
                        .textStyle(.label).foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
            }
            .padding(.top, 8)
            ChoicePills(options: Appearance.allCases, label: \.label, name: "Appearance", selection: $model.appearance)
        }
        // 16, as the lines of the panes below: the words, the pills and the drawing all start on one line.
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .panel(radius: 20)
    }

    // MARK: Signing in

    private var signingIn: some View {
        HStack(alignment: .center, spacing: 2) {
            GuardSlab(on: signInOnOpen)
            VStack(alignment: .leading, spacing: 7) {
                Switch(isOn: $signInOnOpen, label: "Ask for Touch ID or your Mac password when Ignitris\u{00A0}opens")
                Text("So someone else at the front desk can’t open your members’ details. Lock Ignitris any time with ⇧⌘L.")
                    .textStyle(.label).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        // 4 in, so the corner of the drawing's floor stands on the line the words of the other panes start on.
        .padding(.leading, 4).padding(.trailing, 16).padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .panel(radius: 20)
    }

    // MARK: Your gym

    private var gym: some View {
        let showOpen = workspaceChoices.count > 1
        let name = model.workspace?.meta.workspace
        return VStack(spacing: 0) {
            // Which gym this is.
            HStack(alignment: .center, spacing: 12) {
                if let name { Initials(name: name, size: 38) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(name ?? "No gym open yet").textStyle(.title).foregroundStyle(Theme.text)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(kind).textStyle(.label).foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 12)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Gym")
            .accessibilityValue("\(name ?? "No gym open yet"), \(kind)")
            if showOpen {
                Row(label: "Open") { workspaceMenu }
            }
            Row(label: "Changes recorded as") {
                HStack(spacing: 8) {
                    Initials(name: model.actor, size: 26, round: true)
                    value(model.actor)
                }
            }
            if model.isSample {
                Row(label: "Sample gym") {
                    Button { confirmReset = true } label: {
                        HStack(spacing: 6) {
                            Glyph("arrow.counterclockwise", size: 11 * scale)
                            Text("Start Over…")
                        }
                    }
                    .buttonIcon(.leading)
                }
            }
            Row(label: "Your own gym") {
                // The one thing to do next, until there is a gym of the person's own.
                if model.newestLive == nil {
                    setUpButton.buttonStyle(.primaryAction)
                } else {
                    setUpButton
                }
            }
        }
        .panel(radius: 20)
    }

    // MARK: New member lists

    /// A folder new member lists are picked up from, and a reminder when one is due. Both off until turned on.
    private var memberLists: some View {
        VStack(spacing: 0) {
            Row(label: "Folder", line: false) {
                if let folder = model.listFolder {
                    HStack(spacing: 10) {
                        value(folder.lastPathComponent)
                        Button("Stop Watching") { model.stopWatchingListFolder() }
                    }
                } else {
                    Button("Choose a Folder…") { model.chooseListFolder() }
                }
            }
            Text("Save each member list you export to this folder, and Ignitris opens it for you to check. Nothing comes in until you say so.")
                .textStyle(.label).foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16).padding(.bottom, 12)
            VStack(alignment: .leading, spacing: 7) {
                Switch(isOn: Binding(get: { model.remindWhenDue }, set: { model.setRemindWhenDue($0) }),
                       label: "Remind me when a list can be counted")
                Text("A Mac notification on the day a list at your front desk has had its days and no newer member list has come in.")
                    .textStyle(.label).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16).padding(.vertical, 12)
            .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 1).padding(.horizontal, 16) }
        }
        .panel(radius: 20)
    }

    /// The kind of gym and how many locations it has: "Gyms and fitness clubs · 14 locations".
    private var kind: String {
        let sites = model.workspace?.meta.clubs.count ?? 0
        return sites > 0 ? "\(model.vertical.name) · \(Format.plural(sites, model.vertical.site, model.vertical.sites))" : model.vertical.name
    }

    private var setUpButton: some View {
        Button(model.draftExists ? "Continue Setup…" : "Set Up a Gym…") { model.startSetup() }
            .disabled(model.setup != nil)
    }

    private func value(_ text: String) -> some View {
        Text(text).textStyle(.bodyStrong).foregroundStyle(Theme.text)
            .multilineTextAlignment(.trailing)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func name(_ r: WorkspaceRecord) -> String { r.isSample ? "Sample gym" : r.name }

    /// Which gym is open, as a button that opens the list of them. It is the box of the two buttons under it (see
    /// ConsoleButton): their letters, room, corner, fill and edge, so the three controls in this pane are one
    /// shape and one height. It used to be a rounder, shaded pill.
    private var workspaceMenu: some View {
        let current = workspaceChoices.first { $0.id == model.record?.id }
        let title = current.map(name) ?? (model.isSample ? "Sample gym" : model.workspace?.meta.workspace ?? "")
        return Menu {
            ForEach(workspaceChoices) { r in
                Button { model.switchTo(r) } label: {
                    if r.id == model.record?.id { Label(name(r), systemImage: "checkmark") } else { Text(name(r)) }
                }
            }
        } label: {
            let box = RoundedRectangle(cornerRadius: 8, style: .continuous)
            HStack(spacing: 7) {
                Text(title).font(.ig(13.5 * scale, .medium)).foregroundStyle(Color(hex: 0xD7D9DD)).lineLimit(1)
                Glyph("chevron.up.chevron.down", size: 10 * scale).foregroundStyle(Theme.muted).accessibilityHidden(true)
            }
            .padding(.leading, 12.5).padding(.trailing, 10.5).padding(.vertical, 6.5)
            .background(Color(hex: menuHover ? 0x222429 : 0x1C1D21), in: box)
            .overlay(box.strokeBorder(Color(hex: menuHover ? 0x474A51 : 0x37393E)))
            .contentShape(box)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .onHover { menuHover = $0 }
        .accessibilityLabel("Open")
        .accessibilityValue(title)
    }

    // MARK: Your data

    private var yourData: some View {
        VStack(spacing: 0) {
            Row(label: "Stored on this Mac", line: false) {
                Button("Show in Finder") { NSWorkspace.shared.open(AppModel.dataDirectory) }
            }
            Row(label: "Daily backups") {
                Button("Show in Finder") {
                    try? FileManager.default.createDirectory(at: AppModel.backupsDirectory, withIntermediateDirectories: true)
                    NSWorkspace.shared.open(AppModel.backupsDirectory)
                }
            }
            if let l = model.ledger {
                Row(label: "Audit trail") {
                    VStack(alignment: .trailing, spacing: 2) {
                        HStack(spacing: 8) {
                            StatusDot(color: l.isIntact ? Theme.positive : Theme.negative, size: 7)
                            Text(l.isIntact ? "Complete, nothing altered" : "Altered at change \(l.brokenAt ?? 0)")
                                .textStyle(.bodyStrong)
                                .foregroundStyle(l.isIntact ? Theme.text : Theme.negative)
                                .multilineTextAlignment(.trailing)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        // How many changes it holds, only once there are some.
                        if l.isIntact, l.entries > 0 {
                            Text("\(Format.plural(l.entries, "change", "changes")) recorded")
                                .textStyle(.label).foregroundStyle(Theme.muted)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .panel(radius: 20)
    }
}

// MARK: Pieces

/// One line of a settings pane: what it is on the left, its value or its button on the right, a hairline above.
private struct Row<Trailing: View>: View {
    let label: String
    var line = true
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            Text(label).textStyle(.body).foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            trailing
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .frame(minHeight: 46)
        .overlay(alignment: .top) {
            if line { Rectangle().fill(Theme.line).frame(height: 1).padding(.horizontal, 16) }
        }
    }
}

/// An on/off switch with its sentence. On is the fill of a chosen button with the knob in that button's ink (a
/// white knob on black in the light look, black on white in the dark) and the word "On"; off is an empty well
/// with the word "Off". Each is one flat colour: shaded grey, the light look's On read as switched off.
private struct Switch: View {
    @Binding var isOn: Bool
    let label: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var enabled
    @Environment(\.textScale) private var scale

    var body: some View {
        // The switch grows a little with the text, so it stays easy to hit.
        let k = min(scale, 1.25)
        Button { isOn.toggle() } label: {
            HStack(alignment: .center, spacing: 12) {
                Text(label).textStyle(.bodyStrong).foregroundStyle(Theme.text)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Text(isOn ? "On" : "Off").eyebrow(isOn ? Theme.text : Theme.muted)
                    .frame(minWidth: 26 * scale, alignment: .trailing)
                ZStack(alignment: isOn ? .trailing : .leading) {
                    Capsule().fill(isOn ? Color(hex: 0xEAF0F8) : Theme.well)
                    Capsule().strokeBorder(isOn ? Color.clear : Theme.lineStrong, lineWidth: 1)
                    Circle().fill(isOn ? Theme.ink : Theme.muted)
                        .frame(width: 20 * k, height: 20 * k)
                        .padding(3)
                }
                .frame(width: 46 * k, height: 26 * k)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(enabled ? 1 : 0.4)
        .animation(reduceMotion || AppModel.isSnapshot ? nil : .spring(response: 0.28, dampingFraction: 0.82), value: isOn)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(isOn ? "On" : "Off")
        .accessibilityAddTraits(.isButton)
    }
}

/// The door of Ignitris as a slab with a lock on it. While it asks for Touch ID it is lit; with the switch off it
/// is plain graphite and the lock stands open.
private struct GuardSlab: View {
    let on: Bool

    var body: some View {
        Canvas { ctx, size in
            let side: CGFloat = 50
            let c = CGPoint(x: size.width / 2, y: size.height - side * Iso.cy - 10)
            ctx.stroke(Iso.footprint(side: side * 1.3, corner: side * 0.3, at: c), with: .color(Color.fg.opacity(0.13)), lineWidth: 1)
            Iso.draw(IsoSlab(center: c, side: side, height: 20, look: on ? .lit : .solid,
                             glyph: .symbol(on ? "lock.fill" : "lock.open.fill")), in: &ctx)
        }
        .frame(width: 122, height: 86)
        .accessibilityHidden(true)
    }
}

/// The four text sizes as pill tabs in four equal columns, so whatever is drawn under them in the same columns
/// lines up at every text size. The chosen one is the raised pill with a plain white edge.
/// A row of choices in one capsule, the chosen one raised: text size, and dark or light.
private struct ChoicePills<Value: Hashable>: View {
    let options: [Value]
    let label: (Value) -> String
    let name: String
    @Binding var selection: Value
    @Namespace private var pill
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.self) { s in
                let on = s == selection
                Button { selection = s } label: {
                    Text(label(s)).textStyle(on ? .bodyStrong : .body)
                        .foregroundStyle(on ? Theme.text : Theme.muted)
                        .lineLimit(1).minimumScaleFactor(0.8)
                        .padding(.horizontal, 6).padding(.vertical, 7.5)
                        .frame(maxWidth: .infinity)
                        .background {
                            if on {
                                Capsule().fill(Theme.lift)
                                    .overlay(Capsule().strokeBorder(LinearGradient(colors: [Color.fg.opacity(0.42), Color.fg.opacity(0.14)],
                                                                                   startPoint: .top, endPoint: .bottom)))
                                    .shadow(color: Color.shade.opacity(0.35), radius: 5, y: 2)
                                    .matchedGeometryEffect(id: "pill", in: pill)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(Specimen.inset)
        .background(Color.fg.opacity(0.055), in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.line))
        .animation(reduceMotion || AppModel.isSnapshot ? nil : .spring(response: 0.32, dampingFraction: 0.86), value: selection)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(name)
    }
}

/// The measures of the type specimen that the pills above it share.
private enum Specimen {
    static let height: CGFloat = 98
    /// How far the baseline sits above the bottom of the drawing: room for the marks and the sizes under it.
    static let foot: CGFloat = 30
    /// The space inside the row of pills and inside the well, left and right. The same for both, so their four
    /// columns are the same four columns.
    static let inset: CGFloat = 4
}

/// The four text sizes as type on one baseline, like a specimen sheet: each "Aa" is drawn at its real size, in the
/// column of its own pill, and marked with its size under the line. A dashed line carries the height of the chosen
/// one across all four, and the chosen one is marked with a plain white bar. Click a size to choose it.
private struct TypeSpecimen: View {
    @Binding var selection: TextSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.textScale) private var scale
    /// The size under the pointer, which brightens to show it can be chosen.
    @State private var hover: TextSize?

    /// The size of "Aa" at Standard, in points.
    private let base: CGFloat = 30

    var body: some View {
        GeometryReader { geo in
            let count = TextSize.allCases.count
            let column = geo.size.width / CGFloat(count)
            let xs: [CGFloat] = (0..<count).map { (column * (CGFloat($0) + 0.5)).rounded() }
            let baseline = geo.size.height - Specimen.foot
            ZStack(alignment: .topLeading) {
                Canvas { ctx, size in
                    // The line the type stands on, and the cap height of the chosen size carried across the sheet.
                    var line = Path()
                    line.move(to: CGPoint(x: 8, y: baseline + 0.5)); line.addLine(to: CGPoint(x: size.width - 8, y: baseline + 0.5))
                    ctx.stroke(line, with: .color(Color.fg.opacity(0.18)), lineWidth: 1)
                    let cap = (baseline - base * selection.scale * 0.715).rounded() + 0.5
                    var capLine = Path()
                    capLine.move(to: CGPoint(x: 8, y: cap)); capLine.addLine(to: CGPoint(x: size.width - 8, y: cap))
                    ctx.stroke(capLine, with: .color(Color.fg.opacity(0.26)), style: StrokeStyle(lineWidth: 1, dash: [2, 4]))

                    for (i, s) in TextSize.allCases.enumerated() {
                        let on = s == selection, near = s == hover
                        let x = xs[i]
                        let text = ctx.resolve(Text("Aa").font(.ig(base * s.scale, on ? .medium : .regular))
                            .foregroundColor(on ? Theme.text : near ? Theme.text.opacity(0.85) : Theme.muted.opacity(0.7)))
                        let box = text.measure(in: size)
                        ctx.draw(text, at: CGPoint(x: x - box.width / 2, y: baseline - text.firstBaseline(in: size)), anchor: .topLeading)
                        // Where each size stands on the line, and what it is.
                        var tick = Path()
                        tick.move(to: CGPoint(x: x + 0.5, y: baseline + 1)); tick.addLine(to: CGPoint(x: x + 0.5, y: baseline + 6))
                        ctx.stroke(tick, with: .color(Color.fg.opacity(on ? 0.7 : 0.3)), lineWidth: 1)
                        let mark = ctx.resolve(Text(Format.pct(Double(s.scale), 0))
                            .font(.ig(TextStyle.small.size * min(scale, 1.2), mono: true))
                            .foregroundColor(on || near ? Theme.text : Theme.muted))
                        ctx.draw(mark, at: CGPoint(x: x, y: baseline + 10), anchor: .top)
                    }
                }
                // The stretch of the line under the chosen size, in plain white: it is the person's choice.
                Capsule().fill(Theme.text)
                    .frame(width: 44, height: 2)
                    .position(x: xs[selection.rawValue], y: baseline + 1)
                    .animation(reduceMotion || AppModel.isSnapshot ? nil : .spring(response: 0.32, dampingFraction: 0.86), value: selection)
                ForEach(TextSize.allCases) { s in
                    Button { selection = s } label: { Color.clear.contentShape(Rectangle()) }
                        .buttonStyle(.plain)
                        .help(s.label)
                        .onHover { inside in
                            if inside { hover = s } else if hover == s { hover = nil }
                        }
                        .frame(width: max(1, column), height: geo.size.height)
                        .offset(x: column * CGFloat(s.rawValue))
                }
            }
        }
        // The pill tabs above the drawing say the same thing to VoiceOver.
        .accessibilityHidden(true)
    }
}
