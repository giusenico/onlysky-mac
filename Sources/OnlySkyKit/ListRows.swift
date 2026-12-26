// OnlySkyKit — what tells a control from the others of its name («Elimina» in every row of a list): what is written in its row. Never a place
// alone, nor a button beside it: a new mail comes in on top, and there is an «Elimina» with its «Archivia» in the same place.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore

/// The controls of a table, by role and name. Worked out once for each name asked about.
final class ListRows {
    struct Row {
        let element: UIElement
        /// The names in its row, in reading order.
        let written: [String]
        /// Of those, what says which row it is, and where each stands from the control. Not the buttons, unless a list has nothing else:
        /// «Riproduci» beside it becomes «Pausa».
        let told: [String]
        fileprivate let places: [Place]
        /// `told`, but for what changes by itself: «34 %», «1:23», «3 MB di 10».
        let texts: [String]
        /// Those that are nowhere else in the table.
        let alone: Set<String>
        /// With nothing written, the name nearest to it.
        let nearest: String?
        /// Another row has a name where this one has: a list has more than one.
        let isInList: Bool

        var words: [String] { !told.isEmpty ? told : !written.isEmpty ? written : [nearest].compactMap { $0 } }
    }

    /// Where a name stands from the control it belongs to.
    fileprivate struct Place {
        let left: CGFloat, right: CGFloat, top: CGFloat

        init(_ text: CGRect, from control: CGRect) { (left, right, top) = (text.minX - control.minX, text.maxX - control.minX, text.minY - control.minY) }

        /// Lined up on the left, on the right or in the middle, at the same height.
        func isLined(with other: Place) -> Bool {
            let tolerance = TargetResolver.frameTolerance
            return abs(top - other.top) <= tolerance && (abs(left - other.left) <= tolerance || abs(right - other.right) <= tolerance || abs(left + right - other.left - other.right) <= 2 * tolerance)
        }
    }

    private struct Name: Hashable { let role: String, label: String }

    let table: UISnapshot
    private lazy var named = table.elements.filter { TurnRun.gateText($0.label) != nil }
    private var known: [Name: [Row]] = [:]
    /// All that is written in the table, but for the counts.
    private lazy var said = Set(named.map { RowText.withoutCounts($0.label) })

    init(_ table: UISnapshot) { self.table = table }

    /// `element` and those of its role and name.
    func like(_ element: UIElement) -> [Row] {
        let name = Name(role: element.role, label: element.label)
        if let rows = known[name] { return rows }
        let rows = rows(of: table.elements.filter { $0.role == name.role && $0.label == name.label })
        known[name] = rows
        return rows
    }

    /// Of a control that the table leaves out, or has as another element.
    private func row(ofUnlisted element: UIElement) -> Row? {
        rows(of: table.elements.filter { $0.role == element.role && $0.label == element.label && !TargetResolver.closeFrames($0.frame, element.frame) } + [element]).last
    }

    // MARK: - What is written where

    private func rows(of likes: [UIElement]) -> [Row] {
        guard let label = likes.first?.label else { return [] }
        let texts = named.filter { $0.label != label }, frames = likes.map(\.frame), isButton = texts.map { NumberedControl.kind(of: $0) == .control }
        let owners = Self.owners(of: texts.map(\.frame), areButtons: isButton, among: frames)
        let places = zip(texts, owners).map { text, owner in owner.map { Place(text.frame, from: frames[$0.index]) } }
        /// Another row has one in the same place; above or below it, most of them.
        let recurs = texts.indices.map { index in
            guard likes.count > 1, let place = places[index], let owner = owners[index] else { return false }
            func isLined(_ other: Int) -> Bool { places[other]?.isLined(with: place) == true }
            if owner.isAcross { return texts.indices.contains { owners[$0].map { $0.index != owner.index } == true && isLined($0) } }
            return Set(texts.indices.filter(isLined).compactMap { owners[$0]?.index }).count * 3 >= likes.count * 2
        }
        var belongs: [String: Set<Int?>] = [:], mine = likes.map { _ in [Int]() }
        for (index, owner) in owners.enumerated() {
            belongs[texts[index].label, default: []].insert(owner?.index)
            // Above or below it, only what every row has there: the title of a picture, not the heading of the list.
            if let owner, owner.isAcross || recurs[index] { mine[owner.index].append(index) }
        }
        return likes.indices.map { row in
            let all = mine[row], alone = Set(all.map { texts[$0].label }.filter { belongs[$0] == [row] })
            var told = all.filter { !isButton[$0] }
            // The title of a row may be a button, where the other rows have theirs; in a bar one is only beside it.
            if told.isEmpty, all.contains(where: { recurs[$0] && alone.contains(texts[$0].label) }) { told = all }
            let words = told.map { texts[$0].label }
            return Row(
                element: likes[row], written: all.map { texts[$0].label }, told: words, places: told.compactMap { places[$0] }, texts: words.map(RowText.withoutCounts),
                alone: alone, nearest: all.isEmpty ? nearest(to: frames[row], of: texts) : nil, isInList: all.contains { recurs[$0] }
            )
        }
    }

    private struct Owner { let index: Int, isAcross: Bool }

    /// The one in its row, or the nearest. nil: it is as tall as the list, and nobody's.
    private static func owners(of texts: [CGRect], areButtons: [Bool], among likes: [CGRect]) -> [Owner?] {
        /// Of lists side by side, by the first control of a line: whether what is written is all before its control, or all after.
        var isBefore: [Int: Bool?] = [:]
        func side(_ line: [Int]) -> Bool? {
            if let known = isBefore[line[0]] { return known }
            let written = texts.indices.filter { !areButtons[$0] && isOnOneRow(likes[line[0]], texts[$0]) }.map { texts[$0].midX }
            let (before, after) = (written.contains { x in line.allSatisfy { x < likes[$0].minX } }, written.contains { x in line.allSatisfy { x > likes[$0].maxX } })
            let side = before == after ? nil : before
            isBefore[line[0]] = .some(side)
            return side
        }
        return zip(texts, areButtons).map { text, isButton in
            let line = likes.indices.filter { isOnOneRow(likes[$0], text) }
            var from = line.isEmpty ? Array(likes.indices) : line
            if line.count > 1 {
                guard line.allSatisfy({ isOnOneRow(likes[$0], likes[line[0]]) }) else { return nil }
                if !isButton, let isBefore = side(line) {
                    let there = line.filter { isBefore ? likes[$0].midX > text.midX : likes[$0].midX < text.midX }
                    if !there.isEmpty { from = there }
                }
            }
            return from.min { distance(likes[$0], text) < distance(likes[$1], text) }.map { Owner(index: $0, isAcross: !line.isEmpty) }
        }
    }

    private func nearest(to frame: CGRect, of texts: [UIElement]) -> String? {
        texts.filter { RowText.hasLetters($0.label) }.min { Self.distance($0.frame, frame) < Self.distance($1.frame, frame) }?.label
    }

    // MARK: - The same control

    /// The control that `element` of `drawn` is in this table. Nil: it is gone, or nothing says which of its likes it is.
    func find(_ element: UIElement, drawnIn drawn: ListRows) -> UIElement? {
        guard let (mine, before, now) = rows(element, drawn) else { return nil }
        // Its name is the only one like it: only a list of one row may have another in its place.
        if Self.isOnly(before, now) { return checked(now[0].texts == mine.texts ? now[0] : nil, mine, drawn) }
        return checked(same(mine, before, now, here: now.first { Self.isInPlace($0, mine) }, drawn), mine, drawn)
    }

    /// The same, where the place in the table and on the screen is enough when nothing is written in the row (the icons of a toolbar).
    /// `candidate`: the one it has to be, already found near enough; it need not be in the very same place.
    func findOrPlace(_ element: UIElement, drawnIn drawn: ListRows, candidate: UIElement? = nil) -> UIElement? {
        guard let (mine, before, now) = rows(element, drawn) else { return nil }
        let here = now.first { row in candidate.map { $0.id == row.element.id } ?? Self.isInPlace(row, mine) }
        guard mine.told.isEmpty || !mine.isInList && Self.isOneLine(before) && Self.isOneLine(now) else {
            return checked(same(mine, before, now, here: here, drawn), mine, drawn)
        }
        if candidate == nil, here?.element.id != element.id { return nil }
        // The only one with this name has company now: the second product of a shop, in the place of the first.
        if before.count == 1, now.count > 1, RowText.hasLetters(element.label), here?.words != mine.words { return nil }
        return checked(here, mine, drawn)
    }

    /// Of a control that a table leaves out, now `other`: the row says that it is another's.
    func isOtherRow(_ other: UIElement, than element: UIElement, unlistedIn drawn: ListRows) -> Bool {
        guard let mine = drawn.row(ofUnlisted: element), let now = row(ofUnlisted: other) else { return false }
        return (!mine.told.isEmpty && !hasOnlyGoneOn(from: mine, to: now, drawn)) || (!mine.isInList && Self.isAboutAnother(other, in: table, than: element, in: drawn.table))
    }

    private func rows(_ element: UIElement, _ drawn: ListRows) -> (mine: Row, before: [Row], now: [Row])? {
        let before = drawn.like(element)
        return before.first { $0.element.id == element.id }.map { ($0, before, like(element)) }
    }

    private func checked(_ row: Row?, _ mine: Row, _ drawn: ListRows) -> UIElement? {
        guard let row, TargetResolver.sameIdentity(row.element, mine.element), row.texts != mine.texts || hasOnlyGoneOn(from: mine, to: row, drawn) else { return nil }
        return !mine.isInList && Self.isAboutAnother(row.element, in: table, than: mine.element, in: drawn.table) ? nil : row.element
    }

    private func hasOnlyGoneOn(from old: Row, to new: Row, _ drawn: ListRows) -> Bool {
        let seconds = Self.seconds(from: drawn.table, to: table)
        return old.texts == new.texts && zip(old.told, new.told).allSatisfy { RowText.hasOnlyGoneOn(from: $0, to: $1, after: seconds) }
    }

    private static func seconds(from old: UISnapshot, to new: UISnapshot) -> TimeInterval { abs(new.takenAt.timeIntervalSince(old.takenAt)) }

    /// What a panel asks is above its buttons, in no row of theirs: `current`, of the same name, answers something else than `seen` did.
    /// Not when what is written there only moved, or another text says the same of something else: it is of a list.
    static func isAboutAnother(_ current: UIElement, in new: UISnapshot, than seen: UIElement, in old: UISnapshot) -> Bool {
        func above(_ control: UIElement, in table: UISnapshot) -> [UIElement] {
            table.elements.filter { element in
                element.frame.midY <= control.frame.maxY && distance(element.frame, control.frame) <= reach && !element.frame.contains(control.frame)
                    && TurnRun.gateText(element.label) != nil && NumberedControl.kind(of: element) != .control
            }
        }
        let before = above(seen, in: old)
        guard !before.isEmpty else { return false }
        let now = above(current, in: new), seconds = seconds(from: old, to: new)
        return before.sorted { distance($0.frame, seen.frame) < distance($1.frame, seen.frame) }.prefix(3).contains { text in
            let place = Place(text.frame, from: seen.frame), there = now.filter { Place($0.frame, from: current.frame).isLined(with: place) }
            guard let other = there.first, !there.contains(where: { $0.label == text.label }), RowText.isAboutAnother(text.label, other.label, after: seconds) else { return false }
            return !new.elements.contains { $0.label == text.label }
                && !old.elements.contains { $0.label == other.label || ($0.label != text.label && RowText.isSameButForAName(text.label, $0.label)) }
        }
    }

    /// From a button to the text of its panel.
    private static let reach: CGFloat = 200

    private func same(_ mine: Row, _ before: [Row], _ now: [Row], here: Row?, _ drawn: ListRows) -> Row? {
        // Where it was, with nothing put in, taken away or sorted around it.
        if let here, isAsItWas(mine, before, here, now, drawn) { return here }
        let columns = columns(before, now, drawn)
        /// The one that says there what `mine` does, when no other does.
        func told(isExact: Bool) -> Row? {
            let own = Self.key(mine, columns, isExact: isExact)
            guard own.contains(where: RowText.hasLetters), before.count(where: { Self.key($0, columns, isExact: isExact) == own }) == 1 else { return nil }
            let found = now.filter { Self.key($0, columns, isExact: isExact) == own }
            return found.count == 1 ? found[0] : nil
        }
        if let row = told(isExact: false) {
            return row.texts == mine.texts || (row.element.id != here?.element.id && isRestOfOthers(mine, row, columns, drawn)) ? row : nil
        }
        // A count may be what the next row's was: only of one that has moved, with every other still as it was.
        guard Set(before.map(\.told)).isSubset(of: Set(now.map(\.told))), let row = told(isExact: true) else { return nil }
        return row.element.id != here?.element.id && row.told == mine.told ? row : nil
    }

    /// What a row says in `columns`.
    private static func key(_ row: Row, _ columns: [Place], isExact: Bool) -> [String] {
        zip(isExact ? row.told : row.texts, row.places).filter { _, place in columns.contains { $0.isLined(with: place) } }.map(\.0)
    }

    /// Where a name has come, is gone, or has moved with its row, or is there twice: those there are the list's own. What stands beside a row and
    /// stays when the rows move is a folder of the sidebar.
    private func columns(_ before: [Row], _ now: [Row], _ drawn: ListRows) -> [Place] {
        func new(_ rows: [Row], to other: ListRows) -> [Place] { rows.flatMap { row in zip(row.texts, row.places).filter { !other.said.contains($0.0) }.map(\.1) } }
        var places = new(now, to: drawn) + new(before, to: self), was: [String: (row: Row, place: Place)] = [:]
        for row in before { for (word, place) in zip(row.told, row.places) where row.alone.contains(word) { was[word] = (row, place) } }
        for row in now {
            guard let old = zip(row.told, row.places).lazy.compactMap({ word, place in
                row.alone.contains(word) ? was[word].flatMap { !Self.isInPlace($0.row, row) && $0.place.isLined(with: place) ? $0.row : nil } : nil
            }).first else { continue }
            // All that moved with it.
            places += zip(row.texts, row.places).filter { word, place in zip(old.texts, old.places).contains { $0 == word && $1.isLined(with: place) } }.map(\.1)
        }
        for rows in [before, now] {
            var seen: [String: [Place]] = [:]
            for row in rows {
                for (word, place) in zip(row.texts, row.places) {
                    if seen[word]?.contains(where: { $0.isLined(with: place) }) == true { places.append(place) } else { seen[word, default: []].append(place) }
                }
            }
        }
        return places.reduce(into: []) { kept, place in if !kept.contains(where: { $0.isLined(with: place) }) { kept.append(place) } }
    }

    /// What else the two rows say, and not both, is not theirs: it is where it was.
    private func isRestOfOthers(_ mine: Row, _ row: Row, _ columns: [Place], _ drawn: ListRows) -> Bool {
        func isStill(_ one: Row, _ other: Row, in table: ListRows) -> Bool {
            zip(one.texts, one.places).allSatisfy { word, place in
                columns.contains { $0.isLined(with: place) } || other.texts.contains(word) || table.says(word, place, from: one.element.frame)
            }
        }
        return isStill(mine, row, in: self) && isStill(row, mine, in: drawn)
    }

    private static func isInPlace(_ row: Row, _ other: Row) -> Bool { TargetResolver.closeFrames(row.element.frame, other.element.frame) }

    /// Around `here` everything is as it was around `mine`: each row in its place says the same, or has a count that no row had, or only its button
    /// has another name now. More of them, or fewer, only at the end.
    private func isAsItWas(_ mine: Row, _ before: [Row], _ here: Row, _ now: [Row], _ drawn: ListRows) -> Bool {
        let (old, new) = (Self.around(mine, before), Self.around(here, now)), said = Set(before.map(\.words))
        let shift = CGPoint(x: here.element.frame.minX - mine.element.frame.minX, y: here.element.frame.minY - mine.element.frame.minY)
        func isAt(_ now: Row, _ old: Row) -> Bool { TargetResolver.closeFrames(now.element.frame, old.element.frame.offsetBy(dx: shift.x, dy: shift.y)) }
        var both: [Row] = [], gone: [Row] = [], found = Set<Int>()
        for (index, row) in old.enumerated() {
            // Most often it is as far down as it was.
            if let other = index < new.count && isAt(new[index], row) ? new[index] : new.first(where: { isAt($0, row) }) {
                found.insert(other.element.id)
                let isRenamed = row.told.isEmpty ? Self.isOneRenamed(row.written, other.written) : !said.contains(other.words)
                guard row.words == other.words || (isRenamed && hasOnlyGoneOn(from: row, to: other, drawn)) else { return false }
                both.append(row)
            } else if !says(row, movedBy: shift) {
                gone.append(row)
            }
        }
        let come = found.count == new.count ? [] : new.filter { !found.contains($0.element.id) && !drawn.says($0, movedBy: CGPoint(x: -shift.x, y: -shift.y)) }
        guard !gone.isEmpty || !come.isEmpty else { return true }
        func isAtEnd(_ frame: CGRect) -> Bool {
            both.map(\.element.frame).allSatisfy { frame.minY >= $0.maxY || (Self.isOnOneRow(frame, $0) && frame.minX >= $0.maxX) }
        }
        guard gone.allSatisfy({ isAtEnd($0.element.frame) }), come.allSatisfy({ isAtEnd($0.element.frame.offsetBy(dx: -shift.x, dy: -shift.y)) }) else { return false }
        return !Self.canHideOneMore(both)
    }

    /// Among rows that all read alike, one more on top is one more at the end. That each has another word beside it proves nothing: it may be the
    /// sidebar's, where no word is twice.
    private static func canHideOneMore(_ rows: [Row]) -> Bool {
        var columns: [(place: Place, words: [String])] = []
        for row in rows {
            for (word, place) in zip(row.texts, row.places) {
                if let index = columns.firstIndex(where: { $0.place.isLined(with: place) }) { columns[index].words.append(word) } else { columns.append((place, [word])) }
            }
        }
        guard columns.contains(where: { $0.words.count == rows.count && Set($0.words).count == 1 }) else { return false }
        return !columns.contains { Set($0.words).count > 1 && Set($0.words).count < $0.words.count }
    }

    /// Of the buttons of a bar, one: «Riproduci» is «Pausa» now.
    private static func isOneRenamed(_ before: [String], _ now: [String]) -> Bool {
        before.count > 1 && before.count == now.count && zip(before, now).count { $0 != $1 } == 1
    }

    /// Those of its column and of its line.
    private static func around(_ row: Row, _ rows: [Row]) -> [Row] {
        let frame = row.element.frame
        return rows.filter { abs($0.element.frame.midX - frame.midX) <= TargetResolver.frameTolerance || isOnOneRow($0.element.frame, frame) }
    }

    /// What `row` of another table says is here, in the same place.
    private func says(_ row: Row, movedBy shift: CGPoint) -> Bool {
        let control = row.element.frame.offsetBy(dx: shift.x, dy: shift.y)
        return !row.told.isEmpty && zip(row.texts, row.places).allSatisfy { says($0, $1, from: control) }
    }

    private func says(_ word: String, _ place: Place, from control: CGRect) -> Bool {
        named.contains { Place($0.frame, from: control).isLined(with: place) && RowText.withoutCounts($0.label) == word }
    }

    private static func isOnly(_ before: [Row], _ now: [Row]) -> Bool {
        before.count == 1 && now.count == 1 && TurnRun.gateText(before[0].element.label) != nil
    }

    private static func isOneLine(_ rows: [Row]) -> Bool { rows.allSatisfy { isOnOneRow($0.element.frame, rows[0].element.frame) } }

    /// A row of the list `element` is in was put in, taken away, or is elsewhere.
    func hasMoved(_ element: UIElement, drawnIn drawn: ListRows) -> Bool {
        let (before, now) = (drawn.like(element), like(element))
        if Self.isOnly(before, now) { return find(element, drawnIn: drawn) == nil }
        guard before.count(where: \.isInList) == now.count(where: \.isInList) else { return true }
        guard before.first(where: { $0.element.id == element.id })?.isInList == true else { return false }
        return find(element, drawnIn: drawn).map { !TargetResolver.closeFrames($0.frame, element.frame) } ?? true
    }

    // MARK: - Geometry

    static func isOnOneRow(_ a: CGRect, _ b: CGRect) -> Bool { min(a.maxY, b.maxY) - max(a.minY, b.minY) >= 0.5 * min(a.height, b.height) }

    /// Across; 0 when one is above the other.
    static func gap(_ a: CGRect, _ b: CGRect) -> CGFloat { max(0, max(a.minX, b.minX) - min(a.maxX, b.maxX)) }

    /// Between their edges, and a little of how far their middles are, for what touches.
    static func distance(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let down = max(0, max(a.minY, b.minY) - min(a.maxY, b.maxY))
        return hypot(gap(a, b), down) + hypot(a.midX - b.midX, a.midY - b.midY) / 1_000
    }
}
