// OnlySkyAppCore — the two rows of the status menu that are views of their own: the typed-command field and the month's
// spend. (Here, not in the app target, so that they can be drawn offscreen and looked at.)
import AppKit
import Combine
import OnlySkyContract

enum MenuLayout {
    static let width: CGFloat = 340
    static let margin: CGFloat = 14
    /// Level with the titles of the items around it.
    static let textInset: CGFloat = 20
    static let barHeight: CGFloat = 5
}

/// The typed-command field inside the menu. Return submits; the field empties itself. Its Return must be a
/// genuine event, and text that OnlySky itself typed taints the field until it is emptied
/// (`CommandFieldModel`). A refused Return shows a one-line hint under the field for a few seconds; the line
/// is always laid out, so the menu never changes size while it is open.
public final class CommandFieldView: NSView, NSTextFieldDelegate {
    public var onSubmit: ((String) -> Void)?
    private let field = NSTextField()
    private let hintLabel = NSTextField(labelWithString: "")
    private let model: CommandFieldModel
    private var subscription: AnyCancellable?

    public init(model: CommandFieldModel) {
        self.model = model
        super.init(frame: NSRect(x: 0, y: 0, width: MenuLayout.width, height: 54))
        languageChanged()
        field.bezelStyle = .roundedBezel
        field.controlSize = .large
        field.font = SkyType.menuField
        field.target = self
        field.action = #selector(submit)
        field.delegate = self
        field.translatesAutoresizingMaskIntoConstraints = false
        hintLabel.font = SkyType.menuDetail
        hintLabel.textColor = SkyColor.errorNS
        hintLabel.lineBreakMode = .byTruncatingTail
        hintLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(field)
        addSubview(hintLabel)
        NSLayoutConstraint.activate([
            field.leadingAnchor.constraint(equalTo: leadingAnchor, constant: MenuLayout.margin),
            field.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -MenuLayout.margin),
            field.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            hintLabel.leadingAnchor.constraint(equalTo: field.leadingAnchor, constant: 2),
            hintLabel.trailingAnchor.constraint(equalTo: field.trailingAnchor),
            hintLabel.topAnchor.constraint(equalTo: field.bottomAnchor, constant: 3),
        ])
        subscription = model.$hint.sink { [weak self] hint in
            self?.hintLabel.stringValue = hint ?? ""
        }
    }

    public required init?(coder: NSCoder) {
        nil
    }

    public func languageChanged() {
        field.placeholderString = StatusMenuLabels.commandPlaceholder
    }

    public func focus() {
        window?.makeFirstResponder(field)
    }

    /// Empties the field and forgets any taint and hint (the menu opened or closed).
    public func reset() {
        field.stringValue = ""
        model.reset()
    }

    public func controlTextDidChange(_ notification: Notification) {
        model.textChanged(UserInput.currentOrigin)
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

/// The «Spesa» row: «Questo mese: $X,XX di $CAP», a thin bar in the sky's blue (amber from 80%, red at 100%) and, when there is
/// one, the line under it. Sized when shown (the menu is about to open, or open), read as one element by
/// VoiceOver.
public final class SpendMenuView: NSView {
    private let titleLabel = NSTextField(labelWithString: "")
    private let detailLabel = NSTextField(wrappingLabelWithString: "")
    private let bar = SpendBarView()
    private var presentation: SpendPresentation?

    public init() {
        super.init(frame: NSRect(x: 0, y: 0, width: MenuLayout.width, height: 36))
        titleLabel.font = .menuFont(ofSize: 13)
        titleLabel.lineBreakMode = .byTruncatingTail
        detailLabel.font = SkyType.menuDetail
        detailLabel.maximumNumberOfLines = 2
        for view in [titleLabel, detailLabel, bar] as [NSView] {
            view.setAccessibilityElement(false)
            addSubview(view)
        }
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
    }

    public required init?(coder: NSCoder) {
        nil
    }

    public func show(_ spend: SpendPresentation) {
        guard spend != presentation else { return }
        presentation = spend
        titleLabel.stringValue = spend.title
        detailLabel.stringValue = spend.detail ?? ""
        detailLabel.textColor = spend.level == .reached || spend.level == .unreadable ? SkyColor.errorNS : SkyColor.secondaryNS
        detailLabel.isHidden = spend.detail == nil
        bar.presentation = spend
        toolTip = spend.toolTip
        setAccessibilityLabel(spend.accessibilityText)
        layoutRows()
    }

    private func layoutRows() {
        let inset = MenuLayout.textInset
        let width = MenuLayout.width - inset - MenuLayout.margin
        var y: CGFloat = 6
        if !detailLabel.isHidden {
            let detailHeight = detailLabel.sizeThatFits(NSSize(width: width, height: 100)).height
            detailLabel.frame = NSRect(x: inset, y: y, width: width, height: detailHeight)
            y += detailHeight + 4
        }
        bar.frame = NSRect(x: inset, y: y, width: width, height: MenuLayout.barHeight)
        y += MenuLayout.barHeight + 5
        titleLabel.frame = NSRect(x: inset, y: y, width: width, height: 18)
        y += 18 + 4
        setFrameSize(NSSize(width: MenuLayout.width, height: y))
        bar.needsDisplay = true
    }
}

/// The thin bar under the spend line: the track, filled to the spent fraction in the level's colour.
final class SpendBarView: NSView {
    var presentation: SpendPresentation?

    override func draw(_ dirtyRect: NSRect) {
        let track = NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2)
        NSColor.quaternaryLabelColor.setFill()
        track.fill()
        guard let presentation, presentation.fraction > 0 else { return }
        let filled = NSRect(x: bounds.minX, y: bounds.minY, width: max(bounds.height, bounds.width * presentation.fraction), height: bounds.height)
        let path = NSBezierPath(roundedRect: filled, xRadius: bounds.height / 2, yRadius: bounds.height / 2)
        guard presentation.level == .normal else {
            Self.color(presentation.level).setFill()
            path.fill()
            return
        }
        NSGradient(starting: SkyColor.skyDeepNS, ending: SkyColor.skyBrightNS)?.draw(in: path, angle: 0)
    }

    static func color(_ level: SpendPresentation.Level) -> NSColor {
        switch level {
        case .normal: return SkyColor.skyDeepNS
        case .warning: return RingDisplay.amber
        case .reached, .unreadable: return .systemRed
        }
    }
}
