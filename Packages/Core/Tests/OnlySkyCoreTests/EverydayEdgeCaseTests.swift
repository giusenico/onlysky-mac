// Edge cases of the everyday commands: what must ask, what must go to the planner, and what must keep working beside it.
import OnlySkyContract
import Testing
@testable import OnlySkyCore

private let grammar = InstantGrammar()
private let filter = OpenMicFilter()
private let talking = OpenMicContext(inConversation: true)

// MARK: - 3, 4, 9, 10: ⌘Q

private func quit(_ utterance: String, _ app: String, _ id: String, later: Bool = false) async -> GateDecision {
    let context = GateContext(utterance: utterance, appName: app, bundleID: id, hasLaterWords: later)
    return await SafetyGate(policy: SafetyPolicy(profile: .relaxed)).decide(.key(KeyChord(modifiers: [.cmd], key: "q")), target: nil, context: context)
}

@Suite("The ⌘Q exception")
struct QuitExceptionTests {
    private static let asks: [(String, String, String)] = [
        // 3: an app the sentence opens, or only mentions after the order.
        ("Chiudi Chrome, apri Safari e Musica", "Musica", "com.apple.Music"), ("Chiudi Chrome e apri Safari e Note", "Note", "com.apple.Notes"),
        ("Chiudi Chrome, apri Note e Safari", "Safari", "com.apple.Safari"), ("Chiudi Chrome, metti a tutto schermo Safari, Note", "Note", "com.apple.Notes"),
        ("Close Chrome, open Safari and Notes", "Notes", "com.apple.Notes"), ("Chiudi Chrome e torna a Safari, Musica", "Musica", "com.apple.Music"),
        ("Chiudi Chrome. Musica.", "Musica", "com.apple.Music"), ("Chiudi Chrome! Musica", "Musica", "com.apple.Music"), ("Chiudi tutto, Safari", "Safari", "com.apple.Safari"),
        ("Chiudi Chrome, poi Safari", "Safari", "com.apple.Safari"), ("Chiudi YouTube, Safari", "Safari", "com.apple.Safari"), ("Chiudi YouTube e Safari", "Safari", "com.apple.Safari"),
        ("Chiudi Documento1, Note", "Note", "com.apple.Notes"), ("Chiudi Safari, guarda, Musica", "Musica", "com.apple.Music"), ("Chiudi la chiamata e Zoom", "Zoom", "us.zoom.xos"),
        ("Chiudi la foto e Safari", "Safari", "com.apple.Safari"), ("Chiudi le app di giochi e Safari", "Safari", "com.apple.Safari"),
        // "È" is no "e": the app is mentioned, not listed.
        ("Chiudi Chrome, Note è aperta", "Note", "com.apple.Notes"), ("Chiudi Chrome e Safari è lento", "Safari", "com.apple.Safari"), ("Chiudi Chrome, Safari e' lento", "Safari", "com.apple.Safari"),
        // 9: a time, a condition or somebody else's words before the order; and after it.
        ("Alle cinque, chiudi Safari", "Safari", "com.apple.Safari"), ("Domani, chiudi Safari", "Safari", "com.apple.Safari"), ("Una volta finito il download, chiudi Safari", "Safari", "com.apple.Safari"),
        ("Finito il download, chiudi Safari", "Safari", "com.apple.Safari"), ("As soon as the download ends, close Safari", "Safari", "com.apple.Safari"), ("Marco mi fa, chiudi Safari", "Safari", "com.apple.Safari"),
        ("Mi ha risposto, chiudi Safari", "Safari", "com.apple.Safari"), ("Evita di aprire Chrome, chiudi Safari", "Safari", "com.apple.Safari"), ("Apri Chrome e poi chiudi Safari", "Safari", "com.apple.Safari"),
        ("Chiudi Safari, alle cinque", "Safari", "com.apple.Safari"), ("Chiudi Safari, domani", "Safari", "com.apple.Safari"), ("Chiudi Safari, una volta finito il download", "Safari", "com.apple.Safari"),
        ("Chiudi Safari, mi fa Marco", "Safari", "com.apple.Safari"), ("Close Safari, tomorrow", "Safari", "com.apple.Safari"),
        // 10: what the app shows.
        ("Esci dalla foto", "Foto", "com.apple.Photos"), ("Esci dalla mail", "Mail", "com.apple.mail"), ("Esci dall'anteprima", "Anteprima", "com.apple.Preview"), ("Vorrei uscire dalla foto", "Foto", "com.apple.Photos"),
    ]

    @Test("asks", arguments: asks)
    func stillAsks(_ utterance: String, _ app: String, _ id: String) async {
        #expect(await quit(utterance, app, id).code == .shortcut)
    }

    private static let passes: [(String, String, String)] = [
        ("Chiudi Musica", "Musica", "com.apple.Music"), ("Chiudi Safari e Musica", "Musica", "com.apple.Music"), ("Chiudi Safari e Musica", "Safari", "com.apple.Safari"),
        ("Puoi chiudere Firefox per favore?", "Firefox", "org.mozilla.firefox"), ("Chiudi le app di posta e Gmail, grazie", "Mail", "com.apple.mail"),
        ("Ok, ciao OnlySky, chiudi Safari", "Safari", "com.apple.Safari"), ("Chiudi Safari, Note e Musica", "Musica", "com.apple.Music"), ("Chiudi Safari e apri Chrome", "Safari", "com.apple.Safari"),
        ("Esci da Foto", "Foto", "com.apple.Photos"), ("Esci dall'app Foto", "Foto", "com.apple.Photos"), ("Esci dal calendario", "Calendario", "com.apple.iCal"),
    ]

    @Test("does not ask; asks once the owner has said something else for the task (4)", arguments: passes)
    func allowed(_ utterance: String, _ app: String, _ id: String) async {
        #expect(await quit(utterance, app, id) == .allow)
        #expect(await quit(utterance, app, id, later: true).code == .shortcut)
    }
}

// MARK: - 5, 8: the command at the end

@Suite("trailingCommand")
struct TrailingCommandEdgeTests {
    @Test("5: whatever acts on the app in front is the planner's", arguments: [
        "Su Firefox c'è ancora il video, quindi chiudi la scheda.", "Mia mamma non mi risponde su WhatsApp, quindi scrivi ciao mamma tutto bene", "Non serve più. Annulla.",
        "Ho finito con questa, quindi chiudi la scheda.", "Qui non c'è niente. Allora torna indietro.", "Non funziona... Ricarica la pagina!", "Questa pagina è lunga. Scorri giù di 5",
        "Il titolo è pronto, quindi scrivi buongiorno a tutti", "Il messaggio è pronto. Premi invio.", "Ho finito. Salva", "Sono qui. Nuova scheda", "Fa freddo. Chiudi finestra",
    ])
    func inFront(_ utterance: String) {
        #expect(grammar.trailingCommand(utterance) == nil)
    }

    @Test("8: a first request with any verb, a time alone, somebody's words", arguments: [
        "Firma il documento. Apri Mail", "Allega il file, quindi apri Mail", "Esporta il pdf. Apri Safari", "Svuota il cestino. Apri Safari", "Archivia questa mail. Apri Safari",
        "Silenzia tutto. Apri Safari", "Disegna un grafico. Apri Safari", "Sincronizza le foto. Apri Safari", "Analizza questo foglio. Apri Safari", "Contatta Marco. Apri Safari", "Avvisa Marco. Apri Safari",
        "Pulisci il desktop. Apri Safari", "Pubblica il post. Apri Safari", "Ruota la foto. Apri Safari", "Programma una riunione. Apri Safari", "Pianifica la giornata. Apri Safari",
        "Sono stanco, firma il documento, però apri Mail", "Sono stanco e firma il documento. Apri Mail", "Marco, firma il documento. Apri Mail", "Sono stanco firma il documento. Apri Mail", "Ok, firma il documento. Apri Mail", "Sign the document. Open Mail",
        "Alle cinque. Apri Safari", "Alle cinque, quindi apri Safari", "Domani. Apri Safari", "Domani mattina, però apri Safari", "Stasera, però apri Spotify", "Tra poco. Apri Safari",
        "Una volta finito il download. Apri Safari", "Finito il download, allora apri Safari", "Tomorrow. Open Safari", "At five. Open Safari",
        "Gli dico sempre, ma apri Safari", "Gli dico sempre, ma chiudi la scheda", "Marco mi fa, ma apri Safari", "Mi ripete sempre. Apri Safari", "Le dicevo, ma apri Safari", "Mi ha risposto. Apri Safari",
        "Lui fa, ma apri Safari", "La musica, quindi apri Spotify", "Il volume è troppo alto. Apri Safari",
    ])
    func before(_ utterance: String) {
        #expect(grammar.trailingCommand(utterance) == nil)
    }

    private static let kept: [(String, [Action])] = [
        ("Ok, perché devo consegnarlo? Mi apri l'app meteo?", [.open(app: "Weather")]), ("Sono stanco, ma apri Spotify", [.open(app: "Spotify")]),
        ("Oggi sono stanco. Apri Spotify", [.open(app: "Spotify")]), ("È arrivata la posta. Apri la mail", [.open(app: "Mail")]), ("La mail è pronta, quindi apri Safari", [.open(app: "Safari")]),
        ("Marco ha chiuso, però apri Safari", [.open(app: "Safari")]), ("Ho finito. Apri Note", [.open(app: "Notes")]), ("Non funziona. Apri Safari", [.open(app: "Safari")]),
        ("Questo sito è bello. Nuova scheda in Safari", [.open(app: "Safari"), .key(KeyChord(modifiers: [.cmd], key: "t"))]),
    ]

    @Test("kept", arguments: kept)
    func stillFound(_ utterance: String, _ expected: [Action]) {
        #expect(grammar.trailingCommand(utterance) == expected)
    }
}

// MARK: - 7: orders in a conversation

@Suite("In a conversation only orders about the Mac skip the judge")
struct ConversationOrderTests {
    @Test("the judge is asked: nothing says it is about the Mac", arguments: [
        "Chiudi la finestra.", "Apri la finestra.", "Chiudi il rubinetto.", "Aggiungi un po' di sale.", "Scegli tu.", "Abbassa la musica.", "Ordina una pizza.", "Scrivi alla nonna.",
        "Manda un messaggio alla nonna.", "Apri il pacco.", "Apri quella busta.", "Rispondi a tua madre.", "Rispondi quando ti parlo.", "Completa i compiti.", "Cambia canale.",
        "Continua a mangiare.", "Continua così.", "Ferma la palla.", "Ferma un attimo la palla", "Cerca i voli per Roma", "Cerca pane e vino", "Elimina i carboidrati.", "Scegli il gelato.", "Trova le chiavi.", "Cerca le chiavi.", "Stampa la foto della nonna.", "Installa la lavatrice.",
        "Correggi la postura", "Dividi in due.", "Alza il volume.", "Alza il volume della tele.", "Chiudi tutto e andiamo", "Controlla tu", "Cerca un parcheggio", "Avvialo pure.", "Chiudilo", "Gioca tu stavolta.",
        "Metti la musica", "Sposta quella sedia", "Chiudi la finestra e vieni a vedere questa pagina", "Apri il rubinetto, poi guarda la mail", "Ma chiudi la finestra", "Chiudi la finestra e vai su repubblica.it",
    ])
    func judged(_ transcript: String) {
        #expect(filter.judge(transcript, context: talking) == .likelyCommand)
    }

    @Test("certain: a known app, or what only a Mac has", arguments: [
        "Chiudi la finestra di Safari", "Apri una finestra nuova in Safari", "Apri subito una finestra nuova in Safari", "Chiudi la scheda a destra", "Apri il primo link", "Leggi la pagina", "Rinomina il file in fattura",
        "Crea una nuova cartella", "Vai sul sito di Repubblica", "Rispondi a questa mail", "Metti il video a tutto schermo", "Alza il volume del Mac", "Abbassa un po' il volume del computer", "Cerca voli per Roma su internet",
        "Vai sul web e cerca ventuno grammi il film.", "Lancia lo speed test.", "Eppure lanciami Xcode e controlla se i miei test sono passati.", "No, chiudi pure la mappa su Safari.",
        "Perfetto, dai, lancia lo speed test e intanto mettimi un disco su Spotify.", "Clicca su Accedi", "Fai clic sul secondo", "Metti in pausa Spotify", "Open the second link", "Go to the next page", "Take a screenshot",
        "Apri un attimo le note", "Ora apri Safari", "Cerca pane e vino su internet", "Cerca Dr. House su Google", "Cerca Romeo e Giulietta sul web e dimmi quando è uscito", "Vai su repubblica.it", "Apri google.com", "Vedi se è arrivata la mail", "Apri l'e-mail di Marco",
    ])
    func certain(_ transcript: String) {
        #expect(filter.judge(transcript, context: talking) == .command)
    }

    @Test("certain: OnlySky's own work, scrolling", arguments: [
        "Continua", "Continua.", "Prosegui", "prosegui e più veloce", "Continua pure", "Ok, continua", "Riprova", "Dai, riprova", "Ferma", "Fermati", "Scorri giù", "Scorri un po' indietro", "Ferma un attimo", "Continua da dove eri rimasto", "Try again",
    ])
    func ownWork(_ transcript: String) {
        #expect(filter.judge(transcript, context: talking) == .command)
    }

    @Test("«aspetta» keeps its verdict")
    func wait() {
        #expect(filter.judge("Aspetta", context: talking) == .likelyCommand)
        #expect(filter.isPauseRequest("Aspetta"))
    }
}
