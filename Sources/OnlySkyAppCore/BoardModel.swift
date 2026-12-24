// OnlySkyAppCore — the live board as the app shows it: what the session says of it, where its boxes go, and what
// its buttons ask. It draws nothing itself (`BoardStage`, `BoardView`) and owns no window (`BoardWindowController`).
//
// It follows events only: a button asks the session and the board changes when the session says so. What is heard is kept only while
// it is on the board's foot, never logged.
//
// Never in the way of an action: when Kit is about to hit-test a point under the board, or something under it waits for a
// confirmation, the board goes out at once and comes back when the turn ends, if it is still open (`isAside`).
import Combine
import Foundation
import OnlySkyCore
import OnlySkyKit

/// The board as it is drawn.
public struct BoardDisplay: Equatable {
    public let diagram: BoardDiagram
    public let placement: BoardPlacement
    /// The words of the boxes, by id, and of the links that have any, by link id.
    let texts: [String: BoardText]
    public internal(set) var phase: BoardStatus.Phase
    /// The box the last edit made or changed.
    public let latest: String?
    public internal(set) var canUndo: Bool

    public var isDrawing: Bool { phase == .drawing }

    /// Why it stopped by itself.
    var why: String? {
        if case .stopped(let why) = phase { why } else { nil }
    }
}

@MainActor
public final class BoardModel: ObservableObject, HitTestClearing {
    /// «Copiato» stays this long.
    static let noticeDuration: TimeInterval = 1.8

    /// nil: closed.
    @Published public private(set) var display: BoardDisplay?
    /// The last words heard; "" for none.
    @Published public private(set) var hearing = ""
    /// Out of the way until the turn ends.
    @Published public private(set) var isAside = false
    /// How a copy went, for a moment.
    @Published public private(set) var notice: String?

    public var isVisible: Bool { display != nil && !isAside }

    /// Where the board's window is (top-left screen points); nil while it is not on screen.
    public var windowFrame: (() -> CGRect?)?

    /// How many times the boxes were placed.
    private(set) var placements = 0

    private let scheduler: Scheduling
    private let session: () -> (any BoardDriving)?
    private let copyPNG: (Data) -> Bool
    private let savePNG: (Data, String) -> Void
    private let picture: (BoardDisplay) -> Data?
    private var measured: [Label: BoardText] = [:]
    private var noticeWork: ScheduledWork?

    private struct Label: Hashable {
        let words: String
        /// nil: a link's.
        let kind: BoardDiagram.Kind?
    }

    /// `copy`: puts a PNG on the pasteboard, false when it could not. `save`: asks where to put a PNG, with a file name to begin with.
    public init(
        scheduler: Scheduling, session: @escaping () -> (any BoardDriving)?, copy: @escaping (Data) -> Bool,
        save: @escaping (Data, String) -> Void, picture: ((BoardDisplay) -> Data?)? = nil
    ) {
        self.scheduler = scheduler
        self.session = session
        copyPNG = copy
        savePNG = save
        self.picture = picture ?? { BoardPicture.png(of: $0) }
    }

    public func apply(_ event: SessionEvent) {
        switch event {
        case .board(let status?): show(status)
        case .board(nil): shut()
        case .boardHearing(let words): if display?.isDrawing == true { hearing = words }
        case .boardCopyAsked: copy()
        case .state(.idle), .finished: if isAside { isAside = false }
        default: break
        }
    }

    private func show(_ status: BoardStatus) {
        if status.phase != .drawing, !hearing.isEmpty { hearing = "" }
        if let display, display.diagram == status.diagram {
            let same = BoardDisplay(
                diagram: display.diagram, placement: display.placement, texts: display.texts, phase: status.phase, latest: status.latest, canUndo: status.canUndo
            )
            if same != display { self.display = same }
            return
        }
        let (texts, sizes) = measure(status.diagram)
        placements += 1
        display = BoardDisplay(
            diagram: status.diagram, placement: BoardLayout.place(status.diagram, sizes: sizes, previous: display?.placement), texts: texts,
            phase: status.phase, latest: status.latest, canUndo: status.canUndo
        )
    }

    private func shut() {
        if display != nil { display = nil }
        if !hearing.isEmpty { hearing = "" }
        if isAside { isAside = false }
        measured = [:]
        say(nil)
    }

    /// Only new words are measured: each line of an answer changes one box or one link.
    private func measure(_ diagram: BoardDiagram) -> (texts: [String: BoardText], sizes: [String: CGSize]) {
        var texts: [String: BoardText] = [:]
        var sizes: [String: CGSize] = [:]
        for node in diagram.nodes {
            let text = measured[Label(words: node.label, kind: node.kind)] ?? BoardMeasure.box(node)
            measured[Label(words: node.label, kind: node.kind)] = text
            texts[node.id] = text
            sizes[node.id] = BoardMeasure.size(of: node.kind, text)
        }
        for link in diagram.links where !link.label.isEmpty {
            let text = measured[Label(words: link.label, kind: nil)] ?? BoardMeasure.link(link.label)
            measured[Label(words: link.label, kind: nil)] = text
            texts[link.id] = text
            sizes[link.id] = BoardMeasure.size(ofLink: text)
        }
        return (texts, sizes)
    }

    // MARK: - The buttons and the menu

    /// «Lavagna» in the menu: opens it, or brings back the one that is out of the way.
    public func open() {
        guard display == nil else {
            if isAside { isAside = false }
            return
        }
        session()?.drawOnBoard()
    }

    /// «Ferma», «Riprendi».
    public func toggleDrawing() {
        guard let display else { return }
        ask { display.isDrawing ? $0.stopDrawing() : $0.drawOnBoard() }
    }

    public func undo() {
        guard display?.canUndo == true else { return }
        ask { $0.undoOnBoard() }
    }

    public func close() {
        if let session = session() { session.closeBoard() } else { shut() }
    }

    /// With no session any more the drawing stays, and says that nothing is heard.
    private func ask(_ question: (any BoardDriving) -> Void) {
        if let session = session() {
            question(session)
        } else {
            display?.phase = .stopped(why: nil)
            display?.canUndo = false
            hearing = ""
        }
    }

    /// The whole diagram on the pasteboard, as an image.
    public func copy() {
        guard let display, !display.diagram.nodes.isEmpty else { return }
        say(picture(display).map(copyPNG) == true ? BoardTexts.copied : BoardTexts.notCopied)
    }

    public func save() {
        guard let display, !display.diagram.nodes.isEmpty else { return }
        guard let png = picture(display) else { return say(BoardTexts.notSaved) }
        savePNG(png, BoardTexts.fileName(title: display.diagram.title))
    }

    /// How the saving ended, from whoever asked where to put it.
    public func saved(_ done: Bool) {
        say(done ? BoardTexts.saved : BoardTexts.notSaved)
    }

    private func say(_ line: String?) {
        noticeWork?.cancel()
        noticeWork = nil
        if notice != line { notice = line }
        guard line != nil else { return }
        noticeWork = scheduler.schedule(after: Self.noticeDuration) { [weak self] in self?.notice = nil }
    }

    // MARK: - Out of the way

    /// Kit is about to hit-test these squares: the board is out when this returns, if it is on one of them.
    public func clear(boxes: [CGRect]) {
        guard isVisible, let frame = windowFrame?(), OverlayClearance.mustOrderOut(windowFrame: frame, boxes: boxes) else { return }
        isAside = true
    }

    /// Something waits for the owner's yes: they must see it, and its ring.
    public func confirmationShown(frame: CGRect?) {
        guard isVisible, let frame, let window = windowFrame?(),
              OverlayGeometry.overlaps(window, frame, margin: BarGeometry.keepOutMargin) else { return }
        isAside = true
    }
}

/// The board's words (Italian).
public enum BoardTexts {
    public static let menuTitle = "Lavagna"
    public static let menuHint = "Una lavagna che disegna uno schema mentre parli"
    static let empty = "Parla: disegno mentre ascolto."
    static let emptyStopped = "Premi «Riprendi» e parla: disegno mentre ascolto."
    static let listening = "In ascolto"
    static let stopped = "Non sto ascoltando"
    static let resume = "Riprendi"
    static let stop = "Ferma"
    static let undo = "Annulla"
    static let copy = "Copia"
    static let save = "Salva…"
    static let close = "Chiudi"
    static let copied = "Copiata negli appunti"
    static let notCopied = "Copia non riuscita"
    static let saved = "Salvata"
    static let notSaved = "Salvataggio non riuscito"
    static let anyName = "Schema"

    /// For VoiceOver: «Schema: titolo, 8 riquadri».
    static func summary(_ diagram: BoardDiagram) -> String {
        guard !diagram.isEmpty else { return "Schema vuoto" }
        let count = diagram.nodes.count
        return "Schema: \(diagram.title.isEmpty ? "senza titolo" : diagram.title), \(count) \(count == 1 ? "riquadro" : "riquadri")"
    }

    /// The title as a file name: no path in it, not hidden, never empty.
    static func fileName(title: String) -> String {
        let name = title.map { "/:\\".contains($0) ? "-" : $0 }.drop { ".- ".contains($0) }
        let clean = String(name).trimmingCharacters(in: CharacterSet(charactersIn: "- "))
        return clean.isEmpty ? anyName : clean
    }
}
