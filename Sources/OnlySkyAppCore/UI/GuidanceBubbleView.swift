// OnlySkyAppCore — Guida's note: white on the same sky blue as OnlySky's cursor beside it, so the two read as one mark; one
// or two lines. Solid on purpose: it reads the same on any background. Increase Contrast darkens it and adds a
// white border. Click-through and hidden from Accessibility like every overlay (VoiceOver hears the step and the note
// from the bar's announcement).
import AppKit
import SwiftUI

public struct GuidanceBubbleView: View {
    public let note: String
    public let size: CGSize

    @Environment(\.colorSchemeContrast) private var contrast

    public init(note: String, size: CGSize) {
        self.note = note
        self.size = size
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: GuidanceBubbleLayout.cornerRadius, style: .continuous)
        let highContrast = contrast == .increased
        Text(verbatim: note)
            .font(Font(GuidanceBubbleLayout.font))
            .foregroundStyle(.white)
            .lineLimit(2)
            .truncationMode(.tail)
            .multilineTextAlignment(.leading)
            .padding(.horizontal, GuidanceBubbleLayout.horizontalPadding)
            .padding(.vertical, GuidanceBubbleLayout.verticalPadding)
            .frame(width: size.width, height: size.height, alignment: .leading)
            .background(
                LinearGradient(
                    colors: [highContrast ? SkyColor.noteBottom : SkyColor.noteTop, SkyColor.noteBottom], startPoint: .top, endPoint: .bottom
                ),
                in: shape
            )
            .overlay(shape.strokeBorder(Color.white.opacity(highContrast ? 1 : 0.35), lineWidth: highContrast ? 2 : 1))
            .accessibilityHidden(true)
            .allowsHitTesting(false)
    }
}

/// The bubble's font and size: as wide as the note needs, at most `maxWidth`, two lines at most.
public enum GuidanceBubbleLayout {
    static let font = SkyType.note
    public static let maxWidth: CGFloat = 300
    public static let minWidth: CGFloat = 60
    static let horizontalPadding = SkySpace.m
    static let verticalPadding: CGFloat = 7
    static let cornerRadius = SkyRadius.note

    /// The bubble's height for this many lines of the note.
    public static func height(lines: Int) -> CGFloat {
        ceil(lineHeight * CGFloat(lines)) + verticalPadding * 2
    }

    public static func size(for note: String) -> CGSize {
        let measured = measure(note)
        let lines = max(1, min(2, Int((measured.height / lineHeight).rounded())))
        let width = min(maxWidth, max(minWidth, ceil(measured.width) + horizontalPadding * 2 + 2))
        return CGSize(width: width, height: height(lines: lines))
    }

    /// The lines the note wraps to at the bubble's widest, before the two-line limit.
    public static func lines(for note: String) -> Int {
        max(1, Int((measure(note).height / lineHeight).rounded()))
    }

    private static func measure(_ note: String) -> CGRect {
        (note as NSString).boundingRect(
            with: CGSize(width: maxWidth - horizontalPadding * 2, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font]
        )
    }

    private static var lineHeight: CGFloat {
        ceil(font.ascender - font.descender + font.leading)
    }
}
