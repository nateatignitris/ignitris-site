import SwiftUI
import AppKit
import PDFKit
import UniformTypeIdentifiers
import IgnitrisCore
import IgnitrisStore

/// Files Ignitris writes for people: the report, CSV lists, and the audit trail.
@MainActor
enum Exporter {
    // MARK: Report

    static func reportPDF(_ model: AppModel) -> Data? {
        // A gym that has only just set up has nothing to report until a list has gone out.
        guard let ws = model.workspace, model.canReport else { return nil }
        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: ReportPages.size)
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: &box, [kCGPDFContextTitle as String: "Ignitris report: \(ws.meta.workspace)",
                                                                       kCGPDFContextCreator as String: "Ignitris"] as CFDictionary)
        else { return nil }
        for i in 0..<ReportPages.count {
            let r = ImageRenderer(content: ReportPages.page(i, ws: ws, ledger: model.ledger, record: model.record, vertical: model.vertical)
                .frame(width: ReportPages.size.width, height: ReportPages.size.height))
            r.proposedSize = ProposedViewSize(ReportPages.size)
            ctx.beginPDFPage(nil)
            r.render { _, draw in draw(ctx) }
            ctx.endPDFPage()
        }
        ctx.closePDF()
        return data as Data
    }

    static func saveReportPDF(_ model: AppModel) {
        guard let ws = model.workspace, let pdf = reportPDF(model) else { return }
        save(pdf, name: "Ignitris report - \(ws.meta.workspace) - \(stamp(ws.asOf)).pdf", type: .pdf, model: model,
             done: "Saved the report as a PDF.")
    }

    static func printReport(_ model: AppModel) {
        guard let data = reportPDF(model), let doc = PDFDocument(data: data) else { return }
        let info = NSPrintInfo.shared
        info.topMargin = 0; info.bottomMargin = 0; info.leftMargin = 0; info.rightMargin = 0
        guard let op = doc.printOperation(for: info, scalingMode: .pageScaleToFit, autoRotate: true) else { return }
        op.jobTitle = "Ignitris report"
        if let window = NSApp.keyWindow ?? NSApp.mainWindow {
            op.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
        } else {
            op.run()
        }
    }

    // MARK: CSV

    static func csv(_ rows: [[String]]) -> Data {
        let text = rows.map { $0.map(field).joined(separator: ",") }.joined(separator: "\r\n") + "\r\n"
        return Data(text.utf8)
    }

    /// Quotes a field when it needs it, and stops spreadsheet apps reading text as a formula.
    static func field(_ s: String) -> String {
        var v = s
        if let first = v.first, "=+-@".contains(first), Double(v) == nil { v = "'" + v }
        if v.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) {
            v = "\"" + v.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return v
    }

    static func saveActionsCSV(_ model: AppModel, filter: ActionStatus?) {
        guard let ws = model.workspace else { return }
        let rows = ws.actionRows.filter { filter == nil || $0.status == filter }
        var out = [["Person", "Contact", model.vertical.site.upperFirst, "Program", "Offer", "Cost", "Chance", "Goes out", "Status", "Decision"]]
        for r in rows {
            let rung = r.program.rungs[safe: r.given]
            let decision = r.decision.map { "\($0.approved ? "Approved" : "Declined") by \($0.by)" } ?? (r.approval ?? "")
            out.append([r.person.name, r.person.contact, r.person.club, r.program.name, rung?.label ?? "", rung.map { Format.price($0.cost) } ?? "",
                        Format.pct((r.person.chances[safe: r.given] ?? 0) / 100, 0), r.action.dest, r.status.label, decision])
        }
        let what = filter.map { $0.label.lowercased() } ?? "all"
        save(csv(out), name: "Ignitris \(what) - \(stamp(ws.asOf)).csv", type: .commaSeparatedText, model: model,
             done: "Saved \(Format.plural(rows.count, "row", "rows")) as CSV.")
    }

    static func saveCallList(_ model: AppModel) {
        guard let ws = model.workspace else { return }
        let rows = ws.actionRows.filter { $0.status == .call }
        var out = [["Person", "Phone", model.vertical.site.upperFirst, "Offer to make", "Chance they stay"]]
        for r in rows {
            let rung = r.program.rungs[safe: r.given]
            let offer = (rung?.cost ?? 0) == 0 ? "None: ask why, then confirm the cancel" : (rung?.label ?? "")
            out.append([r.person.name, r.person.contact, r.person.club, offer, Format.pct((r.person.chances[safe: r.given] ?? 0) / 100, 0)])
        }
        save(csv(out), name: "Ignitris call list - \(stamp(ws.asOf)).csv", type: .commaSeparatedText, model: model,
             done: "Saved the call list.")
    }

    // MARK: Audit trail

    static func saveLedger(_ model: AppModel) {
        guard let store = model.store, let rec = model.record, let ws = model.workspace else { return }
        do {
            let data = try store.exportLedger(rec)
            save(data, name: "Ignitris audit trail - \(ws.meta.workspace) - \(stamp(ws.asOf)).jsonl", type: .plainText, model: model,
                 done: "Saved the audit trail.")
        } catch {
            model.problem = Problem(title: "Couldn’t export the audit trail", message: String(describing: error))
        }
    }

    // MARK: Helpers

    private static func stamp(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: d)
    }

    private static func save(_ data: Data, name: String, type: UTType, model: AppModel, done: String) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        panel.allowedContentTypes = [type]
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try data.write(to: url, options: .atomic)
            model.orb(.proud, at: .topBar)
            model.say(done)
        } catch {
            model.problem = Problem(title: "Couldn’t save the file", message: String(describing: error))
        }
    }
}
