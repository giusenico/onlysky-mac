// OnlySkyAppCore — the bar's look: a slab of light with the orb on its left (`SkyOrb`: who is speaking and what is going
// on) and quiet type on the right: the owner's sentence small on top, then the one thing to read, large, then a small
// detail. At rest, or while it acts, the same slab closed to a pill: the orb and «In ascolto», «Al lavoro · ti ascolto».
//
// What OnlySky says beside a running task is a second slab under the first: the task shrinks to a strip above
// it, the reply has the size of a reply. It stays in place while the strip changes (the bar grows upwards).
//
// Text is never squeezed: up to 6 lines, then «…» and, under it, how to have the rest. Hidden from Accessibility
// (VoiceOver hears each final reply as an announcement instead). Movement (`animates`): words form, the orb changes
// hour; the window glides (`BarGlide`). At rest nothing moves.
import AppKit
import OnlySkyContract
import SwiftUI

/// For still pictures: one moment of the bar's movements.
struct BarMoment {
    /// How much of the main text has formed, 0…1.
    var formed: Double?
    /// The orb's clock.
    var time: TimeInterval?
}

public struct BarView: View {
    public let content: BarContent
    /// The window is up and Reduce Motion is off.
    let animates: Bool
    /// Fills its window (which may be gliding to the bar's own size) instead of taking its own size.
    let fillsWindow: Bool
    let size: BarTextSize
    /// What its screen has room for (`BarGeometry.room`).
    let maxWidth: CGFloat
    var moment = BarMoment()
    private var type: BarType { BarType(size) }
    private var scale: CGFloat { type.scale }

    public init(content: BarContent, animates: Bool = false, fillsWindow: Bool = false, size: BarTextSize = .standard, maxWidth: CGFloat = .infinity) {
        self.content = content
        self.size = size
        self.maxWidth = maxWidth
        self.animates = animates
        self.fillsWindow = fillsWindow
    }

    public var body: some View {
        let width = BarLayout.width(for: content, size: size, within: maxWidth)
        VStack(alignment: .leading, spacing: SkySize.slabGap) {
            if BarLayout.isStrip(content) {
                strip(width: width)
            } else {
                main(width: width)
            }
            ForEach(Array(content.asides.enumerated()), id: \.offset) { _, aside in
                asideSlab(aside, width: width)
            }
        }
        .fixedSize(horizontal: !fillsWindow, vertical: !fillsWindow)
        .accessibilityHidden(true)
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: SkyRadius.slab * scale, style: .continuous) }

    // MARK: - The slab (and the pill)

    private func main(width: CGFloat) -> some View {
        let isPill = content.isPill
        let centred = isPill || BarLayout.isOneLine(content, width: width, size: size)
        return HStack(alignment: centred ? .center : .top, spacing: (isPill ? SkySpace.s : BarLayout.orbSpacing) * scale) {
            SkyOrb(mark: content.mark, size: (isPill ? SkySize.restingOrb : SkySize.orb) * scale, animates: animates, frozen: moment.time)
            if isPill {
                pillWords
            } else {
                rows(width: width)
                    // The first line of a text on its own is level with the orb.
                    .padding(.top, !centred && content.utterance == nil && content.note == nil ? BarLayout.loneTextDrop * scale : 0)
            }
        }
        .padding(.leading, (isPill ? 6 : BarLayout.leadingPadding) * scale)
        .padding(.trailing, (isPill ? 14 : BarLayout.trailingPadding) * scale)
        .padding(.vertical, (isPill ? 6 : BarLayout.verticalPadding) * scale)
        .frame(width: isPill ? BarLayout.pillWidth(for: content, size: size, within: maxWidth) : width, alignment: .leading)
        .modifier(Slab(
            shape: shape, fills: fillsWindow && content.asides.isEmpty, pin: centred ? .leading : .topLeading,
            hour: content.isResting ? nil : SkyHour(content.mark), asks: content.isQuestion
        ))
    }

    /// The state in a word; what goes with it is what the owner looks for from afar, so it is the darker of the two.
    private var pillWords: some View {
        HStack(spacing: (SkySpace.xs + 1) * scale) {
            Text(verbatim: content.text ?? BarContent.restingText).foregroundStyle(SkyColor.secondary)
            if let beside = content.detail {
                Text(verbatim: "·").foregroundStyle(SkyColor.secondary)
                Text(verbatim: beside).foregroundStyle(SkyColor.text)
            }
        }
        .font(Font(type.resting))
        .lineLimit(1)
    }

    @ViewBuilder
    private func rows(width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: SkySpace.xs) {
            if let utterance = content.utterance {
                oneLine(utterance, type.sentence, SkyColor.secondary)
            }
            if let note = content.note { added(note, type.detail) }
            if let line = content.actionLine { step(line, type.step) }
            if let text = content.text, !BarLayout.isStatus(content) {
                FormingText(text, animates: animates && BarLayout.forms(content), frozen: moment.formed)
                    .font(Font(type.reply))
                    .lineSpacing(SkyType.replyLineSpacing * scale)
                    .foregroundStyle(textColor)
                    .lineLimit(BarModel.maxLines)
                    .truncationMode(.tail)
                    .fixedSize(horizontal: false, vertical: true)
                if BarLayout.showsRest(content, size: size, within: maxWidth) { rest }
            }
            if let detail = BarLayout.smallLine(content) {
                Text(verbatim: detail)
                    .font(Font(type.detail))
                    .foregroundStyle(SkyColor.secondary)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Beside a running task

    /// The task, small, above what OnlySky is saying.
    private func strip(width: CGFloat) -> some View {
        HStack(alignment: .top, spacing: (BarLayout.orbSpacing + (SkySize.orb - SkySize.stripOrb) / 2) * scale) {
            SkyOrb(mark: content.mark, size: SkySize.stripOrb * scale, animates: animates, frozen: moment.time)
            VStack(alignment: .leading, spacing: 3) {
                if let utterance = content.utterance { oneLine(utterance, type.stripSentence, SkyColor.secondary) }
                if let note = content.note { added(note, type.detail) }
                if let line = content.actionLine { step(line, type.stripStep) }
                if let text = content.text, !BarLayout.isStatus(content) {
                    Text(verbatim: text)
                        .font(Font(type.stripText))
                        .foregroundStyle(SkyColor.secondary)
                        .lineLimit(BarLayout.narrationLinesBesideAside)
                        .truncationMode(.tail)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let detail = BarLayout.smallLine(content) {
                    Text(verbatim: detail)
                        .font(Font(type.detail))
                        .foregroundStyle(SkyColor.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 3 * scale)
        }
        .padding(.leading, (BarLayout.leadingPadding + (SkySize.orb - SkySize.stripOrb) / 2) * scale)
        .padding(.trailing, BarLayout.trailingPadding * scale)
        .padding(.vertical, (SkySpace.s + SkySpace.hair) * scale)
        .frame(width: width, alignment: .leading)
        .modifier(Slab(shape: shape, hour: SkyHour(content.mark), asks: false))
    }

    private func asideSlab(_ aside: BarAsideLine, width: CGFloat) -> some View {
        let textWidth = BarLayout.textWidth(inBar: width, size: size)
        let oneLine = BarLayout.lines(of: aside.text, font: type.reply, width: textWidth) == 1
        return HStack(alignment: oneLine ? .center : .top, spacing: BarLayout.orbSpacing * scale) {
            SkyOrb(mark: aside.isQuestion ? .question : .reply, size: SkySize.orb * scale)
            VStack(alignment: .leading, spacing: SkySpace.xs) {
                FormingText(aside.text, animates: animates, frozen: moment.formed)
                    .font(Font(type.reply))
                    .lineSpacing(SkyType.replyLineSpacing * scale)
                    .foregroundStyle(SkyColor.text)
                    .lineLimit(BarModel.maxLines)
                    .truncationMode(.tail)
                    .fixedSize(horizontal: false, vertical: true)
                if BarLayout.showsRest(aside, size: size, within: maxWidth) { rest }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, oneLine ? 0 : BarLayout.loneTextDrop * scale)
        }
        .padding(.leading, BarLayout.leadingPadding * scale)
        .padding(.trailing, BarLayout.trailingPadding * scale)
        .padding(.vertical, BarLayout.verticalPadding * scale)
        .frame(width: width, alignment: .leading)
        .modifier(Slab(shape: shape, hour: .day, asks: aside.isQuestion))
    }

    // MARK: - Rows

    private func oneLine(_ text: String, _ font: NSFont, _ color: Color) -> some View {
        Text(verbatim: text).font(Font(font)).foregroundStyle(color).lineLimit(1).truncationMode(.tail)
    }

    private func added(_ note: String, _ font: NSFont) -> some View {
        HStack(spacing: BarLayout.smallIconSpacing * scale) {
            Image(systemName: "plus.circle.fill").foregroundStyle(SkyColor.accent).frame(width: BarLayout.smallIcon * scale)
            Text(verbatim: note).foregroundStyle(SkyColor.secondary).lineLimit(1).truncationMode(.tail)
        }
        .font(Font(font))
    }

    private func step(_ line: String, _ font: NSFont) -> some View {
        HStack(spacing: BarLayout.smallIconSpacing * scale) {
            if content.actionDone {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(SkyColor.success)
                    .frame(width: BarLayout.smallIcon * scale)
            }
            Text(verbatim: line)
                .foregroundStyle(content.mark == .yourTurn ? SkyColor.turn : SkyColor.text)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .font(Font(content.mark == .yourTurn ? type.stripStep : font))
    }

    /// Only 6 lines fit: how to have the others.
    private var rest: some View {
        Text(verbatim: BarLayout.restText).font(Font(type.detail)).foregroundStyle(SkyColor.accent).lineLimit(1)
    }

    private var textColor: Color {
        switch content.emphasis {
        case .primary, .writing: return SkyColor.text
        case .quiet, .faint: return SkyColor.secondary
        case .warning: return content.mark == .awaiting ? SkyColor.warning : SkyColor.text
        case .error: return SkyColor.text
        }
    }

    /// The warning's text: over 4.5:1 on the slab in both looks.
    static let warningText = SkyColor.warningNS
}

/// The slab under its content; `fills`: it takes the whole window, its content laid out at its own size and pinned to
/// `pin` (one line keeps to the middle, more keep to the top), so the slab grows with the window and uncovers it.
private struct Slab: ViewModifier {
    let shape: RoundedRectangle
    var fills = false
    var pin = Alignment.topLeading
    let hour: SkyHour?
    let asks: Bool

    func body(content: Content) -> some View {
        if fills {
            content
                .fixedSize()
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: pin)
                .clipShape(shape)
                .skySurface(shape, hour: hour, asks: asks)
        } else {
            content.skySurface(shape, hour: hour, asks: asks)
        }
    }
}

/// The bar's sizes (at 100 %: `BarType.scale` has the others), and its width: as wide as its longest line needs, within
/// 300…640 pt and its screen (longer lines wrap; the sentence and the action line are cut with «…»).
public enum BarLayout {
    static let leadingPadding: CGFloat = 14
    static let trailingPadding: CGFloat = 20
    static let verticalPadding: CGFloat = 13
    static let orbSpacing: CGFloat = 13
    static let smallIcon: CGFloat = 15
    static let smallIconSpacing: CGFloat = 5
    /// From the orb's top to a text on its own, so that its first line is level with the orb.
    static let loneTextDrop: CGFloat = 4
    /// The task's running narration while an aside is up: the aside is what the owner is reading.
    static let narrationLinesBesideAside = 2
    /// Under a reply cut at 6 lines.
    static var restText: String {
        tr("Di' «continua a leggere», o apri «\(StatusMenuLabels.lastReply)» dal menu", "Say “keep reading”, or open “\(StatusMenuLabels.lastReply)” in the menu")
    }

    /// The task is only a strip above what OnlySky says beside it: while it runs, not when it has something to say itself.
    static func isStrip(_ content: BarContent) -> Bool {
        guard !content.asides.isEmpty else { return false }
        switch content.emphasis {
        case .writing, .quiet: return true
        case .primary: return content.text == nil
        case .warning, .error, .faint: return false
        }
    }

    /// «Ci penso…», «In background» after an action: they say what goes on, not what to read. Small, with the detail.
    static func isStatus(_ content: BarContent) -> Bool {
        content.emphasis == .quiet && content.text != nil && (content.actionLine != nil || !content.asides.isEmpty)
    }

    /// The small line under the text: the status and the detail, on one line.
    static func smallLine(_ content: BarContent) -> String? {
        let parts = [isStatus(content) ? content.text : nil, content.detail].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: "  ·  ")
    }

    /// Words that come from a voice or from OnlySky form; the bar's own short labels are simply there.
    static func forms(_ content: BarContent) -> Bool {
        content.emphasis == .primary || content.emphasis == .writing
    }

    static func isOneLine(_ content: BarContent, width: CGFloat, size: BarTextSize = .standard) -> Bool {
        guard content.utterance == nil, content.note == nil, content.actionLine == nil, content.detail == nil, let text = content.text else { return false }
        return lines(of: text, font: BarType(size).reply, width: textWidth(inBar: width, size: size)) == 1
    }

    /// A finished reply that is cut.
    static func showsRest(_ content: BarContent, size: BarTextSize = .standard, within room: CGFloat = .infinity) -> Bool {
        guard content.emphasis == .primary, ![.listening, .yourTurn, .dictating].contains(content.mark), let text = content.text else { return false }
        return BarPages.isCut(text, size: size, within: room)
    }

    static func showsRest(_ aside: BarAsideLine, size: BarTextSize = .standard, within room: CGFloat = .infinity) -> Bool {
        !aside.isWriting && BarPages.isCut(aside.text, size: size, within: room)
    }

    static func textWidth(inBar width: CGFloat, size: BarTextSize = .standard) -> CGFloat {
        width - (leadingPadding + SkySize.orb + orbSpacing + trailingPadding) * BarType(size).scale
    }

    /// The lines `text` wraps to.
    static func lines(of text: String, font: NSFont, width: CGFloat) -> Int {
        let height = (text as NSString).boundingRect(
            with: CGSize(width: max(20, width), height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font]
        ).height
        return max(1, Int((height / ceil(font.ascender - font.descender + font.leading)).rounded()))
    }

    /// A pill is as wide as its words (nil), unless its screen has less room than that.
    static func pillWidth(for content: BarContent, size: BarTextSize, within room: CGFloat) -> CGFloat? {
        let type = BarType(size)
        let words = [content.text, content.detail].compactMap { $0 }.joined(separator: " · ")
        let needed = String(words).size(withAttributes: [.font: type.resting]).width + (6 + SkySize.restingOrb + SkySpace.s + 14 + 6) * type.scale
        return needed > min(type.maxWidth, room) ? min(type.maxWidth, room) : nil
    }

    /// `room`: the width its screen has for it.
    public static func width(for content: BarContent, size: BarTextSize = .standard, within room: CGFloat = .infinity) -> CGFloat {
        let type = BarType(size)
        func widest(_ text: String?, _ font: NSFont, extra: CGFloat = 0) -> CGFloat {
            guard let text else { return 0 }
            let width = text.split(whereSeparator: \.isNewline)
                .map { String($0).size(withAttributes: [.font: font]).width }
                .max() ?? 0
            return ceil(width) + extra
        }
        let icon = (smallIcon + smallIconSpacing) * type.scale
        let strip = isStrip(content)
        let needed = max(
            widest(content.utterance, strip ? type.stripSentence : type.sentence),
            widest(content.actionLine, strip ? type.stripStep : type.step, extra: content.actionDone ? icon : 0),
            isStatus(content) ? 0 : widest(content.text, strip ? type.stripText : type.reply),
            widest(smallLine(content), type.detail),
            widest(content.note, type.detail, extra: icon),
            content.asides.map { widest($0.text, type.reply) }.max() ?? 0,
            // Under a long list of short lines.
            showsRest(content, size: size, within: room) || content.asides.contains { showsRest($0, size: size, within: room) } ? widest(restText, type.detail) : 0
        )
        // Padding, the orb and its spacing, and a little slack for rounding.
        let chrome = (leadingPadding + SkySize.orb + orbSpacing + trailingPadding) * type.scale + 4
        return min(type.maxWidth, room, max(BarGeometry.minWidth, needed + chrome))
    }
}
