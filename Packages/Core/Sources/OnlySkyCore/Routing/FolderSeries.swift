// OnlySkyCore — several folders in one order: «riordina i download e i documenti», «rinomina le foto nei download e sulla scrivania», "sort the
// holidays and tax folders". Only the same work in each, one after the other in the sentence; anything else said there is a doubt, and is told.
import OnlySkyContract

extension FolderSentence {
    struct Listed {
        let mention: Mention
        /// The sentence with this folder alone.
        let task: String
    }

    /// Nil: the sentence is about one folder at most.
    var series: [Listed]? {
        guard tidies, !moves, let end = seriesEnd else { return nil }
        let pieces = pieces(upTo: end)
        // «I documenti, solo la cartella banca»: one, said better. «I documenti, non più di dieci cartelle»: one.
        guard pieces.count > 1, !pieces.dropFirst().contains(where: { Self.only.union(["non", "not", "no"]).contains(tokens[$0.lowerBound].word) }) else { return nil }
        if let place = placeSaid(at: pieces[0]) { return places(pieces, from: place, end: end) }
        // «Le cartelle Vacanze e Lavoro», "the holidays and tax folders": bare names.
        let head = tokens[pieces[0]].first { !Self.beforeObject.contains($0.word) }
        let isItalian = head?.word == "cartelle"
        let isPlural = isItalian || tokens[pieces[pieces.count - 1]].last?.word == "folders"
        let entries = pieces.map { entry($0, plural: isPlural) }
        guard entries[0] != nil, entries[1] != nil else { return nil }
        // «… e la scrivania, metti via le foto»: more than a list.
        guard entries.allSatisfy({ $0 != nil }) else { return [Listed(mention: .several, task: "")] }
        let shared = isPlural ? entries.last.flatMap { $0?.mention.container } : nil
        return zip(pieces, entries).compactMap { piece, entry in
            guard let entry else { return nil }
            let words = !isPlural ? text(piece) : isItalian ? "la cartella " + text(entry.name) : "the " + text(entry.name) + " folder"
            return Listed(mention: entry.mention.inside(shared), task: sentence(upTo: verbEnd, words, from: end))
        }
    }

    /// «Rinomina le foto nei download e sulla scrivania»: what is asked, then where. `from`: the word that says where in the first piece.
    private func places(_ pieces: [Range<Int>], from start: Int, end: Int) -> [Listed]? {
        let all = [start..<pieces[0].upperBound] + pieces.dropFirst()
        let found = all.map { piece -> NamedFolder.Place? in
            guard let last = piece.last, tokens[piece].dropLast().allSatisfy({ Self.locating.contains($0.word) || Self.on.contains($0.word) || Self.beforeObject.contains($0.word) }) else { return nil }
            return place(at: last)
        }
        guard found[1] != nil else { return nil }
        guard found.allSatisfy({ $0 != nil }) else { return [Listed(mention: .several, task: "")] }
        return zip(all, found).compactMap { piece, place in place.map { Listed(mention: .place($0), task: sentence(upTo: start, text(piece), from: end)) } }
    }

    /// Where «nei download» begins at the end of `piece`, after what is there: not «in immagini», "into pictures", which may say where things go.
    private func placeSaid(at piece: Range<Int>) -> Int? {
        guard let last = piece.last, place(at: last) != nil, !tokens[piece].contains(where: { Self.folder.contains($0.word) || $0.word == "cartelle" }) else { return nil }
        var start = last - 1
        while start > piece.lowerBound, Self.mine.contains(tokens[start].word) || tokens[start].word == "the" { start -= 1 }
        guard start > piece.lowerBound else { return nil }
        let word = tokens[start].word
        guard Self.locating.contains(word) || Self.on.contains(word), word != "into", word != "to" else { return nil }
        return word != "in" || start < last - 1 || tokens[last].isCapitalized ? start : nil
    }

    // MARK: - One piece

    private struct Entry {
        let mention: Mention
        /// Its words alone, without article and «cartella».
        let name: Range<Int>
    }

    private func entry(_ piece: Range<Int>, plural: Bool) -> Entry? {
        var start = piece.lowerBound
        var end = piece.upperBound
        while start < end, Self.beforeObject.contains(tokens[start].word) || tokens[start].word == "anche" { start += 1 }
        guard start < end else { return nil }
        var isNamed = plural
        if Self.folder.contains(tokens[start].word) || tokens[start].word == "cartelle" {
            isNamed = true
            start += 1
            while start < end, Self.connectors.contains(tokens[start].word) { start += 1 }
        } else if Self.englishFolder.contains(tokens[end - 1].word) || tokens[end - 1].word == "folders" {
            isNamed = true
            end -= 1
        }
        guard start < end else { return nil }
        if end - start == 1, let place = place(at: start) { return Entry(mention: .place(place), name: start..<end) }
        guard isNamed else { return nil }
        var container: NamedFolder.Place?
        if let place = place(at: end - 1) {
            var lead = end - 2
            while lead > start, Self.possessives.contains(tokens[lead].word) || ["la", "the"].contains(tokens[lead].word) || Self.folder.contains(tokens[lead].word) { lead -= 1 }
            if lead > start, Self.containing.contains(tokens[lead].word) { (container, end) = (place, lead) }
        }
        let words = tokens[start..<end]
        guard words.allSatisfy({ !Self.locating.contains($0.word) && !BackgroundVerbs.starts(with: $0.word) }) else { return nil }
        let isElsewhere = container == nil && Self.elsewhere.contains { words.map(\.word).starts(with: $0) }
        return Entry(mention: isElsewhere ? .forbidden : .named(words, in: container), name: start..<end)
    }

    // MARK: - The list

    /// Where the sentence goes on after the list: «per data», "by date". Nil: what follows makes the names ordinary words («per il visto»).
    var seriesEnd: Int? {
        var end = tokens.indices.first { index in
            index > verbEnd && index < orderEnd && (Self.closing.contains(tokens[index].word) || tokens[index - 1].endsClause && !tokens[index - 1].gap.contains(","))
        } ?? orderEnd
        if end + 1 < orderEnd, tokens[end].word == "per", Self.articles.contains(tokens[end + 1].word) { return nil }
        // "Put … in order".
        if end - 2 > verbEnd, tokens[end - 2].word == "in", tokens[end - 1].word == "order" { end -= 2 }
        return end > verbEnd ? end : nil
    }

    private func pieces(upTo end: Int) -> [Range<Int>] {
        var pieces: [Range<Int>] = []
        var start = verbEnd
        for index in verbEnd..<end {
            if ["e", "ed", "and"].contains(tokens[index].word) {
                pieces.append(start..<index)
                start = index + 1
            } else if tokens[index].gap.contains(",") {
                pieces.append(start..<index + 1)
                start = index + 1
            }
        }
        return (pieces + [start..<end]).filter { !$0.isEmpty }
    }

    private func sentence(upTo start: Int, _ words: String, from end: Int) -> String {
        [text(0..<start), words, text(end..<orderEnd)].filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// As it was said, from the first word to the last.
    private func text(_ range: Range<Int>) -> String {
        guard let last = range.last else { return "" }
        return tokens[range].dropLast().map { $0.raw + $0.gap }.joined() + tokens[last].raw
    }

    private static let closing = breaking.subtracting(["e", "ed", "and"]).union(["ora", "adesso", "now", "poi", "then", "mentre", "where", "dove"])
}

extension FolderSentence.Mention {
    fileprivate var container: NamedFolder.Place? {
        if case .named(_, let place) = self { place } else { nil }
    }

    /// «Le cartelle Vacanze e Lavoro nei Documenti»: both of them.
    fileprivate func inside(_ shared: NamedFolder.Place?) -> Self {
        if case .named(let words, nil) = self { .named(words, in: shared) } else { self }
    }
}
