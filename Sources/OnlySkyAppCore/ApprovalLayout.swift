// OnlySkyAppCore — the approval panel's typed-text box: how tall it is, whether it must scroll, and when its
// end counts as shown. The trusted rows (app, action, reason, position, keys) are laid out around it and
// never scroll; the panel grows up to its maximum height, and only the box scrolls beyond that.
import CoreGraphics
import Foundation

public enum ApprovalLayout {
    /// A few monospaced lines: the box is never squeezed below this.
    public static let minTextBoxHeight: CGFloat = 60
    /// The end counts as shown when the visible part reaches this close to the content's end.
    public static let scrollEndTolerance: CGFloat = 2

    public struct Sizing: Equatable, Sendable {
        public let panelHeight: CGFloat
        public let textBoxHeight: CGFloat
        /// The text is taller than its box: it scrolls, and its end must be shown before approving.
        public let overflows: Bool

        public init(panelHeight: CGFloat, textBoxHeight: CGFloat, overflows: Bool) {
            self.panelHeight = panelHeight
            self.textBoxHeight = textBoxHeight
            self.overflows = overflows
        }
    }

    /// `fixedHeight`: the panel with an empty box; `naturalTextHeight`: the whole text at the box's width.
    public static func sizing(fixedHeight: CGFloat, naturalTextHeight: CGFloat, minPanelHeight: CGFloat, maxPanelHeight: CGFloat) -> Sizing {
        let natural = max(0, naturalTextHeight)
        let available = maxPanelHeight - fixedHeight
        if natural <= available {
            return Sizing(panelHeight: max(minPanelHeight, fixedHeight + natural), textBoxHeight: natural, overflows: false)
        }
        let box = max(minTextBoxHeight, available)
        return Sizing(panelHeight: fixedHeight + box, textBoxHeight: box, overflows: natural > box)
    }

    public static func isScrolledToEnd(visibleMaxY: CGFloat, contentHeight: CGFloat) -> Bool {
        visibleMaxY >= contentHeight - scrollEndTolerance
    }
}
