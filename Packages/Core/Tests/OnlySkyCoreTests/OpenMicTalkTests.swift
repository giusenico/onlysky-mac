// Talk reaches OnlySky. The verdict table of the open microphone filter for greetings, small talk, remarks,
// asks for talk and changes of mind, in every context; `isTalk`; `replacement(in:)`.
import Testing
@testable import OnlySkyCore

private let filter = OpenMicFilter()
private let idle = OpenMicContext()
private let talking = OpenMicContext(inConversation: true)
private let running = OpenMicContext(turnRunning: true)
private let both = OpenMicContext(inConversation: true, turnRunning: true)

/// One line of the verdict table: no context, right after a reply, while a turn runs, both.
struct TalkCase: Sendable, CustomTestStringConvertible {
    let transcript: String
    let idle: OpenMicVerdict
    let talking: OpenMicVerdict
    let running: OpenMicVerdict
    let both: OpenMicVerdict
    var testDescription: String { transcript }

    init(_ transcript: String, _ idle: OpenMicVerdict, _ talking: OpenMicVerdict, _ running: OpenMicVerdict, _ both: OpenMicVerdict) {
        self.transcript = transcript
        self.idle = idle
        self.talking = talking
        self.running = running
        self.both = both
    }
}

@Suite("Talk — the verdict table")
struct OpenMicTalkTableTests {
    private static let talk = OpenMicVerdict.ignore(.notARequest)

    /// Said to somebody in the second person: doubtful, heard in conversation; a question is heard while a turn runs.
    static let smallTalk: [TalkCase] = [
        "Ciao, come stai?", "Come va?", "Tutto bene?", "Come stai oggi?", "Ciao, tutto bene?",
        "Ciao come stai", "Ma come stai?", "Mi senti?", "Ciao! Come va?", "Come va, OnlySky?", "How are you?", "Hi, how are you today?",
        "How's it going?", "Ciao, sono Paolo, come stai?", "Bene, e tu?", "E tu come stai?",
    ].map { TalkCase($0, .unsure, .likelyCommand, .likelyCommand, .likelyCommand) }

    static let greetings: [TalkCase] = [
        "Ciao.", "Buongiorno.", "Buongiorno OnlySky", "Ciao OnlySky!", "OnlySky, ciao", "Ehi OnlySky", "Buonasera", "Buonanotte", "Hello.",
        "Good morning",
    ].map { TalkCase($0, .unsure, .likelyCommand, .unsure, .likelyCommand) }

    static let statements: [TalkCase] = [
        "Sono stanco oggi.", "Mi sembra un po' lento.", "Ieri ho visto un bel film.", "Ieri sono andato al mare con Luca.",
        "Non lo so.", "Secondo me ha ragione lui.", "Mi piace molto questa canzone.", "Ciao, sono stanco", "Tutto bene, grazie.",
        "Senti, ieri ho visto Marco al bar.", "Ho cambiato lavoro.", "Sono Marco", "Era bellissimo, davvero.", "Ieri, ho finito tardi.", "I think he's right.",
        "Yesterday I went to the gym.",
    ].map { TalkCase($0, talk, .likelyCommand, talk, .likelyCommand) }

    static let asksForTalk: [TalkCase] = [
        "Raccontami una barzelletta.", "Parliamo un po'.", "Ma perché parli solo in italiano?", "Perché parli solo in italiano?",
        "Mi racconti una storia?", "Puoi raccontarmi una barzelletta?", "Dai, raccontami qualcosa", "Ciao, raccontami una barzelletta",
        "Parlami di Roma", "Facciamo due chiacchiere", "Consigliami un film", "Fammi ridere", "Let's talk", "Talk to me",
        "Ciao, che ore sono?", "Ma che ore sono?", "Possiamo parlare un po'?", "Posso farti una domanda?", "Voglio parlare con te",
    ].map { TalkCase($0, .likelyCommand, .likelyCommand, .likelyCommand, .likelyCommand) }

    /// Doubtful questions: heard while a turn runs.
    static let questions: [TalkCase] = [
        "Il file è stato salvato?", "Domani c'è la riunione?", "Hai visto la partita ieri?", "Hai aperto Spotify?", "Chi sei?",
        "Oggi che fai?", "Did you find it?", "Possiamo parlare dopo?",
    ].map { TalkCase($0, .unsure, .likelyCommand, .likelyCommand, .likelyCommand) }

    /// Openers that drop the running task.
    static let dropping: [TalkCase] = [
        TalkCase("Lascia stare, apri Spotify.", .unsure, .likelyCommand, .likelyCommand, .likelyCommand),
        TalkCase("Basta, apri Spotify", .unsure, .likelyCommand, .likelyCommand, .likelyCommand),
        TalkCase("Anzi no, la seconda", .unsure, .likelyCommand, .likelyCommand, .likelyCommand),
        TalkCase("Never mind, open Spotify", .unsure, .likelyCommand, .likelyCommand, .likelyCommand),
        TalkCase("Lascia stare la mail, apri Spotify", .unsure, .likelyCommand, .likelyCommand, .likelyCommand),
        TalkCase("Lascia perdere Amazon e cerca su eBay", .unsure, .likelyCommand, .likelyCommand, .likelyCommand),
        TalkCase("Basta cercare, apri Spotify", .unsure, .likelyCommand, .likelyCommand, .likelyCommand),
        TalkCase("Ho cambiato idea.", talk, .likelyCommand, .likelyCommand, .likelyCommand),
    ]

    /// They drop the task with a verb that is an order of its own, but may be about a radio: the judge is asked.
    static let droppingOrders: [TalkCase] = [
        TalkCase("Cambia, voglio una canzone più allegra.", .likelyCommand, .likelyCommand, .likelyCommand, .likelyCommand),
        TalkCase("Cambia canzone, metti Vasco", .likelyCommand, .likelyCommand, .likelyCommand, .likelyCommand),
    ]

    /// Said to a person, on the phone, or noise: exactly as before the request.
    static let unchanged: [TalkCase] = [
        TalkCase("Pronto, chi parla?", talk, talk, talk, talk),
        TalkCase("Pronto?", talk, talk, talk, talk),
        TalkCase("Hello?", talk, talk, talk, talk),
        TalkCase("Ci sentiamo dopo.", talk, talk, talk, talk),
        TalkCase("Ciao ciao", talk, talk, talk, talk),
        TalkCase("Ok, ciao", talk, talk, talk, talk),
        TalkCase("Arrivederci", talk, talk, talk, talk),
        TalkCase("Buongiorno a tutti", talk, talk, talk, talk),
        TalkCase("Ciao Marco", talk, talk, talk, talk),
        TalkCase("Ciao Marco, come va il lavoro?", talk, talk, talk, talk),
        TalkCase("Ciao Marco come stai?", talk, talk, talk, talk),
        TalkCase("Ciao bella, come stai?", talk, talk, talk, talk),
        TalkCase("Come stai, Marco?", talk, talk, talk, talk),
        TalkCase("Come stai Marco?", talk, talk, talk, talk),
        TalkCase("Come stai mamma?", talk, talk, talk, talk),
        TalkCase("Sono stanco, Marco.", talk, talk, talk, talk),
        TalkCase("Sono stanco, amore", talk, talk, talk, talk),
        TalkCase("Marco, raccontami una barzelletta", .unsure, .unsure, .unsure, .unsure),
        TalkCase("Raccontami una barzelletta, Marco", .unsure, .likelyCommand, .unsure, .likelyCommand),
        TalkCase("Raccontami una barzelletta Marco", .unsure, .likelyCommand, .unsure, .likelyCommand),
        TalkCase("Marco, hai visto le chiavi?", .unsure, .unsure, .unsure, .unsure),
        TalkCase("Marco hai visto le chiavi?", .unsure, .likelyCommand, .unsure, .likelyCommand),
        TalkCase("Ma Marco, dove sei?", .unsure, .likelyCommand, .unsure, .likelyCommand),
        TalkCase("Signora Maria, viene domani?", .unsure, .likelyCommand, .unsure, .likelyCommand),
        TalkCase("Basta, Marco!", .unsure, .unsure, .unsure, .unsure),
        TalkCase("Lascia stare Marco", .unsure, .likelyCommand, .unsure, .likelyCommand),
        TalkCase("Lascia stare, Marco, apri la porta", .unsure, .likelyCommand, .unsure, .likelyCommand),
        TalkCase("Lascia stare Marco e apri la porta", .unsure, .likelyCommand, .unsure, .likelyCommand),
        TalkCase("Non importa, Marco non viene", .unsure, .likelyCommand, .unsure, .likelyCommand),
        TalkCase("Lascia stare quella finestra", .unsure, .likelyCommand, .unsure, .likelyCommand),
        TalkCase("Parliamo dopo", .unsure, .likelyCommand, .unsure, .likelyCommand),
        TalkCase("Raccontami", .ignore(.tooShort), .ignore(.tooShort), .ignore(.tooShort), .ignore(.tooShort)),
        TalkCase("Grazie a tutti.", .ignore(.filler), .ignore(.filler), .ignore(.filler), .ignore(.filler)),
        TalkCase("Grazie.", .ignore(.filler), .ignore(.acknowledgement), .ignore(.filler), .ignore(.acknowledgement)),
        TalkCase("Sì.", .ignore(.approvalLike), .ignore(.approvalLike), .ignore(.approvalLike), .ignore(.approvalLike)),
        TalkCase("Anzi no, continua", .unsure, .likelyCommand, .unsure, .likelyCommand),
        TalkCase("Non importa, va bene così", .unsure, .likelyCommand, .unsure, .likelyCommand),
        TalkCase("Il volume è troppo alto", .unsure, .likelyCommand, .unsure, .likelyCommand),
        TalkCase("Amazon", .ignore(.tooShort), .ignore(.tooShort), .ignore(.tooShort), .ignore(.tooShort)),
        TalkCase("Lascia stare", .command, .command, .command, .command),
    ] + OpenMicIgnoreTests.conversation.suffix(2).map { TalkCase($0, talk, talk, talk, talk) }

    /// The sentences said to OnlySky, or possibly so.
    static let heard: [TalkCase] = [smallTalk, greetings, statements, asksForTalk, questions, dropping].flatMap { $0 }

    @Test("each sentence in each context", arguments: [heard, droppingOrders, unchanged].flatMap { $0 })
    func verdicts(_ line: TalkCase) {
        #expect(filter.judge(line.transcript, context: idle) == line.idle, "no context")
        #expect(filter.judge(line.transcript, context: talking) == line.talking, "in conversation")
        #expect(filter.judge(line.transcript, context: running) == line.running, "turn running")
        #expect(filter.judge(line.transcript, context: both) == line.both, "in conversation, turn running")
    }

    @Test("a change of mind that only tells a story is a statement: not heard with no conversation open")
    func changeOfMindStory() {
        let transcript = "Ho cambiato idea, Marco non viene"
        #expect(filter.judge(transcript, context: idle) == .ignore(.notARequest))
        #expect(filter.judge(transcript, context: running) == .ignore(.notARequest))
        #expect(filter.judge(transcript, context: talking) == .likelyCommand)
    }

    @Test("OnlySky's name still makes a sentence certain", arguments: [
        "OnlySky, come stai?", "OnlySky, raccontami una barzelletta", "OnlySky, mi senti?", "Ciao OnlySky, come stai?",
    ])
    func named(_ transcript: String) {
        for context in [idle, talking, running, both] {
            #expect(filter.judge(transcript, context: context) == .command, "\(context)")
        }
    }

    @Test("talk alone is never certain: only the name makes it so")
    func neverCertain() {
        for line in Self.heard {
            for context in [idle, talking, running, both] {
                #expect(filter.judge(line.transcript, context: context) != .command, "\(line.transcript) in \(context)")
            }
        }
    }
}

@Suite("Talk — isTalk")
struct OpenMicIsTalkTests {
    @Test("greetings, small talk, statements and asks for talk are talk", arguments: [
        "Ciao.", "Buongiorno OnlySky", "Ciao, come stai?", "Come va?", "Tutto bene?", "OnlySky, come stai?", "Mi senti?",
        "Sono stanco oggi.", "Oggi sono stanco", "Mi sembra un po' lento.", "Ieri ho visto un bel film.", "ieri ho visto un bel sito",
        "OnlySky, ieri ho visto un sito", ", ieri ho visto un bel sito", "Ma sono stanco", "Raccontami una barzelletta.",
        "Dimmi una barzelletta", "Parliamo un po'.", "Ma perché parli solo in italiano?", "Perché non mi rispondi?", "Chi sei?",
        "Come ti chiami?", "Cosa sai fare?", "Parli italiano?", "Arrivederci", "Ciao Marco", "Tell me a joke", "How are you?",
        "Who are you?", "What can you do?", "Bene, e tu?", "Mi chiamo Paolo", "Possiamo parlare un po'?", "Sei bravissimo!",
    ])
    func talk(_ transcript: String) {
        #expect(filter.isTalk(transcript))
    }

    @Test("requests, questions about the screen or the task, noise and lone answers are not", arguments: [
        "", "   ", "...", "Mm.", "Grazie a tutti.", "Grazie mille", "Sì", "Ok, procedi", "Perfetto", "Stop", "Annulla", "OnlySky",
        "Smetti di ascoltare", "Apri Safari", "Scorri giù", "Cerca un regalo su Amazon", "Puoi aprire la mail?", "Ciao, apri Safari",
        "Cosa vedi?", "Che ore sono?", "Il file è stato salvato?", "Hai finito?", "Come giudichi questo grafico?",
        "Secondo te quale conviene?", "Raccontami cosa c'è in questa pagina", "Parlami di questo", "Raccontami una barzelletta e poi apri Spotify",
        "Perché non rispondi a Marco?", "Sono stanco, metti un po' di musica", "Ieri ho visto un sito, cerca il nome",
        "vorrei il documento di ieri", "Lascia stare, apri Spotify.", "Compila il modulo con i miei dati", "Tell me what this says",
    ])
    func notTalk(_ transcript: String) {
        #expect(!filter.isTalk(transcript))
    }

    @Test("a long dictated sentence with a request in it is not talk; a monologue is")
    func long() {
        let monologue = OpenMicIgnoreTests.conversation.last!
        #expect(filter.isTalk(monologue))
        #expect(!filter.isTalk(monologue + ", adesso apri la mail"))
    }
}

@Suite("Change of mind — replacement(in:)")
struct OpenMicReplacementTests {
    @Test("the request after an opener that drops the task", arguments: [
        ("Lascia stare, apri Spotify.", "apri Spotify."),
        ("No aspetta, cerca invece i voli", "cerca invece i voli"),
        ("No, aspetta, cerca invece i voli", "cerca invece i voli"),
        ("Anzi no, chiudi tutto", "chiudi tutto"),
        ("lascia perdere cerca i voli per Roma", "cerca i voli per Roma"),
        ("Lascia stare e apri Spotify", "apri Spotify"),
        ("Lascia stare, ora apri Spotify", "apri Spotify"),
        ("Lascia stare, invece apri Spotify", "apri Spotify"),
        ("Lascia stare. Puoi aprire Spotify?", "Puoi aprire Spotify?"),
        ("Lascia stare, mi apri Spotify?", "mi apri Spotify?"),
        ("Lascia stare, apri Spotify, grazie", "apri Spotify, grazie"),
        ("Ok, lascia stare, apri Spotify", "apri Spotify"),
        ("OnlySky, lascia stare, apri Spotify", "apri Spotify"),
        ("Lascia stare, no, aspetta, apri Spotify", "apri Spotify"),
        ("No aspetta un attimo, apri Spotify", "apri Spotify"),
        ("Ho cambiato idea, apri l'App Store", "apri l'App Store"),
        ("Basta, apri Spotify", "apri Spotify"),
        ("Cambia: metti una canzone allegra", "metti una canzone allegra"),
        ("Annulla e cerca i voli per Roma", "cerca i voli per Roma"),
        ("Lascia stare, chiudi quella", "chiudi quella"),
        ("Never mind, open Spotify", "open Spotify"),
        ("No wait, search for flights", "search for flights"),
        ("Actually no, close everything", "close everything"),
    ])
    func found(_ transcript: String, _ request: String) {
        #expect(filter.replacement(in: transcript) == request)
    }

    @Test("nil: nothing follows, no request verb follows, a mere correction, an approval, or a person is called", arguments: [
        "", "   ", "Lascia stare", "Lascia stare.", "Lascia stare, grazie", "Anzi no", "No aspetta", "Apri Spotify",
        // No request verb.
        "Cambia, voglio una canzone più allegra.", "Lascia stare, la seconda", "Lascia stare quella finestra", "Lascia stare Marco",
        "Lascia stare, prima chiudi la mail", "Ho cambiato idea su Marco",
        // One thing is dropped, maybe not the task: an instruction for it ("cerca su eBay" alone would lose what to look for).
        "Lascia perdere Amazon e cerca su eBay", "Lascia stare la mail, apri Spotify", "Basta cercare, apri Spotify",
        // A correction or an addition for the running task.
        "no, l'altro", "anche in inglese", "anzi, più grande", "No, chiudi quella", "Anzi, apri Safari", "Aspetta, prima chiudi la mail",
        "No aspetta, chiudi quella", "No aspetta, aprilo in Chrome", "No aspetta, apri anche Spotify",
        // Words that approve, resume or stop never start anything.
        "Lascia stare, vai", "Anzi no, continua", "Anzi no, vai avanti", "Anzi no, procedi pure", "Lascia stare, conferma",
        "Lascia stare, fermati", "Lascia stare, annulla",
        // «Basta cercare» asks to stop searching; «Annulla copia» names what to stop.
        "Basta cercare, è tardi", "Basta scrivere", "Annulla copia", "Stop download", "Cancel the order and open Spotify",
        // Said to a person.
        "Lascia stare, apri la porta, Marco", "Lascia stare, Marco, apri la porta", "Marco, lascia stare, apri la porta",
    ])
    func none(_ transcript: String) {
        #expect(filter.replacement(in: transcript) == nil)
    }

    @Test("a replacement is always at least likely while a turn runs")
    func admitted() {
        for transcript in ["Lascia stare, apri Spotify.", "No aspetta, cerca invece i voli", "Anzi no, chiudi tutto", "Basta, apri Spotify"] {
            #expect(filter.replacement(in: transcript) != nil)
            #expect(filter.judge(transcript, context: running) == .likelyCommand, "\(transcript)")
        }
    }
}

@Suite("OpenMicFilter: changing what plays")
struct OpenMicChangeRequestTests {
    @Test("«cambia…» and «suona…» are requests, also while a turn runs", arguments: ["Cambia canzone.", "Suona qualcosa di allegro."])
    func changeRequests(_ sentence: String) {
        let filter = OpenMicFilter()
        #expect(filter.judge(sentence, context: OpenMicContext()) == .likelyCommand)
        #expect(filter.judge(sentence, context: OpenMicContext(turnRunning: true)) == .likelyCommand)
    }
}
