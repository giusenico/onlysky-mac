// OnlySkyKit — what the app is told of the live board.
import OnlySkyCore

/// The board as it is now (`SessionEvent.board`). Sent at every change of it: each edit of a model's answer is one.
public struct BoardStatus: Equatable, Sendable {
    public enum Phase: Equatable, Sendable {
        /// What is heard is drawn.
        case drawing
        /// It stays on screen, and nothing said is drawn. `why`: a readable line when it stopped by itself (Italian).
        case stopped(why: String?)
    }

    public var diagram: BoardDiagram
    public var phase: Phase
    /// The box the last edit made or changed: what to keep in sight.
    public var latest: String?
    /// There is something to undo.
    public var canUndo: Bool

    public init(diagram: BoardDiagram = .init(), phase: Phase = .drawing, latest: String? = nil, canUndo: Bool = false) {
        self.diagram = diagram
        self.phase = phase
        self.latest = latest
        self.canUndo = canUndo
    }
}
