// Open microphone filter: which transcripts of the always-on microphone are commands, which are noise or
// conversation, and which need the small model.
import Testing
@testable import OnlySkyCore

private let filter = OpenMicFilter()

@Suite("Open microphone — commands")
struct OpenMicCommandTests {
    /// Certain: the session runs these at once.
    static let commands: [String] = [
        // The instant grammar (fixed phrases, scrolling, opening apps, typing, stop words).
        "Scorri giù.", "Scorri giù di cinque", "Apri Safari.", "Torna indietro", "Basta!", "Fermati.", "Copia", "Incolla qui",
        "Nuova scheda", "Ricarica la pagina", "Pagina giù", "Passa a Slack", "Stop", "Annulla", "Scrivi ciao a tutti",
        "Ok, apri Spotify", "Chiudi la scheda, grazie", "Indietro", "Seleziona tutto", "Salva", "Zoom avanti", "Schermo intero",
        "Premi invio", "Vai in fondo", "Chiudi questa scheda", "Scheda successiva", "Riapri la scheda chiusa", "Scroll down",
        "Go back", "New tab", "Reload the page", "Select all", "Lascia stare", "Ferma tutto", "Basta così", "Open Safari",
        "Scorri su di tre",
        // Stop listening.
        "Smetti di ascoltare", "Spegni il microfono.",
        // A listed verb after a polite ask, «per favore»/«please», or «mi».
        "Per favore, apri la mail di Marco", "Puoi aprire il file del preventivo?", "Potresti cercare voli per Londra?",
        "Riesci a leggere questa mail?", "Mi apri le impostazioni?", "Mi cerchi il numero di Marco?", "Can you open Spotify?",
        "Could you translate this page?", "Per favore rispondi a Giulia che arrivo",
        "Puoi scrivere a Marco che sono in ritardo?", "Potresti riassumere questa pagina?",
        "Riusciresti a trovare il PDF della fattura?", "Mi mandi il file a Luca?", "Mi leggi l'ultima mail?",
        "Please search for flights to Rome", "Could you send this to Anna?", "Would you open the downloads folder?",
        "Can you scroll to the comments?", "Ok, per favore salva il documento",
        "Dai, puoi riprovare?", "Mi puoi aprire Spotify?",
        // A verb with an attached first-person pronoun ("me" in English).
        "Mostrami le offerte", "Leggimi l'ultima mail", "Spiegami questo grafico", "Fammi vedere le foto", "Dimmi cosa c'è scritto",
        "Aprimi il calendario", "Cercami un volo per Parigi", "Mandami il link", "Dimmelo in breve", "Traducimi questa frase",
        "Riassumimi l'articolo", "Show me my calendar", "Tell me what's on the screen",
        // Addressed by name.
        "OnlySky, apri il calendario", "OnlySky, cerca le offerte",
        // Short questions in the second person or about the screen itself.
        "Cosa vedi?", "Che cosa vedi sullo schermo?", "Cosa c'è scritto qui?", "What's on screen?", "What do you see?",
        "Cosa c'è sullo schermo?", "Che c'è scritto in questa mail?", "What does the screen say?",
    ]

    /// Probably for OnlySky, but someone else could be meant: the session checks the addressee first.
    static let likelyCommands: [String] = [
        "Please close this window", "Per piacere, chiudi tutte le finestre",
        "Scrivi a Marco che arrivo tra dieci minuti", "Rispondi a questa mail dicendo che va bene", "Manda un messaggio a Giulia",
        "Riassumi questa pagina", "Traduci il testo in inglese", "Aggiungi un evento al calendario per domani alle tre",
        "Ok, cerca la ricetta della carbonara", "Allora, chiudi tutte le finestre", "Dai, riprova", "Senti, salva il documento",
        "Continua", "Riprova", "Aprilo", "Clicca su Accedi", "Premi il pulsante blu", "Seleziona la seconda riga", "Vai su YouTube",
        "Scarica il PDF", "Crea una nuova cartella sulla scrivania", "Elimina questo file", "Sposta la finestra a destra",
        "Rinomina il file in fattura", "Metti in pausa il video", "Avvia la presentazione", "Controlla se ci sono nuove mail",
        "Compila il modulo con i miei dati", "Togli il filtro", "Ingrandisci la finestra", "Riduci la finestra", "Sì, apri la mail",
        "No, chiudi quella", "Ciao, apri Safari e cerca il meteo", "Grazie, ora chiudi tutto", "Search for flights to Rome",
        "Go to the next page", "Take a screenshot", "Try again", "Read this email", "Summarize this article",
        // The examples of the ruling: imperatives that may be aimed at someone else, third-person look-alikes.
        "Cerca un libro di cucina su Amazon", "Apri la porta, Marco", "Vai a casa", "Verifica di matematica domani",
        "Cerca sempre di fregarmi", "Alzati",
        // Questions that only have a screen word.
        "Cosa ne pensi della foto?", "Dove sono i miei file?", "C'è una notifica nuova?", "Quale pagina è aperta?",
        "What's on the page?",
        // Questions to an assistant (conversation ruling; these were unsure before it).
        "Che ore sono?", "Quanto costa?", "Perché non funziona?", "Che tempo fa domani?", "Cosa dice Marco?",
    ]

    @Test("these transcripts are certain commands", arguments: commands)
    func command(_ transcript: String) {
        #expect(filter.judge(transcript, awaitingAnswer: false) == .command, "\(transcript)")
    }

    @Test("these transcripts are likely commands", arguments: likelyCommands)
    func likelyCommand(_ transcript: String) {
        #expect(filter.judge(transcript, awaitingAnswer: false) == .likelyCommand, "\(transcript)")
    }

    @Test("every listed request verb starts a likely command plain, a certain one after a polite ask, unless what it does would be missed")
    func everyVerb() {
        let grammar = InstantGrammar()
        func plain(_ transcript: String) -> Bool {
            let verdict = filter.judge(transcript, awaitingAnswer: false)
            return verdict == .likelyCommand || (verdict == .command && grammar.match(transcript) != nil)
        }
        let missed = OpenMicTables.deletionStems + ["chiud", "close", "tagli", "cut", "ricaric", "reload", "refresh"]
        func asked(_ verb: String) -> OpenMicVerdict { missed.contains(where: verb.hasPrefix) ? .likelyCommand : .command }
        for (imperative, infinitive) in OpenMicTables.italianVerbs {
            #expect(plain("\(imperative.capitalized) il documento"), "\(imperative)")
            #expect(filter.judge("Per favore \(imperative) il documento.", awaitingAnswer: false) == asked(imperative), "\(imperative)")
            #expect(filter.judge("Puoi \(infinitive) il documento?", awaitingAnswer: false) == asked(infinitive), "\(infinitive)")
            #expect(filter.judge("\(imperative.capitalized)mi il documento", awaitingAnswer: false) == asked(imperative), "\(imperative)mi")
        }
        for verb in OpenMicTables.englishVerbs {
            #expect(plain("\(verb.capitalized) the document"), "\(verb)")
            #expect(filter.judge("Can you \(verb) the document?", awaitingAnswer: false) == asked(verb), "\(verb)")
        }
    }

    @Test("a long sentence that starts with a request verb is never ignored")
    func longVerbStart() {
        let tail = Array(repeating: "e poi anche quella cosa", count: 10).joined(separator: " ")
        let verdict = filter.judge("Cerca il documento \(tail)", awaitingAnswer: false)
        #expect(verdict == .unsure || verdict == .command, "\(verdict)")
    }

    @Test("stop-listening phrases are commands too")
    func stopListeningIsCommand() {
        #expect(filter.judge("Smetti di ascoltare", awaitingAnswer: false) == .command)
        #expect(filter.judge("Spegni il microfono.", awaitingAnswer: false) == .command)
    }
}

@Suite("Open microphone — ignored")
struct OpenMicIgnoreTests {
    static let empty: [String] = ["", "   ", "...", "?!", "♪♪", " — "]
    static let fillers: [String] = [
        "Mm.", "Mmm", "Eh", "Ehm...", "Grazie.", "Grazie a tutti.", "Grazie mille!", "Sottotitoli a cura di QTSS",
        "Sottotitoli creati dalla comunità Amara.org", "Thank you.", "Thanks for watching!", "Thank you for watching.",
        "Boh", "Mah...", "Per favore", "[Musica]", "Iscriviti al canale!", "Grazie per la visione", "You", "Allora...", "E adesso?",
        "Quindi?",
    ]
    /// Lone approvals and refusals (conversation ruling; these were fillers before it). «Annulla» (Undo) and «Continua»
    /// (OnlySky's resume word) keep their verdicts when no turn runs.
    static let approvals: [String] = [
        "Ah, ok.", "Sì.", "No.", "Ok.", "Okay", "Va bene.", "Sì, sì.", "Uhm, sì", "D'accordo", "Ok grazie",
    ]
    static let tooShort: [String] = ["Amazon", "Pizza.", "Marco", "Domani", "Gatto", "Mamma", "Due", "Bello!", "Perché?"]
    static let conversation: [String] = [
        "Ieri sono andato al mare con Luca.", "Secondo me ha ragione lui.", "Lui ha detto che arriva domani.", "Pronto?",
        "Pronto, chi parla?", "Ciao Marco, come stai?", "Ci sentiamo dopo.", "Ciao ciao", "Buongiorno a tutti", "Io non ci vado stasera.",
        "Mi sono svegliato tardi stamattina.", "Abbiamo finito la riunione alle sei.", "Era bellissimo, davvero.", "Non lo so.",
        "Yesterday I went to the gym.", "I think he's right.", "She said she'd call later.", "Hello?", "Talk to you later.",
        "Mi piace molto questa canzone.", "Senti, ieri ho visto Marco al bar.",
        "Allora io stamattina mi sveglio e trovo la macchina con una gomma a terra quindi chiamo mio fratello che però era al lavoro "
            + "e alla fine ho dovuto aspettare quasi due ore il carro attrezzi sotto la pioggia senza ombrello e senza niente da fare",
        "La riunione di ieri è andata bene ma il cliente voleva altre modifiche al progetto e quindi dobbiamo rivedere tutto il piano "
            + "entro la fine del mese con il team di Milano e quello di Roma che però non sono d'accordo sulle priorità",
    ]

    @Test("nothing but whitespace or punctuation", arguments: empty)
    func isEmpty(_ transcript: String) {
        #expect(filter.judge(transcript, awaitingAnswer: false) == .ignore(.empty), "«\(transcript)»")
        #expect(filter.judge(transcript, awaitingAnswer: true) == .ignore(.empty), "«\(transcript)»")
    }

    @Test("interjections, noise hallucinations and lone answers", arguments: fillers)
    func isFiller(_ transcript: String) {
        #expect(filter.judge(transcript, awaitingAnswer: false) == .ignore(.filler), "\(transcript)")
    }

    @Test("approvals and refusals", arguments: approvals)
    func isApproval(_ transcript: String) {
        #expect(filter.judge(transcript, awaitingAnswer: false) == .ignore(.approvalLike), "\(transcript)")
    }

    @Test("one word that is not a command", arguments: tooShort)
    func isTooShort(_ transcript: String) {
        #expect(filter.judge(transcript, awaitingAnswer: false) == .ignore(.tooShort), "\(transcript)")
    }

    @Test("clear conversation", arguments: conversation)
    func isConversation(_ transcript: String) {
        #expect(filter.judge(transcript, awaitingAnswer: false) == .ignore(.notARequest), "\(transcript)")
    }

    @Test("the counts the brief asks for")
    func counts() {
        #expect(OpenMicCommandTests.commands.count >= 80)
        #expect(OpenMicCommandTests.likelyCommands.count >= 20)
        #expect(Self.empty.count + Self.fillers.count + Self.approvals.count + Self.tooShort.count + Self.conversation.count >= 70)
        #expect(OpenMicUnsureTests.unsure.count >= 31)
    }
}

@Suite("Open microphone — unsure")
struct OpenMicUnsureTests {
    static let unsure: [String] = [
        "Il secondo", "Amazon punto it", "Non aprire niente", "Vorrei comprare un biglietto per Roma",
        "Ho bisogno che tu apra la mail", "Marco, apri la porta", "Aspetta un attimo", "Domani c'è la riunione?", "Il volume è troppo alto",
        "Questo non funziona", "Cerca sempre di fregarmi?", "Vai al cinema stasera?",
        "La pagina non si carica", "No, aspetta", "Aiuto", "Help", "Tipo questa cosa qui", "Hai visto la partita ieri?",
        "Lo schermo è tutto nero", "Il file è stato salvato?", "Hmm, forse dopo", "Fai come vuoi", "Ieri sono andato a cercare casa",
        "Secondo me dovresti chiudere la finestra",
        "Ieri sono andato al mare con Luca, adesso cerca le foto", "Ciao Marco, ci vediamo dopo, intanto apri la mail",
        "Avanti", "Next", "Aspetta", "Giù", "Su", "Wait",
        // Greetings and small talk (these were conversation before it).
        "Ciao!", "Ciao, come stai?", "How are you?",
    ]

    @Test("doubtful transcripts go to the small model", arguments: unsure)
    func isUnsure(_ transcript: String) {
        #expect(filter.judge(transcript, awaitingAnswer: false) == .unsure, "\(transcript)")
    }
}

@Suite("Open microphone — awaiting an answer")
struct OpenMicAwaitingTests {
    @Test("every non-empty, non-noise transcript answers the question", arguments: [
        "Sì", "No.", "Amazon", "Il secondo", "Ok", "Va bene, procedi", "Ciao come stai", "Pronto", "Ieri", "Marco",
        "Quello in alto a destra", "Sì, grazie", "No grazie", "Grazie.", "Grazie mille",
    ])
    func answers(_ transcript: String) {
        #expect(filter.judge(transcript, awaitingAnswer: true) == .command, "\(transcript)")
    }

    @Test("noise stays noise", arguments: ["Mm.", "Ehm", "Grazie a tutti", "Sottotitoli a cura di QTSS", "Thank you.", "You", "[Musica]"])
    func noise(_ transcript: String) {
        #expect(filter.judge(transcript, awaitingAnswer: true) == .ignore(.filler), "\(transcript)")
    }
}

@Suite("Open microphone — stop listening")
struct OpenMicStopListeningTests {
    @Test("whole-utterance stop-listening phrases", arguments: [
        "smetti di ascoltare", "Smetti di ascoltarmi.", "Non ascoltare più", "Disattiva l'ascolto", "Spegni l'ascolto",
        "Spegni il microfono", "Stop listening", "Stop ascolto", "Per favore, smetti di ascoltare.", "Ok, spegni il microfono!",
        "Smetti di ascoltare per favore", "Stop listening, please.", "Smetti di ascoltare per ora",
    ])
    func positives(_ transcript: String) {
        #expect(filter.isStopListening(transcript), "\(transcript)")
    }

    @Test("sentences that only contain a stop-listening phrase do not stop it", arguments: [
        "smetti di ascoltare quella musica", "Non ascoltare quello che dice", "Smetti", "Ascolta", "Spegni la luce", "Stop",
        "Smetti di ascoltare quella canzone e apri Spotify", "Spegni il microfono di Marco", "Fermati", "", "Basta",
    ])
    func negatives(_ transcript: String) {
        #expect(!filter.isStopListening(transcript), "\(transcript)")
    }
}

@Suite("Open microphone — stop while running")
struct OpenMicRunningStopTests {
    @Test("InstantGrammar.isStop(_:whileRunning:) is the public stop check while a task runs")
    func runningStop() {
        let grammar = InstantGrammar()
        #expect(grammar.isStop("Annulla", whileRunning: true))
        #expect(!grammar.isStop("Annulla", whileRunning: false))
        #expect(grammar.isStop("Basta così", whileRunning: false))
    }
}
