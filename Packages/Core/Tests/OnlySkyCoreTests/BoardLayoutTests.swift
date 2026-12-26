// Where the board's boxes and arrows go. What must always hold is checked on many drawn-at-random diagrams, as
// they grow line by line: no overlap, arrows from border to border and never through a box, and boxes that stay where they were.
import Foundation
import Testing
@testable import OnlySkyCore

/// The same numbers every time.
private struct Dice {
    var state: UInt64

    mutating func roll(_ sides: Int) -> Int {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Int((state >> 33) % UInt64(sides))
    }
}

private func diagram(_ lines: String) -> BoardDiagram {
    BoardDiagram(edits: lines.split(separator: "\n").compactMap { BoardEdit(line: String($0)) })
}

/// A size for every box, and one for every arrow's label.
private func sizes(_ diagram: BoardDiagram, seed: Int = 0) -> [String: CGSize] {
    var sizes: [String: CGSize] = [:]
    for (index, node) in diagram.nodes.enumerated() {
        sizes[node.id] = CGSize(width: 70 + CGFloat((index * 37 + seed * 11) % 66) * 2, height: [40, 56, 72][(index + seed) % 3])
    }
    for link in diagram.links where !link.label.isEmpty {
        sizes[link.id] = CGSize(width: 12 + CGFloat(link.label.count) * 7, height: 18)
    }
    return sizes
}

private func place(_ diagram: BoardDiagram, _ previous: BoardPlacement? = nil) -> BoardPlacement {
    BoardLayout.place(diagram, sizes: sizes(diagram), previous: previous)
}

/// Any diagram: links go anywhere, back too.
private func random(_ dice: inout Dice, nodes: Int, links: Int, layout: BoardDiagram.Layout) -> BoardDiagram {
    var diagram = BoardDiagram()
    diagram.apply(.layout(layout))
    for index in 0..<nodes { diagram.apply(.node(.init(id: "n\(index)", label: "Box \(index)"))) }
    for _ in 0..<links {
        let label = dice.roll(4) == 0 ? String(repeating: "x", count: 2 + dice.roll(14)) : ""
        diagram.apply(.link(.init(from: "n\(dice.roll(nodes))", to: "n\(dice.roll(nodes))", label: label)))
    }
    return diagram
}

private func isOnBorder(_ point: CGPoint, of frame: CGRect) -> Bool {
    let near: CGFloat = 0.51
    guard frame.insetBy(dx: -near, dy: -near).contains(point) else { return false }
    return min(abs(point.x - frame.minX), abs(point.x - frame.maxX), abs(point.y - frame.minY), abs(point.y - frame.maxY)) <= near
}

/// What must hold for any drawing. In a map with very many links that are not of the tree, the last of them may pass behind a box.
private func check(_ diagram: BoardDiagram, _ placement: BoardPlacement, _ comment: Comment, isCrowded: Bool = false) {
    #expect(Set(placement.frames.keys) == Set(diagram.nodes.map(\.id)), comment)
    #expect(Set(placement.routes.keys) == Set(diagram.links.map(\.id)), comment)
    let given = sizes(diagram)
    let whole = CGRect(origin: .zero, size: placement.size).insetBy(dx: -0.01, dy: -0.01)
    for (id, frame) in placement.frames {
        #expect(frame.size == given[id], comment)
        #expect(whole.contains(frame), "\(comment): \(id) outside")
    }
    let boxes = diagram.nodes.compactMap { placement.frames[$0.id] }
    for (index, box) in boxes.enumerated() {
        let grown = box.insetBy(dx: -(BoardLayout.boxGap - 0.01), dy: -(BoardLayout.boxGap - 0.01))
        #expect(!boxes[(index + 1)...].contains { $0.intersects(grown) }, "\(comment): boxes closer than \(BoardLayout.boxGap)")
    }
    for link in diagram.links {
        guard let route = placement.routes[link.id], let first = route.first, let last = route.last, route.count >= 2,
              let from = placement.frames[link.from], let to = placement.frames[link.to]
        else {
            Issue.record("\(comment): \(link.id) has no route")
            continue
        }
        #expect(isOnBorder(first, of: from), "\(comment): \(link.id) starts off its box")
        #expect(isOnBorder(last, of: to), "\(comment): \(link.id) ends off its box")
        #expect(route.allSatisfy(whole.contains), "\(comment): \(link.id) outside")
        if link.label.isEmpty == false {
            #expect(placement.labels[link.id]?.size == given[link.id], "\(comment): \(link.id) has no room for its label")
        }
        guard !isCrowded else { continue }
        let line = BoardCurve.samples(route, down: diagram.layout == .down)
        for node in diagram.nodes {
            guard let box = placement.frames[node.id]?.insetBy(dx: 1, dy: 1) else { continue }
            #expect(!line.contains(where: box.contains), "\(comment): \(link.id) goes through \(node.id)")
        }
    }
    guard !isCrowded else { return }
    let labels = placement.labels.values.map { $0.insetBy(dx: 0.01, dy: 0.01) }
    for (index, label) in labels.enumerated() {
        #expect(!boxes.contains { $0.intersects(label) }, "\(comment): a label on a box")
        #expect(!labels[(index + 1)...].contains { $0.intersects(label) }, "\(comment): a label on another")
    }
}

/// The boxes of `ids` from left to right (or from top to bottom).
private func order(_ ids: [String], in placement: BoardPlacement, across: KeyPath<CGRect, CGFloat> = \.midX) -> [String] {
    ids.sorted { placement.frames[$0]![keyPath: across] < placement.frames[$1]![keyPath: across] }
}

@Suite("The board's layout")
struct BoardLayoutTests {
    @Test("A flow goes down: one box under the other on one axis, 56 pt apart, arrows straight from border to border")
    func chain() {
        let flow = diagram("node a start Idea\nnode b step Prototipo\nnode c step Lancio\nlink a b\nlink b c")
        let placement = place(flow)
        check(flow, placement, "chain")
        let (a, b, c) = (placement.frames["a"]!, placement.frames["b"]!, placement.frames["c"]!)
        #expect(a.midX == b.midX && b.midX == c.midX)
        #expect(b.minY - a.maxY == BoardLayout.layerGap && c.minY - b.maxY == BoardLayout.layerGap)
        #expect(placement.routes["a>b"] == [CGPoint(x: a.midX, y: a.maxY), CGPoint(x: b.midX, y: b.minY)])
        #expect(placement.size == CGSize(width: max(a.width, b.width, c.width), height: c.maxY))
    }

    @Test("…or to the right")
    func chainRight() {
        let flow = diagram("layout right\nnode a start Idea\nnode b step Prototipo\nnode c step Lancio\nlink a b\nlink b c")
        let placement = place(flow)
        check(flow, placement, "chain right")
        let (a, b, c) = (placement.frames["a"]!, placement.frames["b"]!, placement.frames["c"]!)
        #expect(a.midY == b.midY && b.midY == c.midY)
        #expect(b.minX - a.maxX == BoardLayout.layerGap && c.minX - b.maxX == BoardLayout.layerGap)
        #expect(placement.routes["b>c"] == [CGPoint(x: b.maxX, y: b.midY), CGPoint(x: c.minX, y: c.midY)])
    }

    @Test("Layers by the longest path: a box stands after everything that leads to it, and what leads only there stands right before")
    func layers() {
        let flow = diagram("node a step A\nnode b step B\nnode c step C\nnode d step D\nnode n note N\nlink a b\nlink b c\nlink a c\nlink c d\nlink n d")
        let placement = place(flow)
        check(flow, placement, "layers")
        let tops = ["a", "b", "c", "d"].map { placement.frames[$0]!.minY }
        #expect(tops == tops.sorted() && Set(tops).count == 4)
        #expect(placement.frames["n"]!.midY == placement.frames["c"]!.midY)
    }

    @Test("A choice: its ways out side by side in the order they were said, the choice above their middle; labels on their arrows")
    func choice() {
        let flow = diagram("node a choice Approvata?\nnode b step Pubblica\nnode c step Correggi\nlink a b sì\nlink a c no")
        let placement = place(flow)
        check(flow, placement, "choice")
        let (a, b, c) = (placement.frames["a"]!, placement.frames["b"]!, placement.frames["c"]!)
        #expect(b.maxX < c.minX && b.midY == c.midY)
        #expect(abs(a.midX - (b.midX + c.midX) / 2) <= 1)
        #expect(placement.labels["a>b"]!.midX < placement.labels["a>c"]!.midX)
        #expect(placement.labels["a>b"]!.minY > a.maxY && placement.labels["a>b"]!.maxY < b.minY)
    }

    @Test("A cycle: the link that closes it goes back beside the boxes, from side to side", arguments: BoardDiagram.Layout.allCases.filter { $0 != .map })
    func cycle(layout: BoardDiagram.Layout) {
        let flow = diagram("layout \(layout.rawValue)\nnode a start A\nnode b step B\nnode c choice C\nnode d step D\nlink a b\nlink b c\nlink c d sì\nlink c a no, da capo\nlink d a")
        let placement = place(flow)
        check(flow, placement, "cycle")
        let along: KeyPath<CGRect, CGFloat> = layout == .down ? \.minY : \.minX
        let places = ["a", "b", "c", "d"].map { placement.frames[$0]![keyPath: along] }
        #expect(places == places.sorted())
        let (from, to) = (placement.routes["c>a"]!.first!, placement.routes["c>a"]!.last!)
        let (c, a) = (placement.frames["c"]!, placement.frames["a"]!)
        #expect(layout == .down ? from.y == c.midY && to.y == a.midY : from.x == c.midX && to.x == a.midX)
    }

    @Test("Two boxes that lead to each other have two arrows, not one over the other")
    func thereAndBack() {
        let flow = diagram("node a step A\nnode b step B\nlink a b chiede\nlink b a risponde")
        let placement = place(flow)
        check(flow, placement, "there and back")
        #expect(!placement.labels["a>b"]!.intersects(placement.labels["b>a"]!))
    }

    @Test("Boxes with no link are a list: rows from left to right, wrapped; a new one moves none of the others")
    func loose() {
        var ideas = BoardDiagram()
        var before: BoardPlacement?
        for index in 0..<40 {
            ideas.apply(.node(.init(id: "n\(index)", label: "Idea \(index)")))
            let placement = place(ideas, before)
            check(ideas, placement, "loose \(index)")
            #expect(placement.size.width <= BoardLayout.rowWidth)
            for (id, frame) in before?.frames ?? [:] {
                #expect(placement.frames[id]!.minX == frame.minX, "\(id) moved sideways")
            }
            before = placement
        }
        #expect(before!.size.height > 300)
        let first = before!.frames["n0"]!, second = before!.frames["n1"]!
        #expect(first.midY == second.midY && first.maxX < second.minX)
    }

    @Test("Beside a flow, the boxes with no link go in a row of their own under it")
    func looseUnderFlow() {
        let flow = diagram("node a step A\nnode x note X\nnode b step B\nnode y note Y\nlink a b")
        let placement = place(flow)
        check(flow, placement, "loose under a flow")
        #expect(placement.frames["x"]!.minY >= placement.frames["b"]!.maxY + BoardLayout.boxGap)
        #expect(placement.frames["x"]!.midY == placement.frames["y"]!.midY)
    }

    @Test("Map: the first box in the middle, branches on both sides, each branch's own beyond it")
    func map() {
        let map = diagram("layout map\nnode r start Viaggio\nnode a step Volo\nnode b step Hotel\nnode c step Cibo\nnode d step Musei\nnode a1 step Orari\nnode a2 step Prezzi\nlink r a\nlink r b\nlink r c\nlink r d\nlink a a1\nlink a a2")
        let placement = place(map)
        check(map, placement, "map")
        let root = placement.frames["r"]!
        let left = ["a", "b", "c", "d"].filter { placement.frames[$0]!.maxX <= root.minX - BoardLayout.layerGap }
        let right = ["a", "b", "c", "d"].filter { placement.frames[$0]!.minX >= root.maxX + BoardLayout.layerGap }
        #expect(!left.isEmpty && !right.isEmpty && left.count + right.count == 4)
        let (a, a1, a2) = (placement.frames["a"]!, placement.frames["a1"]!, placement.frames["a2"]!)
        let isRight = right.contains("a")
        #expect(isRight ? a1.minX >= a.maxX + BoardLayout.layerGap : a1.maxX <= a.minX - BoardLayout.layerGap)
        #expect(a1.maxY < a2.minY && a1.midY < a.midY && a.midY < a2.midY)
    }

    @Test("Map: a tree by the first link in, the other links drawn over it; a box that only points at the tree is on it too")
    func mapTree() {
        let map = diagram("layout map\nnode r start R\nnode a step A\nnode b step B\nnode c step C\nnode x step X\nlink r a\nlink r b\nlink a c\nlink b c\nlink c r\nlink x a")
        let placement = place(map)
        check(map, placement, "map tree")
        let sides = ["a", "c", "x"].map { placement.frames[$0]!.midX < placement.frames["r"]!.midX }
        #expect(Set(sides).count == 1)
        #expect(sides[0] != (placement.frames["b"]!.midX < placement.frames["r"]!.midX))
    }

    @Test("Any diagram: nothing overlaps, arrows go from border to border and never through a box", arguments: BoardDiagram.Layout.allCases)
    func anyDiagram(layout: BoardDiagram.Layout) {
        var dice = Dice(state: 30)
        for round in 0..<60 {
            let nodes = 2 + dice.roll(18)
            let drawn = random(&dice, nodes: nodes, links: dice.roll(nodes * 2), layout: layout)
            check(drawn, place(drawn), "\(layout) \(round)\n\(drawn.text)")
        }
    }

    @Test("The same while it grows and shrinks, each time from the last placement", arguments: BoardDiagram.Layout.allCases)
    func growing(layout: BoardDiagram.Layout) {
        var dice = Dice(state: 7)
        for round in 0..<8 {
            var drawn = BoardDiagram()
            drawn.apply(.layout(layout))
            var before: BoardPlacement?
            for step in 0..<40 {
                let (one, other) = ("n\(dice.roll(14))", "n\(dice.roll(14))")
                switch dice.roll(8) {
                case 0...2: drawn.apply(.node(.init(id: "n\(drawn.nodes.count)", label: "Box")))
                case 3...5: drawn.apply(.link(.init(from: one, to: other, label: dice.roll(3) == 0 ? "se va bene" : "")))
                case 6: drawn.apply(.unlink(from: one, to: other))
                default: if step > 20 { drawn.apply(.drop(one)) }
                }
                let placement = place(drawn, before)
                check(drawn, placement, "\(layout) \(round).\(step)\n\(drawn.text)")
                before = placement
            }
        }
    }

    // MARK: - Steady

    @Test("A new last box leaves the rest of a flow where it was")
    func steadyChain() {
        var flow = diagram("node a start Idea\nnode b step Prototipo\nnode c step Lancio\nlink a b\nlink b c")
        let before = place(flow)
        flow.apply(.node(.init(id: "d", label: "Fine")))
        flow.apply(.link(.init(from: "c", to: "d")))
        let after = place(flow, before)
        let shift = after.frames["a"]!.midX - before.frames["a"]!.midX
        for id in ["a", "b", "c"] {
            #expect(after.frames[id]!.minY == before.frames[id]!.minY)
            #expect(after.frames[id]!.midX - before.frames[id]!.midX == shift)
        }
    }

    @Test("A tree that grows leaf by leaf never swaps two boxes of a layer", arguments: [BoardDiagram.Layout.down, .right])
    func steadyTree(layout: BoardDiagram.Layout) {
        let across: KeyPath<CGRect, CGFloat> = layout == .down ? \.midX : \.midY
        let along: KeyPath<CGRect, CGFloat> = layout == .down ? \.midY : \.minX
        var dice = Dice(state: 99)
        for _ in 0..<12 {
            var tree = diagram("layout \(layout.rawValue)\nnode n0 start Inizio")
            var before = place(tree)
            for index in 1..<24 {
                tree.apply(.node(.init(id: "n\(index)", label: "Box")))
                tree.apply(.link(.init(from: "n\(dice.roll(index))", to: "n\(index)")))
                let after = place(tree, before)
                for one in 0..<index {
                    for other in 0..<one {
                        let (a, b) = ("n\(one)", "n\(other)")
                        guard before.frames[a]![keyPath: along] == before.frames[b]![keyPath: along],
                              after.frames[a]![keyPath: along] == after.frames[b]![keyPath: along] else { continue }
                        let was = before.frames[a]![keyPath: across] < before.frames[b]![keyPath: across]
                        #expect(was == (after.frames[a]![keyPath: across] < after.frames[b]![keyPath: across]), "\(a) and \(b) swapped\n\(tree.text)")
                    }
                }
                before = after
            }
        }
    }

    @Test("The order there was stays, even if another would do; it changes when a crossing goes away")
    func steadyOrder() {
        let fan = diagram("node a step A\nnode b step B\nnode c step C\nnode d step D\nlink a b\nlink a c\nlink a d")
        var before = place(fan)
        #expect(order(["b", "c", "d"], in: before) == ["b", "c", "d"])
        (before.frames["b"], before.frames["d"]) = (before.frames["d"], before.frames["b"])
        #expect(order(["b", "c", "d"], in: place(fan, before)) == ["d", "c", "b"])

        var pairs = diagram("node r step R\nnode a step A\nnode b step B\nnode c step C\nnode d step D\nlink r a\nlink r b\nlink a c\nlink b d")
        let straight = place(pairs)
        #expect(order(["c", "d"], in: straight) == ["c", "d"])
        for edit in [BoardEdit.unlink(from: "a", to: "c"), .unlink(from: "b", to: "d"), .link(.init(from: "a", to: "d")), .link(.init(from: "b", to: "c"))] {
            pairs.apply(edit)
        }
        let turned = place(pairs, straight)
        #expect(order(["a", "b"], in: turned) == order(["c", "d"], in: turned).map { ["c": "b", "d": "a"][$0]! })
    }

    @Test("A box waits under the drawing until its link comes: then it goes after its siblings, wherever it waited")
    func waited() {
        for layout in ["down", "map"] {
            var grown = diagram("layout \(layout)\nnode r start R")
            var before = place(grown)
            for index in 0..<6 {
                for edit in [BoardEdit.node(.init(id: "n\(index)", label: "Box")), .link(.init(from: "r", to: "n\(index)"))] {
                    grown.apply(edit)
                    before = place(grown, before)
                }
            }
            let ids = (0..<6).map { "n\($0)" }
            if layout == "down" {
                #expect(order(ids, in: before) == ids)
            } else {
                #expect(ids.filter { before.frames[$0]!.midX < before.frames["r"]!.midX }.count == 3)
            }
        }
    }

    @Test("Steps one after the other are on one axis, whatever else leads to the first or away from the last")
    func axis() {
        let flow = diagram("node a choice A\nnode n note N\nnode b step B\nnode c choice C\nnode d step D\nlink a b no\nlink a d sì\nlink n b\nlink b c\nlink c d sì\nlink c a no")
        let placement = place(flow)
        check(flow, placement, "axis")
        #expect(placement.frames["b"]!.midX == placement.frames["c"]!.midX)
    }

    @Test("In a map, a link that is not of the tree goes round the boxes, its label in the open")
    func mapDetours() {
        let tree = """
        layout map
        node r start Vendite in calo
        node a step Prezzi alti
        node b step Meno visite al sito
        node c step Consegne lente
        node d data Dati di novembre
        node a1 step Sconto
        node a2 step Un listino molto più semplice per chi torna
        node b1 step Pubblicità ferma
        node b2 step Sito lento
        node c1 choice Cambiare corriere?
        node c2 step Magazzino
        link r a
        link r b
        link r c
        link r d si vede nei
        link a a1
        link a a2
        link b b1
        link b b2
        link c c1
        link c c2
        """
        let ids = ["a", "b", "c", "d", "a1", "a2", "b1", "b2", "c1", "c2"]
        for from in ids {
            for to in ids + ["r"] where from != to && !tree.contains("link \(from) \(to)") {
                let map = diagram(tree + "\nlink \(from) \(to) confermato dai")
                check(map, place(map), "\(from) to \(to)")
            }
        }
        // It leaves where no branch arrives.
        let one = place(diagram(tree + "\nlink b1 d confermato dai"))
        #expect(one.routes["b1>d"]!.first != one.routes["b>b1"]!.last)
        // A few at once.
        let map = diagram(tree + "\nlink b1 d\nlink c2 a1 porta a\nlink a2 c\nlink d b2")
        check(map, place(map), "four at once")
    }

    @Test("A map's branches keep their side, whatever grows on them")
    func steadyMap() {
        var map = diagram("layout map\nnode r start R")
        var before = place(map)
        var sides: [String: Bool] = [:]
        for index in 0..<24 {
            let parent = index < 5 ? "r" : "n\(index % 3)"
            map.apply(.node(.init(id: "n\(index)", label: "Box")))
            map.apply(.link(.init(from: parent, to: "n\(index)")))
            before = place(map, before)
            check(map, before, "map \(index)")
            for box in 0...index {
                let isLeft = before.frames["n\(box)"]!.midX < before.frames["r"]!.midX
                #expect(sides["n\(box)"] ?? isLeft == isLeft, "n\(box) changed side")
                sides["n\(box)"] = isLeft
            }
        }
        #expect(Set(sides.values).count == 2)
    }

    @Test("The same diagram, the same drawing")
    func deterministic() {
        var dice = Dice(state: 5)
        for layout in BoardDiagram.Layout.allCases {
            let drawn = random(&dice, nodes: 30, links: 50, layout: layout)
            let once = place(drawn)
            #expect(place(drawn) == once)
            #expect(place(drawn, once) == place(drawn, once))
        }
        #expect(place(BoardDiagram()) == BoardPlacement())
    }

    @Test("Nothing in it moves when it is placed again as it was", arguments: BoardDiagram.Layout.allCases)
    func settled(layout: BoardDiagram.Layout) {
        let flow = diagram("layout \(layout.rawValue)\nnode a start A\nnode b step B\nnode c choice C\nnode d step D\nnode e note E\nlink a b\nlink b c\nlink c d sì\nlink c b no")
        let once = place(flow)
        #expect(place(flow, once) == once)
    }

    @Test("The largest board there is, in time for the next word", arguments: BoardDiagram.Layout.allCases)
    func fast(layout: BoardDiagram.Layout) {
        var dice = Dice(state: 60)
        let largest = random(&dice, nodes: BoardDiagram.maxNodes, links: 400, layout: layout)
        #expect(largest.nodes.count == 60 && largest.links.count == 120)
        let (given, clock) = (sizes(largest), ContinuousClock())
        var placement: BoardPlacement?
        let times = (0..<9).map { _ in
            clock.measure { placement = BoardLayout.place(largest, sizes: given, previous: placement) }
        }.sorted()
        // About 3 ms optimised; a debug build gets room. The best of nine: the others also tell what else the Mac was doing.
        print("board layout \(layout.rawValue), 60 boxes and 120 links: \(times[0]), worst \(times[8])")
        #expect(times[0] < .milliseconds(400))
    }
}
