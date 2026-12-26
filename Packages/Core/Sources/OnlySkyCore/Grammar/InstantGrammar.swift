// OnlySkyCore — instant commands, Italian and English, resolved with no model (level 1).
//
// Matching is on the whole utterance after normalisation: a longer sentence that merely contains a
// command never matches ("puoi scorrere giù finché trovi il prezzo" → nil). Politeness words at either
// end ("per favore", "please", "ok") are ignored. "scrivi …"/"type …" keep the original text. "apri una nuova
// scheda in Safari" brings the app to the front, then presses the shortcut there. Everyday forms ("mi apri un attimo
// Claude?") are in `EverydayCommands.swift`, web searches in `WebSearch.swift`.
import Foundation
import OnlySkyContract

public struct InstantGrammar: Sendable {
    static let maxScrollAmount = ActionParser.maxScrollAmount
    static let defaultScrollAmount = ActionParser.defaultScrollAmount
    /// Fixed commands are short: a normalised utterance longer than this is never one.
    static let maxCommandLength = 120
    /// Dictated text longer than this is left to the executor (the same cap as the DSL's `type`).
    static let maxTypedLength = ActionParser.maxTypeLength

    public init() {}

    /// The actions for `utterance` if it is, as a whole, an instant command, plain or as people say it ("aprimi un attimo Notion", "mi apri una nuova finestra su Safari"); otherwise nil. It says what the sentence means, not whom it is for.
    public func match(_ utterance: String) -> [Action]? {
        if let plain = plainMatch(utterance) { return plain }
        // «È muto» says how he is: without its accent it would be «e muto», one more order.
        if let first = utterance.first(where: \.isLetter), "èÈ".contains(first) { return nil }
        return everydayMatch(utterance) ?? EnglishCommands.command(EnglishRequest(utterance))?.actions
    }

    /// True for an instant command with nothing but politeness around it ("apri Safari", "ok, scorri giù per favore"): certain
    /// for whoever hears it. A command that `match` takes and this does not ("ora apri un attimo Safari") may be said to a
    /// person, for example about another computer: with no conversation open the addressee is still to be checked.
    public func isPlainCommand(_ utterance: String) -> Bool {
        plainMatch(utterance) != nil
    }

    /// What `match` found takes away a whole text: nobody else must have been meant.
    public static func deletesAll(_ actions: [Action]) -> Bool { actions == EditPhrases.deleteAll }

    private func plainMatch(_ utterance: String) -> [Action]? {
        let analysis = UtteranceTokens(utterance)
        guard !analysis.words.isEmpty else { return nil }

        // "scrivi …" / "digita …" / "type …": the verb decides; the text is kept as spoken.
        if let verbEnd = analysis.verbEnd(Self.typeVerbs) {
            return matchType(analysis, verbEnd: verbEnd)
        }
        if let verbEnd = analysis.verbEnd(Self.englishTypeVerbs) {
            return EnglishTyping.text(analysis, from: verbEnd - 1).map { [.type(element: nil, text: $0)] }
        }

        let core = Self.stripFillers(analysis.words.map(\.text))
        guard !core.isEmpty, core.joined(separator: " ").count <= Self.maxCommandLength else { return nil }
        if Self.isStop(core, whileRunning: false) || OnlySkyName.isWhole(core) { return nil }
        if let fixed = GrammarTables.fixedPhrases[core.joined(separator: " ")] { return fixed }
        if let scroll = SteadyScroll.order(core) { return [scroll.step] }
        if let scroll = matchScroll(core) { return scroll }
        if let keys = KeyPhrases.pressed(core), keys.isCertain { return keys.actions }
        if let nameStart = analysis.verbEnd(GrammarTables.newTabInApp) {
            return matchNew(analysis, nameStart: nameStart, key: "t")
        }
        if let nameStart = analysis.verbEnd(GrammarTables.newWindowInApp) {
            return matchNew(analysis, nameStart: nameStart, key: "n")
        }
        if let nameStart = analysis.verbEnd(GrammarTables.openVerbs) {
            if analysis.words[nameStart - 1].text == "a", nameStart < analysis.words.count, Self.isErrand(analysis.words[nameStart].text) { return nil }
            return appName(analysis, from: nameStart).map { [.open(app: $0)] }
        }
        let english = EnglishRequest(utterance)
        guard english.isPlain, let found = EnglishCommands.command(english), found.isCertain else { return nil }
        return found.actions
    }

    /// True if the whole utterance is a stop phrase ("fermati", "stop", "basta", "basta così", "stop stop").
    /// "non fermarti" or "stop motion tutorial" are not stops. Same as `isStop(_:whileRunning: false)`.
    public func isStop(_ utterance: String) -> Bool {
        isStop(utterance, whileRunning: false)
    }

    /// As `isStop(_:)`; while a task is running "annulla" and "cancel" also stop it (when idle "annulla"
    /// is the Undo command).
    public func isStop(_ utterance: String, whileRunning: Bool) -> Bool {
        let core = Self.stripFillers(TextNormalizer.words(utterance))
        return Self.isStop(core, whileRunning: whileRunning) || Self.isEnglishStop(core, whileRunning: whileRunning)
    }

    /// Of a stop: «ferma tutto», "stop everything". What goes on in the background too, whatever runs in front.
    public func stopsEverything(_ utterance: String) -> Bool {
        isStop(utterance, whileRunning: true) && TextNormalizer.words(utterance).contains { $0 == "tutto" || $0 == "everything" }
    }

    /// The sound, or a scroll that goes on: said to people as well, and without a verb («volume al 30», «prossima canzone»).
    func isAboutSoundOrScroll(_ utterance: String) -> Bool {
        SteadyScroll.start(utterance) != nil || match(utterance).map { $0.count == 1 && SoundKey($0[0]) != nil } == true
    }

    // MARK: - Stop

    /// "Can you stop", "that's enough", "no, stop that".
    private static func isEnglishStop(_ core: [String], whileRunning: Bool) -> Bool {
        var rest = core[...]
        while let lead = EnglishTables.stopLeads.first(where: { rest.starts(with: $0) }) { rest = rest.dropFirst(lead.count) }
        rest = stripFillers(Array(rest))[...]
        func stops(_ words: ArraySlice<String>) -> Bool {
            let phrase = words.joined(separator: " ")
            return EnglishTables.stopPhrases.contains(phrase) || (whileRunning && EnglishTables.runningStopPhrases.contains(phrase)) || (rest.count < core.count && isStop(Array(words), whileRunning: whileRunning))
        }
        return stops(rest) || (rest.last == "now" && stops(rest.dropLast()))
    }

    static func isStop(_ core: [String], whileRunning: Bool) -> Bool {
        guard !core.isEmpty else { return false }
        if GrammarTables.stopPhrases.contains(core.joined(separator: " ")) { return true }
        return core.allSatisfy {
            GrammarTables.stopWords.contains($0) || (whileRunning && GrammarTables.runningStopWords.contains($0))
        }
    }

    // MARK: - Fillers

    static func stripFillers(_ words: [String]) -> [String] {
        var words = words[...]
        var changed = true
        while changed, !words.isEmpty {
            changed = false
            for filler in GrammarTables.leadingFillers where words.starts(with: filler) {
                words = words.dropFirst(filler.count)
                changed = true
                break
            }
            for filler in GrammarTables.trailingFillers where words.count >= filler.count && words.suffix(filler.count).elementsEqual(filler) {
                words = words.dropLast(filler.count)
                changed = true
                break
            }
        }
        return Array(words)
    }

    // MARK: - Typing

    private static let typeVerbs: [[String]] = GrammarTables.typeVerbsItalian.map { [$0] }
    private static let englishTypeVerbs: [[String]] = EnglishTyping.verbs.map { [$0] }

    private func matchType(_ analysis: UtteranceTokens, verbEnd: Int) -> [Action]? {
        var text = analysis.originalText(afterWord: verbEnd - 1)
        let quoted = analysis.original[analysis.tokenRanges[analysis.words[verbEnd - 1].token]].hasSuffix(":") ? text : ItalianTyping.quoted(text)
        text = (quoted ?? text).trimmingCharacters(in: .whitespacesAndNewlines)
        while let first = text.unicodeScalars.first, ":;,.-–—".unicodeScalars.contains(first) {
            text.unicodeScalars.removeFirst()
            text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !text.isEmpty, text.count <= Self.maxTypedLength else { return nil }

        let words = TextNormalizer.words(text)
        if let first = words.first {
            if quoted == nil {
                if GrammarTables.typeRefusedFirstWords.contains(first) ? !ItalianTyping.takesLeave(words) : ItalianTyping.describes(text) { return nil }
                let padded = " " + words.joined(separator: " ") + " "
                if GrammarTables.typeRefusedPrefixes.contains(where: { padded.hasPrefix(" \($0) ") }) { return nil }
            }
            if Self.chainsInstruction(text, words: words) { return nil }
        }
        return [.type(element: nil, text: text)]
    }

    /// "ciao e vai a capo", "hello and hit enter", "ciao, poi invia", "ciao. Invia": a conjunction or a
    /// clause break followed by an imperative verb is a second instruction, not text to type.
    private static func chainsInstruction(_ text: String, words: [String]) -> Bool {
        for (conjunction, next) in zip(words, words.dropFirst())
        where GrammarTables.typeChainConjunctions.contains(conjunction) && GrammarTables.typeChainFollowers.contains(next) {
            return true
        }
        let clauses = text.split(whereSeparator: { ",;:.!?".contains($0) }).dropFirst()
        return clauses.contains { clause in
            TextNormalizer.words(String(clause)).first.map(GrammarTables.typeChainFollowers.contains) ?? false
        }
    }

    // MARK: - Scrolling

    func matchScroll(_ core: [String]) -> [Action]? {
        for (phrase, direction) in GrammarTables.scrollPhrases where core.starts(with: phrase) {
            guard let amount = Self.scrollAmount(Array(core.dropFirst(phrase.count))), amount > 0 else { continue }
            return [.scroll(direction, amount: min(amount, Self.maxScrollAmount))]
        }
        return nil
    }

    /// The amount spoken after a scroll phrase, or nil if the words are not an amount.
    static func scrollAmount(_ words: [String]) -> Int? {
        if words.isEmpty { return defaultScrollAmount }
        let joined = words.joined(separator: " ")
        if GrammarTables.smallAmountPhrases.contains(joined) { return defaultScrollAmount }
        if GrammarTables.largeAmountPhrases.contains(joined) { return GrammarTables.largeScrollAmount }
        var rest = words[...]
        if let first = rest.first, GrammarTables.amountLeadWords.contains(first) { rest = rest.dropFirst() }
        if let last = rest.last, GrammarTables.amountTrailWords.contains(last) { rest = rest.dropLast() }
        guard rest.count == 1, let word = rest.first else { return nil }
        if let value = GrammarTables.numberWords[word] { return value }
        guard word.allSatisfy(\.isASCII), word.allSatisfy(\.isNumber) else { return nil }
        return Int(word) ?? Int.max
    }

    // MARK: - Opening apps

    /// "apri una nuova scheda in Safari", "new window in Chrome": the app, then ⌘T or ⌘N.
    private func matchNew(_ analysis: UtteranceTokens, nameStart: Int, key: String) -> [Action]? {
        guard let app = appName(analysis, from: nameStart),
              GrammarTables.newInAppRefusedWords.isDisjoint(with: analysis.words[nameStart...].map(\.text))
                || GrammarTables.appAliases.values.contains(app) else { return nil }
        return [.open(app: app), .key(KeyChord(modifiers: [.cmd], key: key))]
    }

    /// The app named by everything from word `start` on, or nil if that is not plainly an app's name.
    private func appName(_ analysis: UtteranceTokens, from start: Int) -> String? {
        var tokens = analysis.originalText(afterWord: start - 1)
            .split(whereSeparator: \.isWhitespace)
            .map(String.init)
        tokens = Self.trimTrailingPunctuation(tokens)
        // Trailing politeness ("apri safari per favore").
        var changed = true
        while changed {
            changed = false
            for filler in GrammarTables.trailingFillers where tokens.count > filler.count {
                let tail = tokens.suffix(filler.count).map(TextNormalizer.normalize)
                if tail.elementsEqual(filler) {
                    tokens.removeLast(filler.count)
                    tokens = Self.trimTrailingPunctuation(tokens)
                    changed = true
                }
            }
        }
        let original = tokens.joined(separator: " ")
        // URLs, paths, addresses, or a second clause ("apri Safari, cerca meteo"): not an app name.
        if original.contains(where: { "./:@\\,;".contains($0) }) { return nil }

        let words = TextNormalizer.words(original)
        guard !words.isEmpty else { return nil }
        if let app = GrammarTables.appAliases[words.joined(separator: " ")] { return app }
        if let name = Self.calledApp(tokens) { return Self.appCalled(name) }
        if let first = words.first, GrammarTables.articles.contains(first) {
            return GrammarTables.appAliases[words.dropFirst().joined(separator: " ")]
        }
        if words.contains(where: { GrammarTables.openRefusedWords.contains($0) }) { return nil }
        guard words.count <= GrammarTables.maxAppNameWords else { return nil }
        // "apri pure": words that carry nothing are not a name; nor is "apri bocca". "Apri subito Safari" is Safari, now.
        if tokens.contains(where: Self.isNoName) {
            let rest = words.filter { !EverydayTables.fillerWords.contains($0) }.joined(separator: " ")
            return GrammarTables.softwareNames.contains(rest) ? GrammarTables.appAliases[rest] : nil
        }

        let name = tokens
            .map { $0.trimmingCharacters(in: .punctuationCharacters.union(.symbols)) }
            .filter { !$0.isEmpty }
            .map(Self.capitalizedIfLowercase)
            .joined(separator: " ")
        return name.isEmpty ? nil : name
    }

    /// "L'app meteo", "l'applicazione Note", "the weather app" → the words of the name; nil for anything else.
    static func calledApp(_ tokens: [String]) -> [String]? {
        guard let first = tokens.first, let last = tokens.last, tokens.count > 1 else { return nil }
        let opening = TextNormalizer.words(first)
        if opening.count == 2, opening[0] == "l", EverydayTables.appNouns.contains(opening[1]) { return Array(tokens.dropFirst()) }
        guard opening == ["the"], TextNormalizer.words(last) == ["app"], tokens.count > 2 else { return nil }
        return Array(tokens.dropFirst().dropLast())
    }

    /// The app of that name: one Core knows, or one written as a name. "L'app giusta", "l'app della banca" are not names.
    static func appCalled(_ tokens: [String]) -> String? {
        let words = TextNormalizer.words(tokens.joined(separator: " "))
        let name = words.joined(separator: " ")
        if let app = GrammarTables.appAliases[name] ?? EverydayTables.spokenNames[name] { return app }
        guard words.count <= GrammarTables.maxAppNameWords, isWrittenAsName(tokens),
              !words.contains(where: { GrammarTables.openRefusedWords.contains($0) || OpenMicTables.givenNames.contains($0) }) else { return nil }
        return tokens.map { $0.trimmingCharacters(in: .punctuationCharacters.union(.symbols)) }.joined(separator: " ")
    }

    /// Every word has a capital or a figure first.
    static func isWrittenAsName(_ tokens: [String]) -> Bool {
        tokens.allSatisfy { $0.first { $0.isLetter || $0.isNumber }.map { $0.isUppercase || $0.isNumber } ?? false }
    }

    /// "Passa a prendermi", "passa a casa", "passa a Marco": to a person.
    private static func isErrand(_ word: String) -> Bool {
        OpenMicFilter.isInfinitive(word) || OpenMicTables.placeWords.contains(word) || OpenMicTables.givenNames.contains(word)
    }

    private static func isNoName(_ token: String) -> Bool {
        let word = TextNormalizer.normalize(token)
        return token == token.lowercased() && (EverydayTables.fillerWords.contains(word) || OpenMicTables.houseWords.contains(word))
    }

    static func trimTrailingPunctuation(_ tokens: [String]) -> [String] {
        var tokens = tokens
        while let last = tokens.last {
            let trimmed = String(last.reversed().drop(while: { ".!?,;:…".contains($0) }).reversed())
            if trimmed.isEmpty {
                tokens.removeLast()
            } else {
                tokens[tokens.count - 1] = trimmed
                break
            }
        }
        return tokens
    }

    /// "safari" → "Safari"; a word that already has capitals ("iTerm", "VLC") is kept as spoken.
    private static func capitalizedIfLowercase(_ word: String) -> String {
        guard word == word.lowercased(), let first = word.first else { return word }
        return first.uppercased() + word.dropFirst()
    }
}

// MARK: - Utterance tokens

/// The utterance split into whitespace tokens (with their ranges in the original) and normalised words.
struct UtteranceTokens {
    struct Word {
        let text: String
        let token: Int
        let endsToken: Bool
    }

    let original: String
    let tokenRanges: [Range<String.Index>]
    let words: [Word]

    init(_ original: String) {
        self.original = original
        var ranges: [Range<String.Index>] = []
        var words: [Word] = []
        var index = original.startIndex
        while index < original.endIndex {
            while index < original.endIndex, original[index].isWhitespace { index = original.index(after: index) }
            guard index < original.endIndex else { break }
            let start = index
            while index < original.endIndex, !original[index].isWhitespace { index = original.index(after: index) }
            let normalized = TextNormalizer.words(String(original[start..<index]))
            guard !normalized.isEmpty else { continue }
            ranges.append(start..<index)
            for (offset, word) in normalized.enumerated() {
                words.append(Word(text: word, token: ranges.count - 1, endsToken: offset == normalized.count - 1))
            }
        }
        tokenRanges = ranges
        self.words = words
    }

    /// If the utterance starts (after politeness fillers) with one of `verbs`, the index of the first word
    /// after the verb. The verb must end on a token boundary.
    func verbEnd(_ verbs: [[String]]) -> Int? {
        let texts = words.map(\.text)
        var index = 0
        var skipped = true
        while skipped {
            skipped = false
            for filler in GrammarTables.leadingFillers where texts[index...].starts(with: filler) {
                index += filler.count
                skipped = true
                break
            }
        }
        for verb in verbs where texts[index...].starts(with: verb) {
            let end = index + verb.count
            if words[end - 1].endsToken { return end }
        }
        return nil
    }

    /// The original text from the token that holds word `wordIndex`, to the end.
    func originalText(fromWord wordIndex: Int) -> String {
        String(original[tokenRanges[words[wordIndex].token].lowerBound...])
    }

    /// True if punctuation that ends a clause follows word `wordIndex` ("lascia stare, apri…").
    func endsClause(afterWord wordIndex: Int) -> Bool {
        let token = words[wordIndex].token
        let end = token + 1 < tokenRanges.count ? tokenRanges[token + 1].lowerBound : original.endIndex
        return original[tokenRanges[token].lowerBound..<end].contains { ",.;:!?…–—".contains($0) }
    }

    /// The original text after the token that holds word `wordIndex`.
    func originalText(afterWord wordIndex: Int) -> String {
        String(original[tokenRanges[words[wordIndex].token].upperBound...])
    }
}
