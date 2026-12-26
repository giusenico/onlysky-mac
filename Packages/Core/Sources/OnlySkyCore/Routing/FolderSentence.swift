// OnlySkyCore — how a sentence names a folder (`FolderPhrases`), read without looking at the disk.
import Foundation
import OnlySkyContract

struct FolderSentence {
    struct Token {
        /// As `TextNormalizer.words`.
        let word: String
        let raw: String
        /// What is written between this word and the next.
        var gap = ""

        var isCapitalized: Bool { raw.first?.isUppercase ?? false }
        var slash: Bool { gap.contains("/") }
        var endsClause: Bool { gap.contains { ",;:!?()\n".contains($0) } || gap.hasPrefix(".") && !gap.hasPrefix("./") && gap.count > 1 }
    }

    enum Mention {
        case place(NamedFolder.Place)
        /// «Documenti/Vacanze»: the names after the place.
        case path(NamedFolder.Place, [ArraySlice<Token>])
        /// «La cartella Vacanze [nei Documenti]»; no words: «questa cartella».
        case named(ArraySlice<Token>, in: NamedFolder.Place?)
        /// «La cartella documenti vecchi»: a folder with that name, or one inside the place it begins with. Never the whole place.
        case longer(ArraySlice<Token>, in: NamedFolder.Place)
        case several
        case forbidden
    }

    let tokens: [Token]
    /// A path that starts from the disk, the home folder or a hidden one, or climbs («..»), whatever else is said.
    let isElsewhere: Bool
    /// The verb the sentence begins with, and how many words come up to it.
    let verbEnd: Int
    let tidies: Bool
    /// Where the order ends: «per favore» and the like follow.
    let orderEnd: Int
    private let hasFiles: Bool

    init(_ text: String) {
        tokens = Self.tokens(text)
        isElsewhere = Self.leadsElsewhere(text)
        let words = tokens.map(\.word)
        let order = BoardPhrases.withoutCourtesy(words)
        // Where the order begins among the words: the courtesy is only at its ends.
        let start = order.isEmpty ? 0 : words.indices.first { words[$0...].starts(with: order) } ?? 0
        let length = BackgroundVerbs.tidying(order[...])
        tidies = length > 0
        verbEnd = start + length
        orderEnd = start + order.count
        hasFiles = !Set(words).isDisjoint(with: Self.files)
    }

    /// The words said for a name, up to where the sentence goes on.
    static func name(_ words: ArraySlice<Token>) -> String {
        let end = words.dropFirst().firstIndex { goingOn.contains($0.word) } ?? words.endIndex
        return words[words.startIndex..<end].map(\.raw).joined(separator: " ")
    }

    var mention: Mention? {
        if let index = tokens.indices.first(where: { place(at: $0) != nil && tokens[$0].slash }), let place = place(at: index) {
            return others(than: place, after: index) ? .several : .path(place, steps(after: index))
        }
        let folders = tokens.indices.filter { Self.folder.contains(tokens[$0].word) && isDefinite($0) }
        guard let index = folders.first else { return implied() }
        // «… e la cartella Lavoro», «… alla cartella B»: a second one. «… nella cartella Foto» is where things go, inside the first.
        if folders.dropFirst().contains(where: { !isInto($0) || Self.towards.contains(before($0)) }) { return .several }
        guard !isBeforeOrder(index) else { return .named([], in: nil) }
        // Whatever follows it: «i documenti rispettando la cartella banca».
        guard let earlier = tokens.indices.first(where: { $0 < phraseStart(index) && place(at: $0) != nil && (isPlace($0) || isObject($0)) }), let place = place(at: earlier) else {
            let mention = named(at: index, earlier: nil)
            // «La cartella documenti nella cartella banca»: not all of the documents.
            if case .place = mention, folders.dropFirst().contains(where: { !isDestination($0) }) { return .several }
            return mention
        }
        if isDestination(index), isPlace(earlier) { return .place(place) }
        return isMeant(index, after: earlier) ? named(at: index, earlier: place) : .named([], in: nil)
    }

    /// «I documenti, solo la cartella banca», «i documenti della cartella banca», «nei documenti riordina la cartella banca»: after a place, the folder
    /// to work in. Said in any other way it may as well be the one to leave alone («occhio alla cartella banca»), and it is asked.
    private func isMeant(_ index: Int, after earlier: Int) -> Bool {
        let start = phraseStart(index)
        if Self.only.contains(before(start)) { return true }
        if start == earlier + 2, ["della", "of"].contains(before(start)), !tokens[earlier].endsClause { return true }
        return verbEnd == 0 && (max(earlier + 1, start - 3)..<max(earlier + 1, start)).contains { BackgroundVerbs.tidying(tokens[$0..<start].map(\.word)[...]) == start - $0 }
    }

    /// «Proteggi la cartella banca e riordina i documenti»: said before the order, and not as where to work («nella cartella Vacanze rinomina …»).
    private func isBeforeOrder(_ index: Int) -> Bool {
        guard verbEnd == 0, !Self.opening.contains(tokens[0].word), let order = tokens.indices.first(where: { $0 > index && BackgroundVerbs.tidying(tokens[$0...].map(\.word)[...]) > 0 }) else { return false }
        guard ["in", "nella", "dentro", "inside", "within", "from", "dalla"].contains(before(phraseStart(index))) else { return true }
        return tokens[index..<order].contains(where: \.endsClause) && tokens[order...].prefix(4).indices.contains { place(at: $0) != nil }
    }

    /// Where «la mia cartella …», "the Banca folder" begins.
    private func phraseStart(_ index: Int) -> Int {
        var start = index
        if Self.englishFolder.contains(tokens[index].word) { start = (tokens[..<index].lastIndex { Self.determiners.contains($0.word) || $0.endsClause } ?? index - 1) + 1 }
        while start > 0, ["la", "the"].contains(before(start)) || Self.mine.contains(before(start)) { start -= 1 }
        return start
    }

    var namesOne: Bool { series != nil || mention != nil }

    /// «Riordina i documenti, la cartella banca …», "sort my documents but the Banca folder": after a place, a folder said for itself, with no order and
    /// no «nella». It may well be the one to leave alone, in words that `FolderExclusion` does not know.
    var isApart: Bool {
        guard let index = tokens.indices.first(where: { Self.folder.contains(tokens[$0].word) && isDefinite($0) }),
              let start = tokens[..<index].lastIndex(where: { ["la", "quella", "the", "that", "my"].contains($0.word) }), start > 0,
              (0..<start).contains(where: { place(at: $0) != nil }) else { return false }
        return tokens[start - 1].endsClause || Self.opposing.contains(tokens[start - 1].word) || place(at: start - 1) != nil
    }

    // MARK: - «La cartella …»

    private func named(at index: Int, earlier: NamedFolder.Place?) -> Mention {
        if tokens[index].gap.hasSuffix(" .") { return .forbidden }
        // "My holiday photos folder".
        let start = (tokens[..<index].lastIndex { Self.determiners.contains($0.word) || $0.endsClause } ?? index - 1) + 1
        var name = Self.englishFolder.contains(tokens[index].word) && start < index ? tokens[start..<index] : []
        let isBefore = !name.isEmpty
        // "Sort my downloads and put the invoices in the invoices folder": where things go, inside the first.
        if let earlier, isBefore, tokens[..<start].suffix(2).first.map({ ["in", "into", "to"].contains($0.word) }) == true, tokens[..<start].contains(where: { ["put", "putting", "move", "moving"].contains($0.word) }) {
            return .place(earlier)
        }
        if !isBefore { name = tokens[index].endsClause ? [] : after(index) }
        let container = container(after: isBefore ? index : name.startIndex, isBefore: isBefore)
        if let container, !isBefore { name = name[..<container.start] }

        guard let first = name.first, !Self.goingOn.contains(first.word) else { return .named([], in: earlier) }
        let place = container?.place ?? earlier
        if place == nil {
            let said = name.map(\.word)
            if name.count == 1 || !isBefore, let place = Self.places[first.word] {
                if others(than: place, after: name.startIndex) { return .several }
                // «La cartella documenti vecchi»: it may be the name of one.
                let isLonger = name.dropFirst().first.map { $0.word != first.word && name.startIndex + 1 < orderEnd && !Self.goingOn.union(Self.passing).union(Self.articles).contains($0.word) && !BackgroundVerbs.starts(with: $0.word) } ?? false
                return isLonger ? .longer(name, in: place) : .place(place)
            }
            if Self.elsewhere.contains(where: { said.starts(with: $0) }) { return .forbidden }
        }
        return .named(name, in: place)
    }

    /// The words after «cartella» that may be its name, without «chiamata», «dei».
    private func after(_ index: Int) -> ArraySlice<Token> {
        var rest = tokens[(index + 1)...]
        while let first = rest.first, Self.connectors.contains(first.word) { rest = rest.dropFirst() }
        let end = rest.firstIndex { $0.endsClause }.map { $0 + 1 } ?? rest.endIndex
        return rest[rest.startIndex..<end]
    }

    /// «… nei Documenti» right after the name, before the sentence goes on: the place, and where these words begin.
    private func container(after index: Int, isBefore: Bool) -> (place: NamedFolder.Place, start: Int)? {
        for next in tokens.indices where next > index {
            if Self.breaking.contains(tokens[next].word) || tokens[next - 1].endsClause { return nil }
            guard let place = place(at: next) else { continue }
            var start = next - 1
            while start > index, Self.possessives.contains(tokens[start].word) || Self.folder.contains(tokens[start].word) || ["la", "the"].contains(tokens[start].word) { start -= 1 }
            return start > index && Self.containing.contains(tokens[start].word) ? (place, start) : nil
        }
        return nil
    }

    private func steps(after index: Int) -> [ArraySlice<Token>] {
        var steps: [ArraySlice<Token>] = []
        var start = index + 1
        while start < tokens.count {
            let end = tokens[start...].firstIndex { $0.slash || $0.endsClause } ?? tokens.count - 1
            steps.append(tokens[start...end])
            guard tokens[end].slash else { break }
            start = end + 1
        }
        return steps
    }

    /// «La», «questa»; not «una», «una nuova», nor what the task is to make.
    private func isDefinite(_ index: Int) -> Bool {
        let near = tokens[max(0, index - 4)..<index].map(\.word)
        guard Set(near).isDisjoint(with: Self.indefinite) else { return false }
        return Set(near.suffix(3)).isDisjoint(with: Self.making)
    }

    private func isInto(_ index: Int) -> Bool {
        Self.into.contains(before(index)) || index > 1 && ["the", "a"].contains(before(index)) && ["into", "in", "to"].contains(before(index - 1))
    }

    /// After a verb that puts something there: «metti le fatture nella cartella Conti». Not «i documenti nella cartella banca», «alla cartella banca ci penso io».
    private func isDestination(_ index: Int) -> Bool {
        guard isInto(index) || ["in", "into", "to"].contains(before(phraseStart(index))) else { return false }
        if moves { return true }
        guard let verb = tokens[(tidies ? verbEnd : 0)..<index].lastIndex(where: { Self.putting.contains($0.word) }) else { return false }
        return !Self.towards.contains(before(index)) || !tokens[verb..<index].contains(where: \.endsClause)
    }

    func before(_ index: Int) -> String { index > 0 ? tokens[index - 1].word : "" }

    // MARK: - A place without «cartella»

    func place(at index: Int) -> NamedFolder.Place? { Self.places[tokens[index].word] }

    /// Where the sentence says one of the six as a place, or orders it tidied.
    private var placeIndices: [Int] { tokens.indices.filter { place(at: $0) != nil && isPlace($0) } }

    private func implied() -> Mention? {
        let all = placeIndices
        guard let first = all.first, let place = place(at: first) else { return nil }
        return others(than: place, after: first) ? .several : .place(place)
    }

    /// «Sposta»: from one place to another.
    var moves: Bool { verbEnd > 0 && Self.moving.contains(tokens[verbEnd - 1].word) }

    /// Another of the six, surely meant as a place: «riordina i download mettendo le foto in immagini» may mean a folder to make.
    private func others(than place: NamedFolder.Place, after index: Int) -> Bool {
        placeIndices.contains { $0 > index && self.place(at: $0) != place && (moves || tokens[$0].isCapitalized || isEveryday($0) || before($0) != "in") }
    }

    /// Download and the desktop are rarely anything else.
    private func isEveryday(_ index: Int) -> Bool { [.downloads, .desktop].contains(place(at: index)) }

    private func isPlace(_ index: Int) -> Bool {
        var lead = index - 1
        while lead >= 0, Self.possessives.contains(tokens[lead].word) || lead > 0 && ["the", "tutti"].contains(tokens[lead].word) && Self.locating.contains(tokens[lead - 1].word) { lead -= 1 }
        guard goesOnWell(after: index) else { return false }
        // The order's own object: «riordina i documenti», "tidy up my downloads".
        if isObject(index) { return true }
        let isMine = lead < index - 1 && Self.mine.contains(tokens[index - 1].word)
        guard lead >= 0 else { return false }
        let leading = tokens[lead].word
        if isEveryday(index) { return isMine || Self.locating.contains(leading) || Self.on.contains(leading) || Self.of.contains(leading) }
        return Self.locating.contains(leading) && (tokens[index].isCapitalized || tidies || hasFiles)
    }

    private func isObject(_ index: Int) -> Bool { tidies && index >= verbEnd && tokens[verbEnd..<index].allSatisfy { Self.beforeObject.contains($0.word) } }

    /// «I documenti ufficiali», «i documenti per il visto» are not the folder; «… per data» is.
    private func goesOnWell(after index: Int) -> Bool {
        guard index + 1 < tokens.count, !tokens[index].endsClause else { return true }
        let next = tokens[index + 1].word
        if next == "per" { return index + 2 >= tokens.count || !Self.articles.contains(tokens[index + 2].word) }
        if isEveryday(index), Self.of.contains(next) { return tidies }
        return Self.goingOn.contains(next) || Self.articles.contains(next) || BackgroundVerbs.starts(with: next)
    }

    // MARK: - Elsewhere

    /// «/Users», «~/Library», «Documenti/../..», «Documenti/.git», «iCloud Drive».
    private static func leadsElsewhere(_ text: String) -> Bool {
        for piece in text.split(whereSeparator: \.isWhitespace) {
            let path = piece.trimmingCharacters(in: CharacterSet(charactersIn: "«»\"'“”‘’(),;:"))
            if path.contains("/..") || path.contains("/.") || path.hasPrefix("../") { return true }
            if path.hasPrefix("/"), path.count > 1 { return true }
            if path.hasPrefix("~") {
                let first = path.dropFirst().split(separator: "/").first.map { TextNormalizer.normalize(String($0)) } ?? ""
                if places[first] == nil { return true }
            }
        }
        let words = TextNormalizer.words(text)
        let drive = words.indices.contains { words[$0] == "icloud" && $0 + 1 < words.count && words[$0 + 1] == "drive" }
        return drive && (!Set(words).isDisjoint(with: files.union(folder)) || BackgroundVerbs.tidying(BoardPhrases.withoutCourtesy(words)[...]) > 0)
    }

    private static func tokens(_ text: String) -> [Token] {
        var tokens: [Token] = []
        var raw = ""
        func close() {
            tokens += TextNormalizer.words(raw).map { Token(word: $0, raw: raw) }
            raw = ""
        }
        for character in text {
            if character.isLetter || character.isNumber {
                raw.append(character)
            } else {
                if !raw.isEmpty { close() }
                if !tokens.isEmpty { tokens[tokens.count - 1].gap.append(character) }
            }
        }
        if !raw.isEmpty { close() }
        return tokens
    }
}
