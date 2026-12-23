import SwiftUI
import IgnitrisCore
import UniformTypeIdentifiers

// Locations brought in as a list: a spreadsheet's location column, or a column pasted. The fallback when the finder
// (LocationFinder.swift) can't find a gym's locations, or the owner would rather use their own list.
struct ClubPicker: View {
    @Binding var setup: GymSetup
    @Environment(\.dismiss) private var dismiss
    @State private var names = [String]()
    @State private var selected = Set<String>()
    @State private var filter = ""
    @State private var notice = ""
    @State private var picking = false

    var body: some View {
        let matches = names.filter { filter.isEmpty || $0.localizedCaseInsensitiveContains(filter) }
        VStack(alignment: .leading, spacing: 14) {
            Text("Choose your locations").font(.title2.bold())
            Text("Only add locations you manage. Use the names from your member records whenever possible.")
                .foregroundStyle(.secondary)
            HStack {
                Button("Open CSV or Excel…") { picking = true }
                Button("Paste a column") {
                    let lines = NSPasteboard.general.string(forType: .string) ?? ""
                    review(lines.split(whereSeparator: { $0.isNewline }).map { String($0).components(separatedBy: "\t") })
                }
            }
            Text("Use one column of unique location names, or a file with a Location column.").font(.callout)
            if !notice.isEmpty { Text(notice).foregroundStyle(.secondary) }
            TextField("Filter by name, city or state", text: $filter).textFieldStyle(.roundedBorder)
            HStack {
                Text("\(matches.count) shown").monospacedDigit()
                Spacer()
                Button(filter.isEmpty ? "Select all" : "Select matches") { selected.formUnion(matches) }
                Button("Clear shown") { selected.subtract(matches) }
            }
            List(matches, id: \.self) { name in
                Toggle(name, isOn: Binding(get: { selected.contains(name) }, set: { on in
                    if on { selected.insert(name) } else { selected.remove(name) }
                })).toggleStyle(.checkbox)
            }
            HStack {
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Add \(selected.count) locations") {
                    var copy = setup
                    copy.addClubs(names.filter(selected.contains))
                    setup = copy
                    dismiss()
                }.buttonStyle(.borderedProminent).disabled(selected.isEmpty)
            }
        }
        .padding(24).frame(width: 560, height: 570)
        .fileImporter(isPresented: $picking, allowedContentTypes: [.commaSeparatedText, .plainText, UTType(filenameExtension: "xlsx")!]) { result in
            guard case .success(let url) = result else { return }
            let granted = url.startAccessingSecurityScopedResource()
            defer { if granted { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                if Spreadsheet.kind(data) == .xlsx { review(try Spreadsheet.xlsxRows(data)) }
                else { review(CSV.parse(CSV.text(from: data) ?? "")) }
            } catch { notice = "Couldn’t read that file. Try pasting the location column." }
        }
    }

    private func review(_ rows: [[String]]) {
        let labels = ["location", "location name", "home location", "club", "club name", "home club", "gym", "gym name", "studio", "branch"]
        let index = rows.first?.firstIndex { labels.contains($0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) }
        guard index != nil || rows.allSatisfy({ $0.count == 1 }) else {
            show([], source: "Paste just the location column, or add a Location header.")
            return
        }
        let col = index ?? 0
        show(rows.dropFirst(index == nil ? 0 : 1).compactMap { $0.indices.contains(col) ? $0[col] : nil }, source: "Your list")
    }

    private func show(_ input: [String], source: String) {
        names = ClubList.unique(input, excluding: setup.locations)
        selected = []
        filter = ""
        notice = "\(source) · \(names.count) new · \(input.count - names.count) skipped (blank, repeated or already added)"
    }
}
