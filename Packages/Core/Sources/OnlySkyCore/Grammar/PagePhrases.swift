// OnlySkyCore — moving in what is on the screen with more words than `GrammarTables` has: «torna su», «vai in fondo alla pagina», «passa alla
// prossima scheda», and the few things a page is asked for besides: «stampa questa pagina», «copia tutto».
import OnlySkyContract

enum PagePhrases {
    /// It opens a panel and prints nothing; in Finder it may print at once, and in an editor it opens a file (`Router`).
    static let printing = [press([.cmd], "p")]

    private static let up = [Action.scroll(.up, amount: InstantGrammar.defaultScrollAmount)], down = [Action.scroll(.down, amount: InstantGrammar.defaultScrollAmount)]
    static let top = [press([.cmd], "up")], bottom = [press([.cmd], "down")]
    private static let nextTab = [press([.ctrl], "tab")], previousTab = [press([.ctrl, .shift], "tab")]
    private static let larger = [press([.cmd], "=")], smaller = [press([.cmd], "-")]
    private static let undo = [press([.cmd], "z")]
    private static let copyAll = [press([.cmd], "a"), press([.cmd], "c")]

    private static func press(_ modifiers: Set<Modifier>, _ key: String) -> Action { .key(KeyChord(modifiers: modifiers, key: key)) }
    private static func each(_ lists: [String]...) -> [String] { lists.dropFirst().reduce(lists.first ?? []) { EnglishSpeech.each($0, $1) } }
    private static func table(_ entries: [([String], [Action])]) -> [String: [Action]] {
        Dictionary(entries.flatMap { phrases, actions in phrases.map { ($0, actions) } }) { first, _ in first }
    }

    /// ⌘↑ and ⌘↓ take the cursor to the two ends of a text. Where there is none they do something else: in Finder and in a panel to open a file they
    /// leave the folder and open what is selected, in a player they turn the volume. Home and End only scroll.
    static func ends(_ actions: [Action], in snapshot: UISnapshot) -> [Action] {
        let isTop = actions == top
        // There ⌘↓ is the next paragraph.
        if SafetyPolicy.matches(snapshot.bundleID, anyOf: ["com.microsoft.Word"]) { return [press([.cmd], isTop ? "home" : "end")] }
        if !SafetyPolicy.matches(snapshot.bundleID, anyOf: neverATextsEnds) {
            let focused = snapshot.elements.first(where: \.focused)
            // Some apps to write in do not say where the cursor is.
            if focused.map(SafetyLexicon.isTextInput) ?? SafetyPolicy.matches(snapshot.bundleID, anyOf: SafetyLexicon.writingBundleIDs) { return actions }
        }
        return [press([], isTop ? "home" : "end")]
    }
    /// The menu, or the list, takes the two chords from a field to search in too.
    private static let neverATextsEnds: Set<String> = [
        "com.apple.finder", "com.apple.Music", "com.apple.TV", "com.apple.podcasts", "com.apple.QuickTimePlayerX", "com.spotify.client", "org.videolan.vlc",
    ]

    private static let atTop = ["all inizio della pagina", "in cima alla pagina", "all inizio del documento", "in cima al documento"]
    private static let atBottom = ["alla fine della pagina", "in fondo alla pagina", "alla fine del documento", "in fondo al documento"]
    private static let nextOne = ["alla prossima scheda", "alla scheda successiva", "alla scheda dopo", "al prossimo tab", "al tab successivo"]
    private static let previousOne = ["alla scheda precedente", "al tab precedente"]
    private static let page = ["la pagina", "questa pagina"], printed = ["", "la pagina", "questa pagina", "il documento", "questo documento", "questo"]

    /// Said to people as well, on the stairs or on the phone about another screen: whom they are for is still to be checked.
    static let everyday: [String: [Action]] = table([
        (each(["torna", "vai piu", "vai ancora", "vai ancora piu", "scorri ancora", "scorri piu"], ["su"]) + ["torna in su", "torna un po su", "torna un po piu su", "torna su un po", "vai un po piu su", "sali ancora", "sali ancora un po", "risali", "risali un po", "piu su", "un po piu su", "ancora su", "ancora piu su", "further up", "a bit further up", "a little further up"], up),
        (each(["torna", "vai piu", "vai ancora", "vai ancora piu", "scorri ancora", "scorri piu"], ["giu"]) + ["torna in giu", "torna un po giu", "torna giu un po", "vai un po piu giu", "scendi ancora", "scendi ancora un po", "scorri ancora", "scorri ancora un po", "piu giu", "un po piu giu", "ancora giu", "ancora piu giu", "further down", "a bit further down", "a little further down"], down),
        (each(["vai", "torna", "scorri", "scorri fino"], atTop) + ["torna all inizio", "torna in alto", "scorri in cima", "scorri fino in cima", "scorri all inizio", "scorri fino all inizio", "sali fino in cima"], top),
        (each(["vai", "torna", "scorri", "scorri fino", "scendi", "scendi fino"], atBottom) + ["torna in fondo", "vai fino in fondo", "vai fino alla fine", "scorri in fondo", "scorri fino in fondo", "scorri fino alla fine", "scendi in fondo", "scendi fino in fondo"], bottom),
        (each(["vai", "passa", "spostati"], nextOne), nextTab), (each(["vai", "passa", "torna", "spostati"], previousOne), previousTab),
        (each(["ingrandisci"], page), larger), (each(["rimpicciolisci"], page), smaller),
        (each(["stampa", "stampami"], printed).filter { $0 != "stampami" } + each(["print"], ["", "it", "this", "this page", "the page", "this document", "the document"]), printing),
        (["annulla l ultima modifica"], undo),
        (["copia tutto", "copia tutto il testo", "copy everything", "copy it all", "copy all the text", "copy all of it"], copyAll),
    ])
    /// Only after «puoi».
    static let asked: [String: [Action]] = table([
        (["tornare su", "tornare un po su", "risalire"], up), (["tornare giu", "scendere ancora"], down),
        (each(["andare", "tornare"], atTop) + ["tornare all inizio", "tornare in cima", "andare in cima", "andare all inizio"], top), (each(["andare", "scorrere fino", "scendere fino"], atBottom) + ["andare in fondo", "andare alla fine", "scorrere fino in fondo"], bottom),
        (each(["andare", "passare"], nextOne), nextTab), (each(["andare", "passare", "tornare"], previousOne), previousTab),
        (each(["ingrandire"], page), larger), (each(["rimpicciolire"], page), smaller), (each(["stampare", "stamparmi"], printed).filter { $0 != "stamparmi" }, printing), (["copiare tutto", "copiare tutto il testo"], copyAll),
    ])
}
