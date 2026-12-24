// OnlySkyCore — the app that a sentence already needs while the rest of it is still being said: "apri Firefox e cerca…",
// "guarda subito su Slack se è…".
//
// It only finds the app, among those Core knows or the caller says are open: the answer may bring that app to the front and nothing
// else, before anybody knows how the sentence ends. Whom the sentence is for is `OpenMicFilter`'s to say. A name is taken when the
// words after it cannot belong to it: "apri Visual" waits for "Studio Code". What is dictated or quoted, a verb that writes ("scrivi
// su…": the text may be for the app in front), a negation or a condition is a no.
import Foundation
import OnlySkyContract

public struct LeadingOpen: Equatable, Sendable {
    /// As `Action.open` takes it.
    public let app: String
    /// The name is the last thing said so far: more of it may be coming.
    public let endsThere: Bool

    public init(app: String, endsThere: Bool) {
        self.app = app
        self.endsThere = endsThere
    }
}

extension InstantGrammar {
    /// The app `utterance` starts by asking for. `openApps`: names that count besides those Core knows.
    public func leadingOpen(_ utterance: String, openApps: [String] = []) -> LeadingOpen? {
        guard !utterance.contains(":"), !utterance.contains(where: EverydayTables.quotes.contains) else { return nil }
        let known = Dictionary(openApps.map { (TextNormalizer.normalize($0), $0) }, uniquingKeysWith: { first, _ in first })
        return ordered(utterance, known) ?? Self.placed(utterance, known) ?? Self.checked(utterance, known)
    }

    /// The browser is needed, whichever it is (the caller knows): "apri YouTube e…", "vai su Amazon e…", "guarda subito su internet se…", with
    /// more words after the place. A site only named ("vedi cosa dice wikipedia.org") may be in a mail: no.
    public func leadsToTheWeb(_ utterance: String) -> Bool {
        guard !utterance.contains(":"), !utterance.contains(where: EverydayTables.quotes.contains) else { return false }
        if Self.goesToSite(utterance) { return true }
        let stripped = OpenMicFilter.stripRequestPrefixes(TextNormalizer.words(utterance)[...], OpenMicTables.easedPrefixes)
        let words = OpenMicFilter.withoutLeadIns(stripped).rest
        guard let verb = words.first, Self.placeVerbs.contains(verb) else { return false }
        let object = words.dropFirst().drop { OpenMicTables.hereWords.contains($0) }
        guard let first = object.first, object.count > 1 else { return false }
        if Self.webItself.contains(first) || (Self.openVerbs.contains(verb) && GrammarTables.websiteNames.contains(first)) { return true }
        guard let place = object.prefix(Self.maxObjectWords + 1).firstIndex(where: Self.places.contains),
              object[..<place].allSatisfy({ !Self.breaks.contains($0) }) else { return false }
        let after = object[(place + 1)...]
        return after.count > 1 && after.first.map { GrammarTables.websiteNames.contains($0) || Self.webPlaces.contains($0) } == true
    }

    /// "Apri Firefox e…": the longest beginning that opens a known app.
    private func ordered(_ utterance: String, _ known: [String: String]) -> LeadingOpen? {
        let tokens = utterance.split(whereSeparator: \.isWhitespace)
        for count in stride(from: min(tokens.count, Self.maxLeadingWords), through: 2, by: -1) {
            let head = utterance[..<tokens[count - 1].endIndex]
            guard case .open(let app)? = match(String(head))?.first, let last = TextNormalizer.words(String(tokens[count - 1])).last else { continue }
            let isOpenNow = known[TextNormalizer.normalize(app)] != nil
            guard isOpenNow || (Self.isKnownName(app) && !EverydayTables.tableThings.contains(last)) else { continue }
            guard count < tokens.count else { return LeadingOpen(app: app, endsThere: true) }
            // "Apri Note spese": after an everyday word, the next one may go on with it.
            let next = TextNormalizer.words(String(tokens[count])).first ?? ""
            let isOver = head.last.map { ",.;!?…".contains($0) } == true || Self.goesOn.contains(next) || GrammarTables.softwareNames.contains(last)
            return isOver ? LeadingOpen(app: app, endsThere: false) : nil
        }
        return nil
    }

    /// "Guarda subito su Slack se…", "manda un messaggio su WhatsApp a…": the place named right after the order.
    private static func placed(_ utterance: String, _ known: [String: String]) -> LeadingOpen? {
        let stripped = OpenMicFilter.stripRequestPrefixes(TextNormalizer.words(utterance)[...], OpenMicTables.easedPrefixes)
        let words = OpenMicFilter.withoutLeadIns(stripped).rest
        guard let verb = words.first, placeVerbs.contains(verb) else { return nil }
        let object = words.dropFirst()
        guard let place = object.prefix(maxObjectWords + 1).firstIndex(where: places.contains),
              object[..<place].allSatisfy({ !breaks.contains($0) || ($0 == "a" && articleVerbs.contains(verb)) }) else { return nil }
        let after = object[(place + 1)...]
        for length in stride(from: min(after.count, GrammarTables.maxAppNameWords), through: 1, by: -1) {
            let name = after.prefix(length).joined(separator: " ")
            // "Vedi in note": a single everyday word is no app here.
            let app = length > 1 || GrammarTables.softwareNames.contains(name) ? GrammarTables.appAliases[name] : nil
            guard let app = app ?? known[name] else { continue }
            return LeadingOpen(app: app, endsThere: length == after.count)
        }
        return nil
    }

    /// "Check Slack for…", "look at my calendar and…": English names the app with no "on".
    private static func checked(_ utterance: String, _ known: [String: String]) -> LeadingOpen? {
        let words = TextNormalizer.words(EnglishRequest(utterance, trailing: .courtesy).text)[...]
        guard let verb = checkVerbs.first(where: { words.starts(with: $0) }) else { return nil }
        let object = words.dropFirst(verb.count).drop { $0 == "my" || $0 == "the" }
        for length in stride(from: min(object.count, GrammarTables.maxAppNameWords), through: 1, by: -1) {
            let name = object.prefix(length).joined(separator: " ")
            let app = length > 1 || GrammarTables.softwareNames.contains(name) ? GrammarTables.appAliases[name] : nil
            guard let app = app ?? known[name] else { continue }
            return LeadingOpen(app: app, endsThere: length == object.count)
        }
        return nil
    }

    /// "Go to YouTube and…", "search Amazon for…", "go on the internet and…": a site right after the verb, and something to do there.
    private static func goesToSite(_ utterance: String) -> Bool {
        let words = TextNormalizer.words(EnglishRequest(utterance, trailing: .courtesy).text)[...]
        guard let verb = siteVerbs.first(where: { words.starts(with: $0) }) else { return false }
        let object = words.dropFirst(verb.count).drop { $0 == "the" }
        guard let site = object.first, object.count > 1 else { return false }
        // Google Chrome is an app, "the email from Amazon" is not Amazon.
        return webItself.contains(site) || webPlaces.contains(site) || (GrammarTables.websiteNames.contains(site) && object.dropFirst().first != "chrome")
    }

    /// "Send a message on…": after these "a" is the English article.
    private static let articleVerbs: Set<String> = ["send", "find", "play", "show", "watch", "read", "open", "start", "launch", "look", "check", "see"]
    private static let checkVerbs = OpenMicTables.longestFirst(["check", "check on", "check in", "look at", "look in", "look on", "look inside", "look through", "go through", "search", "search in", "search through", "read"])
    private static let siteVerbs = OpenMicTables.longestFirst([
        "go to", "go on", "go onto", "go over to", "go back to", "jump to", "head to", "head over to", "hop on", "hop over to", "get on", "take me to", "switch to", "open", "open up", "launch", "pull up", "bring up", "load", "load up",
        "check", "look on", "look at", "search", "search on",
    ])
    private static let maxLeadingWords = 10
    private static let maxObjectWords = 8
    private static let goesOn: Set<String> = OpenMicTables.connectors.union(EverydayTables.sequels).union([
        "per", "cosi", "che", "perche", "su", "sul", "sulla", "in", "a", "al", "alla", "dove", "ma", "pero", "to", "so", "but", "then", "because", "where", "that", "which", "if", "when", "please",
    ])
    /// None that writes: what follows it may be the text.
    private static let placeVerbs: Set<String> = [
        "vai", "vieni", "vedi", "guarda", "guardami", "controlla", "controllami", "cerca", "cercami", "manda", "mandami", "leggi", "leggimi", "trova", "trovami", "mostra",
        "mostrami", "torna", "passa", "apri", "aprimi", "metti", "mettimi", "riproduci", "vedere", "guardare", "controllare", "cercare", "cercarmi", "mandare", "leggere", "leggermi",
        "trovare", "trovarmi", "mostrare", "mostrarmi", "andare", "tornare", "aprire", "aprirmi", "mettere", "mettermi", "cerchi", "mandi", "trovi", "mostri", "leggi", "controlli",
        "go", "look", "check", "search", "find", "open", "show", "play", "send", "read", "watch", "listen", "see", "avvia", "avviami", "avviare", "avviarmi", "lancia", "lanciami", "lanciare", "lanciarmi", "launch", "start",
    ]
    private static let places: Set<String> = ["su", "sul", "sullo", "sulla", "in", "dentro", "on"]
    private static let openVerbs: Set<String> = [
        "apri", "aprimi", "aprire", "aprirmi", "open", "avvia", "avviami", "avviare", "avviarmi", "lancia", "lanciami", "lanciare", "lanciarmi", "launch", "start",
    ]
    private static let webItself: Set<String> = ["online"]
    private static let webPlaces: Set<String> = ["internet", "web", "rete"]
    private static let breaks: Set<String> = [
        "non", "che", "a", "ad", "al", "allo", "alla", "ai", "agli", "alle", "se", "quando", "dove", "di", "del", "della", "con", "per", "e", "ed", "o", "ma", "poi", "not", "that", "to",
        "if", "when", "with", "for", "and", "or", "but",
    ]
}
