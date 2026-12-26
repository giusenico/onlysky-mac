// OnlySkyAppCore — the pages of «cosa posso dire?»: what `HelpTable` gives for the app in front, a page being what is read in ten seconds; and
// where they go on the screen.
import CoreGraphics
import Foundation
import OnlySkyCore

public struct HelpPage: Equatable, Sendable {
    public struct Group: Equatable, Sendable {
        public let heading: HelpWords
        public let sentences: [HelpWords]
    }

    public let groups: [Group]
    /// From 1.
    public let number: Int
    public let count: Int

    public static let empty = HelpPage(groups: [], number: 1, count: 1)

    /// For VoiceOver.
    @MainActor
    public var spoken: String {
        groups.map { group in "\(group.heading.text): " + group.sentences.map(\.text).joined(separator: ", ") }.joined(separator: ". ")
    }
}

public enum HelpPages {
    public static let readingTime: TimeInterval = 10

    /// A heading stays with its sentences: it goes on a new page when there is no room for all of it. In large text each has its own, or the page
    /// would be as high as the screen.
    public static func pages(for scene: HelpScene, size: BarTextSize = .standard) -> [HelpPage] {
        var pages: [[HelpSection]] = []
        for section in HelpTable.sections(for: scene) {
            if size.scale <= BarTextSize.large.scale, let last = pages.last, time(last + [section]) <= readingTime {
                pages[pages.count - 1].append(section)
            } else {
                pages.append([section])
            }
        }
        return pages.enumerated().map { index, sections in
            HelpPage(groups: sections.map { .init(heading: $0.heading, sentences: $0.sentences) }, number: index + 1, count: pages.count)
        }
    }

    /// In the language that takes longer: the pages are the same in both.
    static func time(_ sections: [HelpSection]) -> TimeInterval {
        let words = sections.flatMap { [$0.heading] + $0.sentences }
        return Double(words.reduce(0) { $0 + max($1.italian.count, $1.english.count) }) * BarModel.readingTimePerCharacter
    }
}

public enum HelpGeometry {
    /// The part of the screen (AppKit coordinates) that is left when the bar has had its own, with room to grow; nil: the bar is out, and will
    /// come at the bottom.
    public static func room(in visibleFrame: CGRect, bar: CGRect?, size: BarTextSize) -> CGRect {
        let grown = BarGeometry.roomToGrow.height * max(1, size.scale), gap = BarGeometry.keepOutMargin
        var (low, high) = (visibleFrame.minY + gap, visibleFrame.maxY - BarGeometry.topMargin)
        if let bar, bar.midY > visibleFrame.midY {
            high = min(bar.minY, visibleFrame.maxY - BarGeometry.topMargin - grown) - gap
        } else {
            low = max(bar?.maxY ?? 0, visibleFrame.minY + BarGeometry.bottomMargin + grown) + gap
        }
        let width = max(BarGeometry.minWidth, visibleFrame.width - 2 * BarGeometry.sideMargin)
        return CGRect(x: visibleFrame.midX - width / 2, y: low, width: width, height: max(0, high - low))
    }

    /// Every page starts from the same line, where the `tallest` is in the middle.
    public static func frame(_ size: CGSize, tallest: CGFloat, in room: CGRect) -> CGRect {
        let top = min(room.maxY, room.midY + tallest / 2)
        return CGRect(x: room.midX - size.width / 2, y: top - size.height, width: size.width, height: size.height)
    }
}
