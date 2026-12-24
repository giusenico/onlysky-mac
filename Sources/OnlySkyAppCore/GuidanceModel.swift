// OnlySkyAppCore — Guida's mark: on `guidancePoint` OnlySky's cursor glides beside the point the owner has
// to click (`GuidanceGeometry`; Reduce Motion: it appears there) and stays, and a bubble with the note shows
// beside it once it has arrived. A new point replaces the mark. `guidanceCleared` (the guided run ended)
// takes the bubble away and fades the cursor; Esc and a session rebuild take both away at once. When the
// cursor leaves the mark (an action's own cursor, a hit-test clearing next to it) the bubble goes with it.
// As an `OverlayClearance` member the bubble also steps away from any point Kit is about to hit-test.
import Combine
import CoreGraphics
import Foundation
import OnlySkyKit

/// What the bubble's window shows (top-left screen points).
public struct GuidanceBubbleDisplay: Equatable, Sendable {
    public var frame: CGRect
    public var note: String
    public var side: GuidanceBubbleSide

    public init(frame: CGRect, note: String, side: GuidanceBubbleSide) {
        self.frame = frame
        self.note = note
        self.side = side
    }
}

@MainActor
public final class GuidanceModel: ObservableObject, HitTestClearing {
    @Published public private(set) var bubble: GuidanceBubbleDisplay?
    /// The mark being shown, nil when none is up (the bar follows it: `BarModel.follow`).
    @Published public private(set) var mark: GuidanceMark?

    private let cursor: CursorModel
    private let bubbleSize: (String) -> CGSize
    private var note: String?
    /// The bubble stepped away from a hit-tested point: back only with the next point.
    private var bubbleCleared = false
    private var watch: AnyCancellable?

    public init(cursor: CursorModel, bubbleSize: @escaping (String) -> CGSize = { GuidanceBubbleLayout.size(for: $0) }) {
        self.cursor = cursor
        self.bubbleSize = bubbleSize
        // `@Published` sends the new value before it is stored: use it, never `cursor.display`.
        watch = cursor.$display.sink { [weak self] display in self?.cursorMoved(display) }
    }

    public func apply(_ event: SessionEvent) {
        switch event {
        case .guidancePoint(let point, let note):
            show(point: point, note: GuidanceText.note(note))
        case .guidanceCleared:
            end(fading: true)
        case .escapePressed:
            end(fading: false)
        default:
            break
        }
    }

    /// The session was rebuilt: its guided run is gone.
    public func reset() {
        end(fading: false)
    }

    public func clear(boxes: [CGRect]) {
        guard let current = bubble, boxes.contains(where: { $0.intersects(current.frame) }) else { return }
        bubbleCleared = true
        bubble = nil
    }

    private func show(point: CGPoint, note: String?) {
        let size = note.map(bubbleSize) ?? .zero
        let next = GuidanceGeometry.mark(point: point, bubbleSize: size, screens: cursor.screens)
        mark = next
        self.note = note
        bubbleCleared = false
        if bubble != nil { bubble = nil }
        cursor.showMark(next.cursor, keepOut: [next.square])
    }

    private func end(fading: Bool) {
        guard mark != nil else { return }
        mark = nil
        note = nil
        if bubble != nil { bubble = nil }
        cursor.clearMark(fading: fading)
    }

    /// The bubble shows only while the cursor rests at the mark.
    private func cursorMoved(_ display: CursorDisplay?) {
        guard let mark, let note, !bubbleCleared, let display, display.frame == mark.cursor.frame,
              !display.isGliding, !display.isFadingOut
        else {
            if bubble != nil { bubble = nil }
            return
        }
        let next = GuidanceBubbleDisplay(frame: mark.bubble, note: note, side: mark.side)
        if bubble != next { bubble = next }
    }
}
