// OnlySkyCore — sentences that are plainly not over: the silence after one is waited for longer (`ContinuousListening.expectMore`).
//
// The mirror of `looksFinished` and `soundsWhole`, which shorten it. Nobody ends a request on «apri la» or "search for flights to", nor on
// a verb still without what it acts on. Only what cannot be the end counts: a sentence wrongly taken as unfinished answers late, one not
// recognised is cut no more than before. What a grammar takes as a whole command is never unfinished, but for a text to write, which may
// stop anywhere, and for «cerca» alone.
import Foundation
import OnlySkyContract

extension OpenMicFilter {
    /// The words so far cannot be the end of a request: the last one leans on a next one («apri la pagina di», "open Safari and"), the verb
    /// has nothing to act on yet («cerca su»), or the number may go on (`NumberPhrases.mayGoOn`). It decides only how long a silence is
    /// waited for, never what is done.
    public func isPlainlyUnfinished(_ transcript: String) -> Bool {
        let raw = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        let words = TextNormalizer.words(raw)
        guard let last = words.last else { return false }
        if NumberPhrases.mayGoOn(raw) { return true }
        let grammar = InstantGrammar()
        guard !grammar.isStop(raw, whileRunning: true) else { return false }
        // The find bar, or the beginning of «cerca… voli per Roma»: said far more often, and lost if it is cut.
        if !raw.hasSuffix("!"), Unfinished.searches.contains(Self.stripRequestPrefixes(words[...], OpenMicTables.easedPrefixes).rest.joined(separator: " ")) { return true }
        if let actions = grammar.match(raw), !actions.contains(where: { if case .type = $0 { true } else { false } }) { return false }
        let (isQuestion, isExclamation) = (raw.hasSuffix("?"), raw.hasSuffix("!"))
        if Unfinished.hesitations.contains(last) { return words.count > 1 }
        // Without the name and what only asks for it: «puoi», "please".
        let request = Self.stripRequestPrefixes(words[...], OpenMicTables.easedPrefixes).rest
        if !isQuestion, !isExclamation, Unfinished.lacksObject(request, in: words) { return true }
        return Unfinished.leans(on: last, of: words, request: request, raw: raw, isQuestion: isQuestion)
    }

    /// «Dov'è», «là»: with its accent it is not the little word that leans on a next one («e», «la»). Not «però», «perché»: they do.
    static func endsAccented(_ raw: String) -> Bool { lastWritten(raw).map { ["è", "é", "là", "dà", "sé", "sè"].contains($0.lowercased()) } == true }

    fileprivate static func lastWritten(_ raw: String) -> Substring? { raw.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).last }
}

private enum Unfinished {
    // MARK: A last word that leans on a next one

    static func leans(on last: String, of words: [String], request: ArraySlice<String>, raw: String, isQuestion: Bool) -> Bool {
        let before = words.dropLast()
        // Nor «LA», «Serie A» with their capitals.
        guard let previous = before.last, !letterLeads.contains(previous), !OpenMicFilter.endsAccented(raw),
              OpenMicFilter.lastWritten(raw)?.first?.isUppercase == false else { return false }
        if always.contains(last) { return true }
        if last == "all" { return raw.last.map("'’".contains) == true }
        if last == "una" { return !before.contains { $0.hasSuffix("ne") } }
        if possessives.contains(last) { return articles.contains(previous) && copulas.isDisjoint(with: words) }
        // «Di che?», «E poi?»: a question may be all in one of these.
        if isQuestion { return false }
        if goesOn.contains(last) { return true }
        if last == "poi" || last == "then" { return OpenMicTables.conjunctions.contains(previous) || previous == "ma" || previous == "but" }
        if last == "su" { return surfaceVerbs.contains(previous) }
        if last == "on" { return ["click", "tap"].contains(previous) }
        if last == "in" { return particleVerbs.isDisjoint(with: words) }
        // "The file I was looking for", "show me what to look for": the preposition belongs to what came before.
        return englishPrepositions.contains(last) && relatives.isDisjoint(with: request)
    }

    /// Never the end of a sentence, not even of a question.
    private static let always: Set<String> = articles.subtracting(["una"]).union([
        "di", "da", "dal", "dallo", "dalla", "dall", "dagli", "dalle", "con", "col", "coi", "per", "tra", "fra", "agli", "alle", "dell", "nell", "sull", "sui", "sugli",
        "my", "your", "our", "their", "because", "into", "onto", "than",
    ])
    /// Alone or after a verb: «il», «della», "the".
    private static let articles: Set<String> = [
        "il", "lo", "la", "l", "i", "gli", "le", "un", "una", "a", "the", "an", "al", "allo", "alla", "del", "dello", "della", "dei", "degli", "delle", "nel", "nello", "nella", "nei", "negli", "nelle",
        "sul", "sullo", "sulla", "sulle",
    ]
    private static let goesOn: Set<String> = ["e", "ed", "o", "oppure", "che", "se", "non", "ma", "mentre", "cui", "ogni", "mi", "ti", "ci", "vi", "and", "or", "but", "if", "unless"]
    private static let possessives: Set<String> = ["mio", "mia", "miei", "mie", "tuo", "tua", "tuoi", "tue", "suo", "sua", "suoi", "sue", "nostro", "nostra", "nostri", "nostre"]
    /// «Quello è il mio».
    private static let copulas: Set<String> = ["e", "sono", "era", "erano", "sia"]
    private static let englishPrepositions: Set<String> = ["of", "from", "with", "for", "to", "at", "about"]
    private static let relatives: Set<String> = ["i", "you", "we", "they", "he", "she", "what", "which", "who", "where"]
    /// "Log in", "turn the lights on": the particle is the verb's.
    private static let particleVerbs: Set<String> = [
        "log", "logged", "sign", "signed", "zoom", "type", "check", "plug", "come", "go", "scroll", "turn", "fill", "bring", "let", "move", "slide", "fade", "dial", "tune", "put", "join", "stay", "drop", "jump", "key",
    ]
    /// «Clicca su», «cerca su»: not «torna su», «tira su».
    private static let surfaceVerbs: Set<String> = [
        "clicca", "cliccami", "cliccare", "clic", "click", "premi", "premere", "tocca", "toccare", "cerca", "cercami", "cercare", "scrivi", "scrivere", "trova", "trovami", "trovare",
    ]
    private static let letterLeads: Set<String> = ["lettera", "tasto", "opzione", "serie", "premi", "letter", "key", "option", "press", "vitamina", "vitamin"]
    static let hesitations: Set<String> = ["ehm", "uhm", "um", "umm", "uh", "erm", "mmm"]

    // MARK: A verb with nothing to act on

    static func lacksObject(_ rest: ArraySlice<String>, in words: [String]) -> Bool {
        if rest.isEmpty { return asks.contains { words.suffix($0.count).elementsEqual($0) } }
        if asks.contains(where: { rest.elementsEqual($0) }) { return true }
        if verbs.contains(where: { rest.elementsEqual($0) }) { return true }
        // «Cerca su YouTube»: where, not yet what.
        if rest.count == 3, let verb = rest.first, let place = rest.dropFirst().first, ["cerca", "cercami", "search"].contains(verb), ["su", "on"].contains(place) { return true }
        // «Apri Safari e cerca».
        guard rest.count > 2, let last = rest.last, verbs.contains([last]) else { return false }
        return OpenMicTables.conjunctions.contains(rest[rest.endIndex - 2])
    }

    static let searches: Set<String> = ["cerca", "search", "find"]

    private static let asks = ["puoi", "potresti", "vorrei", "vorrei che", "voglio", "voglio che", "can you", "could you", "would you", "i want", "i want you", "i d like", "i would like"].map(OpenMicTables.words)

    /// The grammar's own verbs that open, write and look for something. Not «clicca», "start", "go on": they may be the whole order.
    private static let verbs: Set<[String]> = {
        let needing: Set<String> = ["apri", "avvia", "lancia", "scrivi", "digita", "cerca", "trova"]
        let italian = OpenMicTables.italianVerbs.filter { needing.contains($0.imperative) }
        var all = Set(italian.flatMap { [[$0.imperative], [$0.imperative + "mi"], [$0.infinitive], [String($0.infinitive.dropLast()) + "mi"]] })
        all.formUnion(GrammarTables.openVerbs + EverydayTables.searchVerbs + EverydayTables.searchAfterModal)
        all.formUnion(EnglishTables.openVerbs.filter { [.open, .change, .go].contains($0.verb) && $0.words != ["go", "on"] }.map { $0.words })
        all.formUnion(GrammarTables.typeVerbsItalian.union(EnglishTyping.verbs).union(["find"]).map { [$0] })
        return all
    }()
}
