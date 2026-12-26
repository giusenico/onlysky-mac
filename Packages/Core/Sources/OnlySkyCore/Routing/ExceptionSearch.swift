// OnlySkyCore — what a sentence wants left alone (`FolderExclusion`), found on the disk inside the folders of the task: files and folders by their
// names, and kinds of files («i pdf», "the photos"). Every match is left alone, however many there are; a name that nothing there has is asked about.
import OnlySkyContract

struct ExceptionSearch {
    typealias Token = FolderSentence.Token

    let folders: (NamedFolder) -> [String]
    let files: (NamedFolder) -> [String]

    /// `tasks` with what each is to leave alone, or what to ask.
    func leave(_ exclusion: FolderExclusion, in tasks: [FolderTask]) -> FolderMention {
        guard !exclusion.isUnclear else { return .missing("") }
        let inside = tasks.map { items(in: $0.folder) }
        var left = Left(tasks: tasks)
        for said in exclusion.said {
            if let question = leave(said, among: inside, &left) { return question }
        }
        // «Tranne banca per data, lavoro è a posto».
        if left.unread.contains(where: { isNamed(in: FolderLeftovers(unread: $0), among: inside.flatMap(\.self)) }) { return .missing("") }
        let tasks = left.tasks.enumerated().filter { !left.dropped.contains($0.offset) }.map(\.element)
        // «Riordina la cartella banca ma non la cartella banca»: nothing is left to do.
        guard let first = tasks.first else { return .missing("") }
        return tasks.count == 1 && first.except.isEmpty ? .folder(first.folder) : .folders(tasks)
    }

    // MARK: - What is there

    struct Item {
        /// In the task's folder.
        let path: [String]
        let isFolder: Bool
        /// What the owner may call it: by its name, after the folder it is in, after the place.
        let called: [[String]]
    }

    /// What is right inside `folder`, and one level below.
    func items(in folder: NamedFolder) -> [Item] {
        let places = FolderSentence.places.filter { $0.value == folder.place }.map { [$0.key] }
        let above = folder.path.map(TextNormalizer.words)
        func item(_ path: [String], isFolder: Bool) -> Item {
            let words = path.map(TextNormalizer.words)
            let whole = words.flatMap(\.self)
            var called = [words[words.count - 1], whole] + places.map { $0 + above.flatMap(\.self) + whole }
            if let last = above.last { called.append(last + whole) }
            return Item(path: path, isFolder: isFolder, called: called.filter { !$0.isEmpty })
        }
        func here(_ path: [String]) -> [Item] {
            let place = NamedFolder(folder.place, folder.path + path)
            return folders(place).map { item(path + [$0], isFolder: true) } + files(place).map { item(path + [$0], isFolder: false) }
        }
        let first = here([])
        return first + first.filter(\.isFolder).flatMap { here($0.path) }
    }

    // MARK: - What is said

    private struct Left {
        var tasks: [FolderTask]
        /// The folder itself is to be left alone: «riordina i download e i documenti, i documenti no».
        var dropped = Set<Int>()
        /// What is said after the names, on how to work.
        var unread: [ArraySlice<Token>] = []

        mutating func leave(_ path: [String], of index: Int) {
            guard !tasks[index].except.paths.contains(path) else { return }
            tasks[index].except.paths.append(path)
            name(path.joined(separator: "/"), of: index)
        }

        mutating func name(_ name: String, of index: Int) {
            if !tasks[index].except.names.contains(name) { tasks[index].except.names.append(name) }
        }
    }

    /// One thing after the other. Nil: all understood.
    private func leave(_ said: FolderExclusion.Said, among inside: [[Item]], _ left: inout Left) -> FolderMention? {
        // «Senza creare doppioni»; «non cancellare banca» names what is there.
        if said.needsFolder, !Self.namesFolder(said.words) { return isNamedAnywhere(said.words, among: inside) ? .missing("") : nil }
        var words = said.words
        var isPlural = false
        var isNamed = false
        var isGeneric = false
        var isAvoided = false
        while !words.isEmpty {
            var isDefinite = false
            // «Da leggere» is a name too.
            while let first = words.first, Self.leading.contains(first.word) || FolderExclusion.isTouching(first.word), !Self.isWhole(words, among: inside) {
                isDefinite = Self.definite.contains(first.word)
                isGeneric = isGeneric || Self.whatever.contains(first.word)
                words = words.dropFirst()
            }
            guard let first = words.first else { break }
            let end = Self.separator(in: words)
            var isFolder = isPlural
            if Self.folderWords.contains(first.word) {
                isPlural = Self.plural.contains(first.word)
                isFolder = true
                words = words.dropFirst()
                // «Le cartelle», with no name: all of them.
                if isPlural, words.isEmpty || first.endsClause || FolderSentence.goingOn.contains(words[words.startIndex].word) {
                    for index in inside.indices { inside[index].filter { $0.isFolder && $0.path.count == 1 }.forEach { left.leave($0.path, of: index) } }
                    return nil
                }
                while let next = words.first, FolderSentence.connectors.contains(next.word) { words = words.dropFirst() }
            } else if words[..<max(end, words.startIndex)].contains(where: { Self.folderWords.contains($0.word) }) {
                isFolder = true
            }
            // «Tranne la cartella banca, i pdf in una cartella»: how to work again.
            if isNamed, words[..<max(end, words.startIndex)].indices.dropFirst().contains(where: { FolderSentence.indefinite.contains(words[$0].word) && FolderSentence.locating.contains(words[$0 - 1].word) }) {
                left.unread.append(words)
                return nil
            }
            let name = Self.name(words)
            guard let next = find(words, name, isFolder: isFolder, mayBeHow: said.isDoubtful || said.isAvoiding, among: inside, &left) else {
                if name.isEmpty || name.allSatisfy(Self.generic.contains), !isFolder {
                    isGeneric = true
                    // «Non mettere niente in banca»; «senza cambiare i nomi».
                    if ["niente", "nulla", "nothing"].contains(first.word), !first.endsClause {
                        words = words.dropFirst()
                    } else {
                        left.unread.append(words.dropFirst())
                        words = Self.after(words, taking: 1)
                    }
                    continue
                }
                if said.isAvoiding, !isFolder, name.allSatisfy(Self.avoidable.contains) {
                    isAvoided = true
                    words = Self.after(words, taking: name.count)
                    continue
                }
                // «Senza fretta», «lasciando i nomi originali»; but «senza le bollette» leaves out what is not found there.
                if said.isDoubtful, !isFolder, !isDefinite || name.contains(where: Self.generic.contains) {
                    left.unread.append(words)
                    return nil
                }
                let raw = words.prefix(max(name.count, 1)).map(\.raw).joined(separator: " ")
                return name.isEmpty ? .missing("") : .unknownException(raw)
            }
            isNamed = true
            let rest = Self.after(words, taking: next)
            if rest.isEmpty, words.startIndex + next < words.endIndex { left.unread.append(words[(words.startIndex + next)...]) }
            words = rest
        }
        if isNamed || isAvoided || said.isDoubtful || said.needsFolder || isGeneric && !said.mustName { return nil }
        return .missing("")
    }

    /// How many words of `words` name something, now left alone; nil when nothing does.
    private func find(_ words: ArraySlice<Token>, _ name: [String], isFolder: Bool, mayBeHow: Bool, among inside: [[Item]], _ left: inout Left) -> Int? {
        guard let first = words.first, !name.isEmpty else { return nil }
        let said = words.map(\.word)
        var most = 0
        var found: [(Int, [String])] = []
        // «Senza fretta» is no file «Fretta e furia.txt».
        let isCommon = mayBeHow && name.count == 1 && Self.common.contains(name[0])
        // Whichever has more of the words said, by its whole name or by how it begins: «progetto» for «Progetto Alfa», «banca intesa» for
        // «Banca Intesa 2023» and not «Banca». As many in two: both.
        for (index, items) in inside.enumerated() {
            for item in items where item.isFolder || !isFolder {
                let whole = item.called.filter { said.starts(with: $0) }.map(\.count).max() ?? 0
                let length = max(whole, item.called[0].starts(with: name) && (item.isFolder || !isCommon) ? name.count : 0)
                guard length > 0, length >= most else { continue }
                if length > most { (most, found) = (length, []) }
                found.append((index, item.path))
            }
        }
        // «La cartella banca popolare», where only «Banca» is: not that one.
        if most > 0, most < name.count, Self.kinds[first.word] == nil, !name[most...].allSatisfy(Self.trailing.contains) { return nil }
        found.forEach { left.leave($0.1, of: $0.0) }
        // The folder of a task itself: «riordina i download e i documenti ma non i documenti».
        if name.count == 1, let place = FolderSentence.places[name[0]] {
            let held = left.tasks.indices.filter { NamedFolder(place).holds(left.tasks[$0].folder) }
            left.dropped.formUnion(held)
            if !held.isEmpty { return 1 }
        }
        let isLonger = !found.isEmpty && most > 1
        if !isFolder, !isLonger, let endings = Self.endings(first.word) {
            for index in left.tasks.indices {
                left.tasks[index].except.endings.formUnion(endings)
                left.name(first.raw, of: index)
            }
            return max(most, 1)
        }
        if !found.isEmpty { return most }
        // Another of the six is not touched anyway.
        if name.count == 1, FolderSentence.places[name[0]] != nil { return 1 }
        let itself = left.tasks.indices.filter { index in left.tasks[index].folder.path.last.map { TextNormalizer.words($0) == name } ?? false }
        left.dropped.formUnion(itself)
        return itself.isEmpty ? nil : name.count
    }

    private func isNamedAnywhere(_ words: ArraySlice<Token>, among inside: [[Item]]) -> Bool {
        let there = inside.flatMap(\.self)
        return words.indices.contains { index in
            Self.length(words[index...], isDefinite: index > words.startIndex && Self.definite.contains(words[index - 1].word), among: there) > 0
        }
    }

    /// `words` begin with the whole name of something there.
    private static func isWhole(_ words: ArraySlice<Token>, among inside: [[Item]]) -> Bool {
        let said = words.map(\.word)
        return inside.contains { $0.contains { said.starts(with: $0.called[0]) } }
    }

    private static func endings(_ word: String) -> Set<String>? { kinds[word] ?? (word.hasSuffix("s") ? kinds[String(word.dropLast())] : nil) }

    /// «I pdf», "the photos".
    static func isKind(_ word: String) -> Bool { endings(word) != nil }

    // MARK: - Words

    /// Up to «e», a comma or the end.
    private static func separator(in words: ArraySlice<Token>) -> Int {
        for index in words.indices {
            if joining.contains(words[index].word) { return index }
            if words[index].endsClause { return index + 1 }
        }
        return words.endIndex
    }

    /// The words that may be the name, where nothing on the disk tells.
    private static func name(_ words: ArraySlice<Token>) -> [String] {
        let whole = words[words.startIndex..<max(separator(in: words), words.startIndex)]
        let end = whole.dropFirst().firstIndex { FolderSentence.goingOn.contains($0.word) || folderWords.contains($0.word) } ?? whole.endIndex
        return whole[..<end].map(\.word)
    }

    /// The next thing of the list, after `count` words of this one. Empty: the sentence goes on with how to work.
    private static func after(_ words: ArraySlice<Token>, taking count: Int) -> ArraySlice<Token> {
        var index = words.startIndex + count
        if index > words.startIndex, index <= words.endIndex, words[index - 1].endsClause { return words[index...] }
        while index < words.endIndex {
            if joining.contains(words[index].word) { return words[(index + 1)...] }
            if FolderSentence.breaking.contains(words[index].word) { return [] }
            if words[index].endsClause { return words[(index + 1)...] }
            index += 1
        }
        return []
    }

    /// «La cartella banca», "the Banca folder"; not «una cartella nuova», «altre cartelle».
    private static func namesFolder(_ words: ArraySlice<Token>) -> Bool {
        words.indices.contains { index in
            folderWords.contains(words[index].word) && !plural.contains(words[index].word)
                && words[max(words.startIndex, index - 2)..<index].allSatisfy { !FolderSentence.indefinite.contains($0.word) }
        }
    }

    static let plural: Set<String> = ["cartelle", "sottocartelle", "folders", "subfolders", "directories"]
    static let folderWords = FolderSentence.folder.union(plural)
    private static let joining: Set<String> = ["e", "ed", "and", "o", "od", "or", "ne", "nor"]
    private static let leading: Set<String> = FolderSentence.articles.union(FolderSentence.mine).union(FolderSentence.locating).union(FolderSentence.on).union(FolderSentence.of).union(joining).union([
        "quella", "quello", "quelle", "quelli", "quel", "quei", "questa", "questo", "queste", "questi", "tutto", "tutta", "tutti", "tutte", "qualsiasi", "ogni", "anche", "neanche", "nemmeno", "che", "c", "sta", "sono", "si", "trova", "per", "da",
        "all", "every", "any", "anything", "everything", "whatever", "what", "that", "those", "these", "this", "is", "are", "s", "also", "either", "even", "file", "files", "con", "with", "anzi",
    ])
    private static let whatever: Set<String> = ["anything", "everything", "whatever", "tutto"]
    private static let definite: Set<String> = ["il", "lo", "la", "i", "gli", "le", "l", "quella", "quello", "quelle", "quelli", "quel", "quei", "the", "those", "that", "these", "this", "my", "mio", "mia", "miei", "mie"]
    /// After a name, no part of it: «la cartella banca invece», "Banca must (not be touched)".
    private static let trailing: Set<String> = [
        "invece", "pure", "proprio", "stavolta", "oggi", "ora", "adesso", "grazie", "intera", "intero", "tutta", "tutto", "completamente", "assolutamente", "mia", "mio", "nostra", "deve", "devono", "dovrebbe", "va", "vanno", "e", "ed", "sempre", "mai",
        "please", "thanks", "though", "too", "itself", "today", "now", "entirely", "completely", "either", "anyway", "must", "should", "has", "have", "needs", "is", "are", "at", "for",
    ]
    /// They name nothing: «senza cambiare i nomi», "but don't rename anything else".
    private static let generic: Set<String> = [
        "nulla", "niente", "altro", "altri", "altre", "resto", "nome", "nomi", "stesso", "stessa", "stessi", "stesse", "originale", "originali", "contenuto", "contenuti", "estensione", "estensioni", "struttura", "tipo", "data", "date", "ordine",
        "nothing", "else", "rest", "same", "name", "names", "original", "content", "contents", "extension", "extensions", "structure", "it", "them",
    ]

    /// «Evitando i doppioni»: how to work.
    private static let avoidable: Set<String> = ["doppioni", "doppione", "duplicati", "duplicate", "duplicates", "confusione", "confusion", "errori", "errors", "mistakes"]

    /// How the files of a kind end.
    private static let kinds: [String: Set<String>] = {
        let pictures: Set<String> = ["jpg", "jpeg", "png", "heic", "heif", "gif", "tif", "tiff", "webp", "bmp", "dng", "cr2", "cr3", "nef", "arw", "raw", "svg"]
        let videos: Set<String> = ["mov", "mp4", "m4v", "avi", "mkv", "webm", "mpg", "mpeg", "wmv"]
        let songs: Set<String> = ["mp3", "m4a", "wav", "aif", "aiff", "flac", "aac", "ogg", "wma", "opus"]
        let word: Set<String> = ["doc", "docx", "docm", "odt", "rtf"]
        let excel: Set<String> = ["xls", "xlsx", "xlsm", "numbers", "ods", "csv", "tsv"]
        let slides: Set<String> = ["ppt", "pptx", "key", "odp"]
        let texts: Set<String> = ["txt", "md", "markdown", "rtf"]
        let archives: Set<String> = ["zip", "rar", "7z", "tar", "gz", "tgz", "bz2", "xz"]
        var kinds: [String: Set<String>] = [:]
        func name(_ words: [String], _ endings: Set<String>) { words.forEach { kinds[$0] = endings } }
        name(["foto", "fotografie", "fotografia", "immagini", "immagine", "photos", "photo", "pictures", "picture", "images", "image", "screenshot", "screenshots", "schermate"], pictures)
        name(["video", "videos", "filmati", "filmato", "film", "movies", "movie"], videos)
        name(["musica", "canzoni", "canzone", "brani", "audio", "music", "songs", "song"], songs)
        name(["word"], word)
        name(["excel", "fogli", "spreadsheets"], excel)
        name(["powerpoint", "presentazioni", "presentations", "slides"], slides)
        name(["archivi", "archives", "zip"], archives)
        name(["documenti", "documento", "documents", "document"], word.union(excel).union(slides).union(texts).union(["pdf", "pages"]))
        name(["installer", "installers", "dmg"], ["dmg", "pkg", "iso"])
        name(["testi", "texts"], texts)
        for ending in pictures.union(videos).union(songs).union(word).union(excel).union(slides).union(texts).union(archives).union(["pdf", "epub", "pkg", "psd", "ai", "pages", "json", "xml", "html"]) where kinds[ending] == nil { kinds[ending] = [ending] }
        kinds["jpg"] = ["jpg", "jpeg"]
        kinds["jpeg"] = kinds["jpg"]
        return kinds
    }()
}
