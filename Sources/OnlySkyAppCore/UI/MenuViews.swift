// OnlySkyAppCore — the typed-command field, in the panel under the icon (`MenuPanelView`) and in a window of its own (`TypingBox`).
// (Here, not in the app target, so that it can be drawn offscreen and looked at.)
import AppKit
import Combine
import OnlySkyContract

private enum FieldLayout {
    static let margin: CGFloat = 14
}

/// The typed-command field. Return submits; the field empties itself. Its Return must be a
/// genuine event, and text that OnlySky itself typed taints the field until it is emptied
/// (`CommandFieldModel`). A refused Return shows a one-line hint under the field for a few seconds; the line
/// is always laid out, so nothing around it moves. `isBare`: only the field; whoever holds it draws the box, the keys and the hint.
public final class CommandFieldView: NSView, NSTextFieldDelegate {
    public var onSubmit: ((String) -> Void)?
    /// Esc, in a window of its own (the menu closes by itself).
    public var onEscape: (() -> Void)?
    public var shortcut = TypeShortcut.off { didSet { languageChanged() } }
    private let field = NSTextField()
    private let hintLabel = NSTextField(labelWithString: "")
    let model: CommandFieldModel
    private let isBare: Bool
    private var subscription: AnyCancellable?

    public init(model: CommandFieldModel, width: CGFloat = 340, isBare: Bool = false) {
        self.model = model
        self.isBare = isBare
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: isBare ? 20 : 54))
        languageChanged()
        field.target = self
        field.action = #selector(submit)
        field.delegate = self
        field.translatesAutoresizingMaskIntoConstraints = false
        isBare ? layOutBare() : layOutWhole()
    }

    public required init?(coder: NSCoder) {
        nil
    }

    private func layOutWhole() {
        field.bezelStyle = .roundedBezel
        field.controlSize = .large
        field.font = SkyType.menuField
        hintLabel.font = SkyType.menuDetail
        hintLabel.textColor = SkyColor.errorNS
        hintLabel.lineBreakMode = .byTruncatingTail
        hintLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(field)
        addSubview(hintLabel)
        NSLayoutConstraint.activate([
            field.leadingAnchor.constraint(equalTo: leadingAnchor, constant: FieldLayout.margin),
            field.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -FieldLayout.margin),
            field.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            hintLabel.leadingAnchor.constraint(equalTo: field.leadingAnchor, constant: 2),
            hintLabel.trailingAnchor.constraint(equalTo: field.trailingAnchor),
            hintLabel.topAnchor.constraint(equalTo: field.bottomAnchor, constant: 3),
        ])
        subscription = model.$hint.sink { [weak self] hint in
            self?.hintLabel.stringValue = hint ?? ""
        }
    }

    private func layOutBare() {
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = SkyType.panelField
        field.textColor = SkyColor.textNS
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        addSubview(field)
        NSLayoutConstraint.activate([
            field.leadingAnchor.constraint(equalTo: leadingAnchor),
            field.trailingAnchor.constraint(equalTo: trailingAnchor),
            field.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    public func languageChanged() {
        field.placeholderAttributedString = NSAttributedString(
            string: isBare ? MenuPanelTexts.typeHere : StatusMenuLabels.commandPlaceholder(shortcut),
            attributes: isBare ? [.foregroundColor: SkyColor.secondaryNS, .font: SkyType.panelField] : [.foregroundColor: NSColor.placeholderTextColor, .font: SkyType.menuField]
        )
    }

    /// After what was already written there, if anything.
    public func focus() {
        window?.makeFirstResponder(field)
        field.currentEditor()?.selectedRange = NSRange(location: field.stringValue.utf16.count, length: 0)
    }

    public var isEmpty: Bool { field.stringValue.isEmpty }

    /// Empties the field and forgets any taint and hint (its window was closed by hand, or sent it).
    public func reset() {
        field.stringValue = ""
        model.reset()
    }

    public func controlTextDidChange(_ notification: Notification) {
        model.textChanged(UserInput.currentOrigin)
    }

    public func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard selector == #selector(NSResponder.cancelOperation(_:)), let onEscape else { return false }
        onEscape()
        return true
    }

    @objc private func submit() {
        let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        field.stringValue = ""
        let origin = UserInput.currentOrigin
        guard model.submit(text: text, origin: origin) else {
            if !text.isEmpty {
                let key = SelfInputGuard.verdict(origin, sensitivity: StatusMenuAction.submit.sensitivity, ownPID: UserInput.ownPID)
                UserInput.accept(key.isAccepted ? .synthetic : key, key.isAccepted ? "menu submit (text typed by OnlySky)" : "menu submit")
            }
            return
        }
        onSubmit?(text)
    }
}

/// The same field in a window of its own, opened by its keys (`TypingPanelController`).
public final class TypingBox: NSBox {
    public init(field: CommandFieldView) {
        super.init(frame: NSRect(origin: .zero, size: TypingPanelGeometry.size))
        boxType = .custom
        cornerRadius = 14
        borderWidth = 0
        fillColor = SkyColor.windowNS
        contentViewMargins = .zero
        field.frame.origin.y = (TypingPanelGeometry.size.height - field.frame.height) / 2 - 9
        contentView?.addSubview(field)
    }

    public required init?(coder: NSCoder) {
        nil
    }
}
