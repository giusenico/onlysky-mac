// OnlySkyCore — the instant commands in English (see `EnglishTables`). Italian and English are always active together; English has its
// own rules here because its orders are built with other means: a verb and a particle that may stand apart ("pull my calendar up"), the
// app before the noun ("a new Chrome window"), an ask that leaves the verb as it is ("could you open…").
//
// "Open", "start", "go to", "type" are nouns, adjectives and manners of speaking as well. So a name Core does not know is taken only
// when it is written as a name, and every verb has its own list of things it does not open.
import Foundation
import OnlySkyContract

enum EnglishCommands {
    struct Found {
        let actions: [Action]
        /// Only a computer can be meant, whoever hears it.
        let isCertain: Bool
    }

    /// What `request` orders, if all of it is one instant command.
    static func command(_ request: EnglishRequest) -> Found? {
        guard !request.text.isEmpty else { return nil }
        let written = UtteranceTokens(request.text)
        guard let first = written.words.first?.text, !InstantGrammar.isStop(written.words.map(\.text), whileRunning: false) else { return nil }
        if EnglishTyping.verbs.contains(first) {
            // "Now type hello" is said to people; what was asked for ends before the courtesy, what was ordered keeps every word.
            guard request.isAsked, !request.isLoose else { return nil }
            return EnglishTyping.text(written).map { Found(actions: [.type(element: nil, text: $0)], isCertain: true) }
        }
        if let found = command(written, request) { return found }
        let bare = UtteranceTokens(UtteranceCursor(request.text).rest(without: EnglishSpeech.inside))
        return bare.words.count < written.words.count ? command(bare, request) : nil
    }

    private static func command(_ tokens: UtteranceTokens, _ request: EnglishRequest) -> Found? {
        let words = tokens.words.map(\.text)
        guard !words.isEmpty, words.joined(separator: " ").count <= InstantGrammar.maxCommandLength else { return nil }
        if let found = fixed(words) { return allows(request, words) ? found : nil }
        if let steady = SteadyScroll.start(words) { return Found(actions: [steady.step], isCertain: false) }
        if let found = scroll(words) { return !request.isLoose || request.isAsked || words[0].hasPrefix("scroll") || words.contains("scrolling") ? found : nil }
        if let sound = SoundPhrases.key(words) { return Found(actions: [sound.action], isCertain: false) }
        if let keys = KeyPhrases.pressed(words) { return !request.isLoose || request.isAsked || keys.hasModifiers ? Found(actions: keys.actions, isCertain: keys.isCertain) : nil }
        let phrase = words.joined(separator: " ")
        if let actions = EditPhrases.everyday[phrase] ?? PagePhrases.everyday[phrase] ?? EditPhrases.deletion(words) { return Found(actions: actions, isCertain: false) }
        return newWindow(tokens, words, request) ?? open(tokens, words, request)
    }

    // MARK: - Fixed phrases

    private static func fixed(_ words: [String]) -> Found? {
        let phrase = words.joined(separator: " ")
        if let actions = EnglishTables.certain[phrase] ?? MacPhrases.english.certain[phrase] { return Found(actions: actions, isCertain: true) }
        return (EnglishTables.everyday[phrase] ?? MacPhrases.english.everyday[phrase]).map { Found(actions: $0, isCertain: false) }
    }

    /// The words around the phrase leave no doubt that it is for the Mac.
    private static func allows(_ request: EnglishRequest, _ words: [String]) -> Bool {
        if request.isPlain { return true }
        guard words.count > 1 || EnglishTables.clearSingleWords.contains(words[0]) else { return false }
        if !request.isLoose { return true }
        return !EnglishTables.keyVerbs.contains(words[0]) && !EnglishTables.screenWords.isDisjoint(with: words)
    }

    // MARK: - Scrolling

    /// "Scroll down a bit", "scroll a little further down", "scroll the page down", "scroll down three times", "go down a bit".
    private static func scroll(_ words: [String]) -> Found? {
        if let start = EnglishTables.keepScrolling.first(where: { words.starts(with: $0) }) {
            return moved(words.dropFirst(start.count), needsDirection: false).map { Found(actions: $0, isCertain: false) }
        }
        if let first = words.first, EnglishTables.scrollVerbs.contains([first]) {
            return moved(words.dropFirst(), needsDirection: false).map { Found(actions: $0, isCertain: true) }
        }
        guard let first = words.first, EnglishTables.goVerbs.contains([first]), words.count > 1 else { return nil }
        // "Go down a bit"; "go left" and "go right" are ways to walk.
        guard let actions = moved(words.dropFirst(), needsDirection: true), case .scroll(let direction, _, _)? = actions.first, direction == .down || direction == .up else { return nil }
        return Found(actions: actions, isCertain: first == "go" && !words.contains("page"))
    }

    private static func moved(_ words: ArraySlice<String>, needsDirection: Bool) -> [Action]? {
        var before = words
        var after: ArraySlice<String> = []
        var direction = ScrollDirection.down
        let found = words.indices.lazy.compactMap { index in
            EnglishTables.directions.first { words[index...].starts(with: $0.words) }.map { (index, $0) }
        }.first
        if let (index, spoken) = found {
            (before, after, direction) = (words[..<index], words[(index + spoken.words.count)...], spoken.direction)
        } else if needsDirection {
            return nil
        }
        if let thing = EnglishTables.scrolledThings.first(where: { before.starts(with: $0) }) {
            before = before.dropFirst(thing.count)
        } else if let thing = EnglishTables.scrolledThings.first(where: { after.starts(with: $0) }) {
            after = after.dropFirst(thing.count)
        }
        // "Scroll back up"; "scroll back" alone does not say where.
        if before.first == "back" {
            guard found != nil else { return nil }
            before = before.dropFirst()
        }
        guard before.isEmpty || after.isEmpty, let amount = scrollAmount(before.isEmpty ? after : before), amount > 0 else { return nil }
        return [.scroll(direction, amount: min(amount, InstantGrammar.maxScrollAmount))]
    }

    private static func scrollAmount(_ words: ArraySlice<String>) -> Int? {
        if words.isEmpty { return InstantGrammar.defaultScrollAmount }
        let phrase = words.joined(separator: " ")
        if EnglishTables.smallAmounts.contains(phrase) { return InstantGrammar.defaultScrollAmount }
        if EnglishTables.largeAmounts.contains(phrase) { return GrammarTables.largeScrollAmount }
        var rest = words
        if let first = rest.first, first == "by" || first == "another" { rest = rest.dropFirst() }
        let counted = rest.last.map(EnglishTables.countNouns.contains) ?? false
        if counted { rest = rest.dropLast() }
        if rest.count > 1, rest.last == "more" { rest = rest.dropLast() }
        let number = rest.joined(separator: " ")
        if let count = EnglishTables.countPhrases[number] { return counted || ["once", "twice"].contains(number) ? count : nil }
        if let count = EnglishTables.numbers[number] { return count }
        if counted, let count = EnglishTables.soundAlikeNumbers[number] { return count }
        guard rest.count == 1, !number.isEmpty, number.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        return Int(number) ?? Int.max
    }

    // MARK: - A window or a tab in an app

    /// "Open a new Chrome window", "new Safari tab", "open another tab in my Chrome".
    private static func newWindow(_ tokens: UtteranceTokens, _ words: [String], _ request: EnglishRequest) -> Found? {
        var index = 0
        if EnglishTables.windowMakers.contains(words[0]) {
            index += 1
            if index < words.count, ["up", "me"].contains(words[index]) { index += 1 }
        }
        let determiners = words[index...].prefix(while: EnglishTables.windowDeterminers.contains)
        // "New Finder window" alone; "a Finder window" needs its verb.
        guard !determiners.isEmpty, index > 0 || determiners.contains("new") else { return nil }
        index += determiners.count
        guard let noun = words[index...].firstIndex(where: { ["window", "tab"].contains($0) }) else { return nil }
        let shortcut = Action.key(KeyChord(modifiers: [.cmd], key: words[noun] == "tab" ? "t" : "n"))
        let after = words[(noun + 1)...]
        if noun > index {
            guard after.isEmpty, let app = alias(words[index..<noun].joined(separator: " ")) else { return nil }
            return Found(actions: [.open(app: app), shortcut], isCertain: true)
        }
        guard let preposition = after.first, EnglishTables.windowPrepositions.contains(preposition), after.count > 1, tokens.words[noun + 1].endsToken else { return nil }
        guard let app = name(tokens, from: noun + 2, .open, request), GrammarTables.newInAppRefusedWords.isDisjoint(with: words[(noun + 2)...]) || InstantGrammar.isKnownName(app.name) else { return nil }
        return Found(actions: [.open(app: app.name), shortcut], isCertain: true)
    }

    // MARK: - Opening apps

    private static func open(_ tokens: UtteranceTokens, _ words: [String], _ request: EnglishRequest) -> Found? {
        for (phrase, verb) in EnglishTables.openVerbs where words.starts(with: phrase) && words.count > phrase.count && tokens.words[phrase.count - 1].endsToken {
            let splits = verb == .show && phrase.count == 1
            var end = words.count
            if splits || verb == .open, let ending = EnglishTables.splitEndings.first(where: { words.count > phrase.count + $0.count && words.suffix($0.count).elementsEqual($0) }) {
                // "Open Safari up", never "open Safari to the front".
                guard splits || ending == ["up"] else { continue }
                end -= ending.count
            } else if splits {
                continue
            }
            guard let app = name(tokens, from: phrase.count, to: end, verb, request) else { continue }
            return Found(actions: [.open(app: app.name)], isCertain: app.isCertain)
        }
        return nil
    }

    /// The app named by the words from `start` on, or nil if that is not plainly an app after `verb`.
    private static func name(_ tokens: UtteranceTokens, from start: Int, to end: Int? = nil, _ verb: EnglishTables.OpenVerb, _ request: EnglishRequest) -> (name: String, isCertain: Bool)? {
        let end = end ?? tokens.words.count
        guard start < end, tokens.words[start - 1].endsToken, tokens.words[end - 1].endsToken else { return nil }
        let range = tokens.tokenRanges[tokens.words[start].token].lowerBound..<tokens.tokenRanges[tokens.words[end - 1].token].upperBound
        var written = InstantGrammar.trimTrailingPunctuation(tokens.original[range].split(whereSeparator: \.isWhitespace).map(String.init))
        // URLs, paths, a second clause.
        guard !written.contains(where: { $0.contains(where: { "./:@\\,;?!".contains($0) }) }) else { return nil }
        let article = written.count > 1 ? TextNormalizer.words(written[0]).first.flatMap { EnglishTables.nameArticles.contains($0) ? $0 : nil } : nil
        if article != nil { written.removeFirst() }
        let spoken = TextNormalizer.words(written.joined(separator: " ")).joined(separator: " ")
        if let site = site(spoken, article: article), verb != .start { return (site, verb == .open || verb == .change) }
        // "The App Store" is a name, "the store app" is not one.
        if alias(spoken) == nil, let called = calledApp(written) {
            guard article != "a", article != "an", let app = called.isEmpty ? nil : knownOrWritten(called) else { return nil }
            return (app, verb != .go)
        }
        if EnglishTables.mailWords.contains(spoken) { return (article == nil || article == "my") && verb != .start && verb != .go ? ("Mail", verb == .open) : nil }
        if let app = alias(spoken) { return isMeant(spoken, article: article, verb, request).map { (app, $0) } }
        guard article == nil, verb == .open || verb == .change, !request.isLoose else { return nil }
        // After a pause it may be who is called.
        guard !(request.isAsked && tokens.endsClause(afterWord: start - 1)), let app = unknown(written, spoken, verb, request) else { return nil }
        return (app, true)
    }

    /// "YouTube", "the YouTube website".
    private static func site(_ spoken: String, article: String?) -> String? {
        let words = spoken.split(separator: " ")
        if let noun = words.last, words.count > 1, KnownSites.siteNouns.contains(String(noun)) { return KnownSites.name(words.dropLast().joined(separator: " ")) }
        return article == nil && GrammarTables.appAliases[spoken] == nil ? KnownSites.name(spoken) : nil
    }

    /// Whether the known name `spoken` is opened by `verb`: nil if it is not, true if nothing else can be meant.
    private static func isMeant(_ spoken: String, article: String?, _ verb: EnglishTables.OpenVerb, _ request: EnglishRequest) -> Bool? {
        // The name of software and nothing else, or more words than people put together by chance.
        let isSoftware = GrammarTables.softwareNames.contains(spoken) || (spoken.contains(" ") && EnglishTables.names[spoken] == nil)
        switch verb {
        case .open:
            guard !EnglishTables.tableThings.contains(spoken) || (article == nil && !request.isLoose) else { return nil }
            return true
        case .change: return true
        case .show: return EnglishTables.shownThings.contains(spoken) ? nil : isSoftware
        case .start: return isSoftware ? true : EnglishTables.startable.contains(spoken) ? false : nil
        case .go: return isSoftware ? false : nil
        }
    }

    /// A name Core does not know: written as a name, or a word or two of an utterance that has no capitals at all ("open blender").
    private static func unknown(_ written: [String], _ spoken: String, _ verb: EnglishTables.OpenVerb, _ request: EnglishRequest) -> String? {
        let words = spoken.split(separator: " ").map(String.init)
        guard !words.isEmpty, words.count <= GrammarTables.maxAppNameWords, !words.contains(where: isNoName) else { return nil }
        if InstantGrammar.isWrittenAsName(written) { return clean(written).joined(separator: " ") }
        // One word with a capital somewhere is a name too ("iTerm", "macOS").
        let hasCapitals = written.contains { $0.dropFirst().contains(where: \.isUppercase) }
        guard hasCapitals || (request.isPlain && verb == .open && words.count <= 2 && request.text == request.text.lowercased()) else { return nil }
        return clean(written).map { $0 == $0.lowercased() ? $0.prefix(1).uppercased() + $0.dropFirst() : $0 }.joined(separator: " ")
    }

    private static func isNoName(_ word: String) -> Bool {
        EnglishTables.refusedNameWords.contains(word) || GrammarTables.openRefusedWords.contains(word) || GrammarTables.newInAppRefusedWords.contains(word) && !GrammarTables.websiteNames.contains(word)
            || OpenMicTables.givenNames.contains(word) || OpenMicTables.houseWords.contains(word) || EverydayTables.fillerWords.contains(word)
    }

    /// "Notes app", "app called Blender", "application Notes" → the words of the name; empty for "app" alone, nil without the noun.
    private static func calledApp(_ written: [String]) -> [String]? {
        let words = written.map { TextNormalizer.words($0).joined(separator: " ") }
        guard let first = words.first, let last = words.last else { return nil }
        if EnglishTables.appNouns.contains(first) {
            let rest = written.dropFirst()
            return Array(words.count > 2 && EnglishTables.calledWords.contains(words[1]) ? rest.dropFirst() : rest)
        }
        return EnglishTables.appNouns.contains(last) ? Array(written.dropLast()) : nil
    }

    private static func knownOrWritten(_ written: [String]) -> String? {
        let words = TextNormalizer.words(written.joined(separator: " "))
        if let app = alias(words.joined(separator: " ")) { return app }
        guard words.count <= GrammarTables.maxAppNameWords, InstantGrammar.isWrittenAsName(written), !words.contains(where: isNoName) else { return nil }
        return clean(written).joined(separator: " ")
    }

    static func alias(_ spoken: String) -> String? {
        GrammarTables.appAliases[spoken] ?? EverydayTables.spokenNames[spoken] ?? EnglishTables.names[spoken]
    }

    private static func clean(_ written: [String]) -> [String] {
        written.map { $0.trimmingCharacters(in: .punctuationCharacters.union(.symbols)) }.filter { !$0.isEmpty }
    }
}
