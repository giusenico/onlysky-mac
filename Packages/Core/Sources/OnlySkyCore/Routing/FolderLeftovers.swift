// OnlySkyCore — what a sentence says after the folder to work in: «riordina i documenti, occhio a banca», «… ma i pdf mi servono dove sono». Where it
// names something that is there, by its whole name or by how it begins, and no clear instruction covers it, nothing starts: it may be what the owner
// wants left alone. The disk is read only when such words are left.
import OnlySkyContract

struct FolderLeftovers {
    typealias Token = FolderSentence.Token

    /// One name that may be said, with what follows it up to the end of its part of the sentence.
    struct Candidate {
        let words: ArraySlice<Token>
        /// «Il progetto», "the project": by the first words of the name too.
        let isDefinite: Bool
        /// «I pdf mi servono dove sono»; not «tieni i pdf insieme», where a kind of files only says how to work.
        let mayBeKind: Bool
        /// After «metti», "put": a clear order if it says where, and that is there or is a new folder («metti banca in lavoro»; not «metti banca al riparo»).
        var isPut = false
        /// It is the first word there, and nothing says to wait: «banca in lavoro».
        var isFirst = false
        /// What goes there: *le fatture* of «le fatture in lavoro».
        var put: ArraySlice<Token> = []
        /// What goes on in the next part: «metti le foto | e i video in casa».
        var later: ArraySlice<Token> = []
    }

    private(set) var candidates: [Candidate] = []
    /// What the order is about, before the place: «riordina *banca* nei documenti».
    private(set) var object: ArraySlice<Token> = []
    /// «I documenti, solo la cartella banca mi serve così»: that folder is not said for the work.
    private(set) var isUnclear = false

    /// What follows a name to be left alone; «… che contiene le foto» only describes it.
    init(unread words: ArraySlice<Token>) {
        guard let first = words.first, !["che", "that", "which", "where", "dove"].contains(first.word) else { return }
        read(Array(words), from: 0, isTold: false)
    }

    init(_ sentence: FolderSentence, _ folders: [NamedFolder]) {
        let tokens = Array(sentence.tokens[..<max(sentence.orderEnd, sentence.verbEnd)])
        guard let end = Self.end(of: folders, in: sentence, tokens) else { return }
        if let folder = folders.first, folders.count == 1, !folder.path.isEmpty, end < tokens.count, !tokens[end - 1].endsClause,
           tokens[..<end].dropLast().indices.contains(where: { sentence.place(at: $0) == folder.place && tokens[$0..<end].contains { FolderSentence.only.contains($0.word) } }) {
            isUnclear = !FolderSentence.goingOn.contains(tokens[end].word) || tokens[end].raw.lowercased() == "è"
        }
        // «Cerca nei documenti il contratto»: what it looks for is no doubt; what comes after may be.
        let first = sentence.tidies ? end : tokens.indices.first { $0 >= end && (tokens[$0 - 1].endsClause || Self.parting.contains(tokens[$0].word)) } ?? tokens.count
        // A verb or «per» says what to do with what follows, up to the end of its part, and on through a list.
        // «Dividi i download in immagini e documenti»: the order itself does.
        let isTold = sentence.verbEnd > 0 && Self.dividingVerbs.contains(tokens[sentence.verbEnd - 1].word) && first < tokens.count && Self.places.contains(tokens[first].word)
        read(tokens, from: first, isTold: isTold)
        // «Proteggi banca e riordina i miei download».
        if sentence.verbEnd == 0, let order = tokens.indices.first(where: { BackgroundVerbs.starts(with: tokens[$0].word) }), order > 0 { read(Array(tokens[..<order]), from: 0, isTold: false) }
        // «Riordina banca nei documenti»: not all of the documents.
        if sentence.tidies, folders.count == 1, folders[0].path.isEmpty {
            let words = tokens[sentence.verbEnd..<max(sentence.verbEnd, end)].drop { FolderSentence.beforeObject.contains($0.word) }
            if let stop = words.firstIndex(where: { FolderSentence.locating.contains($0.word) || FolderSentence.on.contains($0.word) }) { object = words[..<stop] }
        }
    }

    private mutating func read(_ tokens: [Token], from first: Int, isTold: Bool) {
        let isEnglish = !Set(tokens.map(\.word)).isDisjoint(with: ["the", "my", "sort", "tidy", "and"])
        var isTold = isTold
        var start = first
        while start < tokens.count {
            let stop = Self.partEnd(from: start, in: tokens)
            let part = tokens[start..<stop]
            let goesOn = isTold && (start == first || Self.isOneMore(part)) && !Self.isHeld(part)
            if !goesOn {
                let next = stop < tokens.count && Self.joining.contains(tokens[stop].word) ? tokens[stop..<Self.partEnd(from: stop, in: tokens)] : []
                isTold = read(part, isEnglish: isEnglish, next: Self.isHeld(next) ? [] : next)
            }
            start = stop
        }
    }

    /// Whether a clear instruction covers one more thing after it: «per lavoro *e casa*».
    private mutating func read(_ part: ArraySlice<Token>, isEnglish: Bool, next: ArraySlice<Token>) -> Bool {
        let isHeld = Self.isHeld(part)
        if !isHeld, Self.isIntoNewFolder(part) { return false }
        let isBare = part.indices.allSatisfy { Self.small.contains(part[$0].word) || FolderSentence.only.contains(part[$0].word) || $0 == part.endIndex - 1 }
        let isGrouped = !isHeld && part.contains { Self.grouped.contains($0.word) }
        let saysHow = isBare || !isHeld && part.contains { Self.together.contains($0.word) }
        // «Metti» needs a place, «rinomina» does not.
        var isPut = false
        var isTold = false
        for index in part.indices {
            let word = part[index].word
            let last = index > part.startIndex ? part[index - 1].word : ""
            if Self.guarding.contains(word) { (isPut, isTold) = (false, false) }
            if !Self.definite.contains(last), Self.isTelling(at: index, in: part, isEnglish: isEnglish) {
                isPut = !isHeld && Self.putting.contains(word)
                isTold = !isHeld && !isPut
                // «Ordini va bene così»: a name, and no order.
                let isFirst = part[..<index].allSatisfy { Self.parting.contains($0.word) }
                guard isFirst, word.hasSuffix("i"), !FolderSentence.putting.contains(word), index + 1 == part.endIndex || !FolderSentence.articles.union(FolderSentence.mine).contains(part[index + 1].word) else { continue }
                candidates.append(Candidate(words: part[index...], isDefinite: false, mayBeKind: false))
                continue
            }
            // «Per lavoro e casa»; not «per banca aspetta».
            if ["per", "by"].contains(word), index == part.endIndex - 2, !isHeld { isTold = true }
            // "Leave a note"; but «occhio a banca».
            let isNew = FolderSentence.indefinite.contains(last) && (last != "a" || isEnglish)
            guard !isTold, !Self.small.contains(word), !isNew, !isGrouped || !ExceptionSearch.isKind(word) else { continue }
            // «Metti le fatture in *lavoro*».
            let lead = part[..<index].reversed().first { !FolderSentence.connectors.contains($0.word) && !FolderSentence.folder.contains($0.word) || Self.places.contains($0.word) }
            if isPut, let lead, Self.places.contains(lead.word) { continue }
            // «Comprese le foto», «soprattutto banca», and nothing more.
            let before = part[..<index]
            if index == part.endIndex - 1, before.contains(where: { Self.including.contains($0.word) }), before.allSatisfy({ Self.including.contains($0.word) || Self.small.contains($0.word) }) { continue }
            // Held in no way, «banca in lavoro» is clear by itself, if nothing comes before.
            let isFirst = !isHeld && before.allSatisfy { Self.small.contains($0.word) }
            // «Metti le foto e i video in casa»: where is said after.
            let isPutLater = isPut && next.contains { Self.places.contains($0.word) }
            var found = Candidate(words: part[index...], isDefinite: Self.definite.contains(last), mayBeKind: !saysHow && !isPutLater, isPut: isPut, isFirst: isFirst, later: isPut ? next : [])
            if !isHeld, let into = before.firstIndex(where: { Self.places.contains($0.word) }) { found.put = part[..<into].drop { Self.small.contains($0.word) } }
            candidates.append(found)
        }
        return isTold
    }

    /// «… in una cartella», "in one folder", «in cartelle per anno».
    private static func isIntoNewFolder(_ part: ArraySlice<Token>) -> Bool {
        part.indices.contains { ["in", "into", "to", "under"].contains(part[$0].word) && part[($0 + 1)...].prefix(3).contains { ExceptionSearch.folderWords.contains($0.word) } } && !part.contains { guarding.contains($0.word) }
    }

    // MARK: - Where it begins, part by part

    /// After the last word that says the folder, and the place it is in. Nil: it is not found in the words.
    private static func end(of folders: [NamedFolder], in sentence: FolderSentence, _ tokens: [Token]) -> Int? {
        if folders.count > 1 { return sentence.seriesEnd }
        guard let folder = folders.first else { return nil }
        guard let name = folder.path.last.map(TextNormalizer.words) else {
            guard let place = tokens.indices.first(where: { sentence.place(at: $0) == folder.place }) else { return nil }
            return place + 1 < tokens.count && FolderSentence.englishFolder.contains(tokens[place + 1].word) ? place + 2 : place + 1
        }
        func said(at index: Int) -> Int { zip(tokens[index...], name).prefix { $0.0.word == $0.1 }.count }
        guard let most = tokens.indices.map(said).max(), most > 0, let start = tokens.indices.first(where: { said(at: $0) == most }) else { return nil }
        var end = start + most
        if end < tokens.count, FolderSentence.englishFolder.contains(tokens[end].word) { end += 1 }
        // «… nei Documenti».
        if end < tokens.count, !tokens[end - 1].endsClause, FolderSentence.containing.contains(tokens[end].word),
           let place = tokens[end...].prefix(4).indices.dropFirst().first(where: { sentence.place(at: $0) == folder.place }) { end = place + 1 }
        return end
    }

    /// Up to a comma, «ma», «e», «che».
    private static func partEnd(from start: Int, in tokens: [Token]) -> Int {
        for index in start..<tokens.count {
            // «Banca è a posto»: no «e».
            if index > start, parting.contains(tokens[index].word), tokens[index].raw.lowercased() != "è" { return index }
            if tokens[index].endsClause { return index + 1 }
        }
        return tokens.count
    }

    /// «… per lavoro *e casa*», «rinomina le foto *e i video*»: one name, and nothing said of it.
    private static func isOneMore(_ part: ArraySlice<Token>) -> Bool {
        part.first.map { joining.contains($0.word) } == true && part.filter { !small.contains($0.word) }.count <= 1
    }

    /// Whatever verb is in it, it does not say what to do now, or says to keep off: «metti banca al sicuro», «banca nel weekend la faccio io», "put Banca away".
    private static func isHeld(_ part: ArraySlice<Token>) -> Bool {
        if FolderExclusion.saysStay(part) { return true }
        return part.indices.contains { index in
            let (word, last) = (part[index].word, index > part.startIndex ? part[index - 1].word : "")
            if ["per", "for"].contains(last), ["ora", "adesso", "now"].contains(word) || word == "il" { return true }
            // «Per settimana» is how to sort.
            if ["per", "by"].contains(last) { return false }
            // «La faccio», «ci penso», «la vediamo».
            let isMine = ["la", "le", "li", "ci", "ne"].contains(last) && word.count > 3 && word.hasSuffix("o") && !ExceptionSearch.isKind(word) && !["moto", "auto", "radio"].contains(word)
            return isMine || holding.contains(word) || part[index].raw.lowercased() == "è" || word == "parte" && last == "da"
        }
    }

    /// «Metti», «raggruppando», «rinomina».
    private static func isTelling(at index: Int, in part: ArraySlice<Token>, isEnglish: Bool) -> Bool {
        let word = part[index].word
        // An order comes first; "I'll sort Banca myself" is none.
        let isGerund = ["ando", "endo", "andoli", "endoli", "andole", "endole", "ing"].contains { word.hasSuffix($0) }
        guard isGerund || part[..<index].allSatisfy({ (small.contains($0.word) || including.contains($0.word)) && !(isEnglish && $0.word == "i") }) else { return false }
        // "Look after Banca".
        return word != "look" && (BackgroundVerbs.starts(with: word) || FolderSentence.putting.contains(word) || dividing.contains(word))
    }

    // MARK: - Words

    private static let parting: Set<String> = FolderSentence.opposing.union(["e", "ed", "and", "che", "that", "poi", "then"])
    private static let joining: Set<String> = ["e", "ed", "and"]
    static let places: Set<String> = ["in", "nel", "nei", "nella", "nelle", "negli", "into", "under", "to"]
    private static let definite: Set<String> = ["il", "lo", "la", "i", "gli", "le", "l", "al", "allo", "alla", "ai", "agli", "alle", "del", "dello", "della", "dei", "degli", "delle", "dal", "dalla", "dai", "dalle", "sul", "sulla", "nel", "nella", "nei", "nelle", "the", "my", "mio", "mia"]
    private static let dividingVerbs = FolderSentence.putting.union(["dividi", "dividimi", "dividere", "divida", "separa", "separami", "smista", "smistami", "split"])
    private static let dividing: Set<String> = [
        "dividendo", "dividendoli", "separando", "riordinando", "ordinando", "ordinandoli", "ordinandole", "organizzando", "rinominando", "sistemando", "classificando", "crea", "creando",
        "dividing", "splitting", "separating", "separate", "divide", "sorting", "organizing", "renaming", "create", "creating",
    ]
    private static let putting = FolderSentence.putting.subtracting(["raggruppa", "raggruppando", "group", "grouping"])
    static let puttingIt: Set<String> = ["mettili", "mettile", "mettilo", "mettila", "spostali", "spostale", "spostalo", "spostala", "raccoglili", "raccoglile"]
    private static let holding: Set<String> = [
        "sicuro", "salvo", "sicurezza", "riparo", "via", "lontano", "fuori", "attorno", "intorno", "dopo", "momento", "volta", "volte", "giorno", "giorni", "settimana", "weekend", "futuro", "seguito", "domani", "stasera", "ultima", "ultimo", "prossimo", "prossima",
        "lunedi", "martedi", "mercoledi", "giovedi", "venerdi", "sabato", "domenica", "io", "noi", "faccio", "penso", "occupo", "sistemo", "riordino", "guardo", "vedo", "tengo", "uso", "non", "no", "mai", "niente", "nulla", "sta", "stanno", "sono", "va", "vanno", "bene", "posto",
        "away", "aside", "safe", "safely", "hold", "side", "around", "after", "later", "time", "moment", "day", "week", "weekend", "future", "tomorrow", "tonight", "next", "last", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday",
        "ll", "we", "myself", "not", "don", "never", "nothing", "is", "are", "stays", "can", "fine", "ok", "okay", "alone",
    ]
    private static let grouped: Set<String> = ["insieme", "together", "separati", "separate", "separately", "separatamente"]
    /// How files are put: a kind named beside them is no name of something to leave.
    private static let together = grouped.union(["parte", "in", "into", "nelle", "nella", "nel", "per", "by"])
    /// They say it of what follows, whatever was said before: «… per anno tenendo fuori banca».
    private static let guarding: Set<String> = [
        "tenendo", "tieni", "tenere", "lasciando", "lascia", "proteggendo", "proteggi", "rispettando", "rispetta", "conservando", "conserva", "mantenendo", "mantieni", "attento", "attenta", "attenzione", "occhio", "tranne", "eccetto",
        "keeping", "keep", "leaving", "leave", "minding", "mind", "sparing", "spare", "protecting", "protect", "preserving", "preserve", "careful", "respecting", "except",
    ]
    private static let including: Set<String> = ["compreso", "compresa", "compresi", "comprese", "incluso", "inclusa", "inclusi", "incluse", "soprattutto", "specialmente", "including", "especially"]
    /// Too small or too common to be a name by themselves: they alone never make the disk be read.
    static let small: Set<String> = FolderSentence.articles.union(FolderSentence.mine).union(FolderSentence.passing).union(parting).union(definite).union([
        "di", "of", "by", "per", "data", "date", "tipo", "type", "types", "anno", "year", "mese", "month", "nome", "name", "dimensione", "size", "estensione", "extension",
    ])
}

extension ExceptionSearch {
    /// Something in `folders` is called as `leftovers` say, and it is not clear what for.
    func isNamed(in leftovers: FolderLeftovers, of folders: [NamedFolder]) -> Bool {
        if leftovers.isUnclear { return true }
        let object = leftovers.object.map(\.word)
        if let folder = folders.first, let first = object.first, !Self.isKind(first), !Self.common.contains(first), self.folders(folder).contains(where: { TextNormalizer.words($0).starts(with: object) }) { return true }
        return !leftovers.candidates.isEmpty && isNamed(in: leftovers, among: folders.flatMap(items))
    }

    func isNamed(in leftovers: FolderLeftovers, among there: [Item]) -> Bool {
        if leftovers.candidates.contains(where: { $0.mayBeKind && Self.isKind($0.words[$0.words.startIndex].word) }) { return true }
        return leftovers.candidates.contains { candidate in
            let length = Self.length(candidate.words, isDefinite: candidate.isDefinite, among: there)
            return length > 0 && !isPutSomewhere(candidate, after: length, among: there)
        }
    }

    /// «Metti le fatture in lavoro», «le foto in una cartella», "photos in another": where is told, and is a folder. Not «banca al riparo», «banca in pausa».
    private func isPutSomewhere(_ candidate: FolderLeftovers.Candidate, after length: Int, among there: [Item]) -> Bool {
        func goesTo(_ words: ArraySlice<Token>) -> Bool {
            let rest = words.drop { FolderSentence.articles.contains($0.word) || FolderSentence.mine.contains($0.word) || FolderSentence.of.contains($0.word) }
            guard let first = rest.first else { return false }
            if rest.prefix(3).contains(where: { Self.folderWords.contains($0.word) }) || FolderSentence.places[first.word] != nil { return true }
            return rest.count == 1 && ["another", "altra", "altro"].contains(first.word) || Self.length(rest, isDefinite: false, among: there.filter(\.isFolder)) > 0
        }
        if let what = candidate.put.first, Self.isKind(what.word) || ["resto", "rest", "altri", "altre", "others"].contains(what.word) || Self.length(candidate.put, isDefinite: true, among: there) == candidate.put.count { return true }
        var rest = candidate.words.dropFirst(length)
        if candidate.isPut {
            let whole = [rest, candidate.later]
            return whole.contains { words in words.firstIndex { FolderLeftovers.places.contains($0.word) }.map { goesTo(words[($0 + 1)...]) } ?? false }
        }
        if let next = rest.first, FolderLeftovers.puttingIt.contains(next.word) { rest = rest.dropFirst() } else if !candidate.isFirst { return false }
        return rest.first.map { FolderLeftovers.places.contains($0.word) } == true && goesTo(rest.dropFirst())
    }

    /// How many of the first of `words` are the name of something there, whole or as it begins: «banca» for «Banca Intesa 2023». Of a file, whose names are
    /// many and of any kind, one word is enough only when it is said as one thing: «il contratto».
    static func length(_ words: ArraySlice<Token>, isDefinite: Bool, among there: [Item]) -> Int {
        let said = words.map(\.word)
        guard let first = said.first else { return 0 }
        let mayBegin = first.count > 2 && !common.contains(first) && !isKind(first)
        return there.map { item in
            let name = item.called[0]
            if let whole = item.called.filter({ said.starts(with: $0) }).map(\.count).max() { return whole }
            if !item.isFolder, name.count > 1, said.starts(with: name.dropLast()), name.dropLast().contains(where: { $0.count > 1 && !common.contains($0) }) { return name.count - 1 }
            let begins = zip(said, name).prefix { $0 == $1 }.count
            return mayBegin && begins > 0 && (item.isFolder || begins > 1 || isDefinite && first.count > 3) ? begins : 0
        }.max() ?? 0
    }

    /// Words of any sentence, that some name may begin with: «Non aprire», «Nuova cartella».
    static let common: Set<String> = FolderLeftovers.small.union(plural).union(FolderSentence.folder).union([
        "file", "files", "non", "sono", "cosa", "cose", "tutto", "tutti", "tutte", "tutta", "niente", "nulla", "piu", "meno", "troppo", "troppe", "troppi", "quando", "dove", "cosi", "fretta", "nuovo", "nuova", "nuovi", "nuove", "vecchio", "vecchia", "vecchi", "vecchie",
        "altro", "altra", "altri", "altre", "resto", "prima", "dopo", "senza", "solo", "trovo", "fatto", "quello", "quella", "quelli", "quelle", "questo", "questa", "questi", "queste", "stesso", "disordine", "ordine", "casino", "doppioni", "duplicati",
        "not", "new", "old", "all", "everything", "anything", "nothing", "what", "how", "this", "these", "those", "they", "other", "another", "rest", "without", "only", "one", "mess", "rush", "duplicates", "same", "find", "done", "order",
    ])
}
