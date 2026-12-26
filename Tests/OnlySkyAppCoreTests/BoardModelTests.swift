// What the board shows of the session's events, when it gets out of the way, and what its buttons ask.
// Neither the pasteboard nor a save panel is touched: both are closures.
import AppKit
import OnlySkyCore
import OnlySkyKit
import Testing
@testable import OnlySkyAppCore

@MainActor
private final class Harness {
    let scheduler = ManualScheduler()
    var session: FakeSession? = FakeSession(configuration: SettingsModel(store: freshStore()).configuration)
    var copied: [Data] = []
    var saved: [(png: Data, name: String)] = []
    var copyWorks = true
    var window: CGRect? = CGRect(x: 600, y: 40, width: 760, height: 520)
    private(set) var pictures = 0
    private(set) var model: BoardModel!

    init(drawsPictures: Bool = false) {
        model = BoardModel(
            scheduler: scheduler, session: { [unowned self] in session },
            copy: { [unowned self] png in
                copied.append(png)
                return copyWorks
            },
            save: { [unowned self] png, name in saved.append((png, name)) },
            picture: drawsPictures ? { BoardPicture.png(of: $0) } : { [unowned self] _ in
                pictures += 1
                return Data([1, 2, 3])
            }
        )
        model.windowFrame = { [unowned self] in window }
    }

    func show(_ lines: String, phase: BoardStatus.Phase = .drawing, latest: String? = nil, canUndo: Bool = true) {
        model.apply(.board(.init(diagram: boardDiagram(lines), phase: phase, latest: latest, canUndo: canUndo)))
    }
}

func boardDiagram(_ lines: String) -> BoardDiagram {
    BoardDiagram(edits: lines.split(separator: "\n").compactMap { BoardEdit(line: String($0)) })
}

@Suite("The live board's model")
@MainActor
struct BoardModelTests {
    private let flow = "title Lancio del prodotto\nnode a start Idea\nnode b step Prototipo\nlink a b"

    @Test("It opens with the first status, follows each change, and closes with nil")
    func follows() throws {
        let board = Harness()
        #expect(board.model.display == nil && !board.model.isVisible)
        board.model.apply(.board(BoardStatus()))
        #expect(board.model.isVisible)
        #expect(board.model.display?.diagram.isEmpty == true && board.model.display?.isDrawing == true)
        board.show(flow, latest: "b")
        let display = try #require(board.model.display)
        #expect(display.latest == "b" && display.canUndo)
        #expect(Set(display.placement.frames.keys) == ["a", "b"] && display.placement.routes["a>b"] != nil)
        board.model.apply(.board(nil))
        #expect(board.model.display == nil && !board.model.isVisible)
    }

    @Test("A board open for hours remembers the size of the words it shows, not of all it has shown")
    func forgetsOldWords() {
        let board = Harness()
        for version in 1...50 { board.show("node a start Idea \(version)\nnode b step Prototipo\nlink a b via \(version)") }
        #expect(board.model.measuredLabels <= 3)
    }

    @Test("The placement is computed only when the diagram changes, each time from the last one")
    func placement() throws {
        let board = Harness()
        board.show(flow)
        let first = try #require(board.model.display?.placement)
        #expect(board.model.placements == 1)
        board.show(flow, phase: .stopped(why: nil), latest: "a", canUndo: false)
        #expect(board.model.placements == 1 && board.model.display?.placement == first)
        #expect(board.model.display?.isDrawing == false)
        board.show(flow + "\nnode c step Lancio\nlink b c")
        #expect(board.model.placements == 2)
        // A new board does not start from the old one's places.
        board.model.apply(.board(nil))
        board.show(flow)
        #expect(board.model.placements == 3 && board.model.display?.placement == first)
    }

    @Test("Every box has its words measured, and every link with words its label")
    func measured() throws {
        let board = Harness()
        board.show("node a choice Il prototipo è stato approvato da tutti?\nnode b step Sì\nlink a b se approvata")
        let display = try #require(board.model.display)
        #expect(Set(display.texts.keys) == ["a", "b", "a>b"])
        #expect(display.placement.labels["a>b"] != nil)
        #expect(display.placement.frames["a"]?.size == BoardMeasure.size(of: .choice, display.texts["a"]!))
    }

    @Test("The words being heard, and none once they are drawn, or once it stops or closes")
    func hearing() {
        let board = Harness()
        board.show(flow)
        board.model.apply(.boardHearing("poi si passa al prototipo"))
        #expect(board.model.hearing == "poi si passa al prototipo")
        board.model.apply(.boardHearing(""))
        #expect(board.model.hearing.isEmpty)
        board.model.apply(.boardHearing("e infine"))
        board.show(flow, phase: .stopped(why: nil))
        #expect(board.model.hearing.isEmpty)
        board.show(flow)
        board.model.apply(.boardHearing("e infine"))
        board.model.apply(.board(nil))
        #expect(board.model.hearing.isEmpty)
    }

    @Test("The buttons ask the session; what is shown changes only with its answer")
    func buttons() throws {
        let board = Harness()
        let session = try #require(board.session)
        board.model.open()
        #expect(session.boardCalls == [.draw] && board.model.display == nil)
        board.show(flow)
        board.model.toggleDrawing()
        #expect(session.boardCalls == [.draw, .stop] && board.model.display?.isDrawing == true)
        board.show(flow, phase: .stopped(why: nil))
        board.model.toggleDrawing()
        board.model.undo()
        board.model.close()
        #expect(session.boardCalls == [.draw, .stop, .draw, .undo, .close] && board.model.display != nil)
        board.model.apply(.board(nil))
        #expect(board.model.display == nil)
    }

    @Test("Nothing to undo: nothing is asked")
    func nothingToUndo() throws {
        let board = Harness()
        board.show(flow, canUndo: false)
        board.model.undo()
        #expect(try #require(board.session).boardCalls.isEmpty)
    }

    @Test("No session any more: the drawing stays, stopped, and can still be copied and closed")
    func noSession() {
        let board = Harness()
        board.show(flow)
        board.session = nil
        board.model.toggleDrawing()
        #expect(board.model.display?.isDrawing == false && board.model.display?.diagram.nodes.count == 2)
        #expect(board.model.display?.canUndo == false)
        board.model.copy()
        #expect(board.copied.count == 1)
        board.model.close()
        #expect(board.model.display == nil)
    }

    // MARK: - Out of the way

    @Test("A point about to be hit-tested under it: out at once; back when the turn ends")
    func aside() {
        let board = Harness()
        board.show(flow)
        board.model.clear(boxes: [CGRect(x: 100, y: 100, width: 44, height: 44)])
        #expect(board.model.isVisible)
        var seen: [Bool] = []
        let watch = board.model.$isAside.dropFirst().sink { seen.append($0) }
        board.model.clear(boxes: [CGRect(x: 100, y: 100, width: 44, height: 44), CGRect(x: 580, y: 100, width: 44, height: 44)])
        #expect(!board.model.isVisible && seen == [true])
        // What is said meanwhile is still drawn, out of sight; no step of the turn brings it back.
        board.show(flow + "\nnode c step Lancio")
        board.model.apply(.state(.acting))
        board.model.apply(.performed(.clickPoint(x: 1, y: 1), .ok))
        #expect(!board.model.isVisible && board.model.display?.diagram.nodes.count == 3)
        board.model.apply(.state(.idle))
        #expect(board.model.isVisible && seen == [true, false])
        watch.cancel()
    }

    @Test("The same with a confirmation's frame under it; closed meanwhile, it does not come back")
    func confirmation() {
        let board = Harness()
        board.show(flow)
        board.model.confirmationShown(frame: nil)
        board.model.confirmationShown(frame: CGRect(x: 20, y: 20, width: 80, height: 24))
        #expect(board.model.isVisible)
        board.model.confirmationShown(frame: CGRect(x: 700, y: 300, width: 80, height: 24))
        #expect(!board.model.isVisible)
        board.model.apply(.board(nil))
        board.model.apply(.state(.idle))
        #expect(!board.model.isVisible)
        // The next one is not out of the way for what happened to this one.
        board.show(flow)
        #expect(board.model.isVisible)
    }

    @Test("«Lavagna» in the menu brings back a board that is out of the way, and asks nothing of it")
    func menuBringsBack() throws {
        let board = Harness()
        board.show(flow, phase: .stopped(why: nil))
        board.model.clear(boxes: [CGRect(x: 700, y: 100, width: 44, height: 44)])
        board.model.open()
        #expect(board.model.isVisible && board.model.display?.isDrawing == false)
        #expect(try #require(board.session).boardCalls.isEmpty)
    }

    // MARK: - Copy and save

    @Test("«Copia», said or clicked: the picture goes to the pasteboard's closure, and the board says so for a moment")
    func copy() {
        let board = Harness()
        board.show(flow)
        board.model.copy()
        #expect(board.copied == [Data([1, 2, 3])] && board.model.notice == BoardTexts.copied)
        board.scheduler.advance(by: BoardModel.noticeDuration + 0.01)
        #expect(board.model.notice == nil)
        board.model.apply(.boardCopyAsked)
        #expect(board.copied.count == 2 && board.model.notice == BoardTexts.copied)
        board.copyWorks = false
        board.model.copy()
        #expect(board.model.notice == BoardTexts.notCopied)
    }

    @Test("«Salva…»: the picture and a file name made of the title")
    func save() {
        let board = Harness()
        board.show(flow)
        board.model.save()
        #expect(board.saved.map(\.name) == ["Lancio del prodotto"] && board.saved.map(\.png) == [Data([1, 2, 3])])
    }

    @Test("No boxes, or no board: nothing to copy or save")
    func nothingToCopy() {
        let board = Harness()
        board.model.copy()
        board.show("title Solo un titolo")
        board.model.copy()
        board.model.save()
        board.model.apply(.boardCopyAsked)
        #expect(board.copied.isEmpty && board.saved.isEmpty && board.pictures == 0 && board.model.notice == nil)
    }

    @Test("A file name has no path in it and is never empty", arguments: [
        ("Lancio", "Lancio"), ("", "Schema"), ("Costi/benefici: 2026", "Costi-benefici- 2026"), ("../../etc", "etc"), (".nascosto", "nascosto"), ("///", "Schema"),
    ])
    func fileName(title: String, name: String) {
        #expect(BoardTexts.fileName(title: title) == name)
    }

    @Test("The picture is the whole diagram at 2x, with its margins and title, whatever the window shows")
    func picture() throws {
        let board = Harness(drawsPictures: true)
        let chain = (0..<60).map { "node n\($0) \($0 == 59 ? "start" : "step") Un passo dopo l'altro, numero \($0)" } + (1..<60).map { "link n\($0 - 1) n\($0)" }
        board.show("title Una catena\n" + chain.joined(separator: "\n"))
        board.model.copy()
        let image = try #require(board.copied.first.flatMap { NSBitmapImageRep(data: $0) })
        let placement = try #require(board.model.display?.placement)
        #expect(CGFloat(image.pixelsHigh) >= placement.size.height * 2 && CGFloat(image.pixelsWide) >= placement.size.width * 2)
        #expect(CGSize(width: image.pixelsWide, height: image.pixelsHigh) == BoardPicture.size(of: board.model.display!).applying(.init(scaleX: 2, y: 2)))
        // The slab's solid colour in the corner, not a hole.
        #expect(try #require(image.colorAt(x: 2, y: 2)).alphaComponent == 1)
        // Drawn to its very end: the last box, in the sky's blue.
        let last = try #require(placement.frames["n59"])
        let bottom = CGFloat(image.pixelsHigh) - (BoardPicture.margin + placement.size.height - last.maxY + 6) * 2
        let blue = try #require(image.colorAt(x: image.pixelsWide / 2, y: Int(bottom)))
        #expect(blue.blueComponent > 0.6 && blue.redComponent < 0.2, "\(blue)")
    }

    @Test("One line for VoiceOver")
    func summary() {
        #expect(BoardTexts.summary(boardDiagram(flow)) == "Schema: Lancio del prodotto, 2 riquadri")
        #expect(BoardTexts.summary(boardDiagram("node a step A")) == "Schema: senza titolo, 1 riquadro")
        #expect(BoardTexts.summary(BoardDiagram()) == "Schema vuoto")
    }
}
