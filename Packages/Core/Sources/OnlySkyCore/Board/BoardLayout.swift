// OnlySkyCore — where the live board's boxes and arrows go. Pure: the same diagram, sizes and last placement
// always give the same drawing.
//
//   down, right   Layers: a box stands after everything that leads to it. A link that would close a cycle does not count for that; it is
//                 drawn beside the boxes, from side to side. An arrow over more than one layer has a place of its own in each one it
//                 passes, and so has a label between two layers: that is why no arrow goes through a box and no label is covered.
//   map           The first box in the middle and a tree by the first link in, left and right of it. The other links are drawn over it.
//
// Boxes that hang together are placed together; what has no link goes in rows under the rest, like a list.
//
// Steady: people are looking at it while it grows. The order across a layer is the one `previous` had, a new box comes after its
// siblings, and two boxes change places only if a crossing goes away with it; a map's branches keep their side.
import CoreGraphics
import Foundation

public struct BoardPlacement: Equatable, Sendable {
    /// By box id, from (0, 0) at the top left.
    public var frames: [String: CGRect]
    /// By `BoardDiagram.Link.id`: where the arrow starts, bends and ends, on the borders of its two boxes. `BoardCurve` goes through them.
    public var routes: [String: [CGPoint]]
    /// Everything fits in it.
    public var size: CGSize
    /// By `BoardDiagram.Link.id`: the room kept for the label, for the links with a size.
    public var labels: [String: CGRect]

    public init(frames: [String: CGRect] = [:], routes: [String: [CGPoint]] = [:], size: CGSize = .zero, labels: [String: CGRect] = [:]) {
        self.frames = frames
        self.routes = routes
        self.size = size
        self.labels = labels
    }
}

public enum BoardLayout {
    /// The least room between two boxes…
    public static let boxGap: CGFloat = 28
    /// …and between two layers.
    public static let layerGap: CGFloat = 56
    /// How wide a row of boxes with no link gets before it wraps (wider only under a wider flow).
    public static let rowWidth: CGFloat = 700
    /// For a box nobody measured.
    static let anySize = CGSize(width: 120, height: 44)

    /// `sizes`: every box by its id and, for the links whose label is to be drawn, the label by `BoardDiagram.Link.id` (an id has no
    /// ">" in it, so they never clash).
    public static func place(_ diagram: BoardDiagram, sizes: [String: CGSize], previous: BoardPlacement?) -> BoardPlacement {
        guard !diagram.nodes.isEmpty else { return BoardPlacement() }
        let sheet = BoardSheet(diagram, sizes: sizes, previous: previous)
        let (groups, loose) = sheet.groups()
        let pieces = groups.map { group in
            if diagram.layout == .map {
                var plan = MapPlan(sheet, group)
                return plan.piece()
            }
            var plan = LayerPlan(sheet, group, down: diagram.layout == .down)
            return plan.piece()
        }

        // The groups in rows, then the rest under them.
        let limit = max(rowWidth, pieces.map(\.size.width).max() ?? 0)
        var rows: [BoardPiece] = []
        for piece in pieces {
            if let last = rows.last, last.size.width + layerGap + piece.size.width <= limit {
                rows[rows.count - 1].add(piece, at: CGPoint(x: last.size.width + layerGap, y: 0))
            } else {
                rows.append(piece)
            }
        }
        if !loose.isEmpty { rows.append(list(loose, sheet, width: limit)) }
        var whole = BoardPiece()
        let width = rows.map(\.size.width).max() ?? 0
        for row in rows {
            let top = whole.size.height > 0 ? whole.size.height + layerGap : 0
            whole.add(row, at: CGPoint(x: ((width - row.size.width) / 2).rounded(.down), y: top))
        }

        var placement = BoardPlacement(size: whole.size)
        for (box, frame) in whole.frames { placement.frames[diagram.nodes[box].id] = frame }
        for (link, route) in whole.routes { placement.routes[diagram.links[link].id] = route }
        for (link, frame) in whole.labels { placement.labels[diagram.links[link].id] = frame }
        return placement
    }

    /// Rows from the left, wrapped: the next box moves none of these sideways.
    private static func list(_ boxes: [Int], _ sheet: BoardSheet, width: CGFloat) -> BoardPiece {
        var piece = BoardPiece()
        var row: [(box: Int, x: CGFloat)] = []
        var x: CGFloat = 0
        var top: CGFloat = 0
        func endRow() {
            let height = row.map { sheet.sizes[$0.box].height }.max() ?? 0
            for (box, x) in row {
                let size = sheet.sizes[box]
                piece.frames.append((box, CGRect(origin: CGPoint(x: x, y: top + ((height - size.height) / 2).rounded(.down)), size: size)))
            }
            top += height + boxGap
            row = []
            x = 0
        }
        for box in boxes {
            let wide = sheet.sizes[box].width
            if !row.isEmpty, x + wide > width { endRow() }
            row.append((box, x))
            x += wide + boxGap
        }
        endRow()
        piece.fit()
        return piece
    }
}

// MARK: - What is to be placed

/// The diagram with its boxes and links by number.
private struct BoardSheet {
    let sizes: [CGSize]
    let links: [(from: Int, to: Int)]
    /// nil: no label to draw.
    let labels: [CGSize?]
    /// Where the boxes and the arrows were. A box that had no link yet was only waiting under the drawing: that place says nothing.
    let frames: [CGRect?]
    let routes: [[CGPoint]?]

    init(_ diagram: BoardDiagram, sizes given: [String: CGSize], previous: BoardPlacement?) {
        func usable(_ size: CGSize?) -> CGSize? {
            size.flatMap { $0.width.isFinite && $0.height.isFinite && $0.width > 0 && $0.height > 0 ? $0 : nil }
        }
        let numbers = Dictionary(uniqueKeysWithValues: diagram.nodes.enumerated().map { ($1.id, $0) })
        sizes = diagram.nodes.map { usable(given[$0.id]) ?? BoardLayout.anySize }
        links = diagram.links.map { (numbers[$0.from] ?? 0, numbers[$0.to] ?? 0) }
        labels = diagram.links.map { $0.label.isEmpty ? nil : usable(given[$0.id]) }
        let linked = Set((previous?.routes.keys).map { $0.flatMap { $0.split(separator: ">").map(String.init) } } ?? [])
        frames = diagram.nodes.map { linked.contains($0.id) ? previous?.frames[$0.id] : nil }
        routes = diagram.links.map { previous?.routes[$0.id] }
    }

    struct Group {
        var boxes: [Int] = []
        var links: [Int] = []
    }

    /// The boxes that hang together, each group by its first box; and those with no link.
    func groups() -> (groups: [Group], loose: [Int]) {
        var near = [[Int]](repeating: [], count: sizes.count)
        for (from, to) in links where from != to {
            near[from].append(to)
            near[to].append(from)
        }
        var group = [Int](repeating: -1, count: sizes.count)
        var groups: [Group] = []
        for first in sizes.indices where group[first] < 0 && !near[first].isEmpty {
            var open = [first]
            group[first] = groups.count
            while let box = open.popLast() {
                for other in near[box] where group[other] < 0 {
                    group[other] = groups.count
                    open.append(other)
                }
            }
            groups.append(Group())
        }
        for box in sizes.indices where group[box] >= 0 { groups[group[box]].boxes.append(box) }
        for (index, link) in links.enumerated() where link.from != link.to { groups[group[link.from]].links.append(index) }
        return (groups, sizes.indices.filter { group[$0] < 0 })
    }
}

/// Some boxes and arrows, placed from (0, 0).
private struct BoardPiece {
    var frames: [(box: Int, frame: CGRect)] = []
    var routes: [(link: Int, points: [CGPoint])] = []
    var labels: [(link: Int, frame: CGRect)] = []
    var size = CGSize.zero

    /// Brings the top left corner of what is in it to (0, 0).
    mutating func fit() {
        var (left, top, right, bottom) = (CGFloat.infinity, CGFloat.infinity, -CGFloat.infinity, -CGFloat.infinity)
        func take(_ rect: CGRect) {
            (left, top, right, bottom) = (min(left, rect.minX), min(top, rect.minY), max(right, rect.maxX), max(bottom, rect.maxY))
        }
        for item in frames { take(item.frame) }
        for item in labels { take(item.frame) }
        for route in routes { for point in route.points { take(CGRect(origin: point, size: .zero)) } }
        guard left.isFinite, top.isFinite else { return }
        let inside = self
        self = BoardPiece()
        add(inside, at: CGPoint(x: -left, y: -top))
        size = CGSize(width: right - left, height: bottom - top)
    }

    mutating func add(_ other: BoardPiece, at origin: CGPoint) {
        frames += other.frames.map { ($0.box, $0.frame.offsetBy(dx: origin.x, dy: origin.y)) }
        labels += other.labels.map { ($0.link, $0.frame.offsetBy(dx: origin.x, dy: origin.y)) }
        routes += other.routes.map { ($0.link, $0.points.map { CGPoint(x: $0.x + origin.x, y: $0.y + origin.y) }) }
        size = CGSize(width: max(size.width, origin.x + other.size.width), height: max(size.height, origin.y + other.size.height))
    }
}

// MARK: - Layers

/// Everything here is told in "along" (the way the flow goes) and "across", so that down and right are one thing.
private struct LayerPlan {
    /// From a box to an arrow that passes beside it, between two such arrows, and from a box to its own arrow going back.
    static let passGap: CGFloat = 18
    static let wireGap: CGFloat = 14
    static let laneGap: CGFloat = 20
    /// From a box to a label between two layers.
    static let labelGap: CGFloat = 22
    /// So many places in the rows are a large board.
    static let large = 240

    /// What stands in a row: a box, or the place an arrow or a label has there. Boxes come first, by their number in `boxes`.
    struct Item {
        var row: Int
        /// Half its extent across.
        var half: CGFloat
        var isBox = false
        /// What orders a row: where it was across, or the order things are met in.
        var key = CGFloat.nan
    }

    /// A link on its way through the rows, from the upper one to the lower one.
    struct Wire {
        let link: Int
        let top: Int
        let bottom: Int
        /// It leads from the lower box to the upper one, beside the boxes.
        let goesBack: Bool
        /// Which side of its boxes, when it goes back: -1 or 1.
        var side = 1
        /// The places it has in the rows between, from the top.
        var passing: [Int] = []
        /// …and beside its two boxes, when it goes back.
        var lanes: (top: Int, bottom: Int)?
        var label: Int?
    }

    struct Tie {
        let other: Int
        /// Where on `other` it is tied: 0 in the middle, -1 and 1 at its sides…
        let side: Int
        /// …and where on the item itself.
        let own: Int
    }

    struct Pull {
        let other: Int
        let isAbove: Bool
        let weight: CGFloat
    }

    let sheet: BoardSheet
    let down: Bool
    let boxes: [Int]
    var items: [Item] = []
    var wires: [Wire] = []
    /// How much room each row takes along; a row of labels is between two rows of boxes.
    var rowSizes: [CGFloat] = []
    var isLabelRow: [Bool] = []
    var rows: [[Int]] = []
    var position: [Int] = []
    var above: [[Tie]] = []
    var below: [[Tie]] = []
    var pulls: [[Pull]] = []
    var x: [CGFloat] = []

    init(_ sheet: BoardSheet, _ group: BoardSheet.Group, down: Bool) {
        self.sheet = sheet
        self.down = down
        boxes = group.boxes
        var local = [Int](repeating: -1, count: sheet.sizes.count)
        for (index, box) in boxes.enumerated() { local[box] = index }
        let ends = group.links.map { (from: local[sheet.links[$0].from], to: local[sheet.links[$0].to]) }
        let (layers, goesBack) = Self.layers(count: boxes.count, ends)
        makeRows(layers, group.links, ends, goesBack)
    }

    private func across(_ size: CGSize) -> CGFloat { down ? size.width : size.height }
    private func along(_ size: CGSize) -> CGFloat { down ? size.height : size.width }
    private func point(_ across: CGFloat, _ along: CGFloat) -> CGPoint { down ? CGPoint(x: across, y: along) : CGPoint(x: along, y: across) }

    /// The layer of each box, and which links go back: in the order they were added, those that lead to where one already comes from.
    private static func layers(count: Int, _ ends: [(from: Int, to: Int)]) -> (layers: [Int], goesBack: [Bool]) {
        var next = [[Int]](repeating: [], count: count)
        var arriving = [Int](repeating: 0, count: count)
        var seen = [Int](repeating: -1, count: count)
        var goesBack = [Bool](repeating: false, count: ends.count)
        for (index, end) in ends.enumerated() {
            var open = [end.to]
            seen[end.to] = index
            while let box = open.popLast(), !goesBack[index] {
                goesBack[index] = box == end.from
                for other in next[box] where seen[other] != index {
                    seen[other] = index
                    open.append(other)
                }
            }
            if !goesBack[index] {
                next[end.from].append(end.to)
                arriving[end.to] += 1
            }
        }
        var layers = [Int](repeating: 0, count: count)
        var order = (0..<count).filter { arriving[$0] == 0 }
        var index = 0
        while index < order.count {
            let box = order[index]
            index += 1
            for other in next[box] {
                layers[other] = max(layers[other], layers[box] + 1)
                arriving[other] -= 1
                if arriving[other] == 0 { order.append(other) }
            }
        }
        // What leads only to one place (a remark on a late step) stands right before it, not at the start with a long arrow.
        var isFree = [Bool](repeating: true, count: count)
        for box in order where !isFree[box] || next[box].count > 1 {
            for other in next[box] { isFree[other] = false }
        }
        for box in order.reversed() where isFree[box] {
            if let nearest = next[box].map({ layers[$0] }).min() { layers[box] = nearest - 1 }
        }
        return (layers, goesBack)
    }

    private mutating func makeRows(_ layers: [Int], _ links: [Int], _ ends: [(from: Int, to: Int)], _ goesBack: [Bool]) {
        // A label goes just after the box its arrow comes from.
        let last = layers.max() ?? 0
        var labelSizes = [CGFloat](repeating: 0, count: last + 1)
        func labelLayer(_ index: Int) -> Int { goesBack[index] ? layers[ends[index].from] - 1 : layers[ends[index].from] }
        for index in ends.indices {
            if let size = sheet.labels[links[index]] { labelSizes[labelLayer(index)] = max(labelSizes[labelLayer(index)], along(size)) }
        }
        var rowOfLayer: [Int] = []
        for layer in 0...last {
            rowOfLayer.append(rowSizes.count)
            rowSizes.append(0)
            isLabelRow.append(false)
            if labelSizes[layer] > 0 {
                rowSizes.append(labelSizes[layer])
                isLabelRow.append(true)
            }
        }
        for (index, box) in boxes.enumerated() {
            let size = sheet.sizes[box], row = rowOfLayer[layers[index]]
            rowSizes[row] = max(rowSizes[row], along(size))
            items.append(Item(row: row, half: across(size) / 2, isBox: true, key: sheet.frames[box].map { down ? $0.midX : $0.midY } ?? .nan))
        }
        for index in ends.indices {
            let end = ends[index], back = goesBack[index]
            var wire = Wire(link: links[index], top: back ? end.to : end.from, bottom: back ? end.from : end.to, goesBack: back)
            if back { wire.side = sideBefore(wire) }
            let labelRow = rowOfLayer[labelLayer(index)] + 1
            let key = keyBefore(wire)
            for row in (items[wire.top].row + 1)..<max(items[wire.top].row + 1, items[wire.bottom].row) {
                let isLabel = row == labelRow && sheet.labels[links[index]] != nil
                if isLabel { wire.label = items.count }
                wire.passing.append(items.count)
                items.append(Item(row: row, half: isLabel ? across(sheet.labels[links[index]] ?? .zero) / 2 : 0, key: key))
            }
            wires.append(wire)
        }
    }

    /// The side an arrow going back had, or the right one.
    private func sideBefore(_ wire: Wire) -> Int {
        guard let start = sheet.routes[wire.link]?.first, let box = sheet.frames[boxes[wire.bottom]] else { return 1 }
        return (down ? start.x < box.minX + 1 : start.y < box.minY + 1) ? -1 : 1
    }

    /// Where a long arrow passed the layers.
    private func keyBefore(_ wire: Wire) -> CGFloat {
        guard let route = sheet.routes[wire.link], route.count > 2 else { return .nan }
        let inner = route.dropFirst().dropLast()
        return inner.reduce(0) { $0 + (down ? $1.x : $1.y) } / CGFloat(inner.count)
    }

    // MARK: The order across

    mutating func piece() -> BoardPiece {
        chooseSides()
        var crossings = arrange()
        // Another side for an arrow that goes back, when it frees one. Not on a large board: it must be there in time for the next word.
        for index in wires.indices.filter({ wires[$0].goesBack }).prefix(items.count < Self.large ? 6 : 0) where crossings > 0 {
            let before = self
            wires[index].side *= -1
            let fewer = arrange()
            if fewer < crossings { crossings = fewer } else { self = before }
        }
        addLanes()
        settleAcross()
        return drawn()
    }

    /// New arrows going back leave the side of a box where another one arrives.
    private mutating func chooseSides() {
        var used: [Int: Set<Int>] = [:]
        func arrives(_ wire: Wire, _ side: Int) -> Int { wire.top * 4 + side + 1 }
        func leaves(_ wire: Wire, _ side: Int) -> Int { wire.bottom * 4 + side + 1 }
        for index in wires.indices where wires[index].goesBack {
            let wire = wires[index]
            func clashes(_ side: Int) -> Bool {
                used[0]?.contains(leaves(wire, side)) == true || used[1]?.contains(arrives(wire, side)) == true
            }
            if sheet.routes[wire.link] == nil, clashes(wire.side), !clashes(-wire.side) { wires[index].side *= -1 }
            used[0, default: []].insert(arrives(wire, wires[index].side))
            used[1, default: []].insert(leaves(wire, wires[index].side))
        }
    }

    /// Orders every row; the crossings left.
    private mutating func arrange() -> Int {
        tie()
        let keys = seedKeys()
        rows = [[Int]](repeating: [], count: rowSizes.count)
        for index in items.indices { rows[items[index].row].append(index) }
        for row in rows.indices {
            rows[row].sort { (keys[$0], $0) < (keys[$1], $1) }
        }
        position = [Int](repeating: 0, count: items.count)
        for row in rows.indices { number(row) }
        swapNeighbours()
        var fewest = crossings()
        guard fewest > 0 else { return 0 }
        // Something still crosses: look further away, then put back whatever changed places for nothing.
        var best = rows
        for round in 0..<6 {
            sortByMedian(downwards: round.isMultiple(of: 2))
            swapNeighbours()
            let now = crossings()
            if now < fewest { (fewest, best) = (now, rows) }
            if fewest == 0 { break }
        }
        rows = best
        for row in rows.indices { number(row) }
        restoreOrder()
        return crossings()
    }

    private mutating func tie() {
        above = [[Tie]](repeating: [], count: items.count)
        below = above
        for wire in wires {
            let side = wire.goesBack ? wire.side : 0
            let path = [wire.top] + wire.passing + [wire.bottom]
            for (upper, lower) in zip(path, path.dropFirst()) {
                let (at, from) = (items[upper].isBox ? side : 0, items[lower].isBox ? side : 0)
                below[upper].append(Tie(other: lower, side: from, own: at))
                above[lower].append(Tie(other: upper, side: at, own: from))
            }
        }
    }

    private mutating func number(_ row: Int) {
        for (index, item) in rows[row].enumerated() { position[item] = index }
    }

    /// Where everything was across; what is new comes after its siblings, or level with what it hangs on.
    private func seedKeys() -> [CGFloat] {
        var keys = items.map(\.key)
        let isNew = !boxes.indices.contains { !keys[$0].isNaN }
        func mean(_ ties: [Tie]) -> CGFloat? {
            let known = ties.map { keys[$0.other] }.filter { !$0.isNaN }
            return known.isEmpty ? nil : known.reduce(0, +) / CGFloat(known.count)
        }
        if isNew {
            // From the first box on, each with all that hangs on it: a tree comes out with no crossing.
            var met: CGFloat = 0
            var forward = [[Int]](repeating: [], count: items.count)
            for wire in wires where !wire.goesBack {
                let path = [wire.top] + wire.passing + [wire.bottom]
                for (upper, lower) in zip(path, path.dropFirst()) { forward[upper].append(lower) }
            }
            let isLedTo = Set(wires.filter { !$0.goesBack }.map(\.bottom))
            for first in boxes.indices where !isLedTo.contains(first) {
                var open = [first]
                while let item = open.popLast() {
                    guard keys[item].isNaN else { continue }
                    keys[item] = met
                    met += 1
                    open += forward[item].reversed()
                }
            }
        }
        // Rows from the top: what leads to a box has its key by then.
        for item in boxes.indices.sorted(by: { (items[$0].row, $0) < (items[$1].row, $1) }) where keys[item].isNaN {
            let row = items[item].row
            func last(_ near: [Tie], _ back: [[Tie]]) -> CGFloat? {
                near.flatMap { back[$0.other] }.map(\.other).filter { $0 != item && items[$0].row == row && !keys[$0].isNaN }.map { keys[$0] }.max()
            }
            if let sibling = last(above[item], below) ?? last(below[item], above) {
                keys[item] = sibling + 0.5
            } else if let level = mean(above[item]) {
                // The first under its box: between those that hang on what is left of it and the others.
                let cousins = boxes.indices.filter { items[$0].row == row && !keys[$0].isNaN }.map { (key: keys[$0], level: mean(above[$0]) ?? keys[$0]) }
                if let left = cousins.filter({ $0.level < level }).map(\.key).max() {
                    keys[item] = left + 0.5
                } else {
                    keys[item] = cousins.map(\.key).min().map { min(level, $0 - 0.5) } ?? level
                }
            } else {
                keys[item] = mean(below[item]) ?? .greatestFiniteMagnitude
            }
        }
        for wire in wires {
            // Level with its boxes, on its own side of them when it goes back.
            let level = (keys[wire.top] + keys[wire.bottom]) / 2 + (wire.goesBack ? 0.25 * CGFloat(wire.side) : 0)
            for item in wire.passing where keys[item].isNaN || (wire.goesBack && isNew) { keys[item] = level }
        }
        return keys
    }

    private func place(_ tie: Tie) -> Int { position[tie.other] * 4 + tie.side + 1 }

    /// The arrows of `left` that cross those of `right` while they stand in this order.
    private func crossings(_ left: Int, _ right: Int) -> Int {
        var count = 0
        for ties in [above, below] {
            for one in ties[left] {
                let place = place(one)
                for other in ties[right] where place > self.place(other) { count += 1 }
            }
        }
        return count
    }

    private func crossings() -> Int {
        var count = 0
        for row in rows.indices.dropLast() {
            // In the order of their upper ends: every lower end that comes after a larger one is a crossing.
            var ends: [Int] = []
            for item in rows[row] {
                let ties = below[item].map { (own: $0.own, place: place($0)) }.sorted { ($0.own, $0.place) < ($1.own, $1.place) }
                ends += ties.map(\.place)
            }
            var tree = [Int](repeating: 0, count: rows[row + 1].count * 4 + 4)
            for (index, end) in ends.enumerated() {
                var smallerOrEqual = 0
                var node = end + 1
                while node > 0 {
                    smallerOrEqual += tree[node]
                    node -= node & -node
                }
                count += index - smallerOrEqual
                node = end + 1
                while node < tree.count {
                    tree[node] += 1
                    node += node & -node
                }
            }
        }
        return count
    }

    /// Neighbours change places only when that takes a crossing away.
    private mutating func swapNeighbours() {
        for _ in 0..<12 {
            var changed = false
            for row in rows.indices {
                for index in rows[row].indices.dropLast() {
                    let (left, right) = (rows[row][index], rows[row][index + 1])
                    guard crossings(right, left) < crossings(left, right) else { continue }
                    swap(row, index)
                    changed = true
                }
            }
            if !changed { return }
        }
    }

    private mutating func swap(_ row: Int, _ index: Int) {
        rows[row].swapAt(index, index + 1)
        position[rows[row][index]] = index
        position[rows[row][index + 1]] = index + 1
    }

    /// Two neighbours that stood the other way round go back, if nothing more crosses for it.
    private mutating func restoreOrder() {
        for _ in 0..<12 {
            var changed = false
            for row in rows.indices {
                for index in rows[row].indices.dropLast() {
                    let (left, right) = (rows[row][index], rows[row][index + 1])
                    guard items[left].key > items[right].key, crossings(right, left) <= crossings(left, right) else { continue }
                    swap(row, index)
                    changed = true
                }
            }
            if !changed { return }
        }
    }

    private mutating func sortByMedian(downwards: Bool) {
        for row in downwards ? Array(rows.indices) : rows.indices.reversed() {
            let sorted = rows[row].map { item in
                let ties = downwards ? above[item] : below[item]
                let median = ties.count > 1 ? ties.map(place).sorted()[(ties.count - 1) / 2] : ties.first.map(place) ?? position[item] * 4 + 1
                return (median: median, before: position[item], item: item)
            }.sorted { ($0.median, $0.before) < ($1.median, $1.before) }
            rows[row] = sorted.map(\.item)
            number(row)
        }
    }

    // MARK: The places across

    /// An arrow that goes back stands beside its two boxes: the one over fewer rows nearer to them.
    private mutating func addLanes() {
        for index in wires.indices.filter({ wires[$0].goesBack }).sorted(by: { (wires[$0].passing.count, $0) < (wires[$1].passing.count, $1) }) {
            let wire = wires[index]
            func lane(beside box: Int) -> Int {
                let row = items[box].row
                items.append(Item(row: row, half: 0))
                let item = items.count - 1
                var place = rows[row].firstIndex(of: box) ?? 0
                if wire.side > 0 {
                    place += 1
                    while place < rows[row].count, rows[row][place] >= firstLane { place += 1 }
                } else {
                    while place > 0, rows[row][place - 1] >= firstLane { place -= 1 }
                }
                rows[row].insert(item, at: place)
                return item
            }
            let top = lane(beside: wire.top)
            wires[index].lanes = (top, lane(beside: wire.bottom))
        }
        position = [Int](repeating: 0, count: items.count)
        for row in rows.indices { number(row) }
    }

    /// The items after this one are lanes: `addLanes` adds them last.
    private var firstLane: Int { (wires.compactMap { $0.passing.last }.max() ?? boxes.count - 1) + 1 }

    /// The least there is between the middles of two neighbours.
    private func apart(_ left: Int, _ right: Int) -> CGFloat {
        let (one, other) = (items[left], items[right])
        let gap: CGFloat
        switch (one.isBox, other.isBox) {
        case (true, true): gap = BoardLayout.boxGap
        case (false, false): gap = Self.wireGap
        default: gap = left >= firstLaneItem || right >= firstLaneItem ? Self.laneGap : Self.passGap
        }
        return one.half + gap + other.half
    }

    /// `firstLane`, once and for all.
    private var firstLaneItem = Int.max

    private mutating func settleAcross() {
        firstLaneItem = firstLane
        pulls = [[Pull]](repeating: [], count: items.count)
        for wire in wires {
            var path = [wire.top] + wire.passing + [wire.bottom]
            if let lanes = wire.lanes {
                path[0] = lanes.top
                path[path.count - 1] = lanes.bottom
            }
            for (upper, lower) in zip(path, path.dropFirst()) {
                // A long arrow is straight before a box is in the middle. One that goes back moves nothing else.
                let weight: CGFloat = wire.goesBack ? 0.01 : items[upper].isBox && items[lower].isBox ? 1 : items[upper].isBox || items[lower].isBox ? 2 : 8
                pulls[lower].append(Pull(other: upper, isAbove: true, weight: weight))
                pulls[upper].append(Pull(other: lower, isAbove: false, weight: weight))
            }
        }
        x = [CGFloat](repeating: 0, count: items.count)
        for row in rows {
            var at: CGFloat = 0
            for (index, item) in row.enumerated() {
                if index > 0 { at += apart(row[index - 1], item) }
                x[item] = at
            }
            for item in row { x[item] -= at / 2 }
        }
        for _ in 0..<4 {
            for row in rows.indices.dropFirst() { settle(row, above: true, below: false) }
            for row in rows.indices.dropLast().reversed() { settle(row, above: false, below: true) }
        }
        for _ in 0..<3 {
            for row in rows.indices { settle(row, above: true, below: true) }
            for row in rows.indices.reversed() { settle(row, above: true, below: true) }
        }
        for chain in chains() { align(chain) }
        // Whole points: borders are sharp, and boxes that should be on one axis are.
        for row in rows {
            var least = -CGFloat.infinity
            for (index, item) in row.enumerated() {
                if index > 0 { least = (x[row[index - 1]] + apart(row[index - 1], item)).rounded(.up) }
                x[item] = max(x[item].rounded(), least)
            }
        }
        // The longest first: it is the outermost.
        for index in wires.indices.sorted(by: { (wires[$1].passing.count, $0) < (wires[$0].passing.count, $1) }) { straighten(wires[index]) }
    }

    /// Each item of the row as near as it can be to the middle of what it is tied to, in order and with room between: the exact least
    /// squares, neighbours that push each other moving as one.
    private mutating func settle(_ row: Int, above: Bool, below: Bool) {
        var blocks: [(sum: CGFloat, weight: CGFloat, count: Int)] = []
        var offsets: [CGFloat] = []
        var offset: CGFloat = 0
        for (index, item) in rows[row].enumerated() {
            if index > 0 { offset += apart(rows[row][index - 1], item) }
            offsets.append(offset)
            var (sum, weight) = (CGFloat(0), CGFloat(0))
            for pull in pulls[item] where pull.isAbove ? above : below {
                sum += x[pull.other] * pull.weight
                weight += pull.weight
            }
            if weight == 0 { (sum, weight) = (x[item] * 0.05, 0.05) }
            blocks.append((sum - offset * weight, weight, 1))
            while blocks.count > 1 {
                let (one, other) = (blocks[blocks.count - 2], blocks[blocks.count - 1])
                guard one.sum / one.weight >= other.sum / other.weight else { break }
                blocks.removeLast()
                blocks[blocks.count - 1] = (one.sum + other.sum, one.weight + other.weight, one.count + other.count)
            }
        }
        var index = 0
        for block in blocks {
            for _ in 0..<block.count {
                x[rows[row][index]] = block.sum / block.weight + offsets[index]
                index += 1
            }
        }
    }

    /// Boxes one after the other with nothing else between them: they belong on one axis.
    private func chains() -> [[Int]] {
        var next = [[Int]](repeating: [], count: boxes.count)
        var arriving = [Int](repeating: 0, count: boxes.count)
        for wire in wires where !wire.goesBack {
            next[wire.top].append(wire.passing.contains { !isLabelRow[items[$0].row] } ? -1 : wire.bottom)
            arriving[wire.bottom] += 1
        }
        func follower(_ box: Int) -> Int? {
            guard next[box].count == 1, let only = next[box].first, only >= 0, arriving[only] == 1 else { return nil }
            return only
        }
        let followers = Set(boxes.indices.compactMap(follower))
        return boxes.indices.filter { !followers.contains($0) }.map { first in
            var chain = [first]
            while let box = follower(chain[chain.count - 1]) { chain.append(box) }
            return chain
        }.filter { $0.count > 1 }
    }

    private mutating func align(_ chain: [Int]) {
        let rooms = chain.map(room)
        let least = rooms.map(\.least).max() ?? 0, most = rooms.map(\.most).min() ?? 0
        guard least <= most else { return }
        // Near the end that has more to be in the middle of.
        func ties(_ box: Int) -> CGFloat { CGFloat(pulls[box].count) }
        let whole = chain.reduce(0) { $0 + ties($1) }
        let line = min(max(chain.reduce(0) { $0 + x[$1] * ties($1) } / whole, least), most)
        for box in chain { x[box] = line }
    }

    private func room(_ item: Int) -> (least: CGFloat, most: CGFloat) {
        let row = rows[items[item].row], index = position[item]
        return (
            index > 0 ? x[row[index - 1]] + apart(row[index - 1], item) : -.infinity,
            index + 1 < row.count ? x[row[index + 1]] - apart(item, row[index + 1]) : .infinity
        )
    }

    /// One line past all the rows where there is room for it, not a wave.
    private mutating func straighten(_ wire: Wire) {
        let passing = wire.passing.filter { !isLabelRow[items[$0].row] }
        let all = wire.lanes.map { [$0.top] + wire.passing + [$0.bottom] } ?? passing
        let rooms = all.map(room)
        let least = rooms.map(\.least).max() ?? 0, most = rooms.map(\.most).min() ?? 0
        if !all.isEmpty, least <= most {
            let wanted: CGFloat
            if wire.goesBack {
                let places = all.map { x[$0] }
                wanted = (wire.side > 0 ? places.max() : places.min()) ?? 0
            } else {
                wanted = [x[wire.bottom], x[wire.top]].first { (least...most).contains($0) } ?? all.reduce(0) { $0 + x[$1] } / CGFloat(all.count)
            }
            let line = min(max(wanted, least), most).rounded()
            if (least...most).contains(line) { for item in all { x[item] = line } }
        }
        // A label (or the place beside one) on the curve between two layers, where it can be.
        let path = [wire.lanes?.top ?? wire.top] + wire.passing + [wire.lanes?.bottom ?? wire.bottom]
        for index in path.indices.dropFirst().dropLast() where isLabelRow[items[path[index]].row] {
            let (least, most) = room(path[index])
            if least <= most { x[path[index]] = min(max((x[path[index - 1]] + x[path[index + 1]]) / 2, least), most) }
        }
    }

    // MARK: The drawing

    private func drawn() -> BoardPiece {
        var tops: [CGFloat] = []
        var top: CGFloat = 0
        for row in rowSizes.indices {
            tops.append(top)
            top += rowSizes[row]
            guard row + 1 < rowSizes.count else { break }
            let label = isLabelRow[row] ? rowSizes[row] : isLabelRow[row + 1] ? rowSizes[row + 1] : nil
            top += label.map { max(Self.labelGap, ((BoardLayout.layerGap - $0) / 2).rounded(.up)) } ?? BoardLayout.layerGap
        }
        func bottom(_ row: Int) -> CGFloat { tops[row] + rowSizes[row] }

        // Down: a row's boxes on one line through their middles. Right: a column's boxes start together, as text does.
        var spans: [(start: CGFloat, end: CGFloat)] = []
        var piece = BoardPiece()
        for (index, box) in boxes.enumerated() {
            let size = sheet.sizes[box], row = items[index].row
            let start = tops[row] + (down ? ((rowSizes[row] - along(size)) / 2).rounded(.down) : 0)
            spans.append((start, start + along(size)))
            piece.frames.append((box, CGRect(origin: point(x[index] - items[index].half, start), size: size)))
        }

        var leaving = [Int](repeating: 0, count: boxes.count)
        var arriving = leaving
        for wire in wires where !wire.goesBack {
            leaving[wire.top] += 1
            arriving[wire.bottom] += 1
        }
        let busySides = sidesBothWays()
        for wire in wires {
            var route: [CGPoint] = []
            /// The place beside a label: only a bend when it is off the curve between the points around it.
            var soft: Set<Int> = []
            func add(_ across: CGFloat, _ along: CGFloat) { route.append(point(across, along)) }
            func pass(_ item: Int) {
                let row = items[item].row
                if isLabelRow[row] {
                    soft.insert(route.count)
                    add(x[item], tops[row] + rowSizes[row] / 2)
                } else {
                    add(x[item], tops[row])
                    add(x[item], bottom(row))
                }
            }
            let (upper, lower) = (items[wire.top].row, items[wire.bottom].row)
            if let lanes = wire.lanes {
                func side(_ box: Int, _ way: CGFloat) -> (border: CGFloat, along: CGFloat) {
                    let middle = (spans[box].start + spans[box].end) / 2
                    return (x[box] + items[box].half * CGFloat(wire.side), middle + (busySides.contains(box * wire.side) ? way * 8 : 0))
                }
                let (end, start) = (side(wire.top, 1), side(wire.bottom, -1))
                add(end.border, end.along)
                add(x[lanes.top], end.along)
                add(x[lanes.top], bottom(upper))
                wire.passing.forEach(pass)
                add(x[lanes.bottom], tops[lower])
                add(x[lanes.bottom], start.along)
                add(start.border, start.along)
            } else {
                let firstStop = wire.passing.first { !isLabelRow[items[$0].row] } ?? wire.bottom
                let lastStop = wire.passing.last { !isLabelRow[items[$0].row] } ?? wire.top
                let isDirect = firstStop == wire.bottom
                let (start, end) = ports(
                    wire, leaving: leaving[wire.top], arriving: arriving[wire.bottom], next: isDirect ? nil : x[firstStop], last: isDirect ? nil : x[lastStop]
                )
                add(start, spans[wire.top].end)
                add(start, bottom(upper))
                wire.passing.forEach(pass)
                add(end, tops[lower])
                add(end, spans[wire.bottom].start)
            }
            if let label = wire.label, let size = sheet.labels[wire.link] {
                let middle = point(x[label], tops[items[label].row] + rowSizes[items[label].row] / 2)
                piece.labels.append((wire.link, CGRect(x: middle.x - size.width / 2, y: middle.y - size.height / 2, width: size.width, height: size.height)))
            }
            route = tidy(route, soft: soft)
            piece.routes.append((wire.link, wire.goesBack ? route.reversed() : route))
        }
        piece.fit()
        return piece
    }

    /// The boxes (times the side) where one arrow going back arrives and another leaves: those two are kept apart.
    private func sidesBothWays() -> Set<Int> {
        var ends: [Set<Int>] = [[], []]
        for wire in wires where wire.goesBack {
            ends[0].insert(wire.top * wire.side)
            ends[1].insert(wire.bottom * wire.side)
        }
        return ends[0].intersection(ends[1])
    }

    /// Where an arrow leaves the upper box and arrives on the lower one: in the middle, or as far from it as makes the arrow straight.
    private func ports(_ wire: Wire, leaving: Int, arriving: Int, next: CGFloat?, last: CGFloat?) -> (start: CGFloat, end: CGFloat) {
        /// The flat part of a border is in every shape at least this far from the middle.
        func reach(_ box: Int, alone: Bool) -> CGFloat {
            guard down else { return 4 }
            let flat = max(4, items[box].half - along(sheet.sizes[boxes[box]]) / 2 - 4)
            return alone ? flat : min(8, flat)
        }
        func near(_ wanted: CGFloat, _ box: Int, _ reach: CGFloat) -> CGFloat? { abs(wanted - x[box]) <= reach ? wanted : nil }
        let (out, into) = (reach(wire.top, alone: leaving == 1), reach(wire.bottom, alone: arriving == 1))
        if let next, let last { return (near(next, wire.top, out) ?? x[wire.top], near(last, wire.bottom, into) ?? x[wire.bottom]) }
        let (top, bottom) = (x[wire.top], x[wire.bottom])
        let least = max(top - out, bottom - into), most = min(top + out, bottom + into)
        guard least <= most else { return (top, bottom) }
        // The middle of the end that is not shared; else as near as can be to both.
        let wanted = arriving > 1 ? bottom : leaving > 1 ? top : ((top + bottom) / 2).rounded()
        let line = min(max(wanted, least), most)
        return (line, line)
    }

    private func tidy(_ route: [CGPoint], soft: Set<Int>) -> [CGPoint] {
        func across(_ point: CGPoint) -> CGFloat { down ? point.x : point.y }
        func along(_ point: CGPoint) -> CGFloat { down ? point.y : point.x }
        var kept: [CGPoint] = []
        for (index, point) in route.enumerated() {
            if soft.contains(index), let before = kept.last, index + 1 < route.count,
               abs(across(point) - (across(before) + across(route[index + 1])) / 2) < 1.5 { continue }
            if let before = kept.last, before == point { continue }
            // Three on one line are two.
            if kept.count > 1 {
                let (one, other) = (kept[kept.count - 2], kept[kept.count - 1])
                if (across(one) == across(other) && across(other) == across(point)) || (along(one) == along(other) && along(other) == along(point)) {
                    kept.removeLast()
                }
            }
            kept.append(point)
        }
        return kept
    }
}

// MARK: - Map

private struct MapPlan {
    /// From a box to the label of a branch, and from the label to what the branch leads to (its arrowhead is there).
    static let beforeLabel: CGFloat = 36
    static let afterLabel: CGFloat = 20

    let sheet: BoardSheet
    let group: BoardSheet.Group
    let root: Int
    var parent: [Int]
    /// The link each box hangs on.
    var via: [Int]
    var children: [[Int]]
    /// The link between a box and the one it hangs on that goes the other way.
    var back: [Int?]
    var frames: [CGRect]

    init(_ sheet: BoardSheet, _ group: BoardSheet.Group) {
        self.sheet = sheet
        self.group = group
        root = group.boxes[0]
        let count = sheet.sizes.count
        parent = [Int](repeating: -1, count: count)
        via = parent
        children = [[Int]](repeating: [], count: count)
        back = [Int?](repeating: nil, count: count)
        frames = [CGRect](repeating: .zero, count: count)
        makeTree()
    }

    private mutating func makeTree() {
        func isUnder(_ box: Int, _ top: Int) -> Bool {
            var at = box
            while at >= 0, at != top { at = parent[at] }
            return at == top
        }
        for link in group.links {
            let (from, to) = sheet.links[link]
            guard to != root, parent[to] < 0, !isUnder(from, to) else { continue }
            (parent[to], via[to]) = (from, link)
        }
        // What only points at the tree hangs on it by that link, with all it leads to.
        while let link = group.links.first(where: { isUnder(sheet.links[$0].from, root) != isUnder(sheet.links[$0].to, root) }) {
            let (from, to) = sheet.links[link]
            var (box, above, by) = isUnder(from, root) ? (to, from, link) : (from, to, link)
            while box >= 0 {
                let next = (parent[box], via[box])
                (parent[box], via[box]) = (above, by)
                (above, box, by) = (box, next.0, next.1)
            }
        }
        for box in group.boxes where box != root { children[parent[box]].append(box) }
        for link in group.links where isBranch(link) && !isOfTree(link) {
            let (from, to) = sheet.links[link]
            back[parent[to] == from ? to : from] = link
        }
    }

    /// How much room a box takes with all that hangs on it.
    private func height(_ box: Int) -> CGFloat {
        max(sheet.sizes[box].height, height(children[box]))
    }

    private func height(_ boxes: [Int]) -> CGFloat {
        boxes.reduce(0) { $0 + height($1) } + BoardLayout.boxGap * CGFloat(max(0, boxes.count - 1))
    }

    /// What is written on a branch: on the link the box hangs on, or on one that goes the other way along it.
    private func label(ofBranch box: Int) -> CGSize? {
        sheet.labels[via[box]] ?? back[box].flatMap { sheet.labels[$0] }
    }

    /// Between a box and one that hangs on it.
    private func isBranch(_ link: Int) -> Bool {
        let (from, to) = sheet.links[link]
        return parent[to] == from || parent[from] == to
    }

    private func gap(_ box: Int) -> CGFloat {
        let labels = children[box].compactMap { label(ofBranch: $0)?.width }
        return labels.max().map { max(BoardLayout.layerGap, Self.beforeLabel + $0 + Self.afterLabel) } ?? BoardLayout.layerGap
    }

    mutating func piece() -> BoardPiece {
        // A branch stays on its side; a new one goes where there is less.
        var sides: [[Int]] = [[], []]
        var fresh: [Int] = []
        for branch in children[root] {
            if let before = sheet.frames[branch], let middle = sheet.frames[root], abs(before.midX - middle.midX) > 1 {
                sides[before.midX > middle.midX ? 0 : 1].append(branch)
            } else {
                fresh.append(branch)
            }
        }
        for branch in fresh { sides[height(sides[0]) <= height(sides[1]) ? 0 : 1].append(branch) }
        let size = sheet.sizes[root]
        frames[root] = CGRect(x: -(size.width / 2).rounded(.down), y: -(size.height / 2).rounded(.down), width: size.width, height: size.height)
        for (index, way) in [1, -1].enumerated() { place(sides[index].sorted(), beside: root, way: CGFloat(way)) }

        var piece = BoardPiece()
        for box in group.boxes { piece.frames.append((box, frames[box])) }
        for link in group.links where isOfTree(link) { draw(link, in: &piece) }
        var detours: MapDetours?
        for link in group.links where !isOfTree(link) { drawOther(link, in: &piece, &detours) }
        piece.fit()
        return piece
    }

    private func isOfTree(_ link: Int) -> Bool { via[sheet.links[link].to] == link || via[sheet.links[link].from] == link }

    private mutating func place(_ boxes: [Int], beside box: Int, way: CGFloat) {
        var top = frames[box].midY - height(boxes) / 2
        let edge = way > 0 ? frames[box].maxX + gap(box) : frames[box].minX - gap(box)
        for child in boxes {
            let size = sheet.sizes[child], room = height(child)
            frames[child] = CGRect(x: way > 0 ? edge : edge - size.width, y: (top + (room - size.height) / 2).rounded(), width: size.width, height: size.height)
            place(children[child], beside: child, way: way)
            // Whole points may take half of one away: never from the room between two boxes.
            top = (top + room + BoardLayout.boxGap).rounded(.up)
        }
    }

    private func draw(_ link: Int, in piece: inout BoardPiece) {
        let (route, middle) = branch(link)
        piece.routes.append((link, route))
        if let size = sheet.labels[link] { piece.labels.append((link, Self.rect(size, at: middle))) }
    }

    /// From a box to one that hangs on it, or back.
    private func branch(_ link: Int) -> (route: [CGPoint], middle: CGPoint) {
        let (from, to) = sheet.links[link]
        let isOut = parent[to] == from
        let (inner, outer) = isOut ? (frames[from], frames[to]) : (frames[to], frames[from])
        let way: CGFloat = outer.midX > inner.midX ? 1 : -1
        let first = CGPoint(x: way > 0 ? inner.maxX : inner.minX, y: inner.midY), last = CGPoint(x: way > 0 ? outer.minX : outer.maxX, y: outer.midY)
        var route = [first, last]
        var middle = CGPoint(x: (first.x + last.x) / 2, y: (first.y + last.y) / 2)
        // Labels stand on the straight end of their branch: branches are as far apart there as their boxes.
        if children[isOut ? from : to].contains(where: { label(ofBranch: $0) != nil }) {
            let bend = CGPoint(x: first.x + way * Self.beforeLabel, y: last.y)
            if first.y != last.y { route.insert(bend, at: 1) }
            middle = CGPoint(x: (bend.x + last.x - way * Self.afterLabel) / 2, y: last.y)
        }
        return (isOut ? route : route.reversed(), middle)
    }

    /// A link that is not of the tree: straight over if nothing is in the way, else round the boxes.
    private func drawOther(_ link: Int, in piece: inout BoardPiece, _ detours: inout MapDetours?) {
        let (from, to) = sheet.links[link]
        let (start, end) = (frames[from], frames[to])
        let size = sheet.labels[link]
        let boxes = group.boxes.map { frames[$0] }
        let labels = piece.labels.map(\.frame)
        func isOpen(_ label: CGRect) -> Bool {
            !boxes.contains { $0.intersects(label.insetBy(dx: -3, dy: -3)) } && !labels.contains { $0.intersects(label) }
        }

        var (route, middle) = isBranch(link) ? branch(link) : straight(start, end, label: size)
        let isClear = BoardCurve.samples(route, down: false).allSatisfy { point in
            !labels.contains { $0.contains(point) }
                && !group.boxes.contains { frames[$0].insetBy(dx: $0 == from || $0 == to ? 1 : -6, dy: $0 == from || $0 == to ? 1 : -6).contains(point) }
        }
        if !isClear || !(size.map { isOpen(Self.rect($0, at: middle)) } ?? true) {
            if detours == nil {
                let others = group.links.filter { !isOfTree($0) }.compactMap { sheet.labels[$0] }
                let widest = CGSize(width: others.map(\.width).max() ?? 0, height: others.map(\.height).max() ?? 0)
                detours = MapDetours(boxes: boxes, labels: labels, widest: widest)
            }
            func take(_ way: [CGPoint]?) -> Bool {
                guard let way, let place = size.map({ Self.place($0, on: way, isOpen: isOpen) }) ?? way[0] else { return false }
                (route, middle) = (way, place)
                detours?.take(way)
                return true
            }
            // Where the box's own branch arrives.
            let inner: CGFloat? = parent[from] < 0 ? nil : start.midX > frames[parent[from]].midX ? start.minX : start.maxX
            if !take(detours?.way(from: start, to: end, notAt: inner)), let size {
                _ = (detours?.waysOutside(from: start, to: end, notAt: inner, label: size) ?? []).contains(where: take)
            }
        }
        piece.routes.append((link, route))
        if let size { piece.labels.append((link, Self.rect(size, at: middle))) }
    }

    /// The middle of the longest piece that has room for a label; pieces that go across first, words lie well on them.
    private static func place(_ size: CGSize, on route: [CGPoint], isOpen: (CGRect) -> Bool) -> CGPoint? {
        struct Piece {
            let start: CGPoint
            let end: CGPoint
            var isAcross: Bool { start.y == end.y }
            var length: CGFloat { abs(start.x - end.x) + abs(start.y - end.y) }
        }
        let pieces = zip(route, route.dropFirst()).map(Piece.init).sorted { one, other in
            one.isAcross == other.isAcross ? one.length > other.length : one.isAcross
        }
        for piece in pieces {
            let extent: CGFloat = piece.isAcross ? size.width : size.height
            // Some of the arrow is seen on both sides.
            let spare: CGFloat = piece.length / 2 - extent / 2 - 12
            var step: CGFloat = 0
            while step <= spare {
                for part: CGFloat in [0.5 - step / piece.length, 0.5 + step / piece.length] {
                    let x: CGFloat = piece.start.x + (piece.end.x - piece.start.x) * part
                    let y: CGFloat = piece.start.y + (piece.end.y - piece.start.y) * part
                    let point = CGPoint(x: x.rounded(), y: y.rounded())
                    if isOpen(rect(size, at: point)) { return point }
                }
                step += 16
            }
        }
        return nil
    }

    private static func rect(_ size: CGSize, at middle: CGPoint) -> CGRect {
        CGRect(x: middle.x - size.width / 2, y: middle.y - size.height / 2, width: size.width, height: size.height)
    }

    /// From side to side, whatever is between, and the middle of it.
    private func straight(_ start: CGRect, _ end: CGRect, label: CGSize?) -> (route: [CGPoint], middle: CGPoint) {
        if start.maxX + BoardLayout.boxGap <= end.minX || end.maxX + BoardLayout.boxGap <= start.minX {
            let way: CGFloat = end.midX > start.midX ? 1 : -1
            let route = [CGPoint(x: way > 0 ? start.maxX : start.minX, y: start.midY), CGPoint(x: way > 0 ? end.minX : end.maxX, y: end.midY)]
            return (route, CGPoint(x: (route[0].x + route[1].x) / 2, y: (route[0].y + route[1].y) / 2))
        }
        // One over the other: round them, on the outer side.
        let isRight = max(start.midX, end.midX) > frames[root].midX
        let room = max(BoardLayout.boxGap, (label?.width ?? 0) / 2 + 8).rounded(.up)
        let x = isRight ? max(start.maxX, end.maxX) + room : min(start.minX, end.minX) - room
        return ([
            CGPoint(x: isRight ? start.maxX : start.minX, y: start.midY), CGPoint(x: x, y: start.midY),
            CGPoint(x: x, y: end.midY), CGPoint(x: isRight ? end.maxX : end.minX, y: end.midY),
        ], CGPoint(x: x, y: (start.midY + end.midY) / 2))
    }
}

/// The ways between the boxes of a map, along lines beside each of them: the shortest with the fewest turns.
private struct MapDetours {
    /// How far from a box its lines are, beside it (an arrowhead and a soft corner fit) and over it (half the room between two boxes).
    static let beside: CGFloat = 20
    static let over: CGFloat = BoardLayout.boxGap / 2
    /// What a turn costs, in points of way.
    static let turn: CGFloat = 40

    let xs: [CGFloat]
    let ys: [CGFloat]
    /// From each crossing to the next one on the right, and to the next one below: how much longer than it is it counts; infinite when
    /// a box is in the way. A way that another arrow took costs more: two on one line would read as one.
    var right: [CGFloat]
    var below: [CGFloat]
    /// How much may still be searched. A map with very many such links must not hold the drawing up: the last ones go straight.
    var budget = 40_000

    /// `widest`: the room of the largest label a way may have to carry. Outside the whole map there is a line on each side where it fits.
    init(boxes: [CGRect], labels: [CGRect], widest: CGSize) {
        let whole = boxes.dropFirst().reduce(boxes[0]) { $0.union($1) }
        let outside = whole.insetBy(dx: -max(30, widest.width / 2 + 10).rounded(.up), dy: -max(30, widest.height / 2 + 10).rounded(.up))
        xs = Set(boxes.flatMap { [$0.minX - Self.beside, $0.maxX + Self.beside] } + [outside.minX, outside.maxX]).sorted()
        ys = Set(boxes.flatMap { [$0.minY - Self.over, $0.maxY + Self.over] } + [outside.minY, outside.maxY]).sorted()
        let (xs, ys) = (xs, ys)
        right = [CGFloat](repeating: 1, count: xs.count * ys.count)
        below = right
        for rect in boxes.map({ $0.insetBy(dx: -8, dy: -8) }) + labels {
            for row in ys.indices where ys[row] > rect.minY && ys[row] < rect.maxY {
                for column in 0..<(xs.count - 1) where xs[column] < rect.maxX && xs[column + 1] > rect.minX { right[row * xs.count + column] = .infinity }
            }
            for column in xs.indices where xs[column] > rect.minX && xs[column] < rect.maxX {
                for row in 0..<(ys.count - 1) where ys[row] < rect.maxY && ys[row + 1] > rect.minY { below[row * xs.count + column] = .infinity }
            }
        }
    }

    private struct Door {
        let crossing: Int
        /// The middle of the box's side, and the point on the line beside it.
        let side: CGPoint
        let corner: CGPoint
        /// What it costs to get from the box to the crossing.
        let cost: CGFloat
    }

    /// The four crossings at the corners of a box. `busy`: the side where an arrow arrives, to leave there would read as one with it.
    private func doors(_ box: CGRect, busy: CGFloat? = nil) -> [Door] {
        var doors: [Door] = []
        for (side, x) in [(box.minX, box.minX - Self.beside), (box.maxX, box.maxX + Self.beside)] {
            for y in [box.minY - Self.over, box.maxY + Self.over] {
                guard let column = xs.firstIndex(of: x), let row = ys.firstIndex(of: y) else { continue }
                doors.append(Door(
                    crossing: row * xs.count + column, side: CGPoint(x: side, y: box.midY), corner: CGPoint(x: x, y: box.midY),
                    cost: Self.beside + abs(y - box.midY) + Self.turn + (side == busy ? 400 : 0)
                ))
            }
        }
        return doors
    }

    /// From the side of one box to the side of another.
    mutating func way(from start: CGRect, to end: CGRect, notAt busy: CGFloat?) -> [CGPoint]? {
        let (starts, ends) = (doors(start, busy: busy), doors(end))
        return search(starts.map { ($0.crossing, $0.cost) }, ends.map { ($0.crossing, $0.cost) }).map { join($0.crossings, starts, ends) }
    }

    /// Ways that go along one side of the whole map, far enough for a label, the shortest first.
    mutating func waysOutside(from start: CGRect, to end: CGRect, notAt busy: CGFloat?, label: CGSize) -> [[CGPoint]] {
        let (starts, ends) = (doors(start, busy: busy), doors(end))
        /// Two lines at least this far apart, about the middle of both boxes, in the order in which the way meets them.
        func pair(_ lines: [CGFloat], _ one: CGFloat, _ other: CGFloat, _ length: CGFloat) -> (Int, Int) {
            let middle = (one + other) / 2
            let least = lines.lastIndex { $0 <= middle - length / 2 } ?? 0
            let most = lines.firstIndex { $0 >= lines[least] + length } ?? lines.count - 1
            return one <= other ? (least, most) : (most, least)
        }
        let columns = pair(xs, start.midX, end.midX, label.width + 32), rows = pair(ys, start.midY, end.midY, label.height + 32)
        let lanes = [0, ys.count - 1].map { ($0 * xs.count + columns.0, $0 * xs.count + columns.1) }
            + [0, xs.count - 1].map { (rows.0 * xs.count + $0, rows.1 * xs.count + $0) }
        var ways: [(cost: CGFloat, way: [CGPoint])] = []
        for (first, last) in lanes {
            guard let there = search(starts.map { ($0.crossing, $0.cost) }, [(first, 0)]), let back = search([(last, 0)], ends.map { ($0.crossing, $0.cost) })
            else { continue }
            ways.append((there.cost + back.cost, join(there.crossings + back.crossings, starts, ends)))
        }
        return ways.sorted { $0.cost < $1.cost }.map(\.way)
    }

    /// Another arrow goes this way.
    mutating func take(_ way: [CGPoint]) {
        for (one, other) in zip(way, way.dropFirst()) {
            if one.y == other.y, let row = ys.firstIndex(of: one.y) {
                for column in 0..<(xs.count - 1) where xs[column] < max(one.x, other.x) && xs[column + 1] > min(one.x, other.x) { right[row * xs.count + column] *= 3 }
            } else if one.x == other.x, let column = xs.firstIndex(of: one.x) {
                for row in 0..<(ys.count - 1) where ys[row] < max(one.y, other.y) && ys[row + 1] > min(one.y, other.y) { below[row * xs.count + column] *= 3 }
            }
        }
    }

    private func join(_ crossings: [Int], _ starts: [Door], _ ends: [Door]) -> [CGPoint] {
        var points = crossings.map { CGPoint(x: xs[$0 % xs.count], y: ys[$0 / xs.count]) }
        if let door = starts.first(where: { $0.crossing == crossings.first }) { points = [door.side, door.corner] + points }
        if let door = ends.first(where: { $0.crossing == crossings.last }) { points += [door.corner, door.side] }
        // Only where it turns.
        var way: [CGPoint] = []
        for point in points where point != way.last {
            if way.count > 1 {
                let (before, last) = (way[way.count - 2], way[way.count - 1])
                if (before.x == last.x && last.x == point.x) || (before.y == last.y && last.y == point.y) { way.removeLast() }
            }
            way.append(point)
        }
        return way
    }

    /// The cheapest way over the crossings (Dijkstra; each crossing twice, reached across or down).
    private mutating func search(_ starts: [(crossing: Int, cost: CGFloat)], _ ends: [(crossing: Int, cost: CGFloat)]) -> (crossings: [Int], cost: CGFloat)? {
        let count = xs.count * ys.count
        guard budget > 0 else { return nil }
        var costs = [CGFloat](repeating: .infinity, count: 2 * count + 1)
        var before = [Int](repeating: -1, count: 2 * count + 1)
        let arrival = 2 * count
        var heap = CostHeap()
        func reach(_ state: Int, _ cost: CGFloat, from last: Int) {
            guard cost < costs[state] else { return }
            (costs[state], before[state]) = (cost, last)
            heap.push(cost, state)
        }
        for start in starts { reach(2 * start.crossing + 1, start.cost, from: -1) }
        while let (cost, state) = heap.pop() {
            guard cost <= costs[state] else { continue }
            if state == arrival { break }
            budget -= 1
            guard budget > 0 else { return nil }
            let (crossing, isDown) = (state / 2, state % 2 == 1)
            let (column, row) = (crossing % xs.count, crossing / xs.count)
            for end in ends where end.crossing == crossing { reach(arrival, cost + end.cost + (isDown ? 0 : Self.turn), from: state) }
            let across = cost + (isDown ? Self.turn : 0), down = cost + (isDown ? 0 : Self.turn)
            if column + 1 < xs.count { reach(2 * (crossing + 1), across + right[crossing] * (xs[column + 1] - xs[column]), from: state) }
            if column > 0 { reach(2 * (crossing - 1), across + right[crossing - 1] * (xs[column] - xs[column - 1]), from: state) }
            if row + 1 < ys.count { reach(2 * (crossing + xs.count) + 1, down + below[crossing] * (ys[row + 1] - ys[row]), from: state) }
            if row > 0 { reach(2 * (crossing - xs.count) + 1, down + below[crossing - xs.count] * (ys[row] - ys[row - 1]), from: state) }
        }
        guard costs[arrival].isFinite else { return nil }
        var way: [Int] = []
        var state = before[arrival]
        while state >= 0 {
            way.append(state / 2)
            state = before[state]
        }
        return (way.reversed(), costs[arrival])
    }
}

/// The cheapest first.
private struct CostHeap {
    private var items: [(cost: CGFloat, state: Int)] = []

    mutating func push(_ cost: CGFloat, _ state: Int) {
        items.append((cost, state))
        var index = items.count - 1
        while index > 0, items[(index - 1) / 2].cost > items[index].cost {
            items.swapAt(index, (index - 1) / 2)
            index = (index - 1) / 2
        }
    }

    mutating func pop() -> (cost: CGFloat, state: Int)? {
        guard let first = items.first else { return nil }
        let last = items.removeLast()
        guard !items.isEmpty else { return first }
        items[0] = last
        var index = 0
        while true {
            var least = index
            for child in [2 * index + 1, 2 * index + 2] where child < items.count && items[child].cost < items[least].cost { least = child }
            guard least != index else { return first }
            items.swapAt(index, least)
            index = least
        }
    }
}

// MARK: - From point to point

/// How an arrow goes through the points of its route: straight where two of them are level, a soft corner between two straight
/// pieces, else an S that leaves and arrives the way the flow goes. An S stays between its two points, in the room between two layers.
public enum BoardCurve {
    public enum Step: Equatable, Sendable {
        case line(CGPoint)
        case curve(CGPoint, control1: CGPoint, control2: CGPoint)

        public var end: CGPoint {
            switch self {
            case .line(let end), .curve(let end, _, _): end
            }
        }
    }

    static let corner: CGFloat = 14

    /// From the first of `points` on. `down`: the flow goes down (otherwise sideways, a map too).
    public static func steps(_ points: [CGPoint], down: Bool) -> [Step] {
        guard points.count > 1 else { return [] }
        func isStraight(_ index: Int) -> Bool {
            abs(points[index].x - points[index + 1].x) < 0.5 || abs(points[index].y - points[index + 1].y) < 0.5
        }
        /// The way the line goes at a point where an S begins or ends, one point long the way the flow goes.
        func heading(_ index: Int, on segment: Int) -> CGVector {
            let step = CGVector(dx: points[segment + 1].x - points[segment].x, dy: points[segment + 1].y - points[segment].y)
            let main = down ? CGVector(dx: 0, dy: step.dy < 0 ? -1 : 1) : CGVector(dx: step.dx < 0 ? -1 : 1, dy: 0)
            guard index > 0, index + 1 < points.count, !isStraight(index - 1), !isStraight(index) else { return main }
            // Between two S the way of both together: it goes through without a wave.
            let across = CGVector(dx: points[index + 1].x - points[index - 1].x, dy: points[index + 1].y - points[index - 1].y)
            let length = down ? abs(across.dy) : abs(across.dx)
            return length < 1 ? main : CGVector(dx: across.dx / length, dy: across.dy / length)
        }
        var steps: [Step] = []
        for index in 0..<(points.count - 1) {
            let (start, end) = (points[index], points[index + 1])
            guard isStraight(index) else {
                let reach = (down ? abs(end.y - start.y) : abs(end.x - start.x)) / 2
                let (out, into) = (heading(index, on: index), heading(index + 1, on: index))
                steps.append(.curve(
                    end, control1: CGPoint(x: start.x + out.dx * reach, y: start.y + out.dy * reach),
                    control2: CGPoint(x: end.x - into.dx * reach, y: end.y - into.dy * reach)
                ))
                continue
            }
            guard index + 2 < points.count, isStraight(index + 1) else {
                steps.append(.line(end))
                continue
            }
            // A corner.
            let after = points[index + 2]
            let (before, next) = (hypot(end.x - start.x, end.y - start.y), hypot(after.x - end.x, after.y - end.y))
            let radius = min(corner, before / 2, next / 2)
            guard radius > 0.5 else {
                steps.append(.line(end))
                continue
            }
            func toward(_ other: CGPoint, _ length: CGFloat, _ distance: CGFloat) -> CGPoint {
                CGPoint(x: end.x + (other.x - end.x) / length * distance, y: end.y + (other.y - end.y) / length * distance)
            }
            steps.append(.line(toward(start, before, radius)))
            steps.append(.curve(toward(after, next, radius), control1: toward(start, before, radius * 0.45), control2: toward(after, next, radius * 0.45)))
        }
        return steps
    }

    /// Points along it, near enough to each other to be a line.
    public static func samples(_ points: [CGPoint], down: Bool) -> [CGPoint] {
        guard let first = points.first else { return [] }
        var samples = [first]
        for step in steps(points, down: down) {
            let start = samples[samples.count - 1]
            switch step {
            case .line(let end):
                let count = max(1, Int(hypot(end.x - start.x, end.y - start.y) / 8))
                samples += (1...count).map { index in
                    let part = CGFloat(index) / CGFloat(count)
                    return CGPoint(x: start.x + (end.x - start.x) * part, y: start.y + (end.y - start.y) * part)
                }
            case .curve(let end, let one, let two):
                samples += (1...16).map { index in
                    let part = CGFloat(index) / 16, rest = 1 - part
                    let (a, b, c, d) = (rest * rest * rest, 3 * rest * rest * part, 3 * rest * part * part, part * part * part)
                    return CGPoint(x: a * start.x + b * one.x + c * two.x + d * end.x, y: a * start.y + b * one.y + c * two.y + d * end.y)
                }
            }
        }
        return samples
    }
}
