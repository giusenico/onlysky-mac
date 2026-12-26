// OnlySkyContract — the buttons of the window in front, as keys (`key closewindow`): no keyboard has them. The window's own button is pressed by
// Accessibility: ⌘W may close a tab only.
//
// What closing would lose, the app asks about itself, and that question is the owner's.

public enum WindowButton: Hashable, Sendable {
    case close

    public init?(_ action: Action?) {
        guard case .key(let chord)? = action, chord.modifiers.isEmpty, chord.key == "closewindow" else { return nil }
        self = .close
    }

    public var action: Action { .key(KeyChord(modifiers: [], key: "closewindow")) }

    /// What it does, as OnlySky says it of itself.
    public var doing: String { tr("Chiudo la finestra", "Closing the window") }
    /// The same as something to do.
    public var toDo: String { tr("chiudere la finestra", "close the window") }
}
