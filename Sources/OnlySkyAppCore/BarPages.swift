// OnlySkyAppCore — how much of a long text the bar shows at once, and what comes after it («continua a leggere»).
import AppKit
import CoreText

enum BarPages {
    /// The first `BarModel.maxLines` lines of `text`, wrapped as on a bar at its widest (a text with nothing to wrap is the same at any width):
    /// `room`, or what the size allows if that is less.
    static func first(of text: String, size: BarTextSize, within room: CGFloat = .infinity) -> Substring {
        lastLine(of: text, size: size, within: room).map { text[..<$0.upperBound] } ?? text[...]
    }

    static func isCut(_ text: String, size: BarTextSize, within room: CGFloat = .infinity) -> Bool {
        lastLine(of: text, size: size, within: room) != nil
    }

    /// What to show after `text`, nil when all of it is on the bar. It takes up the last line, which ended with «…».
    static func next(after text: String, size: BarTextSize, within room: CGFloat = .infinity) -> String? {
        lastLine(of: text, size: size, within: room).map { "… " + text[$0.lowerBound...].drop(while: \.isWhitespace) }
    }

    /// The last line there is room for; nil: there is room for all.
    private static func lastLine(of text: String, size: BarTextSize, within room: CGFloat) -> Range<String.Index>? {
        let type = BarType(size)
        // Nothing this short is cut, and it is asked for at every word that is written.
        guard text.count > shortest || room < type.maxWidth || text.contains(where: \.isNewline) else { return nil }
        let setter = CTFramesetterCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: type.reply]))
        // Two points less than the bar's own: a line that just fits here fits there.
        let width = BarLayout.textWidth(inBar: min(type.maxWidth, room), size: size) - 2
        let frame = CTFramesetterCreateFrame(setter, CFRange(), CGPath(rect: CGRect(x: 0, y: 0, width: width, height: 1_000_000), transform: nil), nil)
        guard let lines = CTFrameGetLines(frame) as? [CTLine], lines.count > BarModel.maxLines else { return nil }
        let last = CTLineGetStringRange(lines[BarModel.maxLines - 1])
        func index(_ offset: Int) -> String.Index { text.utf16.index(text.startIndex, offsetBy: offset, limitedBy: text.endIndex) ?? text.endIndex }
        return index(last.location)..<index(last.location + last.length)
    }

    private static let shortest = 200
}

/// How far each long reply on the bar has been read.
struct BarReading {
    /// Each whole text, and what the bar shows of it now.
    private var shown: [String: String] = [:]

    func text(of whole: String) -> String { shown[whole] ?? whole }

    func applied(to content: BarContent) -> BarContent {
        guard !shown.isEmpty else { return content }
        var content = content
        content.text = content.text.map(text(of:))
        for index in content.asides.indices { content.asides[index].text = text(of: content.asides[index].text) }
        return content
    }

    mutating func turn(_ whole: String, size: BarTextSize, within room: CGFloat) {
        shown[whole] = BarPages.next(after: text(of: whole), size: size, within: room) ?? text(of: whole)
    }

    mutating func keep(only texts: [String?]) {
        guard !shown.isEmpty else { return }
        shown = shown.filter { texts.contains($0.key) }
    }
}
