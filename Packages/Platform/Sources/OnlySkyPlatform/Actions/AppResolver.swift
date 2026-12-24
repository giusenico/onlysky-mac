import Foundation

/// An installed or running application `open "…"` can resolve to.
struct AppCandidate: Equatable, Sendable {
    /// File name without `.app`, localized display name, running name — any of them may match.
    let names: [String]
    let url: URL?
    let bundleID: String?
    let isRunning: Bool

    private static let installFolders = [
        "/Applications/", "/System/Applications/", "/System/Library/CoreServices/",
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications").path + "/",
    ]

    /// Where apps are installed: not one that runs from the Downloads folder or a disk image under a known name.
    var isInstalled: Bool {
        guard let path = url?.standardizedFileURL.path else { return false }
        return Self.installFolders.contains { path.hasPrefix($0) }
    }
}

/// Resolves a spoken app name against candidates by normalized comparison.
///
/// Tiers, best first: exact name (also ignoring spaces: "text edit" → TextEdit); trailing words
/// ("chrome" → Google Chrome); name prefix ("calc" → Calculator); word prefix inside the name.
/// Partial tiers need at least 3 characters. Ties: installed app (`AppCandidate.isInstalled`), then running app, then
/// shorter name, then alphabetical.
/// Only when none of these matches, a name that speech recognition got slightly wrong (`MisheardName`), and
/// only if a single app can be meant.
enum AppResolver {
    static let minimumPartialLength = 3

    static func normalize(_ name: String) -> String {
        var text = name
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasSuffix(".app") { text.removeLast(4) }
        let scalars = text.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : " " }
        return String(scalars).split(separator: " ").joined(separator: " ")
    }

    static func resolve(_ query: String, among candidates: [AppCandidate]) -> AppCandidate? {
        let normalizedQuery = normalize(query)
        guard !normalizedQuery.isEmpty else { return nil }
        let compactQuery = normalizedQuery.replacingOccurrences(of: " ", with: "")
        let queryWords = normalizedQuery.split(separator: " ")
        let allowsPartial = normalizedQuery.count >= minimumPartialLength

        struct Score: Comparable {
            let tier: Int
            let notInstalled: Bool
            let notRunning: Bool
            let length: Int
            let name: String
            let index: Int

            static func < (a: Score, b: Score) -> Bool {
                (a.tier, a.notInstalled ? 1 : 0, a.notRunning ? 1 : 0, a.length, a.name, a.index)
                    < (b.tier, b.notInstalled ? 1 : 0, b.notRunning ? 1 : 0, b.length, b.name, b.index)
            }
        }

        var best: Score?
        for (index, candidate) in candidates.enumerated() {
            for raw in candidate.names {
                let name = normalize(raw)
                guard !name.isEmpty else { continue }
                let tier: Int
                if name == normalizedQuery || name.replacingOccurrences(of: " ", with: "") == compactQuery {
                    tier = 0
                } else if allowsPartial {
                    let nameWords = name.split(separator: " ")
                    if nameWords.count > queryWords.count, Array(nameWords.suffix(queryWords.count)) == queryWords {
                        tier = 1
                    } else if name.hasPrefix(normalizedQuery) {
                        tier = 2
                    } else if (" " + name).contains(" " + normalizedQuery) {
                        tier = 3
                    } else {
                        continue
                    }
                } else {
                    continue
                }
                let score = Score(
                    tier: tier, notInstalled: !candidate.isInstalled, notRunning: !candidate.isRunning, length: name.count, name: name, index: index
                )
                if best.map({ score < $0 }) ?? true { best = score }
            }
        }
        if let best { return candidates[best.index] }
        let alike = candidates.filter { $0.names.contains { SoundAlike.isHeard(compactQuery, as: $0) } }
        return preferred(alike) ?? misheard(compactQuery, among: candidates)
    }

    /// Of apps that match equally well: the installed ones before the others, among them the running one, else the first.
    private static func preferred(_ candidates: [AppCandidate]) -> AppCandidate? {
        let installed = candidates.filter(\.isInstalled)
        let eligible = installed.isEmpty ? candidates : installed
        return eligible.first(where: \.isRunning) ?? eligible.first
    }

    /// The one app whose name is closest to `compactQuery`; nil when two different apps are equally close.
    private static func misheard(_ compactQuery: String, among candidates: [AppCandidate]) -> AppCandidate? {
        let heard = MisheardName(compactQuery)
        var closest = Int.max
        var found: [AppCandidate] = []
        for candidate in candidates {
            let distances = candidate.names.compactMap { heard.distance(to: normalize($0).replacingOccurrences(of: " ", with: "")) }
            guard let distance = distances.min(), distance <= closest else { continue }
            if distance < closest { found = [] }
            closest = distance
            found.append(candidate)
        }
        // Copies of one app (same bundle ID) are not a doubt.
        guard let first = found.first, found.allSatisfy({ $0 == first || ($0.bundleID != nil && $0.bundleID == first.bundleID) }) else {
            return nil
        }
        return preferred(found)
    }
}

/// Names that speech recognition writes as another word, too different for `MisheardName`: said in Italian, «Claude» comes out as
/// «iCloud» or «cloud». They count only when no app has the name as written.
public enum SoundAlike {
    private static let written: [String: Set<String>] = ["claude": ["icloud", "cloud", "clod", "clode", "claud"]]

    /// `heard` may be how `name`, an app's real name, was written down.
    public static func isHeard(_ heard: String, as name: String) -> Bool {
        written[AppResolver.normalize(name)]?.contains(AppResolver.normalize(heard).replacingOccurrences(of: " ", with: "")) == true
    }
}

/// How far a name as heard is from an app's real one, when it may be that name misheard: both of at least 5
/// letters, the first the same, one letter wrong, missing or added; two in names of 9 letters or more, or of 7
/// when only vowels are wrong (what is mostly misheard of English names said in Italian: "fairfox" → Firefox).
/// "x" is also heard as "cs": "firefocs" → Firefox. Names are normalized and without spaces.
struct MisheardName {
    static let minimumLength = 5
    static let vowelSlipLength = 7
    static let twoSlipsLength = 9

    private let heard: String
    private let sound: [Character]

    init(_ heard: String) {
        self.heard = heard
        sound = Self.sound(heard)
    }

    /// Letters changed, missing or added; nil when they are too many for this to be `name`.
    func distance(to name: String) -> Int? {
        guard heard.count >= Self.minimumLength, name.count >= Self.minimumLength, heard.first == name.first else { return nil }
        let other = Self.sound(name)
        guard abs(sound.count - other.count) <= 2 else { return nil }
        let distance = Self.edits(sound, other)
        let forgivesTwo = name.count >= Self.twoSlipsLength
            || (name.count >= Self.vowelSlipLength && Self.consonants(sound) == Self.consonants(other))
        return distance <= (forgivesTwo ? 2 : 1) ? distance : nil
    }

    private static func sound(_ name: String) -> [Character] {
        Array(["cks", "cs", "ks"].reduce(name) { $0.replacingOccurrences(of: $1, with: "x") })
    }

    private static func consonants(_ sound: [Character]) -> [Character] {
        sound.filter { !"aeiouy".contains($0) }
    }

    /// Levenshtein distance.
    private static func edits(_ a: [Character], _ b: [Character]) -> Int {
        var previous = Array(0...b.count)
        for (i, x) in a.enumerated() {
            var row = [i + 1]
            for (j, y) in b.enumerated() {
                row.append(min(previous[j] + (x == y ? 0 : 1), previous[j + 1] + 1, row[j] + 1))
            }
            previous = row
        }
        return previous[b.count]
    }
}
