import SwiftUI
import Charts
import IgnitrisCore
import IgnitrisStore

/// The results report: two US Letter pages, the same on screen, in the PDF and on paper.
struct ReportView: View {
    @Environment(AppModel.self) private var model
    let ws: Workspace

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: "Report", lede: "A two-page summary to share with owners and managers. It shows the same numbers as the app.",
                       eyebrow: "For owners") {
                HStack(spacing: 10) {
                    Button("Print…") { Exporter.printReport(model) }
                    Button("Export PDF…") { Exporter.saveReportPDF(model) }.buttonStyle(.primaryAction)
                }
                .controlSize(.large)
            }
            .padding(.horizontal, 32).padding(.top, 26).padding(.bottom, 20)
            Rectangle().fill(Theme.line).frame(height: 1)
            ScrollView {
                VStack(spacing: 28) {
                    ForEach(0..<ReportPages.count, id: \.self) { i in
                        ReportPages.page(i, ws: ws, ledger: model.ledger, record: model.record, vertical: model.vertical)
                            .frame(width: ReportPages.size.width, height: ReportPages.size.height)
                            .shadow(color: .black.opacity(0.18), radius: 10, y: 3)
                    }
                }
                .padding(36)
                .frame(maxWidth: .infinity)
            }

        }
    }
}

enum ReportPages {
    static let size = CGSize(width: 612, height: 792)
    static let count = 2

    @MainActor @ViewBuilder
    static func page(_ i: Int, ws: Workspace, ledger: LedgerCheck?, record: WorkspaceRecord?, vertical: Vertical) -> some View {
        switch i {
        case 0: ReportPageOne(ws: ws).environment(\.textScale, 1)
        default: ReportPageTwo(ws: ws, ledger: ledger, record: record).environment(\.textScale, 1)
        }
    }
}

private enum Ink {
    static let text = Color(red: 0.09, green: 0.10, blue: 0.12)
    static let muted = Color(red: 0.38, green: 0.40, blue: 0.45)
    static let rule = Color(red: 0.84, green: 0.85, blue: 0.87)
    static let ember = Color(red: 0.12, green: 0.48, blue: 1.0)
    static let green = Color(red: 0.09, green: 0.47, blue: 0.29)
    static let paper = Color.white
}

/// The logo for paper: flat colours only, because gradients and soft light don't survive printing to PDF.
private struct PrintedMark: View {
    let size: CGFloat
    var body: some View {
        ZStack {
            Circle().fill(Color(red: 0.094, green: 0.467, blue: 0.969))
            HStack(spacing: size * 0.065) {
                Ellipse().fill(Color.white).frame(width: size * 0.195, height: size * 0.335)
                Ellipse().fill(Color.white).frame(width: size * 0.195, height: size * 0.335)
            }
            .offset(y: -size * 0.015)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

private struct PageFrame<Content: View>: View {
    let ws: Workspace
    let number: Int
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                HStack(spacing: 6) {
                    PrintedMark(size: 13)
                    Text("Ignitris").font(.system(size: 11, weight: .semibold))
                }
                Spacer()
                Text("\(ws.meta.workspace) · as of \(Format.dateFull(ws.asOf))").font(.system(size: 9)).foregroundStyle(Ink.muted)
            }
            Rectangle().fill(Ink.rule).frame(height: 0.75).padding(.top, 8).padding(.bottom, 22)
            content
            Spacer(minLength: 0)
            Rectangle().fill(Ink.rule).frame(height: 0.75).padding(.bottom, 8)
            HStack {
                Text("Sample workspace: people and businesses are fictional.").font(.system(size: 8)).foregroundStyle(Ink.muted)
                Spacer()
                Text("Page \(number) of \(ReportPages.count)").font(.system(size: 8)).foregroundStyle(Ink.muted)
            }
        }
        .foregroundStyle(Ink.text)
        .padding(.horizontal, 54).padding(.vertical, 44)
        .frame(width: ReportPages.size.width, height: ReportPages.size.height, alignment: .topLeading)
        .background(Ink.paper)
        .environment(\.colorScheme, .light)
    }
}

private struct PaperMetric: View {
    let label: String, value: String, detail: String
    var tone: Color = Ink.text
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.system(size: 8.5)).foregroundStyle(Ink.muted)
            Text(value).font(.system(size: 17, weight: .medium)).monospacedDigit().foregroundStyle(tone)
            Text(detail.keepAmountsTogether).font(.system(size: 8)).foregroundStyle(Ink.muted).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ReportPageOne: View {
    let ws: Workspace
    var body: some View {
        PageFrame(ws: ws, number: 1) {
            if let intro = ws.programs["intro"], let e = ws.estimate(intro) {
                let clear = ws.clearSince(intro)
                Text("Results report").font(.system(size: 10, weight: .medium)).foregroundStyle(Ink.ember)
                Text("\(intro.name) added \(Format.usdSigned(e.total)) over your current rule")
                    .font(.system(size: 21, weight: .semibold)).fixedSize(horizontal: false, vertical: true).padding(.top, 4)
                Text(summary(intro, e, clear).keepAmountsTogether).font(.system(size: 10)).lineSpacing(2.5).foregroundStyle(Ink.text)
                    .fixedSize(horizontal: false, vertical: true).padding(.top, 10)
                HStack(alignment: .top, spacing: 14) {
                    PaperMetric(label: "Extra value", value: Format.usdSigned(e.total), detail: "Range \(Format.usdSigned(e.lo * e.nt)) to \(Format.usdSigned(e.hi * e.nt))", tone: Ink.green)
                    PaperMetric(label: "Gain per \(intro.person)", value: Format.usdSigned(e.diff, 2), detail: "Range \(Format.usdSigned(e.lo, 2)) to \(Format.usdSigned(e.hi, 2))")
                    PaperMetric(label: intro.success, value: Format.pct(e.ignitris.rate), detail: "Current rule \(Format.pct(e.control.rate))")
                    PaperMetric(label: "Ignitris fee", value: Format.usd(e.fee(share: ws.meta.feeShare)), detail: "\(Format.pct(ws.meta.feeShare, 0)) of the low end")
                }
                .padding(.vertical, 14).padding(.horizontal, 14)
                .background(Color(red: 0.97, green: 0.97, blue: 0.975), in: RoundedRectangle(cornerRadius: 6))
                .padding(.top, 16)
                Text("Gain per \(intro.person), with its 95% range").font(.system(size: 9.5, weight: .semibold)).padding(.top, 18)
                PaperChart(points: ws.series(intro), clear: clear).frame(height: 170).padding(.top, 6)
            }
            Text("All programs").font(.system(size: 11, weight: .semibold)).padding(.top, 20).padding(.bottom, 6)
            VStack(spacing: 0) {
                row("Program", "Stage", "Gain per person", "95% range", head: true)
                ForEach(ws.snapshot.programs) { p in
                    if let e = ws.estimate(p) {
                        row(p.name, ws.stage(p).label, Format.usdSigned(e.diff, 2), "\(Format.usdSigned(e.lo, 2)) to \(Format.usdSigned(e.hi, 2))\(e.isClear ? "" : " (not clear yet)")")
                    } else {
                        row(p.name, ws.stage(p).label, "\(Format.usdSigned(ws.simulate(p).gain, 2)) projected", "Not started")
                    }
                }
            }
        }
    }

    private func summary(_ p: Program, _ e: Estimate, _ clear: Date?) -> String {
        let since = ws.start(p).map { "Since \(Format.day($0)), " } ?? ""
        return "\(since)Ignitris has chosen the intro offer for \(Format.int(e.nt)) \(p.people) and kept \(Format.int(e.nc)) on your current offer as a fair comparison, picked at random. After the cost of offers, each \(p.person) Ignitris decided for was worth \(Format.usdSigned(e.diff, 2)) more (95% range \(Format.usdSigned(e.lo, 2)) to \(Format.usdSigned(e.hi, 2))).\(clear.map { " The whole range has been above zero since \(Format.day($0)), so the result is proven." } ?? "")"
    }

    private func row(_ a: String, _ b: String, _ c: String, _ d: String, head: Bool = false) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text(a).frame(width: 130, alignment: .leading)
                Text(b).frame(width: 80, alignment: .leading)
                Text(c).frame(width: 110, alignment: .trailing)
                Text(d.keepAmountsTogether).frame(maxWidth: .infinity, alignment: .trailing)
            }
            .font(.system(size: head ? 8.5 : 9.5, weight: head ? .regular : .regular)).monospacedDigit()
            .foregroundStyle(head ? Ink.muted : Ink.text)
            .padding(.vertical, 6)
            Rectangle().fill(Ink.rule).frame(height: 0.5)
        }
    }
}

private struct PaperChart: View {
    let points: [(date: Date, estimate: Estimate)]
    let clear: Date?
    var body: some View {
        Chart {
            ForEach(points, id: \.date) { p in
                AreaMark(x: .value("Day", p.date), yStart: .value("Low", p.estimate.lo), yEnd: .value("High", p.estimate.hi))
                    .foregroundStyle(Ink.ember.opacity(0.16)).interpolationMethod(.monotone)
            }
            ForEach(points, id: \.date) { p in
                LineMark(x: .value("Day", p.date), y: .value("Gain", p.estimate.diff))
                    .foregroundStyle(Ink.ember).lineStyle(StrokeStyle(lineWidth: 1.6)).interpolationMethod(.monotone)
            }
            RuleMark(y: .value("Zero", 0)).foregroundStyle(Ink.muted).lineStyle(StrokeStyle(lineWidth: 0.6, dash: [3, 3]))
            if let clear {
                RuleMark(x: .value("Clear", clear)).foregroundStyle(Ink.green.opacity(0.7)).lineStyle(StrokeStyle(lineWidth: 0.8))
                    .annotation(position: .top, alignment: .leading) { Text("Clear since \(Format.day(clear))").font(.system(size: 7.5)).foregroundStyle(Ink.green) }
            }
        }
        .chartYAxis { AxisMarks(position: .leading) { v in AxisGridLine().foregroundStyle(Ink.rule); AxisValueLabel { if let d = v.as(Double.self) { Text(Format.usdSigned(d)).font(.system(size: 7.5)).foregroundStyle(Ink.muted) } } } }
        .chartXAxis { AxisMarks(values: .automatic(desiredCount: 6)) { v in AxisValueLabel { if let d = v.as(Date.self) { Text(Format.day(d)).font(.system(size: 7.5)).foregroundStyle(Ink.muted) } } } }
        .chartXScale(range: .plotDimension(startPadding: 2, endPadding: 22))
    }
}

private struct ReportPageTwo: View {
    let ws: Workspace
    let ledger: LedgerCheck?
    let record: WorkspaceRecord?

    var body: some View {
        PageFrame(ws: ws, number: 2) {
            heading("How the result is measured")
            para("Every \(ws.programs["intro"]?.person ?? "person") is placed at random, the moment they arrive, either in the group Ignitris decides for or in a comparison group that keeps your current rule. Because the split is random, the two groups are alike in every way except the offer, so the difference between them is what Ignitris added.")
            para("Each person counts as the value of a success minus the cost of the offer they were given, or nothing if they didn’t succeed. Only people whose deadline has passed are counted, so nothing still in play moves the result. The 95% range is the usual statistical margin: a result is proven once the whole range is above zero.")

            if let intro = ws.programs["intro"], let e = ws.estimate(intro) {
                heading("The fee")
                para("Ignitris charges \(Format.pct(ws.meta.feeShare, 0)) of the low end of the range, and nothing while the range includes zero. For \(intro.name.lowercased()): \(Format.pct(ws.meta.feeShare, 0)) × \(Format.usdSigned(e.lo, 2)) × \(Format.int(e.nt)) \(intro.people) = \(Format.usd(e.fee(share: ws.meta.feeShare))).")
            }

            if let fair = ws.programs["intro"]?.fairness {
                heading("Fairness")
                para("Age is never used to decide; it is kept only to check this. Offers and results are close across every age band: average offer \(range(fair.map(\.avgOffer), usd: true)), joined \(range(fair.map(\.rate), usd: false)).")
            }

            heading("Changes this period")
            let log = ws.snapshot.programs.flatMap { ws.changes($0) }.sorted { $0.at > $1.at }.prefix(7)
            VStack(alignment: .leading, spacing: 5) {
                ForEach(Array(log), id: \.id) { e in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(Format.dayYear(e.at)).font(.system(size: 8.5)).foregroundStyle(Ink.muted).frame(width: 74, alignment: .leading)
                        Text("\(e.what) (\(e.who))".keepAmountsTogether).font(.system(size: 9)).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(.bottom, 12)

            heading("Audit")
            if let ledger, let record {
                para("Every approval, change of offer and setting is recorded in a ledger where each entry is sealed to the one before it with SHA-256. \(ledger.isIntact ? "The ledger was checked when this report was made and is intact (\(Format.plural(ledger.entries, "entry", "entries")))." : "The ledger did NOT pass its check: entry \(ledger.brokenAt ?? 0) has been altered.")")
                VStack(alignment: .leading, spacing: 3) {
                    Text("Data fingerprint  \(record.snapshotSHA256)")
                    Text("Ledger seal         \(ledger.head)")
                }
                .font(.system(size: 7, design: .monospaced)).foregroundStyle(Ink.muted)
            }
        }
    }

    private func range(_ v: [Double], usd: Bool) -> String {
        guard let lo = v.min(), let hi = v.max() else { return "—" }
        return usd ? "\(Format.usd(lo, 2)) to \(Format.usd(hi, 2))" : "\(Format.pct(lo)) to \(Format.pct(hi))"
    }

    private func heading(_ s: String) -> some View {
        Text(s).font(.system(size: 11, weight: .semibold)).padding(.bottom, 5)
    }
    private func para(_ s: String) -> some View {
        Text(s.keepAmountsTogether).font(.system(size: 9.5)).lineSpacing(2.5).fixedSize(horizontal: false, vertical: true).padding(.bottom, 12)
    }
}
