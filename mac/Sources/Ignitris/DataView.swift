import SwiftUI
import Charts
import IgnitrisCore
import IgnitrisStore

struct DataView: View {
    @Environment(AppModel.self) private var model
    let ws: Workspace
    @State private var selected: String?

    var body: some View {
        let id = selected ?? ws.snapshot.sources.first?.id
        Page {
            PageHeader(title: "Data", lede: "The systems Ignitris reads from, exactly what it reads and never reads, and how healthy each feed is today.",
                       eyebrow: "Sources")
            HStack(alignment: .top, spacing: 20) {
                VStack(spacing: 10) {
                    ForEach(ws.snapshot.sources) { s in
                        Button { selected = s.id } label: { SourceRow(ws: ws, source: s, selected: s.id == id) }
                            .buttonStyle(.plain)
                    }
                    TrustCard(ws: ws).padding(.top, 10)
                }
                .frame(width: 340)
                if let s = ws.snapshot.sources.first(where: { $0.id == id }) {
                    SourceDetail(ws: ws, source: s).id(s.id)
                }
            }
        }
    }
}

struct SourceRow: View {
    let ws: Workspace
    let source: Source
    let selected: Bool

    var body: some View {
        HStack(spacing: 12) {
            Circle().fill(Theme.positive).frame(width: 9, height: 9)
            VStack(alignment: .leading, spacing: 3) {
                Text(source.name).textStyle(.bodyStrong)
                Text(source.sync).textStyle(.small).foregroundStyle(Theme.muted)
                Text("Last update: \(Format.when(ws.clock.at(source.last), now: .now))").textStyle(.small).foregroundStyle(Theme.muted)
            }
            Spacer()
            Sparkline(values: source.daily).frame(width: 64, height: 22)
        }
        .padding(14)
        .background(selected ? Theme.accent.opacity(0.09) : Theme.card, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(selected ? Theme.accent.opacity(0.5) : Theme.line))
        .contentShape(Rectangle())
    }
}

struct Sparkline: View {
    let values: [Double]
    var body: some View {
        Chart {
            ForEach(Array(values.enumerated()), id: \.offset) { i, v in
                LineMark(x: .value("Day", i), y: .value("Records", v)).foregroundStyle(Theme.ember).interpolationMethod(.monotone)
            }
        }
        .chartXAxis(.hidden).chartYAxis(.hidden)
        .chartYScale(domain: 0...(max(1, values.max() ?? 1) * 1.1))
    }
}

struct SourceDetail: View {
    let ws: Workspace
    let source: Source

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Card(padding: 22) {
                Text(source.name).textStyle(.title)
                Text(source.role).textStyle(.body).foregroundStyle(Theme.muted).padding(.top, 4)
                HStack(alignment: .top, spacing: 32) {
                    Metric(label: "Access", value: source.access, words: true)
                    Metric(label: "Updates", value: source.sync, words: true)
                    Metric(label: "Last update", value: Format.when(ws.clock.at(source.last), now: .now), words: true)
                    Metric(label: "Records", value: Format.int(Double(source.records)), detail: source.unit.upperFirst)
                }
                .padding(.top, 16)
                if let w = source.write { Note(text: w, icon: "square.and.pencil").padding(.top, 14) }
            }
            Card(padding: 22) {
                Text("New records, last 14 days").textStyle(.heading)
                Text("The last bar is \(Format.day(ws.asOf)) up to \(Format.clock(ws.asOf)), when the data was read.").textStyle(.small).foregroundStyle(Theme.muted).padding(.top, 2)
                Chart {
                    ForEach(Array(source.daily.enumerated()), id: \.offset) { i, v in
                        BarMark(x: .value("Day", ws.clock.addDays(ws.asOf, i - source.daily.count + 1), unit: .day), y: .value("Records", v))
                            .foregroundStyle(LinearGradient(colors: i == source.daily.count - 1
                                                                ? [Theme.brandLight.opacity(0.35), Theme.brand.opacity(0.08)]
                                                                : [Theme.brandLight.opacity(0.95), Theme.brand.opacity(0.25)],
                                                            startPoint: .top, endPoint: .bottom))
                            .cornerRadius(4)
                    }
                }
                .chartXAxis { AxisMarks(values: .stride(by: .day, count: 2)) { v in AxisValueLabel { if let d = v.as(Date.self) { Text(Format.day(d)).textStyle(.small) } } } }
                .chartYAxis { AxisMarks { v in AxisGridLine().foregroundStyle(Theme.line); AxisValueLabel { if let d = v.as(Double.self) { Text(Format.int(d)).textStyle(.small) } } } }
                .frame(height: 170).padding(.top, 12)
            }
            HStack(alignment: .top, spacing: 18) {
                Card(padding: 22) {
                    Text("What Ignitris reads").textStyle(.heading).padding(.bottom, 8)
                    ForEach(source.reads, id: \.self) { r in
                        Label { Text(r).textStyle(.body).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: "checkmark").foregroundStyle(Theme.positive) }
                            .padding(.vertical, 3)
                    }
                }
                Card(padding: 22) {
                    Text("What it never reads").textStyle(.heading).padding(.bottom, 8)
                    ForEach(source.never, id: \.self) { r in
                        Label { Text(r).textStyle(.body).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: "lock").foregroundStyle(Theme.muted) }
                            .padding(.vertical, 3)
                    }
                }
            }
            Card(padding: 22) {
                Text("Checks").textStyle(.heading).padding(.bottom, 4)
                ForEach(source.checks, id: \.self) { c in
                    Fact(label: c.label, value: c.value)
                    Divider()
                }
            }
            if !source.mapping.isEmpty {
                Card(padding: 22) {
                    Text("How fields are matched").textStyle(.heading)
                    Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 10) {
                        GridRow {
                            Text("In \(source.name.lowercased())").textStyle(.label).foregroundStyle(Theme.muted)
                            Text("In Ignitris").textStyle(.label).foregroundStyle(Theme.muted)
                            Text("Example").textStyle(.label).foregroundStyle(Theme.muted)
                        }
                        Divider().gridCellUnsizedAxes(.horizontal)
                        ForEach(source.mapping, id: \.self) { m in
                            GridRow {
                                Text(m.theirs).font(.system(size: 13, design: .monospaced))
                                Text(m.ours).textStyle(.body)
                                Text(m.example).textStyle(.label).foregroundStyle(Theme.muted)
                            }
                        }
                    }
                    .padding(.top, 12)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }
}

/// The audit trail and backups: why every number in Ignitris can be checked.
struct TrustCard: View {
    @Environment(AppModel.self) private var model
    let ws: Workspace

    var body: some View {
        Card(padding: 18) {
            Label { Text("Audit trail").textStyle(.heading) } icon: { Image(systemName: "checkmark.shield").foregroundStyle(Theme.positive) }
            if let l = model.ledger, let rec = model.record {
                Text(l.isIntact
                     ? "Intact. \(Format.plural(l.entries, "change", "changes")) recorded, each sealed to the one before, so none can be edited or removed without it showing."
                     : "Entry \(l.brokenAt ?? 0) doesn’t match its seal. Something changed the data outside Ignitris.")
                    .textStyle(.label).foregroundStyle(l.isIntact ? Theme.muted : Theme.negative).fixedSize(horizontal: false, vertical: true).padding(.top, 6)
                Text("Data fingerprint \(rec.snapshotSHA256.prefix(12))…").font(.system(size: 11.5, design: .monospaced)).foregroundStyle(Theme.muted).padding(.top, 8)
                    .textSelection(.enabled)
            }
            HStack(spacing: 8) {
                Button("Export…") { Exporter.saveLedger(model) }
                Button("Backups") {
                    try? FileManager.default.createDirectory(at: AppModel.backupsDirectory, withIntermediateDirectories: true)
                    NSWorkspace.shared.open(AppModel.backupsDirectory)
                }
            }
            .padding(.top, 12)
        }
    }
}
