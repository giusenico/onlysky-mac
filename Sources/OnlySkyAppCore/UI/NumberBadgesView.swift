// OnlySkyAppCore — the look of the numbers over the controls: white on OnlySky's blue with a white rim and a dark shade, the same in both
// looks, as every mark over the apps (`DrawnMarkView`), because it lies on their colours. Small, and nothing moves.
import AppKit
import SwiftUI

public struct NumberBadgesView: View {
    public let board: NumberBoard

    public init(board: NumberBoard) {
        self.board = board
    }

    public var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(board.badges, id: \.number) { badge in
                NumberBadgeView(number: badge.number)
                    .frame(width: badge.frame.width, height: badge.frame.height)
                    .offset(x: badge.frame.minX - board.frame.minX, y: badge.frame.minY - board.frame.minY)
            }
        }
        .frame(width: board.frame.width, height: board.frame.height, alignment: .topLeading)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

private struct NumberBadgeView: View {
    let number: Int

    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 4, style: .continuous)
        let isStrong = contrast == .increased
        Text(verbatim: String(number))
            .font(Font(NumberBadgeLayout.font))
            .foregroundStyle(.white)
            .fixedSize()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(isStrong ? SkyColor.markShade : Color(nsColor: SkyColor.rgb(SkyColor.markBlue.ground)), in: shape)
            .overlay(shape.strokeBorder(.white, lineWidth: isStrong ? 1.5 : 1))
            .background(shape.stroke(SkyColor.markShade.opacity(isStrong ? 1 : 0.4), lineWidth: 1.5))
    }
}

/// A number's font and size.
public enum NumberBadgeLayout {
    static let font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold)

    public static func size(for number: Int) -> CGSize {
        let measured = (String(number) as NSString).size(withAttributes: [.font: font])
        return CGSize(width: max(16, ceil(measured.width) + 7), height: 16)
    }
}
