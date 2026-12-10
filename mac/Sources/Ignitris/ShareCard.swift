import SwiftUI
import AppKit
import UniformTypeIdentifiers
import IgnitrisCore

// A result as a picture to send to the team or post: the number, its week, its line, on a dark card that looks
// like the app. Made on this Mac; nothing is posted until the person chooses where it goes.

struct ShareFigures {
    let gym: String
    let title: String
    let value: String
    let week: Double?
    let line: [Double]
    let footnote: String

    @MainActor
    static func impact(_ ws: Workspace) -> ShareFigures? {
        // Never a result from too few people for its range to mean anything.
        guard let prog = ws.lead, ws.standing(prog).hasResult, let e = ws.estimate(prog) else { return nil }
        let series = ws.series(prog).map(\.estimate.total)
        let week = series.count > 8 ? series[series.count - 1] - series[series.count - 8] : nil
        let since = ws.clearSince(prog).map { "Proven since \(Format.day($0))" } ?? "Likely between \(Format.usdSigned(e.lo * e.nt)) and \(Format.usdSigned(e.hi * e.nt))"
        let step = max(1, series.count / 60)
        return ShareFigures(gym: ws.meta.workspace, title: "Extra value from \(prog.name.lowercased())", value: Format.usdSigned(e.total),
                            week: week, line: stride(from: 0, to: series.count, by: step).map { series[$0] } + (series.last.map { [$0] } ?? []),
                            footnote: since)
    }
}

/// The card itself, 600 × 338 (16:9), drawn the same on screen and in the picture.
struct ShareCardView: View {
    let f: ShareFigures

    var body: some View {
        ZStack {
            // A hatched ground behind the card, as in the reference.
            Canvas { ctx, size in
                ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(fixed: 0x0E0F12)))
                var x: CGFloat = -size.height
                while x < size.width {
                    var p = Path(); p.move(to: CGPoint(x: x, y: size.height)); p.addLine(to: CGPoint(x: x + size.height, y: 0))
                    ctx.stroke(p, with: .color(.white.opacity(0.035)), lineWidth: 1)
                    x += 9
                }
            }
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 9) {
                    BrandMark(size: 20)
                    Text(f.gym).ov(14, .medium).foregroundStyle(Ov.text)
                    Spacer()
                    Text("Ignitris").ov(12.5).foregroundStyle(Ov.text3)
                }
                Text(f.title).ov(14).foregroundStyle(Ov.text2).padding(.top, 26)
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(f.value).ov(54, .regular, tracking: -2).foregroundStyle(Ov.text)
                    if let w = f.week { TrendBadge(change: w, label: Format.usdSigned(w) + " this week") }
                }
                .padding(.top, 2)
                Sparkline(values: f.line, color: ChartInk.color(0))
                    .frame(height: 64)
                    .padding(.top, 14)
                Spacer(minLength: 0)
                HStack {
                    Circle().fill(ChartInk.up).frame(width: 6, height: 6)
                    Text(f.footnote).ov(12).foregroundStyle(Ov.text2)
                    Spacer()
                    Text("Measured against a random comparison group").ov(11.5).foregroundStyle(Ov.text3)
                }
            }
            .padding(24)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(LinearGradient(colors: [Color(fixed: 0x202226), Color(fixed: 0x17181C)], startPoint: .top, endPoint: .bottom))
            )
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.09)))
            .overlay(alignment: .top) {
                LinearGradient(colors: [.clear, .white.opacity(0.2), .clear], startPoint: .leading, endPoint: .trailing).frame(height: 1).padding(.horizontal, 50)
            }
            .shadow(color: .black.opacity(0.5), radius: 20, y: 12)
            .padding(28)
        }
        .frame(width: 600, height: 338)
        .environment(\.colorScheme, .dark)
    }
}

@MainActor
enum ShareRender {
    static func image(_ f: ShareFigures) -> NSImage? {
        let r = ImageRenderer(content: ShareCardView(f: f).environment(\.chartsStill, true))
        r.scale = 2
        return r.nsImage
    }

    static func png(_ img: NSImage) -> Data? {
        guard let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .png, properties: [:])
    }
}

/// The share button: opens the card with ways to send it.
struct ShareResultButton: View {
    @Environment(AppModel.self) private var model
    let figures: ShareFigures
    @State private var open = false
    @State private var hover = false

    var body: some View {
        Button { open.toggle() } label: {
            Glyph("square.and.arrow.up", size: 12.5)
                .foregroundStyle(hover ? Ov.text : Ov.text2)
                .frame(width: 30, height: 28)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(.white.opacity(hover ? 0.08 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help("Share this result as a picture")
        .accessibilityLabel("Share")
        .popover(isPresented: $open, arrowEdge: .bottom) { ShareSheet(figures: figures) { open = false } }
    }
}

private struct ShareSheet: View {
    @Environment(AppModel.self) private var model
    let figures: ShareFigures
    let done: () -> Void
    @State private var image: NSImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Share this result").ov(15, .medium).foregroundStyle(Ov.text)
            ShareCardView(f: figures)
                .scaleEffect(0.8, anchor: .topLeading)
                .frame(width: 480, height: 270, alignment: .topLeading)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            Text("A picture for your team, a partner or a post. No names or member details are on it.")
                .ov(12.5).foregroundStyle(Ov.text3).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button {
                    if let image { NSPasteboard.general.clearContents(); NSPasteboard.general.writeObjects([image]); model.say("Copied the picture.") }
                    done()
                } label: { Label { Text("Copy") } icon: { Glyph("doc.on.doc", size: 12) } }
                .buttonStyle(OvButtonStyle(primary: false))
                Button { save(); done() } label: { Label { Text("Save…") } icon: { Glyph("arrow.down.to.line", size: 12) } }
                    .buttonStyle(OvButtonStyle(primary: false))
                Spacer()
                if let image {
                    ShareLink(item: Image(nsImage: image), preview: SharePreview(figures.title, image: Image(nsImage: image))) {
                        Label { Text("Share…") } icon: { Glyph("square.and.arrow.up", size: 12) }
                    }
                    .buttonStyle(OvButtonStyle(primary: true))
                }
            }
        }
        .padding(18)
        .frame(width: 516)
        .onAppear { image = ShareRender.image(figures) }
    }

    private func save() {
        guard let image, let data = ShareRender.png(image) else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "\(figures.gym) result.png"
        if panel.runModal() == .OK, let url = panel.url {
            do { try data.write(to: url); model.say("Saved the picture.") } catch { model.say("Couldn’t save the picture.") }
        }
    }
}
