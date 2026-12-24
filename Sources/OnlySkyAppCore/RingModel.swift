// OnlySkyAppCore — the ring «in attesa di conferma» (dashed, amber) around a confirmation's `targetFrame`
// while the approval panel is up. (The solid «sto agendo» ring is gone: OnlySky's own cursor, `CursorModel`,
// shows where it acts.)
//
// It follows the approval's prompt only (`follow`), with no timer of its own — the panel's 30 s timeout is
// an outcome. It goes on every outcome (approve, deny, timeout, cancellation, the session replaced)
// synchronously, before the panel is dismissed and before Kit hears the answer, so it is already gone when
// the platform hit-tests the click. Session events do not touch it.
import CoreGraphics
import Combine
import Foundation

public enum RingStyle: Equatable, Sendable {
    /// «In attesa di conferma»: dashed amber.
    case awaitingConfirmation
}

/// What the ring's windows draw: a frame (top-left screen points) and a style.
public struct RingDisplay: Equatable, Sendable {
    /// Space between the target's frame and the ring: no strip ever covers the frame.
    public static let gap: CGFloat = 3

    public static func thickness(_ style: RingStyle) -> CGFloat {
        4
    }

    public static func isDashed(_ style: RingStyle) -> Bool {
        true
    }

    public let frame: CGRect
    public let style: RingStyle

    public init(frame: CGRect, style: RingStyle) {
        self.frame = frame
        self.style = style
    }
}

@MainActor
public final class RingModel: ObservableObject, HitTestClearing {
    /// What to draw now; nil when the ring is hidden.
    @Published public private(set) var display: RingDisplay?
    /// The frame of the action waiting for confirmation; nil when no panel is up or it has no frame.
    public private(set) var confirmationFrame: CGRect?

    private var approvalSubscription: AnyCancellable?

    public init() {}

    /// Shows the ring for every prompt of `approval` that has a frame, and removes it when the prompt ends.
    /// `@Published` delivers the change synchronously, before the panel is presented or dismissed.
    public func follow(_ approval: ApprovalModel) {
        approvalSubscription = approval.$prompt.sink { [weak self] prompt in
            self?.showConfirmationTarget(prompt?.targetFrame)
        }
    }

    /// The ring on `frame`; nil (or an unusable frame) removes it.
    public func showConfirmationTarget(_ frame: CGRect?) {
        confirmationFrame = frame.flatMap { OverlayGeometry.isUsable($0) ? $0 : nil }
        let next = confirmationFrame.map { RingDisplay(frame: $0, style: .awaitingConfirmation) }
        if next != display { display = next }
    }

    public func clearConfirmationTarget() {
        showConfirmationTarget(nil)
    }

    /// Kit is about to hit-test these squares: the ring goes at once if its strips (out to `ringOutset` from
    /// the frame, plus the usual 2 pt margin) touch one, until the next prompt. (Its windows check their own
    /// frames too, after the screen clamping.)
    public func clear(boxes: [CGRect]) {
        guard let display else { return }
        let reach = ConfirmationGeometry.ringOutset + CursorGeometry.targetMargin
        let ring = display.frame.insetBy(dx: -reach, dy: -reach)
        guard boxes.contains(where: { $0.intersects(ring) }) else { return }
        showConfirmationTarget(nil)
    }

    /// The session was rebuilt: no outcome will arrive for the ring on screen.
    public func reset() {
        showConfirmationTarget(nil)
    }
}
