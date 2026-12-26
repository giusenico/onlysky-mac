// OnlySkyCore — "chiudi Safari": the owner's own order to close the app in front, by name.
//
// The gate confirms ⌘Q because it closes an app. When the sentence itself orders that and names that app, the confirmation asks
// again for what was just said. This file only answers whether it does. Any doubt — a negation, a condition, a time, a correction,
// words told or dictated, something of the app rather than the app, anything said before the order or later in the task — is a no,
// and the gate asks as always. It reads the owner's sentence and the name of the app in front, never the screen.
import Foundation
import OnlySkyContract

enum QuitRequest {
    /// True if `context.utterance` starts by ordering to close the app in front, by name or as "the app" / "this app": alone or in a
    /// list of apps ("chiudi Safari, Note e Musica"), and the owner said nothing else for the task since.
    static func names(_ context: GateContext, policy: SafetyPolicy) -> Bool {
        let front = realNames(context)
        let said = TextNormalizer.words(context.utterance)
        guard !context.hasLaterWords, !front.isEmpty, said.allSatisfy({ !doubts.contains($0) }),
              !said.indices.contains(where: { OpenMicFilter.starts(said[$0...], withAnyOf: laterPhrases) || isInFigures(said[$0...]) }),
              !context.utterance.contains(where: EverydayTables.quotes.contains),
              // "Chiudi Chrome, Note è aperta": as a normalised word "è" would be the "e" of a list.
              !context.utterance.contains(#/(^|[^\p{L}])([èÈ]|[eE]['’](?=\s))(?!\p{L})/#) else { return false }
        // Greetings, OnlySky's name and soft words may stand alone before the order ("ok, ciao OnlySky, chiudi…").
        guard let clauses = sentences(context.utterance).lazy.map({ $0.drop { isEmptyTalk($0) } }).first(where: { !$0.isEmpty }),
              let first = clauses.first, let order = orderedObject(first) else { return false }
        // "Chiudi Safari?" is not sure of it, "mi chiudi Safari?" asks.
        let asked = order.asked || said.indices.contains { OpenMicFilter.starts(said[$0...], withAnyOf: polite) }
        guard asked || !context.utterance.contains("?") else { return false }
        if isFrontApp(order.object, afterArticle: order.endsWithArticle) { return true }
        var thing = Thing(order.object, afterArticle: order.endsWithArticle)
        if thing.isApp(front, bundleID: context.bundleID, policy: policy) { return true }
        // From one known app to the next. "Apri Safari", "torna a Note", "tutto" end the list.
        for clause in clauses.dropFirst() {
            guard thing.isKnownApp else { return false }
            thing = Thing(clause[...])
            if thing.isKnownApp, thing.isApp(front, bundleID: context.bundleID, policy: policy) { return true }
        }
        return false
    }

    /// The same for the app in front, and `utterance` orders nothing else: ⌘Q is all there is to do. Finder does not close.
    static func isWhole(_ utterance: String, front: UISnapshot) -> Bool {
        let parts = sentences(utterance).map { $0.filter { !isEmptyTalk($0) } }.filter { !$0.isEmpty }
        return parts.count == 1 && parts[0].count == 1 && front.bundleID != "com.apple.finder"
            && names(GateContext(utterance: utterance, appName: front.appName, bundleID: front.bundleID), policy: SafetyPolicy())
    }

    /// An app is what `utterance` first orders to close, whichever is in front, or everything.
    static func isOrder(_ utterance: String) -> Bool {
        guard let clause = sentences(utterance).joined().first(where: { !isEmptyTalk($0) }), let order = orderedObject(clause) else { return false }
        let thing = Thing(order.object, afterArticle: order.endsWithArticle)
        return isFrontApp(order.object, afterArticle: order.endsWithArticle) || thing.isKnownApp || thing.isWholeLibrary || ["tutto", "everything"].contains(thing.name)
    }

    // MARK: - The order

    /// Close or quit, as an order; `infinitive` only after "puoi", "vorrei" and the like.
    private static let orders = OpenMicTables.longestFirst(["chiudi", "chiudimi", "termina", "quit", "close", "exit", "terminate"] + leaving("esci")
        + ["exit out of", "exit from", "quit out of", "close out of"])
    private static let infinitives = OpenMicTables.longestFirst(["chiudere"] + leaving("uscire"))
    private static func leaving(_ verb: String) -> [String] { ["da", "dal", "dalla", "dallo", "dall"].map { "\(verb) \($0)" } }
    private static let wishes = OpenMicTables.longestFirst([
        "vorrei", "voglio", "devi", "dovresti", "i want to", "i would like to", "i d like to", "you should", "you must", "you have to", "you need to",
    ])
    private static let polite = OpenMicTables.longestFirst(["per favore", "per piacere", "please"])

    /// Anywhere in what was said, these leave a doubt: not, unless, when, rather, "he said", "write", at five.
    private static let doubts: Set<String> = Set([
        "non", "no", "mai", "senza", "nessuna", "nessun", "nessuno", "neanche", "nemmeno", "tranne", "eccetto", "salvo", "meno", "invece",
        "not", "don", "doesn", "never", "without", "except", "unless", "instead", "but",
        "se", "quando", "appena", "dopo", "prima", "finche", "mentre", "tra", "fra", "qualora", "poiche", "if", "when", "whenever", "after", "before", "until", "once", "while", "later",
        "anzi", "cioe", "intendevo", "volevo", "aspetta", "annulla", "ferma", "fermati", "lascia", "basta", "wait", "actually", "rather", "mean", "cancel", "stop",
        "detto", "dice", "dicono", "diceva", "disse", "chiesto", "scritto", "said", "says", "told",
        "fa", "risposto", "ripete", "dico", "dicevo",
        "scrivi", "scrivere", "scrivimi", "digita", "digitare", "detta", "manda", "mandagli", "mandale", "rispondi", "digli", "dille", "type", "write", "reply", "send", "tell",
        "alle", "ore", "minuti", "minuto", "mezzogiorno", "mezzanotte", "entro", "volta", "finito", "finita", "soon", "minutes", "hours", "at",
        // "T" is what is left of "can't", "won't", "isn't".
        "t", "dont", "cant", "wont", "cannot", "neither", "nor", "none", "nobody", "nothing", "till", "til", "because", "since", "provided",
        "meant", "wanted", "hold", "leave", "enough", "forget", "nevermind", "scratch", "undo",
        "say", "saying", "asked", "asks", "wrote", "written", "replied", "answered", "repeats", "quote",
        "typing", "writing", "dictate", "answer", "respond", "text",
        "hour", "minute", "noon", "midnight", "by", "finished", "done",
        "hang", "nah", "nope", "seconds", "secondi", "evening", "overnight", "shortly", "save", "salva", "following",
        "scherzo", "scherzavo", "ripensandoci", "kidding", "joking", "thought", "thoughts",
        "lunedi", "martedi", "mercoledi", "giovedi", "venerdi", "sabato", "domenica", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday",
    ]).union(OpenMicTables.timeWords)
    /// "Tra un attimo", said after the order: "in" alone is also a place.
    private static let laterPhrases = OpenMicTables.longestFirst(["in a", "in an", "in one", "in half", "in about", "in two", "in five", "in ten"]
        + ["three", "four", "six", "seven", "eight", "nine", "fifteen", "twenty", "thirty", "forty", "fifty", "sixty"].map { "in \($0)" })
    /// "In 20".
    private static func isInFigures(_ words: ArraySlice<String>) -> Bool { words.first == "in" && words.dropFirst().first?.allSatisfy(\.isNumber) == true }

    /// `EverydayTables.fillers` with the English twins of "subito", "un attimo", "mi".
    private static let fillers = OpenMicTables.longestFirst(EverydayTables.fillers.map { $0.joined(separator: " ") } + [
        "right now", "right away", "immediately", "for me", "for now", "for a moment", "for a second", "for a sec",
    ])
    fileprivate static let appNouns = EverydayTables.appNouns.union(["application"])

    /// What the clause orders to close, if that is all it starts with; `asked`: as a favour ("puoi", "mi"); `endsWithArticle`:
    /// "esci dalla…".
    private static func orderedObject(_ clause: [String]) -> (object: ArraySlice<String>, asked: Bool, endsWithArticle: Bool)? {
        let stripped = withoutLead(clause)
        var rest = stripped.rest
        var wished = stripped.modal
        if let wish = wishes.first(where: { rest.starts(with: $0) }) {
            rest = rest.dropFirst(wish.count)
            wished = true
        }
        guard let verb = (orders + (wished ? infinitives : [])).first(where: { rest.starts(with: $0) }) else { return nil }
        return (rest.dropFirst(verb.count), wished || stripped.clitic || stripped.polite, verb.count == 2 && verb[1] != "da")
    }

    /// "Ok", "ciao OnlySky", "per favore": nothing is said yet.
    private static func isEmptyTalk(_ clause: [String]) -> Bool {
        withoutLead(clause).rest.isEmpty
    }

    /// What comes before the order. «So esci pure da Slack»: "so" there is a misheard "sì" or "su"; "lo so, chiudi…" is not.
    /// «Nel senso chiudi subito Spotify».
    private static func withoutLead(_ clause: [String]) -> OpenMicFilter.Stripped {
        var stripped = OpenMicFilter.stripRequestPrefixes(clause[...], OpenMicTables.easedPrefixes)
        while let lead = [["si"], ["so"], ["nel", "senso"], ["yes"], ["yeah"], ["yep"]].first(where: { stripped.rest.starts(with: $0) }) {
            stripped = OpenMicFilter.stripRequestPrefixes(stripped.rest.dropFirst(lead.count), OpenMicTables.easedPrefixes)
        }
        return stripped
    }

    /// The sentences, each cut at commas and "e"; as normalised words, a word said twice counts once. "Poi" ends one: what follows
    /// is another request. Not cut at ":" ("scrivi: chiudi Safari").
    private static func sentences(_ utterance: String) -> [[[String]]] {
        utterance.split(whereSeparator: { ";.!?…".contains($0) }).flatMap { sentence in
            let clauses = sentence.split(separator: ",").map { TextNormalizer.words(String($0)) }
            var parts: [[[String]]] = [[]]
            for words in clauses {
                for (index, piece) in words.split(omittingEmptySubsequences: false, whereSeparator: { ["poi", "then"].contains($0) }).enumerated() {
                    if index > 0 { parts.append([]) }
                    parts[parts.count - 1] += piece.split(whereSeparator: { ["e", "ed", "and"].contains($0) }).map { words in
                        words.reduce(into: [String]()) { if $0.last != $1 { $0.append($1) } }
                    }
                }
            }
            return parts.filter { !$0.isEmpty }
        }
    }

    // MARK: - The thing closed

    /// "L'app", "questa app", "this app" and nothing else: the one in front.
    private static func isFrontApp(_ object: ArraySlice<String>, afterArticle: Bool) -> Bool {
        let words = withoutFillers(object)
        if afterArticle, words.count == 1, let noun = words.first { return appNouns.contains(noun) }
        guard words.count == 2, let first = words.first, let noun = words.last else { return false }
        return ["l", "questa", "quest", "the", "this"].contains(first) && appNouns.contains(noun)
    }

    private static func withoutFillers(_ object: ArraySlice<String>) -> ArraySlice<String> {
        var words = object
        while let filler = fillers.first(where: { words.starts(with: $0) }) { words = words.dropFirst(filler.count) }
        while let filler = fillers.first(where: { words.count >= $0.count && words.suffix($0.count).elementsEqual($0) }) { words = words.dropLast(filler.count) }
        return words
    }

    private struct Thing {
        private(set) var name = ""
        private(set) var hasArticle = false
        private var article = ""
        /// "L'app …", "the … app".
        private(set) var isCalledApp = false
        /// "Le app di …", "the … apps".
        private(set) var isKind = false

        /// The whole object must be a name, with an article, "app" and words that carry nothing: whatever else is said is about
        /// something else ("la finestra di Safari", "Safari tra dieci minuti").
        init(_ object: ArraySlice<String>, afterArticle: Bool = false) {
            var words = QuitRequest.withoutFillers(object)
            hasArticle = afterArticle
            let plural = words.drop { ["tutte", "le", "varie"].contains($0) }
            if plural.startIndex > words.startIndex, let noun = plural.first, noun == "app" || noun == "applicazioni", plural.dropFirst().first == "di" {
                isKind = true
                name = plural.dropFirst(2).joined(separator: " ")
                return
            }
            let apps = words.drop { ["all", "the", "various"].contains($0) }
            if apps.startIndex > words.startIndex, apps.count > 1, let noun = apps.last, noun == "apps" || noun == "applications" {
                isKind = true
                name = apps.dropLast().joined(separator: " ")
                return
            }
            if let first = words.first, ["il", "lo", "la", "l", "i", "gli", "le", "the"].contains(first) {
                hasArticle = true
                article = first
                words = words.dropFirst()
            }
            if let first = words.first, words.count > 1, QuitRequest.appNouns.contains(first) {
                isCalledApp = true
                words = words.dropFirst()
            } else if hasArticle, words.count > 1, let last = words.last, last == "app" || last == "application" {
                isCalledApp = true
                words = words.dropLast()
            }
            name = words.joined(separator: " ")
        }

        func isApp(_ front: Set<String>, bundleID: String, policy: SafetyPolicy) -> Bool {
            // "Chiudi finestra" is never an app, whatever the one in front is called.
            guard !name.isEmpty, !GrammarTables.openRefusedWords.contains(name) else { return false }
            if isKind, let ids = Self.kinds[name]?(policy), SafetyPolicy.matches(bundleID, anyOf: ids) { return true }
            // "Chiudi le note", "chiudi la foto": what is in the app, perhaps.
            if hasArticle, !isCalledApp, Self.contentNames.contains(name), !isWholeLibrary { return false }
            return front.contains(QuitRequest.realName(spoken: name))
        }

        /// "Chiudi le foto", "chiudi le note", "chiudi la musica": all of them is the app that shows them. These apps keep everything by
        /// themselves, so nothing is lost by closing them (no second question). "La foto" is one.
        var isWholeLibrary: Bool { Self.libraries[name].map { $0 == article } ?? false }
        private static let libraries = ["foto": "le", "note": "le", "mappe": "le", "musica": "la", "promemoria": "i", "contatti": "i", "podcast": "i", "libri": "i"]
            .merging(["photos", "notes", "maps", "music", "reminders", "contacts", "podcasts", "books"].map { ($0, "the") }) { own, _ in own }

        /// Core's tables have it as an app: not a website, not any word ("tutto", "la scheda"), nor what an app shows ("la foto").
        var isKnownApp: Bool {
            if hasArticle, !isCalledApp, Self.contentNames.contains(name) { return false }
            return (isKind && Self.kinds[name] != nil) || GrammarTables.appAliases[name] != nil || EverydayTables.spokenNames[name] != nil
        }

        /// Kinds that the policy's own lists tell. For the others only the app's name counts ("le app di musica" is Music).
        private static let kinds: [String: @Sendable (SafetyPolicy) -> Set<String>] = [
            "messaggistica": { $0.messagingBundleIDs }, "chat": { $0.messagingBundleIDs },
            "messaging": { $0.messagingBundleIDs }, "posta": { $0.mailBundleIDs }, "mail": { $0.mailBundleIDs }, "email": { $0.mailBundleIDs },
        ]
        /// Names of apps that, after an article, are also what those apps show.
        private static let contentNames: Set<String> = [
            "note", "notes", "foto", "photos", "musica", "music", "mail", "messaggi", "messages", "contatti", "contacts", "promemoria", "reminders", "libri", "books", "podcast",
            "podcasts", "anteprima", "preview", "mappe", "maps", "pages", "numbers", "word", "impostazioni", "settings",
        ]
    }

    // MARK: - Names

    /// One name for an app, however it is spoken or shown: Core's tables, else the name as it is.
    fileprivate static func realName(spoken name: String) -> String {
        TextNormalizer.normalize(GrammarTables.appAliases[name] ?? EverydayTables.spokenNames[name] ?? name)
    }

    /// The app in front, by every name it goes by. Visual Studio Code calls itself "Code".
    private static func realNames(_ context: GateContext) -> Set<String> {
        if SafetyPolicy.matches(context.bundleID, anyOf: ["com.microsoft.VSCode"]) { return [realName(spoken: "visual studio code")] }
        return Set(([context.appName] + context.appNames).map { realName(spoken: TextNormalizer.normalize($0)) }).subtracting([""])
    }
}
