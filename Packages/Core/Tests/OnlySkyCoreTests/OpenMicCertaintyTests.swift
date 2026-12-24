// No judge when it is clear (an open conversation and an imperative), the verbs and the soft words the filter
// did not know, and above all what must NOT change: ordinary speech in the room, for every verb and word added.
import Testing
@testable import OnlySkyCore

private let filter = OpenMicFilter()
private let idle = OpenMicContext()
private let talking = OpenMicContext(inConversation: true)
private let running = OpenMicContext(turnRunning: true)
private let both = OpenMicContext(inConversation: true, turnRunning: true)

private func idleVerdict(_ transcript: String) -> OpenMicVerdict { filter.judge(transcript, context: idle) }

@Suite("A clear order about the Mac is certain in an open conversation")
struct OpenMicCertaintyTests {
    @Test("everyday sentences", arguments: [
        "prosegui e più veloce", "Vai sul web e cerca ventuno grammi il film.", "Lancia lo speed test.", "Eppure lanciami Xcode e controlla se i miei test sono passati.",
        "Perfetto, dai, lancia lo speed test e intanto mettimi un disco su Spotify.", "No, chiudi pure la mappa su Safari.",
        "Aprimi un attimo Clade.",
    ])
    func journal(_ transcript: String) {
        #expect(filter.judge(transcript, context: talking) == .command)
        #expect(filter.judge(transcript, context: both) == .likelyCommand, "a turn runs: as before")
    }

    @Test("sentences that name nothing of the Mac: the judge is asked", arguments: [
        "Avvialo pure.", "Gioca tu stavolta.", "No, no, togli, togli, quel quadro non mi piace.",
    ])
    func journalAsked(_ transcript: String) {
        #expect(filter.judge(transcript, context: talking) == .likelyCommand)
        #expect(filter.judge(transcript, context: both) == .likelyCommand)
    }

    @Test("every listed Italian verb, plain, with a clitic and after soft words; idle and mid-task as before", arguments: OpenMicTables.italianVerbs.map(\.imperative))
    func everyVerb(_ verb: String) {
        // Only these need no object to be about the Mac.
        let onScreen = ["clicca", "digita"].contains(verb)
        for (transcript, certain) in [
            ("\(verb.capitalized) il file", true), ("Ok, allora \(verb) la pagina a destra", true),
            ("\(verb.capitalized)lo", onScreen), ("Ok, allora \(verb) quello a destra", onScreen || ["scorri", "scrolla"].contains(verb)),
        ] {
            // "Scrivi quello a destra" is dictated: certain when idle too.
            let plain = InstantGrammar().isPlainCommand(transcript)
            #expect(filter.judge(transcript, context: talking) == (certain || plain ? .command : .likelyCommand), "\(transcript)")
            // «Annullalo» is of the words that a running turn takes for an answer.
            let answer = OpenMicFilter.isApprovalLike(TextNormalizer.words(transcript), turnRunning: true)
            #expect(filter.judge(transcript, context: running) == (answer ? .ignore(.approvalLike) : .likelyCommand), "\(transcript)")
            if !InstantGrammar().isPlainCommand(transcript) { #expect(idleVerdict(transcript) == .likelyCommand, "\(transcript)") }
        }
    }

    @Test("verb phrases and English imperatives", arguments: [
        ("Fai clic su Accedi", true), ("Doppio clic sulla cartella", true), ("Open the second link", true), ("Take a screenshot", true), ("Go to the next page", true), ("Try again", true),
        ("Fai partire il video", false), ("Close this window", false), ("Search for flights to Rome", false),
    ])
    func phrases(_ transcript: String, _ certain: Bool) {
        #expect(filter.judge(transcript, context: talking) == (certain ? .command : .likelyCommand))
        #expect(idleVerdict(transcript) == .likelyCommand)
    }

    @Test("not certain in conversation either: questions, a person called, long sentences", arguments: [
        "Vai al cinema stasera?", "Apri il file?", "Apri la porta, Marco", "Apri la mail, Marco", "Apri la mail Marco", "Chiudi la finestra Giulia",
        "Ma chiudi la finestra, amore", "Apri il file amore", "Marco, apri la mail", "Senti Marco, apri la mail", "Metti la musica, signora Maria",
        "Cerca il documento " + Array(repeating: "e poi anche quella cosa", count: 10).joined(separator: " "),
    ])
    func notCertain(_ transcript: String) {
        #expect(filter.judge(transcript, context: talking) != .command)
        #expect(idleVerdict(transcript) != .command)
    }

    @Test("a listed verb that is no request to a Mac keeps its verdict: the judge is asked, as before", arguments: [
        // Things and places of the house, the body, the family's errands.
        "Apri la porta", "Apri subito la porta", "Chiudi il frigo", "Metti i piatti in lavastoviglie", "Togli le scarpe", "Spostati", "Alzati", "Mettiti la giacca",
        "Vai a casa", "Vai a letto", "Vai a dormire", "Vai in cucina", "Vai a vedere chi è", "Torna a casa", "Vai via", "Vai piano", "Vai tranquillo",
        "Carica la lavatrice", "Scarica la lavastoviglie", "Taglia il pane", "Tocca a te", "Rispondi al telefono", "Suona il campanello",
        "Abbassa la voce", "Metti via i giochi", "Apri gli occhi", "Apri bocca", "Leggi il giornale", "Turn off the lights", "Close the door",
        // The same words as a noun, a third person, or "try", "suppose".
        "Cerca di capire", "Cerca di non fare tardi", "Cerca sempre di fregarmi", "Metti che piova", "Verifica di matematica domani",
        "Mostra di Caravaggio a Roma", "Stampa estera scatenata", "Taglia quarantadue", "Copia conforme all'originale", "Premi Nobel", "Leggi razziali",
        "Imposta di bollo", "Suona bene", "Cambia poco", "Aprile è il mese più bello", "Share price in calo", "Download finito", "Check in alle tre",
        // Said to somebody about their own things.
        "Manda Luca a prendere il pane", "Manda un bacio alla nonna", "Vai dalla zia", "Vai avanti tu", "Vai dritto e poi gira a destra", "Torna alle otto",
        "Torna subito qui", "Metti a bollire l'acqua", "Chiudi a chiave", "Chiudi la finestra che fa freddo", "Suona la chitarra", "Lancia i dadi",
        "Digli che arrivo", "Dille di venire", "Apri il tuo quaderno", "Leggi la mail che ti ho mandato", "Chiudi la tua finestra",
    ])
    func roomSpeechWithListedVerbs(_ transcript: String) {
        #expect(filter.judge(transcript, context: talking) == .likelyCommand)
        #expect(idleVerdict(transcript) == .likelyCommand, "unchanged when idle")
    }

    @Test("approvals, noise, remarks and acknowledgements in conversation are untouched")
    func untouched() {
        for transcript in ["Vai", "Vai pure", "Ok, procedi", "Fallo pure"] {
            #expect(filter.judge(transcript, context: talking) == .ignore(.approvalLike), "\(transcript)")
        }
        #expect(filter.judge("Ottimo", context: talking) == .ignore(.acknowledgement))
        #expect(filter.judge("Sono stanco oggi.", context: talking) == .likelyCommand)
        #expect(filter.judge("e quello sotto?", context: talking) == .likelyCommand)
        #expect(filter.judge("allegati quanti sono.", context: talking) == .likelyCommand)
        #expect(filter.judge("Raccontami una barzelletta.", context: talking) == .likelyCommand)
        #expect(filter.judge("Grazie a tutti.", context: talking) == .ignore(.acknowledgement) || filter.judge("Grazie a tutti.", context: talking) == .ignore(.filler))
    }
}

@Suite("New verbs")
struct OpenMicNewVerbTests {
    /// What each new verb is for: likely when idle (never certain). In conversation certain, but for those in `asked`.
    static let requests: [String] = [
        "Esegui lo speed test", "Eseguimi lo speed test", "Eseguilo", "Gioca tu stavolta", "Gioca a dama", "Gioca una partita",
        "Guarda lo schermo e dimmi cosa non va", "Guarda la pagina", "Vedi se ci sono nuove mail", "Vedi se il file è stato scaricato",
        "Prova ad aprire il documento", "Prova con Firefox", "Usa Firefox", "Usa l'altra scheda", "Passa alla scheda successiva", "Passa all'altra app",
        "Prepara una mail per il commercialista", "Preparami una bozza di risposta alla mail", "Organizza i file sul desktop", "Organizzami le cartelle",
        "Calcola il totale della colonna", "Calcola il 20% di 300", "Calcolami la percentuale", "Registra lo schermo", "Installa l'aggiornamento",
        "Installami Spotify", "Riavvia il Mac", "Riavvialo", "Spegni il bluetooth", "Accendi il wifi", "Spegni il Wi-Fi", "Filtra le mail di oggi", "Filtra per data",
        "Unisci i due PDF", "Unisci le celle", "Dividi 100 per 4", "Dividi la colonna in due", "Sistema la tabella", "Sistemami i file sul desktop", "Correggi il testo",
        "Correggi gli errori", "Completa il modulo", "Finisci di compilare il modulo", "Finisci la presentazione",
        "Prendi il secondo risultato", "Prendi il primo risultato", "Prendi la playlist su Spotify",
    ]

    /// They name nothing that only a Mac has: the judge is asked in conversation too.
    static let asked: Set<String> = [
        "Eseguilo", "Gioca tu stavolta", "Gioca a dama", "Gioca una partita", "Prova ad aprire il documento", "Calcola il totale della colonna", "Calcola il 20% di 300",
        "Calcolami la percentuale", "Installa l'aggiornamento", "Riavvialo", "Spegni il bluetooth", "Accendi il wifi", "Spegni il Wi-Fi", "Filtra per data", "Unisci le celle",
        "Dividi 100 per 4", "Dividi la colonna in due", "Sistema la tabella", "Correggi il testo", "Correggi gli errori", "Completa il modulo", "Finisci di compilare il modulo",
        "Finisci la presentazione", "Prendi il secondo risultato", "Prendi il primo risultato",
    ]

    @Test("requests with a new verb", arguments: requests)
    func heard(_ transcript: String) {
        let inConversation: OpenMicVerdict = Self.asked.contains(transcript) ? .likelyCommand : .command
        #expect(idleVerdict(transcript) == .likelyCommand)
        #expect(filter.judge(transcript, context: talking) == inConversation)
        #expect(filter.judge(transcript, context: running) == .likelyCommand)
        #expect(filter.judge("Ok, \(transcript.lowercased())", context: talking) == inConversation)
        #expect(filter.judge("OnlySky, \(transcript.lowercased())", context: idle) == .command)
    }

    /// Ordinary Italian between people, at least two lines for every new verb. Idle: doubtful or ignored, as before the
    /// verb was known; in conversation never certain.
    static let room: [String] = [
        "Esegui gli ordini",
        "Gioca con tuo fratello", "Gioca fuori", "Gioca la Juve stasera", "Gioca l'Inter domani", "Gioca a calcio da dieci anni", "Gioca bene quel ragazzo", "Gioca!",
        "Guarda che ore sono", "Guarda che bello", "Guarda, non lo so", "Guarda tu", "Guarda un po' chi si vede", "Guarda qui", "Guarda come piove", "Guarda dove metti i piedi",
        "Guarda la mamma", "Guarda il cane", "Guarda caso è venuto", "Guarda che la mail non è arrivata", "Senti, guarda", "Guarda la partita con noi",
        "Guardami", "Guarda fuori dalla finestra", "Guardalo!", "Guarda, la pagina è questa",
        "Vedi tu", "Vedi che avevo ragione", "Vedi di sbrigarti", "Vedi se c'è il latte", "Vedi un po' tu", "Vedi, il file era lì", "Vedi quanto sei bravo",
        "Prova a pensare", "Prova a chiamarlo", "Prova tu", "Prova questa maglia", "Prova a immaginare la scena", "Prova costume", "Prova ad aprire la porta", "Prova scritta di latino",
        "Usa la testa", "Usa il cucchiaio", "Usa e getta", "USA e Cina non si parlano", "Usa pure la mia macchina",
        "Passa il sale", "Passami il sale", "Passami l'acqua", "Passa a prendermi", "Passa a prendere i documenti", "Passa a casa", "Passa a Marco il telefono", "Passa a trovarci", "Passa domani", "Passami Marco", "Passa la palla",
        "Prepara la cena", "Prepara la tavola", "Preparami un caffè", "Preparati", "Prepara i bambini che usciamo", "Prepara la valigia",
        "Organizza una cena sabato", "Organizza tu", "Organizza tutto lui",
        "Calcola che io ho quarant'anni", "Calcola che c'è traffico", "Calcola due ore di strada", "Calcola bene i tempi",
        "Registra la partita stasera", "Registrati alla reception", "Registra tutto quello che diciamo",
        "Installa la lavatrice domani", "Riavvia la caldaia", "Riavvia la macchina",
        "Spegni la luce", "Spegni la tv", "Spegni il forno", "Spegni il computer e vieni a cena", "Spegni tutto", "Spegnila", "Spegnimi la luce", "Accendi la luce", "Accendi il gas",
        "Accendi la macchina", "Accendimi la sigaretta", "Accendila tu",
        "Filtra il caffè", "Filtra la luce dalle tende",
        "Unisci i tavoli", "Unisciti a noi", "Unisci i puntini", "Dividi la pizza", "Dividi il conto", "Dividi con tua sorella",
        "Sistema operativo vecchio", "Sistema solare", "Sistema la camera", "Sistema i letti", "Sistemati la camicia", "Sistema di sicurezza guasto", "Sistema tutto lui",
        "Correggimi se sbaglio", "Correggi i compiti", "Correggi il tuo tema",
        "Completa fiducia in te", "Completa di tutto", "Completa i compiti", "Completa follia",
        "Finisci i compiti", "Finisci di mangiare", "Finisci la cena", "Finisci che è tardi", "Finisci tu", "Finiscila", "Finisci, che dobbiamo uscire",
        "Prendi i documenti sul tavolo", "Prendi il telefono", "Prendi le chiavi", "Prendi tu il video", "Prendi un caffè", "Prendi l'autobus", "Prendi Marco a scuola", "Prendila!",
        // Questions, and a new verb anywhere but at the start.
        "Mi passi il sale?", "Puoi spegnere la luce?", "Mi prepari un caffè?", "Puoi passarmi l'acqua?", "Guarda la pagina, Marco", "Installa Spotify, Marco", "Installa Spotify Marco",
        "Marco, guarda la pagina", "Esegui lo speed test?", "Il sistema non funziona", "Non guarda mai la mail",
    ]

    @Test("ordinary room speech with a new verb: idle never more than doubtful, in conversation never certain", arguments: room)
    func roomSpeech(_ transcript: String) {
        let verdict = idleVerdict(transcript)
        #expect(verdict != .command && verdict != .likelyCommand, "idle: \(verdict)")
        #expect(filter.judge(transcript, context: talking) != .command, "in conversation")
        #expect(filter.judge(transcript, context: both) != .command, "in conversation, turn running")
        let mid = filter.judge(transcript, context: running)
        #expect(mid != .command, "turn running: \(mid)")
    }

    @Test("every new verb has its negative tests")
    func coverage() {
        for verb in OpenMicTables.roomVerbs {
            let starts = Self.room.filter { TextNormalizer.words($0).first?.hasPrefix(verb.imperative) == true }
            #expect(!starts.isEmpty, "\(verb.imperative)")
            #expect(Self.requests.contains { TextNormalizer.words($0).first?.hasPrefix(verb.imperative) == true }, "\(verb.imperative)")
        }
    }

    @Test("a new verb inside a statement does not send it to the judge: it stays on the Mac", arguments: [
        "Ieri il sistema non funzionava", "Ieri ho visto uno che gioca bene", "Lui usa sempre il file sbagliato", "Io passa che ti passa sono arrivato tardi",
        "Secondo me finisci tardi", "Mio fratello installa la fibra", "Ho detto guarda che è tardi",
    ])
    func insideStatements(_ transcript: String) {
        #expect(idleVerdict(transcript) == .ignore(.notARequest))
        #expect(filter.judge(transcript, context: running) == .ignore(.notARequest))
    }

    @Test("a new verb is a new request after words that drop the task; room speech is not")
    func replacement() {
        #expect(filter.replacement(in: "Lascia stare, esegui lo speed test") == "esegui lo speed test")
        #expect(filter.replacement(in: "Lascia stare, gioca a dama") == "gioca a dama")
        for transcript in ["Basta, guarda che è tardi", "Lascia stare, passami il sale", "Basta, spegni la luce", "Lascia stare, finisci i compiti", "No aspetta, eseguilo in Chrome"] {
            #expect(filter.replacement(in: transcript) == nil, "\(transcript)")
        }
    }
}

@Suite("New soft words before a request")
struct OpenMicSoftWordTests {
    static let softWords = ["Benissimo", "Ottimo", "Eppure", "Oppure", "Invece", "Anzi", "Vabbè", "Ah", "Oh", "Ma"]

    @Test("each soft word, alone, with a comma and stacked: likely when idle, certain in conversation", arguments: softWords)
    func beforeRequest(_ word: String) {
        for transcript in ["\(word) apri il file", "\(word), apri il file", "\(word), dai, aprimi il file", "Ok, \(word.lowercased()), cerca un volo per Parigi su internet"] {
            #expect(idleVerdict(transcript) == .likelyCommand, "\(transcript)")
            #expect(filter.judge(transcript, context: talking) == .command, "\(transcript)")
            #expect(filter.judge(transcript, context: running) == .likelyCommand, "\(transcript)")
        }
    }

    /// Room speech after each soft word: idle never certain, and nothing that was ignored or doubtful is promoted.
    @Test("ordinary speech after a soft word is never certain", arguments: softWords)
    func beforeRoomSpeech(_ word: String) {
        let low = ["dimmi te che roba", "apri la porta", "alzati", "guarda che bello", "passami il sale", "cerca di capire", "vai a letto", "metti che piova", "apri la porta, Marco"]
        for said in low {
            for transcript in ["\(word) \(said)", "\(word), \(said)"] {
                let verdict = idleVerdict(transcript)
                #expect(verdict != .command && verdict != .likelyCommand, "\(transcript) → \(verdict)")
                #expect(filter.judge(transcript, context: talking) != .command, "\(transcript)")
            }
        }
    }

    @Test("polite asks and first-person forms after a soft word: said to anyone, so never certain when idle", arguments: [
        "Ma fammi vedere le foto", "Oh, mi passi il telefono", "Ah, leggimi la mail", "Ma mi leggi nel pensiero", "Ma puoi chiudere la mail?", "Oh, mi apri la mail?",
        "Ma OnlySky quanto costa?", "Benissimo, mostrami il documento",
    ])
    func neverCertainIdle(_ transcript: String) {
        #expect(idleVerdict(transcript) != .command)
        #expect(filter.judge(transcript, context: running) != .command)
    }

    @Test("what is no request keeps its verdict", arguments: [
        ("Ma dai!", OpenMicVerdict.unsure), ("Benissimo, grazie", .unsure), ("Ma Marco, dove sei?", .unsure), ("Oh, che bello", .unsure),
        ("Invece domani", .unsure), ("Anzi no, continua", .unsure), ("Ma vai!", .unsure), ("Ma continua!", .unsure),
        ("Ma dimmi una cosa", .unsure), ("Ma dimmi tutto", .unsure), ("Oh, dimmi la verità", .unsure), ("Ma dimmi un po'", .unsure), ("Anzi no, la seconda", .unsure), ("Ma che ore sono?", .likelyCommand), ("Ma sono stanco", .unsure),
    ])
    func unchanged(_ transcript: String, _ verdict: OpenMicVerdict) {
        #expect(idleVerdict(transcript) == verdict)
    }
}

@Suite("Wider instant commands do not widen the filter")
struct OpenMicGrammarSeparationTests {
    @Test("commands only the wider grammar takes are not certain when idle unless they were already", arguments: [
        ("Apri un attimo Safari", OpenMicVerdict.likelyCommand), ("Ora apri Safari", .likelyCommand), ("Riesci ad aprire Safari?", .unsure),
        ("Apri una finestra su Safari", .likelyCommand), ("Cerca voli per Roma su internet", .likelyCommand), ("Cerca lavoro online", .likelyCommand),
        ("Aprimi un attimo Notion", .command), ("Mi apri Spotify?", .command),
        // Certain before, still certain: the app is known. Not so with a word that is no app's name.
        ("Apri subito Safari", .command), ("Apri Safari adesso", .command), ("Apri pure Spotify", .command), ("apri una nuova scheda in Safari subito", .command),
        ("Apri subito Marco", .likelyCommand), ("Apri pure la posta", .likelyCommand), ("Apri pure", .likelyCommand), ("Ciao, mi apri una nuova finestra su Safari.", .command),
    ])
    func idleVerdicts(_ transcript: String, _ verdict: OpenMicVerdict) {
        #expect(idleVerdict(transcript) == verdict)
    }
}
