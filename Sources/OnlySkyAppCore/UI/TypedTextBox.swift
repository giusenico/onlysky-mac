// OnlySkyAppCore — the approval panel's box with the whole text a `type` action would write: monospaced, not
// selectable, not editable, wrapped by character (a long token never runs off the side), left-to-right
// paragraphs, and scrollable when taller than its box. Only this box scrolls; the trusted rows around it stay
// put. It tells the model when its text overflows and when its end has come into view; keyboard scrolls
// (trusted ↓ / Page Down / End, decided by `ApprovalModel`) arrive as `ApprovalScrollRequest`s. Wheel and
// trackpad scrolling work as usual; scroll events OnlySky posts itself never reach it (`ApprovalPanel`), and
// every wheel event is also handed to the model, which restarts the countdown only for trusted ones.
import AppKit
import SwiftUI

final class TypedTextScrollView: NSScrollView {
    static let font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
    static let inset = NSSize(width: 6, height: 6)
    static let borderWidth: CGFloat = 1

    var onOverflowChange: ((Bool) -> Void)?
    var onEndShown: (() -> Void)?
    /// Every wheel/trackpad event over the box, before it scrolls.
    var onWheel: ((NSEvent) -> Void)?

    private let textView: NSTextView
    private var reportedOverflow: Bool?
    private var observer: NSObjectProtocol?

    init() {
        textView = NSTextView(frame: .zero)
        super.init(frame: .zero)
        textView.isEditable = false
        textView.isSelectable = false
        textView.isRichText = false
        textView.drawsBackground = false
        textView.textContainerInset = Self.inset
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        documentView = textView
        hasVerticalScroller = true
        hasHorizontalScroller = false
        autohidesScrollers = true
        borderType = .noBorder
        drawsBackground = true
        backgroundColor = SkyColor.windowNS
        wantsLayer = true
        layer?.cornerRadius = SkyRadius.field
        layer?.borderWidth = Self.borderWidth
        layer?.borderColor = NSColor.separatorColor.cgColor
        contentView.postsBoundsChangedNotifications = true
        observer = NotificationCenter.default.addObserver(
            forName: NSView.boundsDidChangeNotification, object: contentView, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkPosition() }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    /// `header`: what the text is, for VoiceOver.
    func show(_ text: String, header: String = ApprovalPrompt.typedHeader) {
        textView.setAccessibilityLabel(header)
        guard textView.string != text else { return }
        textView.textStorage?.setAttributedString(NSAttributedString(string: text, attributes: Self.attributes))
        reportedOverflow = nil
        contentView.scroll(to: .zero)
        reflectScrolledClipView(contentView)
        needsLayout = true
    }

    func perform(_ kind: ApprovalScrollRequest.Kind) {
        switch kind {
        case .pageDown:
            pageDown(nil)
        case .end:
            textView.scrollToEndOfDocument(nil)
        }
    }

    override func layout() {
        super.layout()
        checkPosition()
    }

    override func scrollWheel(with event: NSEvent) {
        onWheel?(event)
        super.scrollWheel(with: event)
    }

    /// The real overflow (the panel's estimate is corrected if it was wrong) and whether the end is in view.
    private func checkPosition() {
        guard let layoutManager = textView.layoutManager, let container = textView.textContainer else { return }
        layoutManager.ensureLayout(for: container)
        let contentHeight = layoutManager.usedRect(for: container).height + 2 * Self.inset.height
        let visible = contentView.bounds
        guard visible.height > 0 else { return }
        let overflows = contentHeight > visible.height + ApprovalLayout.scrollEndTolerance
        if overflows != reportedOverflow {
            reportedOverflow = overflows
            onOverflowChange?(overflows)
        }
        if overflows, ApprovalLayout.isScrolledToEnd(visibleMaxY: visible.maxY, contentHeight: contentHeight) {
            onEndShown?()
        }
    }

    static var attributes: [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byCharWrapping
        paragraph.baseWritingDirection = .leftToRight
        return [.font: font, .foregroundColor: NSColor.textColor, .paragraphStyle: paragraph]
    }

    /// The text's whole height in a box `width` wide, measured as if a (legacy) scroller took its room, so
    /// the estimate errs towards "it scrolls".
    static func naturalHeight(of text: String, boxWidth: CGFloat) -> CGFloat {
        let scroller = NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy)
        let width = max(20, boxWidth - scroller - 2 * inset.width)
        let storage = NSTextStorage(string: text, attributes: attributes)
        let layoutManager = NSLayoutManager()
        let container = NSTextContainer(size: NSSize(width: width, height: .greatestFiniteMagnitude))
        layoutManager.addTextContainer(container)
        storage.addLayoutManager(layoutManager)
        layoutManager.ensureLayout(for: container)
        return ceil(layoutManager.usedRect(for: container).height) + 2 * inset.height
    }
}

/// The box inside the SwiftUI panel.
struct TypedTextBox: NSViewRepresentable {
    let promptID: Int
    let text: String
    let header: String
    let scrollRequest: ApprovalScrollRequest?
    let model: ApprovalModel

    final class Coordinator {
        var handledScrollID: Int?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> TypedTextScrollView {
        let view = TypedTextScrollView()
        let id = promptID
        // Reported after the layout pass (never while SwiftUI updates), and only for the request shown.
        view.onOverflowChange = { [weak model] overflows in
            DispatchQueue.main.async {
                guard let model, model.prompt?.id == id else { return }
                model.typedTextOverflows(overflows)
            }
        }
        view.onEndShown = { [weak model] in
            DispatchQueue.main.async {
                guard let model, model.prompt?.id == id else { return }
                model.typedTextScrolledToEnd()
            }
        }
        // While the event is handled (not during a SwiftUI update); no CGEvent → origin unknown → ignored.
        view.onWheel = { [weak model] event in
            guard let model, model.prompt?.id == id, let cgEvent = event.cgEvent else { return }
            model.userScrolledTypedText(ApprovalKeyEvent(cgEvent: cgEvent, timestamp: event.timestamp))
        }
        view.show(text, header: header)
        context.coordinator.handledScrollID = scrollRequest?.id
        return view
    }

    func updateNSView(_ view: TypedTextScrollView, context: Context) {
        view.show(text, header: header)
        guard let request = scrollRequest, request.id != context.coordinator.handledScrollID else { return }
        context.coordinator.handledScrollID = request.id
        view.perform(request.kind)
    }
}
