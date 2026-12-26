// OnlySkyCore — when an alert goes off, look after look. It must be news: what was so when the alert was set says nothing until it has changed.
//
// - What goes away (a text, an app, an unfinished download) must be gone on two looks in a row: a page that redraws itself loses everything
//   for a moment.
// - A look that could not be taken (`AlertSight.none`: the screen is locked, a password is being typed) counts for nothing, and neither does
//   a window that shows another page than the one the text was on.
import Foundation

/// What one look has seen.
public enum AlertSight: Equatable, Sendable {
    /// Nothing could be looked at.
    case none
    /// How many times each window of the app has the text.
    case text([Window])
    case running(Bool)
    /// The names in the Downloads folder.
    case files([String])
    case heard(AwaitedSound)
    /// What the model answered about the screen.
    case answer(Bool)

    public struct Window: Equatable, Sendable {
        public let window: Int
        /// The site it shows, for a browser.
        public let page: String?
        public let matches: Int
        /// False when there was no time to read all of it: there may be more.
        public let isComplete: Bool

        public init(window: Int, page: String?, matches: Int, isComplete: Bool = true) {
            self.window = window
            self.page = page
            self.matches = matches
            self.isComplete = isComplete
        }
    }
}

public struct AlertWatch: Sendable {
    public let check: AlertCheck
    public let setAt: Date
    /// The least there has been of it, for what must appear; nil before the first look.
    private var least: Int?
    /// It has been there, for what must go.
    private var wasThere = false
    /// Looks in a row that say the same news, not yet believed.
    private var again = 0
    /// The page of each window the text was on.
    private var pages: [Int: String] = [:]
    /// The finished files there were, and the unfinished ones seen last.
    private var finished: Set<String>?
    private var unfinished: Set<String> = []

    private static let looksToBelieve = 2

    public init(_ check: AlertCheck, setAt: Date) {
        self.check = check
        self.setAt = setAt
    }

    /// Whether what the check waits for was already so at the first look: it goes off when it happens again.
    public var isAlreadySo: Bool {
        switch check {
        case .textAppears, .appOpens, .screen: (least ?? 0) > 0
        case .textDisappears, .appQuits: least == 0 && !wasThere
        case .downloadFinishes, .time, .sound: false
        }
    }

    /// Something it waits for was being downloaded at the last look.
    public var isDownloading: Bool { !unfinished.isEmpty }

    /// True the moment the alert goes off. Looked at further, it goes off again when it happens again.
    public mutating func look(_ sight: AlertSight, at now: Date) -> Bool {
        switch (check, sight) {
        case (.time(let date), _): return now >= date
        case (.sound(let sound), .heard(let heard)): return sound == heard
        case (.textAppears, .text(let windows)): return hasMore(count(windows))
        case (.textDisappears, .text(let windows)): return isGone(count(windows))
        case (.appOpens, .running(let runs)): return hasMore(runs ? 1 : 0)
        case (.appQuits, .running(let runs)): return isGone(runs ? 1 : 0)
        case (.downloadFinishes(let name), .files(let names)): return hasDownloaded(name, names)
        case (.screen, .answer(let isSo)):
            defer { least = isSo ? 1 : 0 }
            return isSo && least == 0
        default:
            again = 0
            return false
        }
    }

    // MARK: - More of it, or none

    /// Nil: a window shows another page than the one the text was on, or could not be read to the end and has less of it than before.
    private mutating func count(_ windows: [AlertSight.Window]) -> Int? {
        for window in windows {
            guard let page = window.page else { continue }
            if let held = pages[window.window], held != page { return nil }
            if window.matches > 0 { pages[window.window] = page }
        }
        let count = windows.reduce(0) { $0 + $1.matches }
        if let least, count <= least, !windows.allSatisfy(\.isComplete) { return nil }
        return count
    }

    private mutating func hasMore(_ count: Int?) -> Bool {
        guard let count, let least else {
            again = 0
            least = least ?? count
            return false
        }
        if count > least {
            (self.least, again) = (count, 0)
            return true
        }
        again = count < least ? again + 1 : 0
        if again == Self.looksToBelieve { (self.least, again) = (count, 0) }
        return false
    }

    private mutating func isGone(_ count: Int?) -> Bool {
        guard let count else { again = 0; return false }
        least = min(least ?? count, count)
        if count > 0 { (wasThere, again) = (true, 0) } else if wasThere { again += 1 }
        guard again == Self.looksToBelieve else { return false }
        (wasThere, again) = (false, 0)
        return true
    }

    // MARK: - Downloads

    private mutating func hasDownloaded(_ name: String?, _ names: [String]) -> Bool {
        let wanted = names.filter { file in !file.hasPrefix(".") && name.map { Self.folded(file).contains(Self.folded($0)) } != false }
        let parts = Set(wanted.filter { Self.withoutSuffix($0) != nil })
        // Firefox holds the place of the finished file with an empty one.
        let whole = Set(wanted.filter { file in !parts.contains(file) && !parts.contains { Self.holdsPlace(file, of: $0) } })
        guard let known = finished else {
            (finished, unfinished) = (whole, parts)
            return false
        }
        // While something is being downloaded, a file saved there by something else is not it.
        let hasEnded = unfinished.isEmpty || !unfinished.isSubset(of: parts)
        again = hasEnded && !whole.isSubset(of: known) ? again + 1 : 0
        if again == 0 { unfinished.formUnion(parts) }
        // Given up: gone, with nothing in its place.
        if again == 0, hasEnded { unfinished = parts }
        guard again == Self.looksToBelieve else { return false }
        (finished, unfinished, again) = (whole, parts, 0)
        return true
    }

    private static func withoutSuffix(_ file: String) -> String? {
        partial.first { file.lowercased().hasSuffix($0) }.map { String(file.dropLast($0.count)) }
    }

    /// «film.mp4» for «film.mp4.part» and for «film.Xy12.mp4.part».
    private static func holdsPlace(_ file: String, of part: String) -> Bool {
        guard let base = withoutSuffix(part) else { return false }
        let pieces = file.split(separator: ".", omittingEmptySubsequences: false)
        guard base != file, pieces.count > 1, let kind = pieces.last else { return base == file }
        return base.hasPrefix(pieces.dropLast().joined(separator: ".") + ".") && base.hasSuffix("." + kind)
    }

    private static let partial = [".crdownload", ".download", ".part", ".partial", ".opdownload", ".aria2", ".filepart"]

    // MARK: - Text

    /// How many lines of `screen` have `text` in them, whatever the capitals, the accents and the spaces.
    public static func lines(with text: String, in screen: String) -> Int {
        let wanted = folded(text)
        guard !wanted.isEmpty else { return 0 }
        return screen.split(whereSeparator: \.isNewline).count { folded(String($0)).contains(wanted) }
    }

    private static func folded(_ text: String) -> String {
        text.precomposedStringWithCompatibilityMapping.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
