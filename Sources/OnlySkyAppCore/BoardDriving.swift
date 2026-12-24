// OnlySkyAppCore — what the board's own buttons and the menu ask of the session. Nothing here is ever asked by a model.

@MainActor
public protocol BoardDriving: AnyObject {
    /// Opens an empty board, or starts drawing again on the one that is open.
    func drawOnBoard()
    /// Nothing said is drawn any more; the board stays.
    func stopDrawing()
    /// The board as it was before the last change.
    func undoOnBoard()
    func closeBoard()
}
