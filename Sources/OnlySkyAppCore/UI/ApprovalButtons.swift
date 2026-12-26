// OnlySkyAppCore — the approval panel's two buttons. What they show is SwiftUI; the click is taken by a plain view that hands the model the mouse
// events themselves, down and up, so that only a real click counts (`ApprovalModel.buttonPressed`). No key, no accessibility press and no
// other program can work them: they have no action to call.
import AppKit
import SwiftUI

struct ApprovalButtonView: View {
    static let height: CGFloat = 44

    let button: ApprovalButton
    let title: String
    @ObservedObject var model: ApprovalModel
    @State private var isDown = false

    var body: some View {
        HStack(spacing: SkySpace.s) {
            Text(verbatim: title).lineLimit(1)
            if button == .cancel { SkyKeycap(label: "esc") }
        }
        .font(SkyType.approvalButton)
        .foregroundStyle(button == .approve ? SkyColor.window : SkyColor.text)
        .padding(.horizontal, button == .approve ? 24 : 16)
        .frame(minWidth: 110, minHeight: Self.height)
        .background(fill, in: Capsule())
        .opacity(button == .cancel || model.isArmed ? 1 : 0.4)
        .overlay { ApprovalClicks(button: button, title: title, model: model, isDown: $isDown) }
    }

    private var fill: Color {
        switch button {
        case .approve: SkyColor.text.opacity(isDown ? 0.75 : 1)
        case .cancel: SkyColor.text.opacity(isDown ? 0.2 : 0.09)
        }
    }
}

private struct ApprovalClicks: NSViewRepresentable {
    let button: ApprovalButton
    let title: String
    let model: ApprovalModel
    @Binding var isDown: Bool

    func makeNSView(context: Context) -> ApprovalClickView {
        ApprovalClickView(button)
    }

    func updateNSView(_ view: ApprovalClickView, context: Context) {
        view.model = model
        view.onDownChange = { isDown = $0 }
        view.setAccessibilityLabel(title)
    }
}

final class ApprovalClickView: NSView {
    let button: ApprovalButton
    weak var model: ApprovalModel?
    var onDownChange: ((Bool) -> Void)?

    init(_ button: ApprovalButton) {
        self.button = button
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// One click is enough, the panel key or not.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    /// The panel moves by its background, not by its buttons.
    override var mouseDownCanMoveWindow: Bool { false }

    override func mouseDown(with event: NSEvent) {
        // No CGEvent: origin unknown, ignored (fails closed).
        guard let origin = Self.origin(of: event) else { return }
        onDownChange?(true)
        model?.buttonPressed(origin, on: button)
    }

    override func mouseDragged(with event: NSEvent) {
        onDownChange?(isInside(event))
    }

    override func mouseUp(with event: NSEvent) {
        onDownChange?(false)
        guard let origin = Self.origin(of: event) else { return }
        model?.buttonReleased(origin, on: button, inside: isInside(event))
    }

    override func accessibilityPerformPress() -> Bool { false }

    private func isInside(_ event: NSEvent) -> Bool {
        bounds.contains(convert(event.locationInWindow, from: nil))
    }

    private static func origin(of event: NSEvent) -> ApprovalKeyEvent? {
        event.cgEvent.map { ApprovalKeyEvent(cgEvent: $0, timestamp: event.timestamp) }
    }
}
