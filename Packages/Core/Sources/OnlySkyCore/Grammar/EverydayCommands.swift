// OnlySkyCore — instant commands as people say them: with words that carry nothing around and inside ("ciao,
// aprimi un attimo Notion"), as asks ("mi apri…", "puoi aprirmi…", "riesci ad aprire…"), with a window or a tab in an app
// ("mi apri una nuova finestra su Safari").
//
// The same words are said to people, so this level takes less than the plain one: apps and what is on a screen, never the
// phrases that also move a person ("scendi subito", "torna indietro", "taglia pure"). A name Core does not know is taken only
// after "mi" or "puoi", written as a name ("aprimi un attimo Clade"). `isPlainCommand` tells the two levels apart.
import OnlySkyContract

extension InstantGrammar {
    func everydayMatch(_ utterance: String) -> [Action]? {
        var cursor = UtteranceCursor(utterance)
        let opening = cursor.takeOpening()
        let command = UtteranceTokens(cursor.rest(without: EverydayTables.fillers))
        let words = command.words.map(\.text)
        let phrase = words.joined(separator: " ")
        guard let first = words.first, phrase.count <= Self.maxCommandLength else { return nil }
        if let actions = opening.modal ? MacPhrases.italian.asked[phrase] ?? EditPhrases.asked[phrase] ?? PagePhrases.asked[phrase]
            : MacPhrases.italian.everyday[phrase] ?? EditPhrases.everyday[phrase] ?? PagePhrases.everyday[phrase] { return actions }
        // «Fine riga»: "fine" is not a courtesy there.
        let whole = Self.stripFillers(cursor.texts)
        if !opening.modal, let actions = EditPhrases.everyday[whole.joined(separator: " ")] { return actions }
        if let actions = EditPhrases.deletion(words, asked: opening.modal) { return actions }
        if let sound = SoundPhrases.key(words, asked: opening.modal) { return [sound.action] }
        if let scroll = SteadyScroll.start(words) { return [scroll.step] }
        // «Adesso premi invio» is said to people; a shortcut is not.
        if let keys = KeyPhrases.pressed(words, asked: opening.modal), opening.modal || opening.clitic || keys.hasModifiers || words == whole { return keys.actions }

        // «Vai su YouTube», and on an app whose name is no word of every day.
        if let go = (opening.modal ? KnownSites.goAfterModal : KnownSites.goVerbs).first(where: { words.starts(with: $0) }), let name = Self.site(command, from: go.count) {
            return [.open(app: name)]
        }
        if let (nameStart, firstPerson) = Self.openVerb(command, words, opening) {
            // Someone who serves the speaker is asked: any app. Otherwise only names that are surely software.
            let asked = (firstPerson || opening.modal || opening.clitic) && !opening.eased
            if let new = Self.newWindow(words, from: nameStart) { return newWindowActions(new, command, asked: asked) }
            return (everydayApp(command, from: nameStart, asked: asked) ?? Self.site(command, from: nameStart)).map { [.open(app: $0)] }
        }
        guard !opening.modal, !opening.clitic else { return nil }
        if let new = Self.newWindow(words, from: 0), new.isNew { return newWindowActions(new, command, asked: false) }
        if words.count > 1, !EverydayTables.keyVerbs.contains(first), !EverydayTables.screenNouns.isDisjoint(with: words),
           let fixed = GrammarTables.fixedPhrases[phrase] { return fixed }
        return EverydayTables.scrollVerbs.contains(first) ? matchScroll(words) : nil
    }

    /// The index of the first word after "apri" and the like, in the form that the opening allows.
    private static func openVerb(_ command: UtteranceTokens, _ words: [String], _ opening: UtteranceCursor.Opening) -> (Int, firstPerson: Bool)? {
        for phrase in opening.modal ? EverydayTables.switchAfterModal : EverydayTables.switchPhrases
        where words.starts(with: phrase) && command.words[phrase.count - 1].endsToken { return (phrase.count, false) }
        // English has its own rules (`EnglishCommands`): one form for all, and other things that "open" does.
        guard command.words[0].endsToken, words[0] != "open", words[0] != "launch", let forms = EverydayTables.openForms[words[0]] else { return nil }
        let allowed = forms.contains { form in
            switch form {
            case .plain, .firstPerson: return !opening.modal && !opening.clitic
            case .afterModal: return opening.modal
            case .afterClitic: return opening.clitic && !opening.modal
            }
        }
        return allowed ? (1, forms == [.firstPerson]) : nil
    }

    // MARK: - A window or a tab

    private struct NewWindow {
        /// "n" or "t", with ⌘.
        let key: String
        /// "Nuova", not just "una": enough without an app ("mi apri una finestra?" is about the room).
        let isNew: Bool
        /// The first word of the app's name; nil when nothing follows.
        let nameStart: Int?
        /// "Del terminale".
        let hasArticle: Bool
    }

    /// "Una finestra su …", "una nuova scheda in …", "un'altra finestra di …", from word `start`.
    private static func newWindow(_ words: [String], from start: Int) -> NewWindow? {
        var index = start
        var isNew = false
        func word() -> String? { index < words.count ? words[index] : nil }
        if let article = word(), EverydayTables.newArticles.contains(article) { index += 1 }
        if let other = word(), EverydayTables.otherWords.contains(other) { index += 1 }
        if let new = word(), EverydayTables.newWords.contains(new) { (index, isNew) = (index + 1, true) }
        guard let noun = word(), let key = EverydayTables.newNouns[noun] else { return nil }
        index += 1
        if !isNew, let new = word(), EverydayTables.newWords.contains(new) { (index, isNew) = (index + 1, true) }
        guard let preposition = word() else { return NewWindow(key: key, isNew: isNew, nameStart: nil, hasArticle: false) }
        let joined = EverydayTables.inTheWords.contains(preposition)
        guard joined || EverydayTables.inWords.contains(preposition), index + 1 < words.count else { return nil }
        return NewWindow(key: key, isNew: isNew, nameStart: index + 1, hasArticle: joined)
    }

    private func newWindowActions(_ new: NewWindow, _ command: UtteranceTokens, asked: Bool) -> [Action]? {
        let shortcut = Action.key(KeyChord(modifiers: [.cmd], key: new.key))
        guard let nameStart = new.nameStart else { return new.isNew ? [shortcut] : nil }
        return everydayApp(command, from: nameStart, asked: asked && !new.hasArticle).map { [.open(app: $0), shortcut] }
    }

    // MARK: - Names

    /// The website, or the software, named by everything from word `start` on, in one breath ("vai su, YouTube è acceso").
    private static func site(_ command: UtteranceTokens, from start: Int) -> String? {
        guard start > 0, start < command.words.count, command.words[start - 1].endsToken, !command.endsClause(afterWord: start - 1) else { return nil }
        let name = command.words[start...].map(\.text).joined(separator: " ")
        return KnownSites.name(name) ?? (GrammarTables.softwareNames.contains(name) ? GrammarTables.appAliases[name] : nil)
    }

    /// The app named by everything from word `start` on. `asked`: any name written as one; otherwise only known software.
    private func everydayApp(_ command: UtteranceTokens, from start: Int, asked: Bool) -> String? {
        guard start < command.words.count, start == 0 || command.words[start - 1].endsToken else { return nil }
        let tokens = Self.trimTrailingPunctuation(command.originalText(fromWord: start).split(whereSeparator: \.isWhitespace).map(String.init))
        let original = tokens.joined(separator: " ")
        guard !original.contains(where: { "./:@\\,;".contains($0) }) else { return nil }
        if let name = Self.calledApp(tokens) { return Self.appCalled(name) }
        let words = TextNormalizer.words(original)
        let article = words.count > 1 && GrammarTables.articles.contains(words[0])
        let name = (article ? words.dropFirst() : words[...]).joined(separator: " ")
        if let app = GrammarTables.appAliases[name] ?? EverydayTables.spokenNames[name] {
            return asked || !EverydayTables.tableThings.contains(name) ? app : nil
        }
        // "Aprimi un attimo, Marco": after a pause it may be who is called.
        guard asked, !article, start > 0, !command.endsClause(afterWord: start - 1), words.count <= GrammarTables.maxAppNameWords,
              !words.contains(where: Self.isNoAppName), Self.isWrittenAsName(tokens) else { return nil }
        return tokens.map { $0.trimmingCharacters(in: .punctuationCharacters.union(.symbols)) }.joined(separator: " ")
    }

    /// Words that are not part of an app's name after "mi apri": things, websites (the planner can go there), people, private windows.
    private static func isNoAppName(_ word: String) -> Bool {
        GrammarTables.openRefusedWords.contains(word) || GrammarTables.newInAppRefusedWords.contains(word) || OpenMicTables.givenNames.contains(word)
            || OpenMicTables.houseWords.contains(word) || EverydayTables.demonstratives.contains(word)
    }
}

// MARK: - Cursor

/// Reads an utterance from the left, whole tokens at a time.
struct UtteranceCursor {
    /// What stood before the command.
    struct Opening {
        /// "Puoi", "can you".
        var modal = false
        /// "Mi" ("mi apri…").
        var clitic = false
        /// Words that people use with each other too ("ma", "invece", "riesci ad"): see `OpenMicTables.easedPrefixes`.
        var eased = false
    }

    let tokens: UtteranceTokens
    let texts: [String]
    var index = 0

    init(_ utterance: String) {
        tokens = UtteranceTokens(utterance)
        texts = tokens.words.map(\.text)
    }

    var isAtEnd: Bool { index >= texts.count }

    /// Moves past the first of `phrases` found here, if it ends a token.
    @discardableResult
    mutating func take(_ phrases: [[String]]) -> Bool {
        guard let end = Self.end(of: phrases, in: tokens, at: index) else { return false }
        index = end
        return true
    }

    mutating func skip(_ phrases: [[String]]) {
        while take(phrases) {}
    }

    /// Greetings, politeness, OnlySky's name, soft words, "puoi", "mi".
    mutating func takeOpening() -> Opening {
        var opening = Opening()
        while !isAtEnd {
            // "Mi senti?".
            if texts[index...].starts(with: ["mi", "senti"]) { break }
            if let prefix = OpenMicTables.easedPrefixes.first(where: { $0.words.first == texts[index] && Self.end(of: [$0.words], in: tokens, at: index) != nil }) {
                take([prefix.words])
                switch prefix.kind {
                case .modal: opening.modal = true
                case .clitic: opening.clitic = true
                case .soft where !OpenMicTables.requestPrefixes.contains(where: { $0.words == prefix.words }): opening.eased = true
                case .soft, .polite, .named, .greeting: break
                }
            } else if take(EverydayTables.looseModals) {
                opening.modal = true
                opening.eased = true
            } else if !((opening.modal || opening.clitic) && take(EverydayTables.fillers)) {
                break
            }
        }
        return opening
    }

    /// What is left, as written, without `fillers` (lowercase ones: "Ora" may be a name). A pause after a dropped one stays: "un
    /// attimo, Marco" → ", Marco".
    func rest(without fillers: [[String]]) -> String {
        var kept: [String] = []
        var at = index
        while at < tokens.words.count {
            let end = Self.end(of: fillers, in: tokens, at: at)
            if let end, !kept.isEmpty, Self.isLowercase(tokens, at..<end) {
                if tokens.endsClause(afterWord: end - 1), let last = kept.last, !",.;:!?".contains(last.last ?? ",") { kept[kept.count - 1] = last + "," }
                at = end
            } else {
                let token = tokens.words[at].token
                kept.append(String(tokens.original[tokens.tokenRanges[token]]))
                while at < tokens.words.count, tokens.words[at].token == token { at += 1 }
            }
        }
        return kept.joined(separator: " ")
    }

    /// The end of the first of `phrases` found at word `index`, from the start of a token to the end of one.
    static func end(of phrases: [[String]], in tokens: UtteranceTokens, at index: Int) -> Int? {
        guard index < tokens.words.count, index == 0 || tokens.words[index - 1].endsToken else { return nil }
        let word = tokens.words[index].text
        // The first word alone rules out nearly every phrase.
        for phrase in phrases where phrase.first == word && index + phrase.count <= tokens.words.count {
            guard tokens.words[index + phrase.count - 1].endsToken, zip(tokens.words[index...], phrase).allSatisfy({ $0.text == $1 }) else { continue }
            return index + phrase.count
        }
        return nil
    }

    static func isLowercase(_ tokens: UtteranceTokens, _ words: Range<Int>) -> Bool {
        words.allSatisfy { !tokens.original[tokens.tokenRanges[tokens.words[$0].token]].contains(where: \.isUppercase) }
    }
}
