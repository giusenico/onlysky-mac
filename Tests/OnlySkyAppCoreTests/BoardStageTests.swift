// How the board moves, how large it is drawn, where its window opens, and that its words can be read.
import AppKit
import OnlySkyCore
import OnlySkyKit
import SwiftUI
import Testing
@testable import OnlySkyAppCore

@MainActor
private final class StageHarness {
    let scheduler = ManualScheduler()
    let model: BoardModel
    let stage: BoardStage
    var reducesMotion = false

    init(room: CGSize = CGSize(width: 760, height: 418)) {
        model = BoardModel(scheduler: scheduler, session: { nil }, copy: { _ in true }, save: { _, _ in }, picture: { _ in nil })
        var reduces: () -> Bool = { false }
        stage = BoardStage(model: model, scheduler: scheduler, reduceMotion: { reduces() }, room: room)
        reduces = { [unowned self] in reducesMotion }
    }

    var diagram = BoardDiagram()

    func draw(_ lines: String, latest: String? = nil) {
        for line in lines.split(separator: "\n") {
            if let edit = BoardEdit(line: String(line)) { diagram.apply(edit) }
        }
        model.apply(.board(.init(diagram: diagram, latest: latest, canUndo: true)))
    }

    func box(_ id: String) -> BoardScene.Box? { stage.now.boxes.first { $0.node.id == id } }
    func arrow(_ id: String) -> BoardScene.Arrow? { stage.now.arrows.first { $0.id == id } }
}

private func ends(_ line: BoardScene.Line) -> (CGPoint, CGPoint) {
    switch line {
    case .route(let points, _), .free(let points): (points[0], points[points.count - 1])
    }
}

private func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }

@Suite("The live board's movement")
@MainActor
struct BoardStageTests {
    @Test("A new box is there at once, faint, and whole in a fifth of a second; at the end all is where the placement says")
    func appears() throws {
        let board = StageHarness()
        board.draw("node a start Idea")
        #expect(board.stage.isMoving)
        let first = try #require(board.box("a"))
        #expect(first.presence == 0 && first.frame == board.model.display?.placement.frames["a"])
        board.scheduler.advance(by: 0.05)
        #expect(try #require(board.box("a")).presence > 0.4)
        board.scheduler.advance(by: 0.16)
        #expect(try #require(board.box("a")).presence == 1)
        board.scheduler.advance(by: 0.2)
        #expect(!board.stage.isMoving)
        #expect(board.stage.now == BoardScene(try #require(board.model.display), camera: board.stage.now.camera))
    }

    @Test("A box whose link comes with it is at its own place from the start: nobody has seen it anywhere else")
    func appearsLinked() throws {
        let board = StageHarness()
        board.draw("node a start Idea\nnode b step Prototipo\nlink a b")
        board.scheduler.advance(by: 1)
        board.draw("node c step Altro")
        board.draw("link a c")
        let place = board.model.display?.placement.frames["c"]
        #expect(try #require(board.box("c")).frame == place)
        board.scheduler.advance(by: 0.1)
        #expect(try #require(board.box("c")).frame == place)
    }

    @Test("The glide is over in 0.35 s at the most")
    func short() {
        #expect(BoardGlide.duration <= 0.35)
    }

    @Test("An edit while the others still move: nothing jumps, and everything arrives")
    func neverJumps() throws {
        let board = StageHarness()
        let lines = [
            "node a start Idea", "node b step Prototipo", "link a b", "node c choice Funziona?", "link b c", "node d step Lancio", "link c d sì", "node e step Si corregge",
            "link c e no", "link e b", "node f note Entro marzo", "node a start Idea di partenza della squadra", "layout right", "drop f", "unlink e b", "layout map",
        ]
        for line in lines {
            let before = board.stage.now
            board.draw(line)
            let after = board.stage.now
            for box in after.boxes {
                guard let was = before.boxes.first(where: { $0.node.id == box.node.id }) else { continue }
                #expect(distance(was.frame.origin, box.frame.origin) < 0.01 && was.presence == box.presence, "\(box.node.id) jumped at «\(line)»")
            }
            #expect(before.camera == after.camera || before.boxes.isEmpty)
            for arrow in after.arrows {
                guard let was = before.arrows.first(where: { $0.id == arrow.id }) else { continue }
                #expect(distance(ends(was.line).0, ends(arrow.line).0) < 0.01 && distance(ends(was.line).1, ends(arrow.line).1) < 0.01, "\(arrow.id) jumped at «\(line)»")
            }
            // Frame by frame no box goes faster than a glide over the whole board would.
            var last = after
            for _ in 0..<4 {
                board.scheduler.advance(by: 1.0 / 60)
                let now = board.stage.now
                for box in now.boxes {
                    guard let was = last.boxes.first(where: { $0.node.id == box.node.id }) else { continue }
                    #expect(distance(was.frame.origin, box.frame.origin) < 160)
                }
                last = now
            }
        }
        board.scheduler.advance(by: 1)
        #expect(board.stage.now == BoardScene(try #require(board.model.display), camera: board.stage.now.camera))
    }

    @Test("Arrows hold on to their boxes all the way: new ones, moved ones, and when the flow turns")
    func attached() throws {
        let board = StageHarness()
        board.draw("node a start Idea\nnode b step Prototipo\nlink a b\nnode x step Altro")
        board.scheduler.advance(by: 1)
        for line in ["link x b", "node c step Terzo\nlink a c", "layout right", "layout down"] {
            board.draw(line)
            for _ in 0..<12 {
                board.scheduler.advance(by: 0.03)
                let scene = board.stage.now
                for arrow in scene.arrows {
                    let (start, end) = ends(arrow.line)
                    for (point, id) in [(start, arrow.from), (end, arrow.to)] {
                        let frame = try #require(scene.boxes.first { $0.node.id == id }).frame
                        #expect(frame.insetBy(dx: -1, dy: -1).contains(point), "\(arrow.id) let go of \(id) at «\(line)»")
                    }
                }
            }
        }
    }

    @Test("What is taken away fades where it was")
    func fades() throws {
        let board = StageHarness()
        board.draw("node a start Idea\nnode b step Prototipo\nlink a b")
        board.scheduler.advance(by: 1)
        let place = try #require(board.box("b")).frame
        board.draw("drop b")
        board.scheduler.advance(by: 0.05)
        let leaving = try #require(board.box("b"))
        #expect(leaving.presence < 1 && leaving.presence > 0 && leaving.frame == place)
        #expect(try #require(board.arrow("a>b")).presence < 1)
        board.scheduler.advance(by: 1)
        #expect(board.box("b") == nil && board.arrow("a>b") == nil)
    }

    @Test("Reduce Motion: everything is simply where it goes")
    func reduceMotion() throws {
        let board = StageHarness()
        board.reducesMotion = true
        board.draw("node a start Idea\nnode b step Prototipo\nlink a b")
        #expect(!board.stage.isMoving)
        #expect(board.stage.now.boxes.allSatisfy { $0.presence == 1 })
        #expect(try #require(board.box("b")).frame == board.model.display?.placement.frames["b"])
    }

    @Test("Stopped, resumed, closed: nothing glides; a new board begins from nothing")
    func phases() {
        let board = StageHarness()
        board.draw("node a start Idea")
        board.scheduler.advance(by: 1)
        board.model.apply(.board(.init(diagram: board.diagram, phase: .stopped(why: nil))))
        #expect(!board.stage.isMoving && board.stage.now.boxes.count == 1)
        board.model.apply(.board(nil))
        #expect(!board.stage.isMoving && board.stage.now.boxes.isEmpty)
    }

    // MARK: - How large

    private let window = CGSize(width: 760, height: 418)

    @Test("As large as fits, never above 1, never so small that a word is under 9 pt")
    func scale() {
        #expect(BoardCamera.on(CGSize(width: 200, height: 200), in: window, layout: .down, newest: nil, last: nil).scale == 1)
        let fitted = BoardCamera.on(CGSize(width: 300, height: 418 / 0.9 - 40), in: window, layout: .down, newest: nil, last: nil)
        #expect(fitted.scale < 1 && fitted.scale > BoardCamera.leastScale)
        #expect(BoardCamera.on(CGSize(width: 300, height: 9000), in: window, layout: .down, newest: nil, last: nil).scale == BoardCamera.leastScale)
        let smallest = [BoardMeasure.boxFont, BoardMeasure.startFont, BoardMeasure.noteFont, BoardMeasure.linkFont].map(\.pointSize).min() ?? 0
        #expect(smallest * BoardCamera.leastScale >= 9)
    }

    @Test("The stage knows the room it is really given: the window's first look does not end a glide", arguments: [CGSize(width: 760, height: 520), CGSize(width: 521, height: 333)])
    func exactRoom(window: CGSize) {
        let board = BoardOnStage(window: window).draw("node a start Idea")
        _ = ImageRenderer(content: board.view(dark: false)).cgImage
        #expect(board.stage.room == BoardView.room(in: window))
        #expect(board.stage.isMoving)
    }

    @Test("The window is dragged by anything but its buttons and its edges, which resize it")
    func drags() {
        let size = CGSize(width: 760, height: 520)
        let board = BoardOnStage(window: size).draw(BoardScenes.steps).settled()
        let host = NSHostingView(rootView: BoardView(model: board.model, stage: board.stage, animates: false))
        host.frame = CGRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        let buttons = board.stage.buttons
        #expect(buttons.minX > 300 && buttons.maxX < 760 && buttons.minY > 520 - BoardView.footHeight && buttons.maxY < 520 && buttons.height == 28)
        for point in [CGPoint(x: 100, y: 24), CGPoint(x: 380, y: 100), CGPoint(x: 60, y: 300), CGPoint(x: 150, y: 496)] {
            #expect(board.stage.dragsWindow(at: point, in: size), "\(point)")
        }
        for point in [CGPoint(x: buttons.midX, y: buttons.midY), CGPoint(x: buttons.minX, y: buttons.minY), CGPoint(x: 2, y: 300), CGPoint(x: 757, y: 300), CGPoint(x: 300, y: 518)] {
            #expect(!board.stage.dragsWindow(at: point, in: size), "\(point)")
        }
    }

    @Test("Six steps fit in the window as it first opens")
    func sixSteps() {
        let board = StageHarness(room: BoardView.room(in: BoardWindowFrame.first))
        board.draw(BoardScenes.steps)
        #expect(board.stage.hidden == EdgeInsets())
    }

    @Test("A drawing that fits grows from its start and stays there; a map stands in the middle")
    func placeInWindow() {
        for height in [60, 160, 260] as [CGFloat] {
            let camera = BoardCamera.on(CGSize(width: 100, height: height), in: window, layout: .down, newest: nil, last: nil)
            #expect(camera.origin == CGPoint(x: 330, y: BoardCamera.margin))
        }
        #expect(BoardCamera.on(CGSize(width: 100, height: 60), in: window, layout: .right, newest: nil, last: nil).origin == CGPoint(x: BoardCamera.margin, y: 179))
        #expect(BoardCamera.on(CGSize(width: 100, height: 60), in: window, layout: .map, newest: nil, last: nil).origin == CGPoint(x: 330, y: 179))
    }

    @Test("Too large to fit: it shows the newest box, moving no more than it must, and never past its own end")
    func follows() {
        let content = CGSize(width: 300, height: 4000)
        let least = BoardCamera.leastScale
        func on(_ top: CGFloat, _ last: BoardCamera?) -> BoardCamera {
            BoardCamera.on(content, in: window, layout: .down, newest: CGRect(x: 100, y: top, width: 100, height: 40), last: last)
        }
        let start = on(0, nil)
        #expect(start.origin.y == BoardCamera.margin)
        #expect(on(200, start) == start)
        let down = on(1500, start)
        #expect(abs(down.origin.y + 1540 * least - (window.height - BoardCamera.margin)) < 0.01)
        #expect(on(1400, down) == down)
        #expect(abs(on(3960, down).origin.y - (window.height - BoardCamera.margin - 4000 * least)) < 0.01)
        let edges = down.hidden(content, in: window)
        #expect(edges.top > 0 && edges.bottom > 0 && edges.leading == 0 && edges.trailing == 0)
        #expect(abs(edges.top + window.height + edges.bottom - content.height * least) < 0.01)
        #expect(start.hidden(content, in: window).top == 0)
    }

    @Test("The owner scrolls as far as the drawing goes; one that fits does not move")
    func scrolls() {
        let content = CGSize(width: 300, height: 4000)
        let camera = BoardCamera.on(content, in: window, layout: .down, newest: nil, last: nil)
        let lower = camera.moved(by: CGSize(width: 40, height: -300), content, in: window)
        #expect(lower.origin == CGPoint(x: camera.origin.x, y: camera.origin.y - 300))
        #expect(lower.moved(by: CGSize(width: 0, height: 9000), content, in: window) == camera)
        #expect(camera.moved(by: CGSize(width: 0, height: -90000), content, in: window).origin.y == window.height - BoardCamera.margin - 4000 * BoardCamera.leastScale)

        let board = StageHarness()
        board.draw("node a start Idea")
        board.scheduler.advance(by: 1)
        let before = board.stage.now
        board.stage.scroll(by: CGSize(width: 0, height: -100))
        #expect(board.stage.now == before)
        board.draw("drop a\n" + (0..<30).map { "node n\($0) step Passo" + ($0 > 0 ? "\nlink n\($0 - 1) n\($0)" : "") }.joined(separator: "\n"), latest: "n29")
        board.scheduler.advance(by: 1)
        #expect(board.stage.hidden.top > 0 && board.stage.hidden.bottom == 0)
        let end = board.stage.now.camera
        board.stage.scroll(by: CGSize(width: 0, height: 100))
        #expect(board.stage.now.camera.origin.y == end.origin.y + 100)
    }

    @Test("A larger window: the drawing goes with it at once")
    func resizes() {
        let board = StageHarness(room: CGSize(width: 400, height: 200))
        board.draw((0..<8).map { "node n\($0) step Passo" + ($0 > 0 ? "\nlink n\($0 - 1) n\($0)" : "") }.joined(separator: "\n"))
        board.scheduler.advance(by: 1)
        #expect(board.stage.now.camera.scale == BoardCamera.leastScale)
        board.stage.resize(CGSize(width: 1000, height: 1400))
        #expect(board.stage.now.camera.scale == 1 && !board.stage.isMoving && board.stage.hidden == EdgeInsets())
    }

    // MARK: - The window's frame

    @Test("The window opens where it was left; if that is off every screen, at the top right of the pointer's")
    func opening() {
        let screens = [CGRect(x: 0, y: 70, width: 1512, height: 875), CGRect(x: 1512, y: 0, width: 1920, height: 1055)]
        func open(_ saved: CGRect?, on index: Int = 0) -> CGRect { BoardWindowFrame.opening(saved: saved, screens: screens, pointer: screens[index]) }
        #expect(open(nil) == CGRect(x: 1512 - 20 - 760, y: 945 - 20 - 520, width: 760, height: 520))
        #expect(open(nil, on: 1).maxX == 3412)
        let left = CGRect(x: 60, y: 200, width: 900, height: 600)
        #expect(open(left, on: 1) == left)
        // Half off the screen is where the owner put it; a display that is gone is not.
        #expect(open(CGRect(x: -500, y: 200, width: 900, height: 600)).minX == -500)
        #expect(open(CGRect(x: 6000, y: 200, width: 900, height: 600)) == open(nil))
        #expect(open(CGRect(x: 60, y: 200, width: 50, height: 50)).size == BoardWindowFrame.least)
        // A small screen: all of it is still on it.
        let small = CGRect(x: 0, y: 0, width: 640, height: 400)
        #expect(small.contains(BoardWindowFrame.opening(saved: nil, screens: [small], pointer: small)))
    }

    @Test("The frame is remembered, and nonsense is not")
    func remembered() {
        let store = freshStore()
        #expect(BoardWindowFrame.load(from: store) == nil)
        let frame = CGRect(x: -20.5, y: 40, width: 800, height: 500)
        BoardWindowFrame.save(frame, in: store)
        #expect(BoardWindowFrame.load(from: store) == frame)
        BoardWindowFrame.save(.zero, in: store)
        #expect(BoardWindowFrame.load(from: store) == frame)
        store.set([1.0, 2.0], forKey: BoardWindowFrame.key)
        #expect(BoardWindowFrame.load(from: store) == nil)
    }
}

@Suite("The live board's look")
@MainActor
struct BoardLookTests {
    private func luminance(_ hex: UInt32) -> Double {
        func linear(_ shift: UInt32) -> Double {
            let value = Double((hex >> shift) & 0xFF) / 255
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(16) + 0.7152 * linear(8) + 0.0722 * linear(0)
    }

    private func contrast(_ one: UInt32, _ other: UInt32) -> Double {
        let (a, b) = (luminance(one), luminance(other))
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    @Test("Words read on every kind of box (4.5:1), arrows show on the slab (3:1)", arguments: [false, true], [false, true])
    func readable(isDark: Bool, highContrast: Bool) {
        func hex(_ shades: SkyColor.Shades) -> UInt32 { shades.hex(isDark: isDark, highContrast: highContrast) }
        for kind in BoardDiagram.Kind.allCases {
            guard let ink = BoardInk.kind(kind) else {
                #expect(contrast(0xFFFFFF, BoardInk.skyTop) >= 4.5 && contrast(0xFFFFFF, BoardInk.skyBottom) >= 4.5)
                continue
            }
            #expect(contrast(hex(SkyColor.textShades), hex(ink.fill)) >= 4.5, "\(kind)")
            if highContrast { #expect(contrast(hex(ink.rim), hex(SkyColor.slabShades)) >= 4.5, "\(kind)'s rim") }
        }
        #expect(contrast(hex(BoardInk.arrow), hex(SkyColor.slabShades)) >= 3)
    }

    @Test("Each kind has a shape of its own that touches its frame where arrows end", arguments: BoardDiagram.Kind.allCases)
    func shapes(kind: BoardDiagram.Kind) {
        for size in [CGSize(width: 76, height: 38), CGSize(width: 220, height: 72)] {
            let frame = CGRect(origin: CGPoint(x: 40, y: 20), size: size)
            let path = BoardShape.path(kind, in: frame)
            #expect(frame.insetBy(dx: -0.1, dy: -0.1).contains(path.boundingRect))
            for (dx, dy) in [(0, -0.5), (0, 0.5), (-0.5, 0), (0.5, 0)] as [(CGFloat, CGFloat)] {
                let point = CGPoint(x: frame.midX + dx * (size.width - 3), y: frame.midY + dy * (size.height - 3))
                #expect(path.contains(point), "\(kind): \(dx), \(dy)")
            }
        }
    }

    @Test("Labels: about 170 pt wide and three lines at most, lines of like length, nothing cut that could be shown")
    func labels() throws {
        func box(_ label: String) -> BoardText { BoardMeasure.box(.init(id: "a", label: label)) }
        #expect(box("Idea").lines == ["Idea"])
        let two = box("Il cliente firma il contratto di vendita")
        try #require(two.lines.count == 2)
        #expect( two.lines.joined(separator: " ") == "Il cliente firma il contratto di vendita")
        #expect(abs(BoardMeasure.length(two.lines[0], BoardMeasure.boxFont) - BoardMeasure.length(two.lines[1], BoardMeasure.boxFont)) < 60)
        let longest = "Controllare che la bozza del contratto sia completa e firmata"
        #expect(longest.count == BoardDiagram.maxLabelLength + 1)
        let three = box(String(longest.dropLast()))
        #expect(three.lines.count <= 3 && !three.lines.joined().contains("…") && three.size.width <= BoardMeasure.boxWidth * BoardMeasure.stretch)
        // A word is never broken when it can be whole.
        #expect(box("Condensazione nelle nuvole").lines == ["Condensazione", "nelle nuvole"])
        for label in ["Un controllo precipitevolissimevolmente", "Responsabilizzazione internazionale", "A internazionalizzazione"] {
            let words = Set(label.split(separator: " ").map(String.init))
            #expect(Set(box(label).lines.flatMap { $0.split(separator: " ").map(String.init) }) == words, "\(label)")
            #expect(Set(BoardMeasure.link(label).lines.flatMap { $0.split(separator: " ").map(String.init) }).isSubset(of: words) || label.contains("precipit"), "\(label)")
        }
        let shout = box(String(repeating: "W", count: 60))
        #expect(shout.lines.count == 3 && shout.lines[2].hasSuffix("…"))
        let link = BoardMeasure.link("se il cliente ha già pagato almeno la metà")
        #expect(link.lines.count <= 3 && link.size.width <= BoardMeasure.linkWidth)
    }

    @Test("An arrow's tip is just off the box it points at, its line inside the head")
    func arrowheads() {
        for (points, down) in [([CGPoint(x: 0, y: 0), CGPoint(x: 0, y: 56)], true), ([CGPoint(x: 0, y: 0), CGPoint(x: 120, y: 56)], true), ([CGPoint(x: 0, y: 0), CGPoint(x: 80, y: 90)], false)] {
            let (line, head) = BoardPainter.paths(.route(points, down: down))
            let box = head.boundingRect
            #expect(down ? abs(box.maxY - (56 - BoardPainter.breath)) < 0.01 : abs(box.maxX - (80 - BoardPainter.breath)) < 0.01)
            #expect(down ? line.boundingRect.maxY < box.maxY - 3 : line.boundingRect.maxX < box.maxX - 3)
        }
    }
}
