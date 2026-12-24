// OnlySkyAppCore — the words on the board, broken into lines and measured once: the layout gets the sizes, the drawing
// the very same lines, so a label can never wrap in another way than the one its box was made for.
import AppKit
import CoreText
import OnlySkyCore

/// Words in their lines.
struct BoardText: Equatable {
    let lines: [String]
    /// The widest line, by the height of all of them.
    let size: CGSize
}

@MainActor
enum BoardMeasure {
    static let boxFont = NSFont.systemFont(ofSize: 13, weight: .medium)
    static let startFont = NSFont.systemFont(ofSize: 13, weight: .semibold)
    static let noteFont = NSFont.systemFont(ofSize: 13)
    static let linkFont = NSFont.systemFont(ofSize: 12)
    static let boxLine: CGFloat = 17
    static let linkLine: CGFloat = 15
    static let maxLines = 3
    /// Where a box's words wrap. Long words may need a little more to stay within three lines.
    static let boxWidth: CGFloat = 170
    static let linkWidth: CGFloat = 116
    static let stretch: CGFloat = 1.3
    /// Around a link's label, on the patch that is kept clear for it.
    static let patch = CGSize(width: 6, height: 2)

    static func font(_ kind: BoardDiagram.Kind) -> NSFont {
        switch kind {
        case .start: startFont
        case .note: noteFont
        case .step, .choice, .data: boxFont
        }
    }

    static func box(_ node: BoardDiagram.Node) -> BoardText {
        wrap(node.label, font: font(node.kind), width: boxWidth, line: boxLine)
    }

    static func link(_ label: String) -> BoardText {
        wrap(label, font: linkFont, width: linkWidth, line: linkLine)
    }

    /// The box around these words: each shape needs its own room beside them.
    static func size(of kind: BoardDiagram.Kind, _ text: BoardText) -> CGSize {
        let sides: CGFloat = switch kind {
        case .step: 14
        case .start: 20
        case .choice: 16 + BoardShape.point
        case .data: 14 + BoardShape.band
        case .note: 15
        }
        return CGSize(width: max(76, even(text.size.width + 2 * sides)), height: even(text.size.height + 19))
    }

    static func size(ofLink text: BoardText) -> CGSize {
        CGSize(width: even(text.size.width + 2 * patch.width), height: even(text.size.height + 2 * patch.height))
    }

    /// Even numbers: middles are whole points, so borders are sharp and boxes on one axis really are.
    private static func even(_ value: CGFloat) -> CGFloat { (value / 2).rounded(.up) * 2 }

    /// Lines of about the same length: the narrowest that takes no more lines than `width` does.
    static func wrap(_ label: String, font: NSFont, width: CGFloat, line: CGFloat) -> BoardText {
        let words = NSAttributedString(string: label, attributes: [.font: font])
        let setter = CTTypesetterCreateWithAttributedString(words)
        func breaks(_ width: CGFloat) -> [NSRange] {
            var ranges: [NSRange] = []
            var start = 0
            while start < words.length {
                let count = max(1, CTTypesetterSuggestLineBreak(setter, start, Double(width)))
                ranges.append(NSRange(location: start, length: count))
                start += count
            }
            return ranges
        }
        // Narrower than its longest word, a line would break it.
        let word = ceil(label.split(separator: " ").map { length(String($0), font) }.max() ?? 0) + 1
        var widest = width
        while breaks(widest).count > maxLines || widest < word, widest < width * stretch { widest += 8 }
        var ranges = breaks(widest)
        if ranges.count > 1, ranges.count <= maxLines {
            var (narrow, wide) = (min(max(widest / 2, word), widest), widest)
            while wide - narrow > 2 {
                let middle = (narrow + wide) / 2
                if breaks(middle).count <= ranges.count { wide = middle } else { narrow = middle }
            }
            ranges = breaks(wide)
        }
        var lines = ranges.map { words.attributedSubstring(from: $0).string.trimmingCharacters(in: .whitespaces) }
        if lines.count > maxLines {
            var last = lines[(maxLines - 1)...].joined(separator: " ")
            while !last.isEmpty, length(last + "…", font) > widest { last.removeLast() }
            lines = lines.prefix(maxLines - 1) + [last.trimmingCharacters(in: .whitespaces) + "…"]
        }
        return BoardText(lines: lines, size: CGSize(width: ceil(lines.map { length($0, font) }.max() ?? 0), height: CGFloat(lines.count) * line))
    }

    static func length(_ line: String, _ font: NSFont) -> CGFloat {
        CGFloat(CTLineGetTypographicBounds(CTLineCreateWithAttributedString(NSAttributedString(string: line, attributes: [.font: font])), nil, nil, nil))
    }
}
