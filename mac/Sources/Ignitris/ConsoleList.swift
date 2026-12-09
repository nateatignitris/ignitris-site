import SwiftUI
import AppKit
import IgnitrisCore

// ConsoleList: the one list in Ignitris. People, Approvals and Members all use it, so a list looks and behaves the
// same wherever it is: wide-capital headings that sort, glass rows, one selection, the same keys.
//
//     private enum Col { case name, plan, visits }
//     @State private var sort = [KeyPathComparator(\Member.name)]
//     @State private var picked: Member.ID?
//     @Environment(\.textScale) private var scale
//
//     ConsoleList(shown, columns: [                      // `shown` is already filtered and sorted(using: sort)
//         ConsoleColumn(Col.name, "Name", width: .flexible(min: 150 * scale), sort: KeyPathComparator(\.name)),
//         ConsoleColumn(.plan, "Membership", width: .fixed(110 * scale), sort: KeyPathComparator(\.plan), foldsInto: .name),
//         ConsoleColumn(.visits, "Visits", width: .fixed(70 * scale), alignment: .trailing, sort: KeyPathComparator(\.visits)),
//     ], selection: $picked, sort: $sort, label: "Members",
//        rowLabel: { "\($0.name). \($0.plan). \($0.visits) visits." }) { member, cell in
//         switch cell.column {
//         case .name: Text(member.name).textStyle(.bodyStrong).foregroundStyle(Theme.text).lineLimit(2)
//         case .plan: Text(member.plan).textStyle(cell.folded ? .small : .body).foregroundStyle(Theme.muted).lineLimit(1)
//         case .visits: Text(Format.int(Double(member.visits))).textStyle(.body).foregroundStyle(Theme.text)
//         }
//     }
//     .onOpen { show($0) }                                      // double-click and Return
//     .rowMenu { m in Button("Show \(m.name)") { show(m) } }    // right-click, and VoiceOver's actions
//     .emptyState { Text("No members match").textStyle(.title).foregroundStyle(Theme.text) }
//     .footer { Text(Format.plural(shown.count, "member", "members")).eyebrow() }
//
// What to know:
//  • You own the rows and their order. A click on a heading only writes to `sort`; sort the rows yourself, and
//    keep the sorted array (in @State or a cache) rather than building it on every pass of `body`. The list does
//    no work in proportion to the number of rows when the selection or the pointer moves, as long as it is
//    handed the same array.
//  • Widths are in points. Multiply by the textScale environment value for anything that holds words.
//  • When the columns can't all fit, a column with `foldsInto` gives up its own column and is drawn under the
//    one it names (lowest `foldOrder` first, then from the right). Its heading moves under that heading too. The
//    cell is told with `cell.folded`, so it can draw a smaller version. Nothing is ever dropped.
//  • The list has the card, the focus ring and the scrolling. It fills the room it is given.
//  • Keys, when the list has focus: Up, Down, Home, End, Page Up, Page Down, Option-Up and Option-Down move the
//    selection; Return opens; typing letters jumps to the first row whose `rowLabel` starts with them.
//  • A selection that is not in `rows` is cleared, so it never points at a row that has gone. Don't show the list
//    with an empty array while the real rows are still loading.
//  • It reads nothing from AppModel: everything it shows is passed in.

// MARK: Columns

/// How wide a column is, in points.
enum ConsoleColumnWidth: Equatable {
    case fixed(CGFloat)
    /// Shares out the room left over by `weight`, never under `min` and never over `max`.
    case flexible(min: CGFloat, max: CGFloat = .infinity, weight: CGFloat = 1)

    fileprivate var least: CGFloat {
        switch self {
        case .fixed(let w): w
        case .flexible(let min, _, _): min
        }
    }
    fileprivate var most: CGFloat {
        switch self {
        case .fixed(let w): w
        case .flexible(let min, let max, _): Swift.max(min, max)
        }
    }
    fileprivate var weight: CGFloat {
        switch self {
        case .fixed: 0
        case .flexible(_, _, let weight): Swift.max(weight, 0)
        }
    }
}

/// One column of a ConsoleList. `ID` is usually a small enum of the screen's own.
struct ConsoleColumn<Row, ID: Hashable> {
    let id: ID
    var title: String
    var width: ConsoleColumnWidth
    /// Where the heading and the cell sit in the column.
    var alignment: HorizontalAlignment
    /// Set to let the heading sort. The first click uses this comparator as it is; the next turns it round.
    var sort: KeyPathComparator<Row>?
    /// The column this one is drawn under when the list is too narrow for it to have a column of its own.
    var foldsInto: ID?
    /// Which column folds first when room runs out: the lowest. Ties fold from the right.
    var foldOrder: Int

    init(_ id: ID, _ title: String, width: ConsoleColumnWidth, alignment: HorizontalAlignment = .leading,
         sort: KeyPathComparator<Row>? = nil, foldsInto: ID? = nil, foldOrder: Int = 0) {
        self.id = id
        self.title = title
        self.width = width
        self.alignment = alignment
        self.sort = sort
        self.foldsInto = foldsInto
        self.foldOrder = foldOrder
    }
}

/// What a cell is told about where it is being drawn.
struct ConsoleCell<ID: Hashable> {
    let column: ID
    /// The room the cell has, in points: its column's width, or the width of the column it is folded under.
    let width: CGFloat
    /// True when the column has no room of its own and the cell is drawn as a line under another column.
    let folded: Bool
    /// The columns that are folded under this one right now.
    let holds: Set<ID>
}

// MARK: The list

struct ConsoleList<Row: Identifiable, ID: Hashable, Cell: View>: View {
    private let rows: [Row]
    private let columns: [ConsoleColumn<Row, ID>]
    private let selection: Binding<Row.ID?>?
    private let sort: Binding<[KeyPathComparator<Row>]>?
    private let label: String
    private let rowLabel: (Row) -> String
    private let cell: (Row, ConsoleCell<ID>) -> Cell
    private var open: ((Row) -> Void)?
    private var menu: ((Row) -> AnyView)?
    private var banner: AnyView?
    private var empty: AnyView?
    private var footer: AnyView?
    private var scope: AnyHashable?

    /// The selection, when the screen keeps none of its own: the keys still need somewhere to be.
    @State private var own: Row.ID?
    /// Where the selected row is in `rows`, when that is known.
    @State private var cursor: Int?
    @State private var memo = ConsoleListMemo<Row>()
    /// The width a standing scroll bar takes from the rows; 0 when bars only show while scrolling.
    @State private var gutter: CGFloat = 0
    @FocusState private var focused: Bool
    @Environment(\.controlActiveState) private var window

    /// - Parameters:
    ///   - rows: what to list, already filtered and sorted.
    ///   - selection: the one selected row. Leave it out and the list keeps its own.
    ///   - sort: written when a heading is clicked. Leave it out and no heading sorts.
    ///   - label: what VoiceOver calls the list ("People").
    ///   - rowLabel: what VoiceOver reads for a row, built from the row's data and starting with its name.
    ///   - cell: what to draw for one row in one column.
    init(_ rows: [Row], columns: [ConsoleColumn<Row, ID>], selection: Binding<Row.ID?>? = nil,
         sort: Binding<[KeyPathComparator<Row>]>? = nil, label: String, rowLabel: @escaping (Row) -> String,
         @ViewBuilder cell: @escaping (Row, ConsoleCell<ID>) -> Cell) {
        self.rows = rows
        self.columns = columns
        self.selection = selection
        self.sort = sort
        self.label = label
        self.rowLabel = rowLabel
        self.cell = cell
    }

    /// What a double-click on a row, or Return, does.
    func onOpen(_ action: @escaping (Row) -> Void) -> ConsoleList {
        var list = self
        list.open = action
        return list
    }

    /// Buttons for a row's right-click menu. VoiceOver is offered the same buttons as the row's actions, so
    /// anything a cell can do with a click (Approve, Decline) belongs here too.
    func rowMenu<Menu: View>(@ViewBuilder _ menu: @escaping (Row) -> Menu) -> ConsoleList {
        var list = self
        list.menu = { AnyView(menu($0)) }
        return list
    }

    /// What the rows were chosen by (the filters and the search). When it changes the list starts again from
    /// the top, unless the picked row is still listed: then that row is brought into view.
    func scope<Key: Hashable>(_ key: Key) -> ConsoleList {
        var list = self
        list.scope = AnyHashable(key)
        return list
    }

    /// A strip inside the card, above the headings.
    func banner<Banner: View>(@ViewBuilder _ banner: () -> Banner) -> ConsoleList {
        var list = self
        list.banner = AnyView(banner())
        return list
    }

    /// Shown in place of the headings and rows when there are no rows.
    func emptyState<Empty: View>(@ViewBuilder _ empty: () -> Empty) -> ConsoleList {
        var list = self
        list.empty = AnyView(empty())
        return list
    }

    /// A line that stays at the foot of the card, under the rows: a count, say.
    func footer<Footer: View>(@ViewBuilder _ footer: () -> Footer) -> ConsoleList {
        var list = self
        list.footer = AnyView(footer())
        return list
    }

    // MARK: Body

    var body: some View {
        let picked = self.picked
        // A whole number that only changes when the list is handed a different array.
        let generation = memo.note(rows)
        // The same 15 as .panel() below, so the clip, the edge and the focus ring are one curve.
        let card = RoundedRectangle(cornerRadius: 15, style: .continuous)
        GeometryReader { geo in
            // With scroll bars set to always show (or a mouse plugged in), the bar takes about 15 points from the
            // rows but not from the headings: the columns are fitted to what the rows really have, and the
            // headings stop where the rows stop, so every heading stays over its column.
            let layout = ConsoleListLayout.fit(columns, width: geo.size.width - gutter - ConsoleListMetrics.pad * 2)
            VStack(spacing: 0) {
                if let banner {
                    banner
                    hairline
                }
                if rows.isEmpty {
                    Group { if let empty { empty } }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ConsoleListHeader(columns: columns, layout: layout, sorted: sort?.wrappedValue.first,
                                      sorts: sort != nil, toggle: toggle)
                        .padding(.trailing, gutter)
                    hairline
                    scroller(layout, picked: picked, width: geo.size.width)
                }
                if let footer {
                    hairline
                    footer
                        .padding(.horizontal, ConsoleListMetrics.pad).padding(.vertical, 9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.fg.opacity(0.022))
                }
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .clipShape(card)
        .panel()
        .overlay {
            // The list has the keys: a plain white edge, as on a field with the cursor in it. Only in the window
            // that has the keyboard.
            if (focused && window == .key) || ConsoleListMetrics.showsFocus {
                card.strokeBorder(Color.fg.opacity(0.62), lineWidth: 1.25)
                    .background(RoundedRectangle(cornerRadius: 17, style: .continuous).stroke(Color.fg.opacity(0.1), lineWidth: 3).padding(-2))
                    .allowsHitTesting(false)
            }
        }
        .contentShape(card)
        .focusable(!rows.isEmpty, interactions: .edit)
        .focused($focused)
        .focusEffectDisabled()
        .onKeyPress(keys: [.upArrow, .downArrow, .home, .end, .pageUp, .pageDown, .return]) { key($0) }
        .onKeyPress(characters: .alphanumerics, phases: .down) { find($0) }
        .onChange(of: generation, initial: true) { settle() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(label), \(Format.plural(rows.count, "row", "rows"))")
        .accessibilityRotor("Rows") {
            // Every row, not only the ones that have been drawn so far.
            ForEach(ConsoleListNumbered(rows: rows)) { item in
                AccessibilityRotorEntry(Text(rowLabel(item.row)), id: item.id)
            }
        }
    }

    private var hairline: some View { Rectangle().fill(Theme.line).frame(height: 1) }

    private func scroller(_ layout: ConsoleListLayout<ID>, picked: Row.ID?, width: CGFloat) -> some View {
        // The row above the selected one drops its rule, so nothing runs along the top of the glass.
        let at = picked == nil ? nil : cursor.flatMap { $0 < rows.count && rows[$0].id == picked ? $0 : nil }
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    // One view for each row, so the stack can count and place rows it has not built.
                    ForEach(ConsoleListNumbered(rows: rows)) { item in
                        ConsoleListRow(row: item.row, index: item.index, count: rows.count, columns: columns, layout: layout,
                                       selected: item.id == picked, ruled: item.index + 1 < rows.count && item.index + 1 != at,
                                       label: rowLabel, cell: cell, tap: tapped, open: open, menu: menu, memo: memo)
                    }
                }
                // What a standing scroll bar takes from the rows (nothing, when bars only show while scrolling).
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { rowsWidth in
                    let taken = max(0, (width - rowsWidth).rounded())
                    if taken != gutter { gutter = taken }
                }
            }
            // Margins of the scroll view, not padding on the rows: a jump to the first row then leaves the list
            // exactly where it rests, instead of 4 points up. The foot margin is the height of the fade below, so
            // the last row of all is read at full strength.
            .contentMargins(.top, 4, for: .scrollContent)
            .contentMargins(.bottom, ConsoleListMetrics.fade, for: .scrollContent)
            .scrollContentBackground(.hidden)
            // The window cuts the list wherever it happens to: the last points fade out, so a row cut through
            // its second line reads as "more below" and no rule is left lying along the card's edge.
            .footFade(ConsoleListMetrics.fade)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { memo.viewport = $0 }
            .onChange(of: picked) { _, id in
                // Picked with the keys, or from outside the list (a plot, another screen): bring it into view.
                if id != nil, let i = settle() { reveal(i, with: proxy) }
            }
            .onChange(of: scope) { _, _ in
                if let i = settle() { reveal(i, with: proxy) }
                else if let first = rows.first { proxy.scrollTo(first.id, anchor: .top) }
            }
            .task {
                // Opened with someone already picked.
                if let i = settle() { reveal(i, with: proxy) }
            }
        }
    }

    // MARK: Selection

    private var picked: Row.ID? { selection?.wrappedValue ?? own }

    private func pick(_ id: Row.ID?) {
        if let selection { selection.wrappedValue = id } else { own = id }
    }

    /// Where the selected row is. No search when the list itself made the selection.
    private func place() -> Int? {
        guard let id = picked else { return nil }
        if let cursor, cursor < rows.count, rows[cursor].id == id { return cursor }
        return rows.firstIndex { $0.id == id }
    }

    /// Makes the selection and the rows agree: a selection that is not in the rows is cleared. Runs when the
    /// list is handed different rows and when the selection changes. Gives the selected row's place, if any.
    @discardableResult private func settle() -> Int? {
        guard picked != nil else {
            if cursor != nil { cursor = nil }
            return nil
        }
        if let i = place() {
            if cursor != i { cursor = i }
            return i
        }
        cursor = nil
        pick(nil)
        return nil
    }

    /// Scrolls the selected row into view. A row that is on screen, or next to one that is, moves the list no
    /// further than it must: a click, or a step with an arrow key. Anything further off is a jump (Page Down, End,
    /// typing a name, a pick from outside the list) and sets the row in the middle with its neighbours round it.
    /// The jump is made by putting an earlier row at the top: SwiftUI builds the rows for where it first aims, and
    /// aiming a far row at the middle or the foot of the list leaves a gap above it until the next scroll.
    private func reveal(_ index: Int, with proxy: ScrollViewProxy) {
        let near = (max(index - 1, 0)...min(index + 1, rows.count - 1)).contains { memo.live.contains(rows[$0].id) }
        if near {
            proxy.scrollTo(rows[index].id)
        } else {
            proxy.scrollTo(rows[max(index - memo.page / 2, 0)].id, anchor: .top)
        }
    }

    private func tapped(_ row: Row, _ index: Int) {
        let now = ProcessInfo.processInfo.systemUptime
        let twice = memo.lastTap.map { $0.id == row.id && now - $0.at < NSEvent.doubleClickInterval } ?? false
        memo.lastTap = twice ? nil : (row.id, now)
        cursor = index
        pick(row.id)
        focused = true
        if twice { open?(row) }
    }

    private func toggle(_ column: ConsoleColumn<Row, ID>) {
        guard let sort, let by = column.sort else { return }
        var order = sort.wrappedValue
        if let first = order.first, first.keyPath == by.keyPath {
            order[0].order = first.order == .forward ? .reverse : .forward
        } else {
            order = [by] + order.filter { $0.keyPath != by.keyPath }
        }
        sort.wrappedValue = order
        focused = true
    }

    // MARK: Keys

    private enum Move { case first, last, by(Int) }

    private func key(_ press: KeyPress) -> KeyPress.Result {
        guard !rows.isEmpty, press.modifiers.isDisjoint(with: [.command, .control]) else { return .ignored }
        let ends = press.modifiers.contains(.option)
        switch press.key {
        case .downArrow: move(ends ? .last : .by(1))
        case .upArrow: move(ends ? .first : .by(-1))
        case .home: move(.first)
        case .end: move(.last)
        case .pageDown: move(.by(memo.page))
        case .pageUp: move(.by(-memo.page))
        case .return:
            guard let open, let i = place() else { return .ignored }
            open(rows[i])
        default: return .ignored
        }
        return .handled
    }

    private func move(_ to: Move) {
        let last = rows.count - 1
        let next: Int
        switch to {
        case .first: next = 0
        case .last: next = last
        case .by(let n): next = place().map { min(max($0 + n, 0), last) } ?? (n > 0 ? 0 : last)
        }
        cursor = next
        // A held key must not start an animation for every row it passes.
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { pick(rows[next].id) }
    }

    /// Letters typed quickly one after another jump to the first row that starts with them.
    private func find(_ press: KeyPress) -> KeyPress.Result {
        guard !rows.isEmpty, press.modifiers.isDisjoint(with: [.command, .control, .option]) else { return .ignored }
        let now = ProcessInfo.processInfo.systemUptime
        if now - memo.typedAt > 1 { memo.typed = "" }
        memo.typed += press.characters
        memo.typedAt = now
        let typed = memo.typed
        if let i = rows.firstIndex(where: { rowLabel($0).range(of: typed, options: [.anchored, .caseInsensitive, .diacriticInsensitive]) != nil }) {
            cursor = i
            pick(rows[i].id)
        }
        return .handled
    }
}

// MARK: The pieces

private enum ConsoleListMetrics {
    /// From the edge of the card to the first and last column.
    static let pad: CGFloat = 14
    /// Between columns.
    static let gap: CGFloat = 12
    /// How much of the foot of the rows fades out.
    static let fade: CGFloat = 22

    /// `--list-focus` draws the focus edge in a snapshot, where no window ever has the keys.
    #if DEBUG
    static let showsFocus = CommandLine.arguments.contains("--list-focus")
    /// `--list-hover` draws the third row as it looks under the pointer.
    static let showsHover = CommandLine.arguments.contains("--list-hover")
    #else
    static let showsFocus = false
    static let showsHover = false
    #endif
}

/// What the list remembers between passes that must not redraw anything when it changes.
@MainActor
private final class ConsoleListMemo<Row: Identifiable> {
    /// The array last handed in. Holding it keeps its storage alive, so "same storage" below can only mean
    /// "same rows".
    private var held: [Row] = []
    private var generation = 0
    var lastTap: (id: Row.ID, at: TimeInterval)?
    /// The rows the list has built: those on screen, more or less.
    var live: Set<Row.ID> = []
    var typed = ""
    var typedAt: TimeInterval = 0
    var viewport: CGFloat = 480
    var rowHeight: CGFloat = 58

    nonisolated init() {}

    /// A number that goes up each time the rows are a different array from the last. Constant time.
    func note(_ rows: [Row]) -> Int {
        let same = held.count == rows.count && held.withUnsafeBufferPointer { a in
            rows.withUnsafeBufferPointer { b in a.baseAddress == b.baseAddress }
        }
        if !same {
            held = rows
            generation &+= 1
        }
        return generation
    }

    /// How many rows Page Up and Page Down move by: one less than fit, so the last one seen stays in sight.
    var page: Int { max(1, Int(viewport / max(rowHeight, 24)) - 1) }
}

/// The rows with their place in the list, made as they are asked for: nothing is copied or counted up front.
private struct ConsoleListNumbered<Row: Identifiable>: RandomAccessCollection {
    struct Item: Identifiable {
        let index: Int
        let row: Row
        var id: Row.ID { row.id }
    }
    let rows: [Row]
    var startIndex: Int { 0 }
    var endIndex: Int { rows.count }
    var indices: Range<Int> { 0..<rows.count }
    func index(after i: Int) -> Int { i + 1 }
    func index(before i: Int) -> Int { i - 1 }
    func index(_ i: Int, offsetBy n: Int) -> Int { i + n }
    func distance(from start: Int, to end: Int) -> Int { end - start }
    subscript(i: Int) -> Item { Item(index: i, row: rows[i]) }
}

/// Which columns have a column of their own, how wide each is, and what is folded under it.
private struct ConsoleListLayout<ID: Hashable>: Equatable {
    struct Slot: Identifiable, Equatable {
        /// The column's place in the list's columns.
        let column: Int
        let width: CGFloat
        /// The columns drawn under this one, in their own order.
        let folded: [Int]
        let holds: Set<ID>
        var id: Int { column }
    }
    var slots: [Slot]

    static func fit<Row>(_ columns: [ConsoleColumn<Row, ID>], width: CGFloat) -> ConsoleListLayout {
        let n = columns.count
        let gap = ConsoleListMetrics.gap
        guard n > 0 else { return ConsoleListLayout(slots: []) }
        let places = Dictionary(columns.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
        var folded = [Bool](repeating: false, count: n)

        // The column a folded one ends up under: follow `foldsInto` to the first column that still stands.
        func host(of i: Int) -> Int? {
            var at = i
            for _ in 0..<n {
                guard let into = columns[at].foldsInto, let j = places[into], j != i else { return nil }
                if !folded[j] { return j }
                at = j
            }
            return nil
        }
        func standing() -> [Int] { (0..<n).filter { !folded[$0] } }
        func held(by i: Int) -> [Int] { (0..<n).filter { folded[$0] && host(of: $0) == i } }
        // A column is never narrower than the widest thing folded under it needs.
        func least(_ i: Int) -> CGFloat { held(by: i).reduce(columns[i].width.least) { max($0, columns[$1].width.least) } }
        func need(_ cols: [Int]) -> CGFloat { cols.reduce(0) { $0 + least($1) } + gap * CGFloat(max(cols.count - 1, 0)) }

        // Fold one column at a time until the rest fit.
        while need(standing()) > width {
            let able = standing().filter { host(of: $0) != nil }
            guard let next = able.min(by: { (columns[$0].foldOrder, -$0) < (columns[$1].foldOrder, -$1) }) else { break }
            folded[next] = true
        }

        let cols = standing()
        var widths = cols.map(least)
        var spare = width - need(cols)
        if spare > 0 {
            // Share out what is left among the columns that stretch, until each has all it will take.
            var open = cols.indices.filter { columns[cols[$0]].width.weight > 0 && widths[$0] < columns[cols[$0]].width.most }
            while spare > 0.5, !open.isEmpty {
                let total = open.reduce(CGFloat(0)) { $0 + columns[cols[$1]].width.weight }
                var given: CGFloat = 0
                for k in open {
                    let add = min(spare * columns[cols[k]].width.weight / total, columns[cols[k]].width.most - widths[k])
                    widths[k] += add
                    given += add
                }
                spare -= given
                open = open.filter { widths[$0] < columns[cols[$0]].width.most - 0.01 }
                if given < 0.01 { break }
            }
        } else if spare < 0 {
            // Narrower than everything folded can stand: every column gives way a little. None is dropped.
            let room = max(width - gap * CGFloat(cols.count - 1), CGFloat(cols.count) * 24)
            let all = widths.reduce(0, +)
            if all > 0 { widths = widths.map { $0 * room / all } }
        }
        return ConsoleListLayout(slots: zip(cols, widths).map { i, w in
            let under = held(by: i)
            return Slot(column: i, width: w.rounded(.down), folded: under, holds: Set(under.map { columns[$0].id }))
        })
    }
}

/// The headings: wide capitals that sort. A folded column's heading follows the heading it is folded into, on the
/// same line when there is room and under it when there is not, so every heading that sorts can still be reached
/// and the second line of a row is named.
private struct ConsoleListHeader<Row, ID: Hashable>: View {
    let columns: [ConsoleColumn<Row, ID>]
    let layout: ConsoleListLayout<ID>
    let sorted: KeyPathComparator<Row>?
    let sorts: Bool
    let toggle: (ConsoleColumn<Row, ID>) -> Void
    @Environment(\.textScale) private var scale

    var body: some View {
        HStack(alignment: .top, spacing: ConsoleListMetrics.gap) {
            ForEach(layout.slots) { slot in
                let column = columns[slot.column]
                ConsoleFoldFlow(alignment: column.alignment, gap: 9 + 8 * scale, lineSpacing: 5) {
                    heading(column, lead: true)
                    ForEach(slot.folded, id: \.self) { i in
                        ConsoleFoldDot()
                        heading(columns[i], lead: false)
                    }
                }
                .frame(width: slot.width, alignment: Alignment(horizontal: column.alignment, vertical: .top))
            }
        }
        .padding(.horizontal, ConsoleListMetrics.pad).padding(.vertical, 12)
        .frame(maxWidth: .infinity, minHeight: 26 + 14 * scale, alignment: .leading)
        .background(Color.fg.opacity(0.022))
    }

    private func heading(_ column: ConsoleColumn<Row, ID>, lead: Bool) -> ConsoleListHeading {
        let order = sorted.flatMap { first in column.sort.flatMap { $0.keyPath == first.keyPath ? first.order : nil } }
        return ConsoleListHeading(title: column.title, order: order, lead: lead,
                                  action: sorts && column.sort != nil ? { toggle(column) } : nil)
    }
}

private struct ConsoleListHeading: View {
    let title: String
    /// Set when the list is in this column's order.
    let order: SortOrder?
    /// A column's own heading. Headings folded under it are a step quieter.
    let lead: Bool
    let action: (() -> Void)?
    @State private var hover = false
    @Environment(\.textScale) private var scale

    var body: some View {
        if let action {
            Button(action: action) {
                // A taller target than the words themselves, without moving them.
                words.padding(.vertical, 6).contentShape(Rectangle()).padding(.vertical, -6)
            }
            .buttonStyle(.plain)
            .onHover { hover = $0 }
            .help("Sort by \(title.lowerFirst)")
            .accessibilityLabel(title)
            .accessibilityValue(order == nil ? "Not sorted" : order == .forward ? "Sorted, lowest first" : "Sorted, highest first")
            .accessibilityHint("Sorts the list by \(title.lowerFirst)")
            .accessibilityAddTraits(.isHeader)
        } else {
            words.accessibilityAddTraits(.isHeader)
        }
    }

    private var words: some View {
        HStack(spacing: 5) {
            Text(title).eyebrow(order != nil || hover ? Theme.text : lead ? Theme.text.opacity(0.78) : Theme.muted)
                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            if let order {
                Glyph(order == .forward ? "chevron.up" : "chevron.down", size: 7.5 * scale).foregroundStyle(Theme.text)
                    .accessibilityHidden(true)
            }
        }
    }
}

/// One row: a cell for each column that stands, with whatever is folded under it. It is handed everything it
/// shows; the pointer resting on it redraws this row and no other.
private struct ConsoleListRow<Row: Identifiable, ID: Hashable, Cell: View>: View {
    let row: Row
    let index: Int
    let count: Int
    let columns: [ConsoleColumn<Row, ID>]
    let layout: ConsoleListLayout<ID>
    let selected: Bool
    /// Whether a hairline is ruled under the row.
    let ruled: Bool
    let label: (Row) -> String
    let cell: (Row, ConsoleCell<ID>) -> Cell
    let tap: (Row, Int) -> Void
    let open: ((Row) -> Void)?
    let menu: ((Row) -> AnyView)?
    let memo: ConsoleListMemo<Row>
    @State private var hover = false
    @Environment(\.textScale) private var scale

    var body: some View {
        let pointed = hover || (ConsoleListMetrics.showsHover && index == 2)
        HStack(alignment: .center, spacing: ConsoleListMetrics.gap) {
            ForEach(layout.slots) { slot in
                let column = columns[slot.column]
                VStack(alignment: column.alignment, spacing: 3) {
                    cell(row, ConsoleCell(column: column.id, width: slot.width, folded: false, holds: slot.holds))
                    if !slot.folded.isEmpty {
                        ConsoleFoldFlow(alignment: column.alignment, gap: 7 + 6 * scale) {
                            ForEach(Array(slot.folded.enumerated()), id: \.element) { k, i in
                                if k > 0 { ConsoleFoldDot() }
                                cell(row, ConsoleCell(column: columns[i].id, width: slot.width, folded: true, holds: []))
                            }
                        }
                    }
                }
                .frame(width: slot.width, alignment: Alignment(horizontal: column.alignment, vertical: .center))
            }
        }
        .padding(.horizontal, ConsoleListMetrics.pad).padding(.vertical, 9)
        // Comfortable at any text size, and taller whenever a cell needs more lines: never a fixed height.
        .frame(maxWidth: .infinity, minHeight: 40 + 18 * scale, alignment: .leading)
        .background { ConsoleListRowGlass(selected: selected, hover: pointed) }
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.line).frame(height: 1).padding(.horizontal, ConsoleListMetrics.pad)
                .opacity(ruled && !selected ? 1 : 0)
        }
        .contentShape(Rectangle())
        .onTapGesture { tap(row, index) }
        .onHover { hover = $0 }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { memo.rowHeight = $0 }
        .onAppear { memo.live.insert(row.id) }
        .onDisappear { memo.live.remove(row.id) }
        .modifier(ConsoleListRowMenu(row: row, menu: menu))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label(row))
        .accessibilityValue("Row \(index + 1) of \(count)")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { tap(row, index) }
        .modifier(ConsoleListRowActions(row: row, open: open, menu: menu))
    }
}

/// Glass under the pointer; lighter glass with a plain white edge on the selected row.
private struct ConsoleListRowGlass: View {
    let selected: Bool
    let hover: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        let fill: (top: Double, bottom: Double) = selected ? (0.13, 0.07) : hover ? (0.06, 0.03) : (0, 0)
        let edge: (top: Double, bottom: Double) = selected ? (0.56, 0.2) : hover ? (0.14, 0.03) : (0, 0)
        shape.fill(LinearGradient(colors: [Color.fg.opacity(fill.top), Color.fg.opacity(fill.bottom)], startPoint: .top, endPoint: .bottom))
            .overlay {
                shape.strokeBorder(LinearGradient(colors: [Color.fg.opacity(edge.top), Color.fg.opacity(edge.bottom)], startPoint: .top, endPoint: .bottom), lineWidth: 1)
            }
            .padding(.horizontal, 5).padding(.vertical, 1)
    }
}

/// The right-click menu, when the screen gave one.
private struct ConsoleListRowMenu<Row>: ViewModifier {
    let row: Row
    let menu: ((Row) -> AnyView)?
    func body(content: Content) -> some View {
        if let menu { content.contextMenu { menu(row) } } else { content }
    }
}

/// What VoiceOver can do with a row besides select it: open it, and whatever is in its menu.
private struct ConsoleListRowActions<Row>: ViewModifier {
    let row: Row
    let open: ((Row) -> Void)?
    let menu: ((Row) -> AnyView)?
    func body(content: Content) -> some View {
        switch (open, menu) {
        case (let open?, let menu?): content.accessibilityAction(named: "Open") { open(row) }.accessibilityActions { menu(row) }
        case (let open?, nil): content.accessibilityAction(named: "Open") { open(row) }
        case (nil, let menu?): content.accessibilityActions { menu(row) }
        case (nil, nil): content
        }
    }
}

// MARK: Folded lines

private struct ConsoleFoldDotKey: LayoutValueKey { static let defaultValue = false }

/// The small dot between two things folded on to one line. The flow hides it at the start and end of a line.
private struct ConsoleFoldDot: View {
    var body: some View {
        Circle().fill(Theme.faint).frame(maxWidth: 2.5, maxHeight: 2.5)
            .layoutValue(key: ConsoleFoldDotKey.self, value: true)
            .accessibilityHidden(true)
    }
}

/// What is folded under a column: set on one line with a dot between, and on to further lines when the column is
/// too narrow, so nothing is cut off.
private struct ConsoleFoldFlow: Layout {
    var alignment: HorizontalAlignment = .leading
    /// Between two things on a line, where the dot sits.
    var gap: CGFloat = 13
    var lineSpacing: CGFloat = 2

    private struct Piece {
        let index: Int
        var frame: CGRect
        let dot: Bool
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> (pieces: [Piece], hidden: [Int], size: CGSize) {
        var lines: [[Piece]] = []
        var line: [Piece] = []
        var hidden: [Int] = []
        var x: CGFloat = 0
        var dot: Int?
        for i in subviews.indices {
            if subviews[i][ConsoleFoldDotKey.self] {
                if let dot { hidden.append(dot) }
                dot = i
                continue
            }
            let size = subviews[i].sizeThatFits(ProposedViewSize(width: width.isFinite ? width : nil, height: nil))
            // A cell that draws nothing takes no room and no dot.
            guard size.width > 0.5, size.height > 0.5 else {
                hidden.append(i)
                continue
            }
            if !line.isEmpty, x + gap + size.width > width + 0.5 {
                lines.append(line)
                line = []
                x = 0
            }
            if line.isEmpty {
                if let dot { hidden.append(dot) }
            } else {
                if let dot { line.append(Piece(index: dot, frame: CGRect(x: x + gap / 2 - 1.25, y: 0, width: 2.5, height: 2.5), dot: true)) }
                x += gap
            }
            dot = nil
            line.append(Piece(index: i, frame: CGRect(x: x, y: 0, width: size.width, height: size.height), dot: false))
            x += size.width
        }
        if let dot { hidden.append(dot) }
        if !line.isEmpty { lines.append(line) }

        let widest = lines.map { $0.last?.frame.maxX ?? 0 }.max() ?? 0
        var pieces: [Piece] = []
        var y: CGFloat = 0
        for (n, line) in lines.enumerated() {
            let height = line.map(\.frame.height).max() ?? 0
            let slack = widest - (line.last?.frame.maxX ?? 0)
            let shift = alignment == .trailing ? slack : alignment == .center ? slack / 2 : 0
            for var piece in line {
                piece.frame.origin.x += shift
                piece.frame.origin.y = y + (height - piece.frame.height) / 2
                pieces.append(piece)
            }
            y += height + (n < lines.count - 1 ? lineSpacing : 0)
        }
        return (pieces, hidden, CGSize(width: widest, height: y))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(subviews, width: proposal.width ?? .infinity).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let made = arrange(subviews, width: max(proposal.width ?? bounds.width, bounds.width))
        for piece in made.pieces {
            subviews[piece.index].place(at: CGPoint(x: bounds.minX + piece.frame.minX, y: bounds.minY + piece.frame.minY),
                                        proposal: ProposedViewSize(piece.frame.size))
        }
        for i in made.hidden { subviews[i].place(at: bounds.origin, proposal: .zero) }
    }
}
