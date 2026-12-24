// OnlySkyKit — where on the screen the work is, for the app's own windows: the bar with what OnlySky says moves away from it by itself. Frames only, never a word of what they hold, in memory only.
import CoreGraphics
import OnlySkyContract

/// Global screen points, origin at the main display's top-left corner.
public struct WorkArea: Equatable, Sendable {
    /// The field, or the page, that has the keyboard.
    public let focus: CGRect?
    /// Everything else in the window in front: texts, buttons, fields, and the areas that hold them.
    public let items: [CGRect]

    public init(focus: CGRect? = nil, items: [CGRect] = []) {
        self.focus = focus
        self.items = items
    }

    init(_ table: UISnapshot) {
        focus = table.elements.first { $0.focused }?.frame
        items = table.elements.filter { !$0.focused }.map(\.frame)
    }
}

extension Session {
    /// A table just read, for its request or while listening: the app hears of it when it is not OnlySky's own window.
    func noteWork(on table: UISnapshot) {
        guard let workArea = deps.workArea, !table.elements.isEmpty,
              !CaptureGuard.isExcluded(table.bundleID, by: [CaptureGuard.ownBundleID]) else { return }
        workArea(WorkArea(table))
    }
}
