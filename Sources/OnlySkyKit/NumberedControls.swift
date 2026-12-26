// OnlySkyKit — which controls of a table get a number («mostra i numeri»), and which control a number still is on a newer table.
import CoreGraphics
import OnlySkyContract
import OnlySkyCore

/// A control and its number, as they were drawn.
struct NumberedItem: Equatable, Sendable {
    let number: Int
    let element: UIElement
}

/// What was said of the numbers that were up, with the controls they were drawn on.
struct NumberedOrder: Equatable, Sendable {
    let order: NumberOrder
    let items: [NumberedItem]
    /// The table they were drawn from.
    let table: UISnapshot

    /// What to do on `fresh`; nil when it shows another window or page, or a control is not there any more.
    func action(on fresh: UISnapshot) -> Action? {
        guard NumberedControls.isSameWindow(fresh, table) else { return nil }
        let (drawn, now) = (ListRows(table), ListRows(fresh))
        let found = items.compactMap { now.find($0.element, drawnIn: drawn) }
        guard found.count == items.count, let first = found.first, let last = found.last else { return nil }
        let (x, y) = (Int(first.frame.midX), Int(first.frame.midY))
        switch order {
        case .press: return NumberedControl.action(for: first)
        case .doubleClick: return .pointerClick(x: x, y: y, button: .left, count: 2, modifiers: [])
        case .rightClick: return .pointerClick(x: x, y: y, button: .right, count: 1, modifiers: [])
        case .drag: return .drag(fromX: x, fromY: y, toX: Int(last.frame.midX), toY: Int(last.frame.midY), modifiers: [])
        }
    }
}

enum NumberedControls {
    /// More are clutter: the others are on the pages after.
    static let max = 80
    private static let minSide: CGFloat = 5
    /// Two controls this close, centre to centre, are one thing to press.
    private static let sameSpot: CGFloat = 10
    /// The cells of one row of a table touch; those of a grid of pictures do not.
    private static let touching: CGFloat = 4
    private static let besideLink: CGFloat = 12

    static func pageCount(of table: UISnapshot, max: Int = max) -> Int { (distinct(in: table).count + max - 1) / max }

    /// In reading order, numbered from 1. The first page has what is most likely to be pressed.
    static func choose(from table: UISnapshot, page: Int = 0, max: Int = max) -> [NumberedItem] {
        // Stable: of a kind, those that are read first.
        let ranked = distinct(in: table).enumerated().sorted { $0.element.kind == $1.element.kind ? $0.offset < $1.offset : $0.element.kind > $1.element.kind }
        return ranked.dropFirst(page * max).prefix(max).map(\.element.element).sorted { $0.id < $1.id }.enumerated().map { index, element in
            NumberedItem(number: index + 1, element: element)
        }
    }

    /// Everything there is to press, each once.
    private static func distinct(in table: UISnapshot) -> [Candidate] {
        var kept: [Candidate] = []
        for element in table.elements {
            guard let kind = NumberedControl.kind(of: element), element.frame.width >= minSide, element.frame.height >= minSide else { continue }
            let candidate = Candidate(element: element, kind: kind, span: element.frame)
            if let index = kept.firstIndex(where: { isSame($0, candidate) }) {
                let span = kept[index].span.union(candidate.span)
                if isBetter(candidate, than: kept[index]) { kept[index] = candidate }
                if kind == .cell { kept[index].span = span }
            } else {
                kept.append(candidate)
            }
        }
        return kept
    }

    /// The control `item` was drawn on, in a newer table (`ListRows`).
    static func find(_ item: NumberedItem, drawnFrom table: UISnapshot, in fresh: UISnapshot) -> UIElement? {
        ListRows(fresh).find(item.element, drawnIn: ListRows(table))
    }

    /// A row was put in, taken away or sorted, or so much else is gone or has come, that the numbers are to be drawn again.
    static func hasChanged(_ items: [NumberedItem], drawnFrom table: UISnapshot, page: Int = 0, to fresh: UISnapshot) -> Bool {
        guard isSameWindow(fresh, table) else { return true }
        if TargetResolver.looksTheSame(table, fresh) { return false }
        let (drawn, now) = (ListRows(table), ListRows(fresh))
        if items.contains(where: { now.hasMoved($0.element, drawnIn: drawn) }) { return true }
        let still = items.count { item in now.find(item.element, drawnIn: drawn).map { TargetResolver.closeFrames(item.element.frame, $0.frame) } ?? false }
        let changes = items.count - still + abs(choose(from: fresh, page: page).count - items.count)
        return changes > Swift.max(2, items.count / 5)
    }

    static func isSameWindow(_ one: UISnapshot, _ other: UISnapshot) -> Bool {
        one.bundleID == other.bundleID && one.windowTitle == other.windowTitle && one.pageHost == other.pageHost
    }

    // MARK: - One thing to press

    private struct Candidate {
        let element: UIElement
        let kind: NumberedControl.Kind
        /// Of a cell, with those of its row already merged into it.
        var span: CGRect
    }

    private static func isSame(_ one: Candidate, _ other: Candidate) -> Bool {
        let (a, b) = (one.span, other.span)
        if one.kind == .cell, other.kind == .cell { return ListRows.isOnOneRow(a, b) && ListRows.gap(a, b) <= touching }
        let common = a.intersection(b)
        if !common.isNull, common.width * common.height >= 0.7 * Swift.max(area(a), area(b)) { return true }
        // A cell is as wide as its list: what is in the middle of it is something else.
        if one.kind == .cell || other.kind == .cell { return false }
        // A picture and a title that lead to the same page.
        if one.kind == .link, other.kind == .link, TurnRun.gateText(one.element.label) != nil, one.element.label == other.element.label {
            return ListRows.isOnOneRow(a, b) && ListRows.gap(a, b) <= besideLink
        }
        return !common.isNull && hypot(a.midX - b.midX, a.midY - b.midY) <= sameSpot
    }

    /// The one with a name; then the control inside the other. Of the cells of a row, the first with a name.
    private static func isBetter(_ one: Candidate, than other: Candidate) -> Bool {
        if one.kind != other.kind { return one.kind > other.kind }
        let named = (TurnRun.gateText(one.element.label) != nil, TurnRun.gateText(other.element.label) != nil)
        if one.kind == .cell { return named.0 && !named.1 }
        return named.0 == named.1 ? area(one.element.frame) < area(other.element.frame) : named.0
    }

    private static func area(_ frame: CGRect) -> CGFloat { frame.width * frame.height }
}
