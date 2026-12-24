// OnlySkyAppCore — the approval panel's button. What it shows is SwiftUI; the click is taken by a plain view that hands the model the mouse
// events themselves, down and up, so that only a real click counts (`ApprovalModel.buttonPressed`). No key, no accessibility press and no
// other program can work it: it has no action to call.
import AppKit
import SwiftUI

struct ApproveButton: View {
    let title: String
    @ObservedObject var model: ApprovalModel
    @State private var isDown = false

    var body: some View {
        Text(verbatim: title)
            .font(SkyType.heading)
            .foregroundStyle(SkyColor.window)
            .lineLimit(1)
            .padding(.horizontal, 20)
            .frame(minWidth: 96, minHeight: 34)
            .background(SkyColor.text.opacity(isDown ? 0.75 : 1), in: Capsule())
            .opacity(model.isArmed ? 1 : 0.4)
            .overlay { ApproveClicks(title: title, model: model, isDown: $isDown) }
    }
}

private struct ApproveClicks: NSViewRepresentable {
    let title: String
    let model: ApprovalModel
    @Binding var isDown: Bool

    func makeNSView(context: Context) -> ApproveClickView {
        ApproveClickView()
    }

    func updateNSView(_ view: ApproveClickView, context: Context) {
        view.model = model
        view.onDownChange = { isDown = $0 }
        view.setAccessibilityLabel(title)
    }
}

final class ApproveClickView: NSView {
    weak var model: ApprovalModel?
    var onDownChange: ((Bool) -> Void)?

    init() {
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// One click is enough, the panel key or not.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    /// The panel moves by its background, not by its button.
    override var mouseDownCanMoveWindow: Bool { false }

    override func mouseDown(with event: NSEvent) {
        // No CGEvent: origin unknown, ignored (fails closed).
        guard let origin = Self.origin(of: event) else { return }
        onDownChange?(true)
        model?.buttonPressed(origin)
    }

    override func mouseDragged(with event: NSEvent) {
        onDownChange?(isInside(event))
    }

    override func mouseUp(with event: NSEvent) {
        onDownChange?(false)
        guard let origin = Self.origin(of: event) else { return }
        model?.buttonReleased(origin, inside: isInside(event))
    }

    override func accessibilityPerformPress() -> Bool { false }

    private func isInside(_ event: NSEvent) -> Bool {
        bounds.contains(convert(event.locationInWindow, from: nil))
    }

    private static func origin(of event: NSEvent) -> ApprovalKeyEvent? {
        event.cgEvent.map { ApprovalKeyEvent(cgEvent: $0, timestamp: event.timestamp) }
    }
}
