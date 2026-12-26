// OnlySkyCore — «riordina i documenti ma lascia stare la cartella banca», "sort my downloads except the PDFs": the part of the sentence that says
// what is to be left alone. It is cut out before a place to work in is looked for, so that it can never be the place; what it names is matched on
// the disk by `FolderSearch`. When in doubt it counts as said: too much left alone does no harm.
import OnlySkyContract

struct FolderExclusion {
    typealias Token = FolderSentence.Token

    struct Said {
        /// What is left alone: one thing or a list, with the words around it.
        let words: ArraySlice<Token>
        /// Nothing on the disk may have that name: it was no name then («lasciando i nomi originali»).
        var isDoubtful = false
        /// It counts only when it says «cartella»: «senza creare doppioni» is about how to work.
        var needsFolder = false
        /// «Evitando …», "avoid …": what is avoided may be a way of working («i doppioni»).
        var isAvoiding = false
        /// «…, anzi non toccarla», «tranne …»: with nothing named, it is asked what.
        var mustName = false
    }

    private(set) var said: [Said] = []
    /// What is left alone was said, and not what: «riordina la cartella banca, anzi non toccarla».
    private(set) var isUnclear = false
    /// The sentence without all this.
    let rest: String
    /// The same with the place said in it: «riordina tutto tranne i pdf nei download». Nil when there is none, or no order is left.
    let restWithPlace: String?
    /// Only this, as it was said.
    let spoken: String

    var isEmpty: Bool { said.isEmpty && !isUnclear }

    init(_ sentence: FolderSentence) {
        let tokens = sentence.tokens
        var cut = Set<Int>()
        var places = Set<Int>()
        var index = 0
        while index < tokens.count {
            guard !cut.contains(index), let marker = Self.marker(at: index, in: tokens) else {
                index += 1
                continue
            }
            let after = index + marker.length
            if marker.isAfter {
                let start = Self.objectStart(before: index, in: tokens, cut: cut)
                if let start, start < index, !BackgroundVerbs.starts(with: tokens[start].word) {
                    said.append(Said(words: tokens[start..<index], mustName: true))
                } else {
                    isUnclear = true
                }
                cut.formUnion((start ?? index)..<after)
                index = after
                continue
            }
            // «Riordina i documenti tranne»: and what?
            if after == tokens.count, !marker.isAsideToo, !marker.isLeaving, !marker.needsFolder {
                isUnclear = true
                cut.formUnion(index..<after)
                index = after
                continue
            }
            // «Mettili a parte»: aside; «lascia stare, riordina i download»: that was something else.
            guard after < tokens.count, !tokens[after - 1].endsClause || !marker.isAsideToo && !BackgroundVerbs.starts(with: tokens[after].word) else {
                index = after
                continue
            }
            let end = Self.objectEnd(from: after, in: tokens)
            var words = tokens[after..<end]
            var isDoubtful = marker.isDoubtful
            if marker.isLeaving {
                let whole = words.count
                words = Self.withoutStay(words)
                isDoubtful = words.count == whole
                // «Tieni i pdf nella cartella pdf», "leave a note": not something left as it is.
                if isDoubtful, marker.isKeeping || words.first.map({ FolderSentence.indefinite.contains($0.word) }) != false {
                    index += 1
                    continue
                }
            }
            guard !words.isEmpty else {
                index = after
                continue
            }
            said.append(Said(words: words, isDoubtful: isDoubtful, needsFolder: marker.needsFolder, isAvoiding: marker.isAvoiding, mustName: marker.mustName))
            cut.formUnion(Self.conditionStart(before: index, in: tokens)..<end)
            if let place = Self.placeSaid(at: end, from: after, in: sentence) { places.formUnion(place..<end) }
            index = end
        }
        // «… e», «ma»: what joined it to the rest.
        for index in tokens.indices where !cut.contains(index) && Self.joining.contains(tokens[index].word) && (index + 1 == tokens.count || cut.contains(index + 1)) { cut.insert(index) }
        // «Non toccare la cartella banca ma riordina i documenti».
        let begins = tokens.indices.first { !cut.contains($0) && !(cut.contains($0 - 1) && Self.joining.contains(tokens[$0].word)) } ?? tokens.count
        rest = Self.text(tokens.indices.filter { $0 >= begins && !cut.contains($0) }, of: tokens)
        let withPlace = Self.text(tokens.indices.filter { $0 >= begins && !cut.contains($0) || places.contains($0) }, of: tokens)
        restWithPlace = places.isEmpty || BackgroundVerbs.working(BoardPhrases.withoutCourtesy(TextNormalizer.words(rest))[...]) == 0 ? nil : withPlace
        spoken = Self.text(tokens.indices.filter(cut.contains), of: tokens)
    }

    // MARK: - The words that say so

    private struct Marker {
        var length: Int
        /// What is left alone was said before: «la cartella banca lasciala stare».
        var isAfter = false
        var needsFolder = false
        var isDoubtful = false
        var isAvoiding = false
        /// «Tranne»: something to leave alone must follow; «senza cambiare i nomi» names nothing.
        var mustName = false
        /// «Lascia …», "leave …": what it leaves is followed by how, «stare», "alone".
        var isLeaving = false
        var isKeeping = false
        var isAsideToo = false
    }

    private static func marker(at index: Int, in tokens: [Token]) -> Marker? {
        let words = tokens[index...].prefix(6).map(\.word)
        let before = index > 0 ? tokens[index - 1].word : ""
        let isNew = index == 0 || tokens[index - 1].endsClause || joining.contains(before)
        // «…, la cartella banca esclusa», "… is off limits", «… deve restare com'è».
        if let phrase = closing.first(where: { words.starts(with: $0) }), index + phrase.count == tokens.count || tokens[index + phrase.count - 1].endsClause, objectStart(before: index, in: tokens, cut: []) != index {
            return Marker(length: phrase.count, isAfter: true)
        }
        if let phrase = phrases.first(where: { words.starts(with: $0) }), index + phrase.count < tokens.count || !remaining.contains(words[0]) {
            let isAvoiding = avoiding.contains(words[0])
            // «Evitando di creare troppe cartelle»: as «senza creare».
            if isAvoiding, let verb = words.indices.dropFirst().first(where: { words[$0] != "di" }), isInfinitive(words[verb]) || words[verb].hasSuffix("ing"), !isTouching(words[verb]) { return Marker(length: verb + 1, needsFolder: true) }
            return Marker(length: phrase.count, isAvoiding: isAvoiding, mustName: true, isAsideToo: phrase == ["a", "parte"])
        }
        if remaining.contains(words[0]) {
            let stays = stay(startingAt: tokens[(index + 1)...])
            if stays > 0 { return Marker(length: 1 + stays, isAfter: true) }
        }
        if words[0] == "no", !isNew, tokens[index].endsClause || index == tokens.count - 1, objectStart(before: index, in: tokens, cut: []) != nil { return Marker(length: 1, isAfter: true) }
        if leavingIt.contains(words[0]) || leaving.contains(words[0]) && words.count > 1 && ["it", "them"].contains(words[1]) {
            let length = leavingIt.contains(words[0]) ? 1 : 2
            let rest = tokens[(index + length)...]
            return Marker(length: length + stay(startingAt: rest), isAfter: true)
        }
        if leaving.contains(words[0]) || keeping.contains(words[0]) {
            let stays = stay(startingAt: tokens[(index + 1)...])
            // «Lascia stare la cartella banca».
            return stays > 0 && !keeping.contains(words[0]) ? Marker(length: 1 + stays) : Marker(length: 1, isLeaving: true, isKeeping: keeping.contains(words[0]))
        }
        return negation(at: index, in: tokens, words, before: before, isNew: isNew)
    }

    /// «Non toccare …», «ma non la cartella …», «senza spostare …», "don't touch …", "without the …".
    private static func negation(at index: Int, in tokens: [Token], _ words: [String], before: String, isNew: Bool) -> Marker? {
        var length = 0
        for phrase in negations where words.starts(with: phrase) { length = max(length, phrase.count) }
        guard length > 0, words.count > length else { return nil }
        // «I file che non uso»; but «basta che non tocchi la cartella banca», "as long as you don't touch the Banca folder".
        let isRelative = relative.contains(before)
        let next = words[length]
        // «… non va toccata», «… non si tocca», "… must not be touched".
        if !isRelative, let last = words.indices.dropFirst(length).prefix(3).first(where: { touched.contains(words[$0]) || $0 > length && words[$0 - 1] == "si" && isTouching(words[$0]) }) { return Marker(length: last + 1, isAfter: true) }
        if clitics.contains(next), words.count > length + 1, isTouching(words[length + 1]) || touchingYou.contains(words[length + 1]) { return Marker(length: length + 2, isAfter: true) }
        if isTouching(next) || touchingYou.contains(next) || using.contains(next) {
            // «Nella cartella banca non entrare»; "the files I don't open" says which ones.
            let last = tokens[index + length]
            if index + length + 1 == tokens.count || last.endsClause && !last.gap.contains(":") { return isRelative ? nil : Marker(length: length + 1, isAfter: true) }
            if ["la", "lo", "le", "li"].contains(where: { next.hasSuffix("r" + $0) }) || words.count > length + 1 && ["it", "them"].contains(words[length + 1]) {
                return Marker(length: length + (words.count > length + 1 && ["it", "them"].contains(words[length + 1]) ? 2 : 1), isAfter: true)
            }
            // «Senza rinominare i file», «senza usare lettere accentate»: how to work; «senza rinominare le fatture» names some.
            return Marker(length: length + 1, isDoubtful: renaming.contains(next) || using.contains(next))
        }
        guard !isRelative else { return nil }
        let isVerb = words[0].hasPrefix("do") || words[0] == "never" || isInfinitive(next) || words[0] == "without" && next.hasSuffix("ing")
        if isVerb { return Marker(length: length + 1, needsFolder: true) }
        // «Ricette senza glutine».
        if ["senza", "without"].contains(words[0]) { return Marker(length: length, isDoubtful: true) }
        // «Non c'è fretta», «ma non troppo»: what is named in it is looked for with all the rest (`FolderLeftovers`).
        return isNew && !idle.contains(next) ? Marker(length: length, mustName: true) : nil
    }

    static func isTouching(_ word: String) -> Bool {
        touching.contains(word) || ["la", "lo", "le", "li", "ne"].contains { word.hasSuffix("r" + $0) && touching.contains(word.dropLast(2) + "e") }
    }

    private static func isInfinitive(_ word: String) -> Bool {
        ["are", "ere", "ire", "arla", "arlo", "arle", "arli", "arne", "erla", "erlo", "erle", "erli", "irla", "irlo", "irle", "irli"].contains { word.hasSuffix($0) && word.count > $0.count + 1 }
    }

    // MARK: - How far it goes

    /// Up to where the sentence orders something else. After a comma the list goes on: what is said there is left alone too.
    private static func objectEnd(from start: Int, in tokens: [Token]) -> Int {
        for index in start..<tokens.count {
            if index > start {
                let (word, before) = (tokens[index].word, tokens[index - 1])
                if opposing.contains(word) { return index }
                if BackgroundVerbs.starts(with: word), !naming.contains(before.word) { return index }
                if marker(at: index, in: tokens) != nil { return index }
                if before.gap.contains(","), FolderSentence.breaking.subtracting(["e", "ed", "and", "con", "with"]).contains(word) { return index }
            }
            if tokens[index].endsClause, !tokens[index].gap.contains(",") { return index + 1 }
        }
        return tokens.count
    }

    /// «…, *basta che* non tocchi la cartella banca», "… *as long as you* don't touch the Banca folder": of the same thing.
    private static func conditionStart(before index: Int, in tokens: [Token]) -> Int {
        let before = tokens[..<index].map(\.word)
        return index - (conditions.first { before.suffix($0.count) == $0[...] }?.count ?? 0)
    }

    /// «… nei documenti», "… in my downloads" at the end of what is left alone: where it begins.
    private static func placeSaid(at end: Int, from start: Int, in sentence: FolderSentence) -> Int? {
        guard end - start > 2, sentence.place(at: end - 1) != nil else { return nil }
        var lead = end - 2
        while lead > start, FolderSentence.possessives.contains(sentence.tokens[lead].word) || ["la", "the"].contains(sentence.tokens[lead].word) || FolderSentence.folder.contains(sentence.tokens[lead].word) { lead -= 1 }
        return lead > start && FolderSentence.containing.contains(sentence.tokens[lead].word) ? lead : nil
    }

    /// «…, la cartella banca lasciala stare»: where what comes before `end` begins. Nil: at no break, so the whole sentence is about it.
    private static func objectStart(before end: Int, in tokens: [Token], cut: Set<Int>) -> Int? {
        var joint: Int?
        for index in stride(from: end - 1, through: 0, by: -1) {
            if cut.contains(index) || opposing.contains(tokens[index].word) || index < end - 1 && tokens[index].endsClause { return index + 1 }
            if joint == nil, ["e", "ed", "and"].contains(tokens[index].word) { joint = index + 1 }
        }
        return joint ?? (end > 0 && !BackgroundVerbs.starts(with: tokens[0].word) ? 0 : nil)
    }

    /// How many words say that something stays as it is: «stare», «com'è», "alone".
    private static func stay(startingAt words: ArraySlice<Token>) -> Int {
        let said = words.prefix(4).map(\.word)
        return stays.filter { said.starts(with: $0) }.map(\.count).max() ?? 0
    }

    /// «Banca in pace», "Banca as it is".
    static func saysStay(_ words: ArraySlice<Token>) -> Bool { words.indices.contains { stay(startingAt: words[$0...]) > 0 } }

    private static func withoutStay(_ words: ArraySlice<Token>) -> ArraySlice<Token> {
        let said = words.map(\.word)
        guard let stay = stays.filter({ said.count > $0.count && said.suffix($0.count) == $0[...] }).map(\.count).max() else { return words }
        return words.dropLast(stay)
    }

    private static func text(_ indices: [Int], of tokens: [Token]) -> String {
        indices.enumerated().map { place, index in
            let isLast = place == indices.count - 1
            return tokens[index].raw + (isLast ? "" : indices[place + 1] == index + 1 || !tokens[index].gap.isEmpty ? tokens[index].gap : " ")
        }.joined()
    }

    // MARK: - Words

    private static let joining = FolderSentence.opposing.union(["e", "ed", "and"])
    private static let opposing = FolderSentence.opposing.union(["poi", "then"])
    private static let relative: Set<String> = ["che", "cui", "se", "quando", "perche", "that", "which", "who", "if", "when", "i", "you", "we", "they"]
    private static let clitics: Set<String> = ["la", "lo", "le", "li"]
    /// Before a name, where «ordini», «lista» are no order.
    private static let naming = FolderSentence.folder.union(FolderSentence.connectors).union(FolderSentence.articles).union(FolderSentence.mine).union(["cartelle", "folders", "di", "file"])

    private static let phrases: [[String]] = EnglishSpeech.phrases([
        "tranne", "eccetto", "eccettuato", "eccettuata", "salvo", "fuorche", "escluso", "esclusa", "esclusi", "escluse", "escludi", "escludere", "escludendo", "escludimi", "a parte", "ignora", "ignorare", "ignorando",
        "salta", "saltare", "saltando", "evita", "evitare", "evitando", "trascura", "trascurando", "risparmia", "risparmiando", "ad eccezione", "a eccezione", "con l eccezione", "fatta eccezione per", "all infuori", "al di fuori",
        "tutto meno", "tutti meno", "tutte meno", "except for", "except", "excepting", "excluding", "exclude", "apart from", "aside from", "other than", "save for", "skip", "skipping", "ignore", "ignoring", "avoid", "avoiding",
        "stai lontano", "stai alla larga", "stai fuori", "resta fuori", "tieniti lontano", "tieniti fuori", "giu le mani", "a esclusione", "ad esclusione", "con esclusione", "con l esclusione", "al netto", "meno la cartella", "meno le cartelle", "meno quella", "meno il file",
        "stay away from", "stay out of", "keep away from", "keep out of", "keep off", "steer clear of", "hands off", "besides", "barring", "but for", "leave out", "leaving out", "with the exception of", "everything but", "all but", "anything but", "not counting", "not including", "minus",
    ])
    private static let conditions: [[String]] = EnglishSpeech.phrases([
        "basta che", "purche", "a patto che", "a condizione che", "l importante e che", "importante e che", "as long as you", "so long as you", "provided you", "provided that you", "make sure you", "just make sure you", "be sure you", "just",
    ])
    /// They say it of what comes before.
    private static let closing: [[String]] = EnglishSpeech.phrases(["escluso", "esclusa", "esclusi", "escluse", "eccettuato", "eccettuata", "excluded", "excepted", "off limits", "is off limits", "not included"])
    private static let remaining: Set<String> = ["resta", "restano", "resti", "restare", "rimane", "rimangono", "rimanga", "rimanere", "stia", "stay", "stays", "remain", "remains"]
    private static let touched: Set<String> = [
        "toccata", "toccato", "toccate", "toccati", "spostata", "spostato", "spostate", "spostati", "mossa", "aperta", "aperto", "letta", "modificata", "cambiata", "rinominata", "riordinata", "inclusa", "considerata",
        "touched", "moved", "opened", "changed", "renamed", "sorted", "included",
    ]
    private static let negations: [[String]] = [["non"], ["senza"], ["without"], ["don", "t"], ["dont"], ["do", "not"], ["never"], ["not"], ["shouldn", "t"], ["mustn", "t"], ["isn", "t"]]
    private static let touching: Set<String> = [
        "toccare", "tocca", "tocchi", "toccarmi", "spostare", "spostarmi", "muovere", "considerare", "includere", "contare", "guardare", "aprire", "leggere", "rinominare", "riordinare", "ordinare", "sistemare", "organizzare", "pulire",
        "modificare", "cambiare", "entrare", "andare", "lavorare", "mettere",
        "smistare", "archiviare", "raggruppare", "catalogare", "classificare", "comprimere", "dividere", "separare", "accorpare", "unire", "mischiare", "trattare", "disturbare",
        "touch", "touching", "move", "moving", "include", "including", "open", "opening", "read", "reading", "rename", "renaming", "sort", "sorting", "tidy", "tidying", "organize", "organizing", "clean", "cleaning", "look", "looking",
        "change", "changing", "mess", "messing", "go", "going", "work", "working", "consider", "considering",
        "group", "grouping", "archive", "archiving", "compress", "compressing", "zip", "zipping", "merge", "merging", "split", "splitting", "mix", "mixing", "disturb", "disturbing", "alter", "altering", "modify", "modifying", "enter", "entering",
    ]
    /// The same after «non» only: «che non tocchi». Elsewhere «ordini» and «archivi» are names.
    private static let touchingYou: Set<String> = [
        "sposti", "spostino", "tocchino", "toccate", "tocchiate", "muova", "muovi", "consideri", "considera", "includa", "includi", "conti", "guardi", "apra", "apri", "legga", "leggi", "rinomini", "rinomina", "riordini", "riordina", "ordini",
        "ordina", "sistemi", "sistema", "organizzi", "organizza", "pulisca", "pulisci", "modifichi", "modifica", "cambi", "cambia", "entri", "entra", "vada", "vai", "lavori", "lavora", "metta", "metti", "sposta",
        "smisti", "archivi", "raggruppi", "cataloghi", "classifichi", "comprima", "divida", "separi", "accorpi", "unisca", "mischi", "tratti", "disturbi",
    ]
    private static let renaming: Set<String> = ["rinominare", "rinomini", "rinomina", "cambiare", "cambi", "modificare", "modifichi", "rename", "renaming", "change", "changing", "modify", "modifying"]
    private static let using: Set<String> = ["usare", "usi", "use", "using"]
    private static let avoiding: Set<String> = ["evita", "evitare", "evitando", "avoid", "avoiding"]
    /// After «non», where the sentence says how things are, or how much.
    private static let idle: Set<String> = ["c", "ci", "trovo", "capisco", "so", "vedo", "riesco", "troppo", "troppi", "troppe", "piu", "too", "more"]
    private static let leaving: Set<String> = ["lascia", "lasci", "lasciami", "lasciare", "lasciando", "lasciate", "leave", "leaving"]
    private static let leavingIt: Set<String> = ["lasciala", "lascialo", "lasciale", "lasciali", "lasciarla", "lasciarlo", "lasciarle", "lasciarli", "escludila", "escludilo", "escludile", "escludili", "saltala", "saltalo", "saltale", "saltali", "ignorala", "ignoralo", "ignorale", "ignorali"]
    private static let keeping: Set<String> = ["tieni", "tenere", "tenendo", "keep", "keeping"]
    private static let stays: [[String]] = EnglishSpeech.phrases([
        "stare", "perdere", "fuori", "in pace", "da parte", "cosi com e", "cosi come e", "cosi come sono", "com e", "come e", "come sta", "come sono", "come stanno", "dov e", "dove e", "dove sta", "dove sono", "dove stanno", "dove si trova",
        "intatta", "intatto", "intatte", "intatti", "li dov e", "li dove sono", "alone", "out", "out of it", "as is", "as it is", "as they are", "where it is", "where they are", "untouched", "be", "in peace", "in place",
    ])
}
