// OnlySkyAppCore — the look of what OnlySky draws over the apps: a line in one of four colours with a white rim and a dark shade, so that
// it reads on any background; words in white on the same colour; and the card, OnlySky's own slab with its rows. Nothing moves once it is
// up. Click-through and hidden from Accessibility like every overlay (the planner says in words what it marked).
import AppKit
import OnlySkyModels
import SwiftUI

extension ScreenDrawing.Colour {
    var sky: SkyColor.Mark {
        switch self {
        case .blue: return SkyColor.markBlue
        case .red: return SkyColor.markRed
        case .orange: return SkyColor.markOrange
        case .green: return SkyColor.markGreen
        }
    }
}

public struct DrawnMarkView: View {
    public let mark: DrawnMark

    @Environment(\.colorSchemeContrast) private var contrast

    public init(mark: DrawnMark) {
        self.mark = mark
    }

    public var body: some View {
        content
            .frame(width: mark.frame.width, height: mark.frame.height)
            .accessibilityHidden(true)
            .allowsHitTesting(false)
    }

    @ViewBuilder
    private var content: some View {
        let edge = DrawingGeometry.edge
        switch mark.shape {
        case .circle: line(Ellipse()).padding(edge)
        case .rectangle: line(RoundedRectangle(cornerRadius: 6, style: .continuous)).padding(edge)
        case .underline: line(Underline()).padding(edge)
        case .arrow(let from, let to): line(Arrow(from: from, to: to))
        case .label(let text):
            Text(verbatim: text)
                .font(Font(DrawnLabelLayout.font))
                .foregroundStyle(.white)
                .lineLimit(1)
                .padding(.horizontal, DrawnLabelLayout.padding)
                .frame(width: mark.frame.width, height: mark.frame.height)
                .background(Color(nsColor: SkyColor.rgb(mark.colour.sky.ground)), in: Capsule())
                .overlay(Capsule().strokeBorder(Color.white, lineWidth: contrast == .increased ? 2.5 : 1.5))
        }
    }

    private func line(_ shape: some Shape) -> some View {
        func stroke(_ width: CGFloat) -> StrokeStyle { StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round) }
        return ZStack {
            shape.stroke(SkyColor.markShade.opacity(contrast == .increased ? 1 : 0.45), style: stroke(9))
            shape.stroke(Color.white, style: stroke(7))
            shape.stroke(Color(nsColor: SkyColor.rgb(mark.colour.sky.line)), style: stroke(4))
        }
    }
}

private struct Underline: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        }
    }
}

private struct Arrow: Shape {
    let from, to: CGPoint

    func path(in rect: CGRect) -> Path {
        let angle = atan2(to.y - from.y, to.x - from.x)
        let head = min(16, max(8, hypot(to.x - from.x, to.y - from.y) * 0.4))
        return Path { path in
            path.move(to: from)
            path.addLine(to: to)
            for side in [CGFloat.pi * 0.8, -CGFloat.pi * 0.8] {
                path.move(to: to)
                path.addLine(to: CGPoint(x: to.x + head * cos(angle + side), y: to.y + head * sin(angle + side)))
            }
        }
    }
}

/// A label's font and size: one line.
public enum DrawnLabelLayout {
    static let font = SkyType.note
    static let padding = SkySpace.m

    public static func size(for text: String) -> CGSize {
        let measured = (text as NSString).size(withAttributes: [.font: font])
        return CGSize(width: ceil(measured.width) + padding * 2 + 2, height: ceil(measured.height) + SkySpace.m)
    }
}

// MARK: - The card

public struct DrawnCardView: View {
    public let card: ScreenDrawing.Card
    public let size: CGSize

    public init(card: ScreenDrawing.Card, size: CGSize) {
        self.card = card
        self.size = size
    }

    public var body: some View {
        let hasBoxes = DrawnCardLayout.hasBoxes(card)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: DrawnCardLayout.markSpace) {
                Capsule().fill(Color(nsColor: SkyColor.rgb(card.colour.sky.line))).frame(width: DrawnCardLayout.stripe)
                Text(verbatim: card.title).font(Font(DrawnCardLayout.titleFont)).foregroundStyle(SkyColor.text).lineLimit(DrawnCardLayout.maxLines)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(height: DrawnCardLayout.titleHeight(card))
            ForEach(Array(card.rows.enumerated()), id: \.offset) { _, row in
                HStack(alignment: .top, spacing: DrawnCardLayout.markSpace) {
                    if hasBoxes { box(row.done) }
                    Text(verbatim: row.text)
                        .font(Font(DrawnCardLayout.rowFont))
                        .foregroundStyle(row.done == true ? SkyColor.secondary : SkyColor.text)
                        .lineLimit(DrawnCardLayout.maxLines)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(height: DrawnCardLayout.rowHeight(row.text, hasBoxes: hasBoxes), alignment: .top)
                .padding(.top, DrawnCardLayout.rowSpace)
            }
        }
        .padding(DrawnCardLayout.padding)
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .skySurface(RoundedRectangle(cornerRadius: SkyRadius.card, style: .continuous))
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    /// Ticked, to do, or a row of another kind among them: its words stay in line with the others.
    @ViewBuilder
    private func box(_ done: Bool?) -> some View {
        Image(systemName: done == true ? "checkmark.circle.fill" : "circle")
            .font(.system(size: DrawnCardLayout.box, weight: .medium))
            .foregroundStyle(done == true ? SkyColor.success : SkyColor.secondary)
            .frame(width: DrawnCardLayout.box, height: DrawnCardLayout.box)
            .opacity(done == nil ? 0 : 1)
    }
}

/// The card's fonts and size: as wide as its words need, up to `maxWidth`; two lines at most for the title and for each row.
public enum DrawnCardLayout {
    static let titleFont = NSFont.systemFont(ofSize: SkyType.step.pointSize, weight: .semibold)
    static let rowFont = SkyType.step
    public static let minWidth: CGFloat = 180
    public static let maxWidth: CGFloat = 320
    static let maxLines = 2
    static let padding = SkySpace.l
    static let rowSpace = SkySpace.s
    static let markSpace = SkySpace.s
    static let stripe: CGFloat = 4
    static let box: CGFloat = 17

    static func hasBoxes(_ card: ScreenDrawing.Card) -> Bool { card.rows.contains { $0.done != nil } }

    public static func size(for card: ScreenDrawing.Card) -> CGSize {
        let beside = hasBoxes(card) ? box + markSpace : 0
        let widest = card.rows.map { width($0.text, rowFont) + beside }.max() ?? 0
        let content = max(width(card.title, titleFont) + stripe + markSpace, widest)
        let height = titleHeight(card) + card.rows.reduce(0) { $0 + rowSpace + rowHeight($1.text, hasBoxes: hasBoxes(card)) }
        return CGSize(width: min(maxWidth, max(minWidth, content + padding * 2)), height: height + padding * 2)
    }

    static func titleHeight(_ card: ScreenDrawing.Card) -> CGFloat {
        height(card.title, titleFont, width: maxWidth - padding * 2 - stripe - markSpace)
    }

    static func rowHeight(_ text: String, hasBoxes: Bool) -> CGFloat {
        height(text, rowFont, width: maxWidth - padding * 2 - (hasBoxes ? box + markSpace : 0))
    }

    private static func width(_ text: String, _ font: NSFont) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: font]).width) + 2
    }

    private static func height(_ text: String, _ font: NSFont, width: CGFloat) -> CGFloat {
        let line = ceil(font.ascender - font.descender + font.leading)
        let measured = (text as NSString).boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font]
        )
        return line * CGFloat(max(1, min(maxLines, Int((measured.height / line).rounded()))))
    }
}
