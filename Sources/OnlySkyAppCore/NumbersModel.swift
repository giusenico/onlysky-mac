// OnlySkyAppCore — the numbers over the controls («mostra i numeri»), as their windows show them: one board for each display. Kit says
// what is up, whole, every time it changes (`SessionEvent.numbers`) and when it goes.
//
// As an `OverlayClearance` member: a board over a point Kit is about to hit-test goes, and stays away (Kit takes the numbers down with it).
import Combine
import CoreGraphics
import OnlySkyKit

@MainActor
public final class NumbersModel: ObservableObject, HitTestClearing {
    @Published public private(set) var boards: [NumberBoard] = []
    /// The displays, in top-left points.
    public var screens: () -> [CGRect] = { [] }

    private let badgeSize: (Int) -> CGSize

    public init(badgeSize: @escaping (Int) -> CGSize = { NumberBadgeLayout.size(for: $0) }) {
        self.badgeSize = badgeSize
    }

    public func apply(_ event: SessionEvent) {
        guard case .numbers(let shown) = event else { return }
        show(NumberBadgeGeometry.boards(shown, badgeSize: badgeSize, screens: screens()))
    }

    /// The session was rebuilt: the new one shows none.
    public func reset() { show([]) }

    public func clear(boxes: [CGRect]) {
        show(boards.filter { !OverlayClearance.mustOrderOut(windowFrame: $0.frame, boxes: boxes) })
    }

    private func show(_ next: [NumberBoard]) {
        if next != boards { boards = next }
    }
}
