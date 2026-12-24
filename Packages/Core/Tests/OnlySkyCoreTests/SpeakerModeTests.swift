// "ascolta solo me" / "ascolta tutti". A wrong yes changes who may command, so most of these are refusals.
import OnlySkyContract
import Testing
@testable import OnlySkyCore

private let grammar = InstantGrammar()
private let filter = OpenMicFilter()

@Suite("Who may command — speakerMode(_:)")
struct SpeakerModeTests {
    static let onlyOwner = [
        // The request's own.
        "ascolta solo me", "rispondi solo a me", "accetta comandi solo da me", "gli altri non possono darti comandi", "non ascoltare gli altri",
        // Words around, a time, pauses.
        "Ascolta solo me.", "OnlySky, ascolta solo me!", "Ciao OnlySky, ascolta solo me, per favore.", "Ok, ascolta solo me, grazie", "Ehi Only Sky, per favore, rispondi solo a me",
        "Da ora ascolta solo me", "D'ora in poi ascolta solo me", "D’ora in avanti, ascolta solo me.", "Adesso ascolta solo me", "Ascolta solo me, da ora in poi", "Ascolta, da ora in poi, solo me",
        "Ascolta da adesso solo me", "Per ora ascolta solo me", "No, ascolta solo me", "Anzi, ascolta solo me", "Ascolta, ascolta solo me", "Mi raccomando, ascolta solo me", "Tu ascolta solo me",
        // Other words for it.
        "Ascolta soltanto me", "Ascolta solamente me", "Ascolta esclusivamente me", "Ascolta sempre e solo me", "Ascolta solo la mia voce", "Rispondi solo alla mia voce", "Ascolta solo i miei comandi",
        "Obbedisci solo a me", "Dai retta solo a me", "Dai, dai retta solo a me", "Accetta ordini solo da me", "Accetta solo comandi da me", "Prendi ordini solo da me", "Accetta solo i miei comandi",
        "Esegui solo i miei comandi", "Segui solo i miei comandi", "Ascolta me e nessun altro", "Ascolta me, non gli altri", "Ascolta me e basta", "Ascolta solo me e nessun altro",
        "Devi ascoltare solo me", "Devi rispondere solo a me", "Da ora devi accettare comandi solo da me", "D'ora in poi devi ascoltare soltanto me", "Continua ad ascoltare solo me", "Torna ad ascoltare solo me",
        // The others.
        "Le altre persone non possono darti comandi", "Altre persone non possono darti ordini", "Gli altri non possono comandarti", "Gli altri non possono parlarti", "Gli altri non ti possono dare comandi",
        "Gli altri non possono più darti comandi", "Da ora gli altri non possono darti comandi", "Gli altri, da ora, non possono darti comandi", "Gli altri non devono darti ordini", "Non possono darti comandi gli altri",
        "Nessun altro può darti comandi", "Nessun'altra persona può darti comandi", "Nessuno tranne me può darti comandi", "Non può darti comandi nessun altro", "Solo io posso darti comandi", "Soltanto io ti posso dare ordini",
        "Non ascoltare più gli altri", "Non ascoltare nessun altro", "Non ascoltare le altre persone", "Non ascoltare altri", "Non devi ascoltare gli altri", "Non devi più ascoltare nessun altro", "Smetti di ascoltare gli altri",
        "Non accettare comandi da nessun altro", "Non accettare più ordini dagli altri", "Non eseguire i comandi degli altri", "Non dare retta agli altri", "Non obbedire a nessun altro",
        // Said twice.
        "Ascolta solo me, non ascoltare gli altri", "Ascolta solo me. Gli altri non possono darti comandi.", "Non ascoltare gli altri e ascolta solo me", "Gli altri non possono darti comandi, solo io",
        // English.
        "Listen only to me", "Only listen to me", "Listen to me only", "Please listen only to me", "From now on, only listen to me", "OnlySky, respond only to me, please", "Answer only to me", "Take commands only from me",
        "Only accept commands from me", "You must listen only to me", "Listen to me and no one else", "Don't listen to anyone else", "Don’t listen to the others", "Do not listen to other people", "Stop listening to the others",
        "Others can't give you commands", "The others cannot give you orders", "No one else can give you commands", "Only I can give you commands", "Don't take orders from anybody else", "Only follow my commands",
        // A yes, a wish.
        "Sì, ascolta solo me", "Sì ascolta solo me", "Si, ascolta solo me", "Ok, sì, ascolta solo me", "Yes, listen only to me",
        "Voglio che ascolti solo me", "Vorrei che ascoltassi solo me", "Voglio che tu ascolti solo me", "Da ora voglio che ascolti solo me", "OnlySky, vorrei che tu ascoltassi solo me, per favore", "Voglio che rispondi solo a me",
        "Voglio che tu risponda solo a me", "Voglio che accetti comandi solo da me", "Voglio che ascolti me e nessun altro", "Non voglio che gli altri ti diano comandi", "Non voglio che altre persone ti diano ordini",
        "Non voglio più che gli altri ti diano comandi", "Non voglio che nessun altro ti dia comandi", "Voglio che gli altri non ti diano comandi", "Non voglio che gli altri possano darti comandi",
        "Non voglio che ascolti gli altri", "Non voglio che tu ascolti nessun altro", "Non voglio che accetti comandi dagli altri",
        "I want you to listen only to me", "I want you to only listen to me", "I'd like you to listen only to me", "I don't want you to listen to the others", "I don't want anyone else to give you commands",
    ]

    static let everyone = [
        "ascolta tutti", "possono parlare tutti", "possono darti comandi anche gli altri", "non ascoltare più solo me",
        "Ascolta tutti.", "OnlySky, ascolta tutti per favore", "Buongiorno OnlySky, ascolta tutti", "Da ora ascolta tutti", "Adesso ascolta di nuovo tutti", "Ascolta tutti, d'ora in poi", "Anzi, ascolta tutti",
        "Ascolta pure tutti", "Ascolta tutti quanti", "Ascolta chiunque", "Ascolta chiunque parli", "Ascolta anche gli altri", "Ascolta anche le altre persone", "Ascolta pure gli altri", "Devi ascoltare tutti",
        "Torna ad ascoltare tutti", "Ricomincia ad ascoltare tutti", "Accetta comandi da tutti", "Accetta ordini anche dagli altri", "Prendi ordini da chiunque", "Obbedisci a tutti", "Esegui i comandi di tutti",
        "Tutti possono parlare", "Ora possono parlare tutti", "Tutti possono darti comandi", "Tutti ti possono dare comandi", "Possono darti comandi tutti", "Possono parlare anche gli altri", "Anche gli altri possono darti comandi",
        "Gli altri possono darti comandi", "Le altre persone possono darti ordini", "Possono darti ordini anche altre persone", "Chiunque può darti comandi", "Può darti comandi chiunque", "Ti possono parlare anche gli altri",
        "Non ascoltare solo me", "Non devi ascoltare solo me", "Non devi più ascoltare solo me", "Da ora non ascoltare più solo me", "Non rispondere più solo a me", "Non rispondere solo a me", "Non accettare più comandi solo da me",
        "Smetti di ascoltare solo me", "Non ascoltare solo la mia voce", "Ascolta tutti, non solo me", "Non ascoltare più solo me, ascolta tutti", "Non ascoltare solo me e ascolta anche gli altri",
        "Listen to everyone", "Listen to everybody, please", "Listen to everyone again", "From now on listen to anyone", "Everyone can talk", "Everybody can speak", "Anyone can give you commands", "Everyone can talk to you",
        "Others can give you commands too", "Listen to the others too", "Don't listen only to me", "Don't only listen to me", "Stop listening only to me", "Take commands from everyone", "You must listen to everyone",
        "Sì, ascolta tutti", "Voglio che ascolti tutti", "Voglio che ascolti anche gli altri", "Ora voglio che ascolti tutti", "Voglio che anche gli altri possano darti comandi",
    ]
    /// The session has already stopped what there was to stop, and gives the whole sentence.
    static let afterStop: [(String, SpeakerMode)] = [
        ("Basta, ascolta solo me", .onlyOwner), ("Lascia stare, ascolta solo me", .onlyOwner), ("Stop, listen only to me", .onlyOwner), ("Stop. Ascolta solo me.", .onlyOwner), ("Basta ascolta solo me", .onlyOwner),
        ("Basta così, da ora ascolta solo me", .onlyOwner), ("No, basta, ascolta solo me!", .onlyOwner), ("OnlySky, fermati, rispondi solo a me", .onlyOwner), ("Fermati e rispondi solo a me", .onlyOwner),
        ("Stop stop, ascolta solo me", .onlyOwner), ("Lascia perdere, non ascoltare gli altri", .onlyOwner), ("Smettila, ascolta solo me", .onlyOwner), ("Basta, voglio che ascolti solo me", .onlyOwner),
        ("Basta, ascolta tutti", .everyone), ("Never mind, listen to everyone", .everyone), ("Ferma tutto, non ascoltare più solo me", .everyone),
    ]

    @Test("only the owner", arguments: onlyOwner)
    func owner(_ utterance: String) {
        #expect(grammar.speakerMode(utterance) == .onlyOwner)
    }

    @Test("everyone", arguments: everyone)
    func all(_ utterance: String) {
        #expect(grammar.speakerMode(utterance) == .everyone)
    }

    @Test("a stop word in front changes nothing", arguments: afterStop)
    func stopFirst(_ utterance: String, _ mode: SpeakerMode) {
        #expect(grammar.speakerMode(utterance) == mode)
        #expect(!grammar.isStop(utterance, whileRunning: true))
        #expect(!filter.isStopListening(utterance))
        #expect(grammar.match(utterance) == nil)
    }

    @Test("nil: a stop word elsewhere or with something else, and «annulla», which is Undo when nothing runs", arguments: [
        "Ascolta solo me, basta", "Ascolta tutti, stop", "Ascolta solo me. Basta, non ascoltare gli altri", "Basta ascoltare solo me", "Basta ascoltare gli altri", "Basta, apri Safari", "Basta, puoi ascoltare solo me?", "Basta, ascoltami",
        "Lascia stare gli altri", "Lascia stare gli altri, ascolta solo me", "Lascia stare", "Basta", "Basta, non ascoltare più", "Basta, smetti di ascoltare", "Stop, stop listening", "Stop listening. Only to me", "Basta e", "Non fermarti, ascolta solo me",
        "Annulla, ascolta solo me", "Cancel, listen only to me", "Aspetta, ascolta solo me", "Stop, Marco, ascolta solo me",
        // Perhaps a question whose "?" was not heard.
        "Basta. E gli altri possono darti comandi",
    ])
    func stopElsewhere(_ utterance: String) {
        #expect(grammar.speakerMode(utterance) == nil)
    }

    @Test("nil: other wishes. The ones that let everybody in are only the three listed", arguments: [
        "Voglio ascoltare solo me", "Voglio che ascolti solo Marco", "Voglio che ascolti", "Voglio che ascolti me", "Voglio che mi ascolti", "Voglio che lui ascolti solo me", "Voglio che Marco ascolti solo me", "Vorrei che ascoltassi solo me?",
        "Se vuoi che ascolti solo me", "Vuoi che ascolti solo te", "Gli ho detto che voglio che ascolti solo me", "Voglio che ascolti solo me e apri Safari", "Non voglio che ascolti solo me", "Non voglio che ascolti tutti", "Non voglio che ascolti",
        "Non voglio che ascolti me e nessun altro", "Non voglio che gli altri ti parlino", "Non voglio che gli altri vengano", "Non vorrei che gli altri ti dessero comandi", "Voglio che gli altri ti diano comandi", "Vorrei che ascoltassi tutti",
        "Vorrei che anche gli altri potessero darti comandi", "Voglio che tutti possano parlare", "Puoi ascoltare anche gli altri", "Si ascolta solo me", "Si ascoltano tutti", "Sì", "Sì, ascoltami", "Ascolta solo me, sì",
        "I want him to listen only to me", "I want you to listen to me", "I want you to listen to everyone", "I don't want you to listen only to me", "I don't want you to listen to me", "I want to listen only to me",
    ])
    func otherWishes(_ utterance: String) {
        #expect(grammar.speakerMode(utterance) == nil)
    }

    @Test("nil: a question, also a polite ask in that form", arguments: [
        "Ascolti solo me?", "Ascolta solo me?", "Possono parlare tutti?", "Gli altri possono darti comandi?", "Gli altri non possono darti comandi?", "Ascolta solo me, ok?", "Ascolta tutti, no?",
        "Puoi ascoltare solo me?", "Puoi ascoltare solo me", "Puoi ascoltare tutti", "Potresti ascoltare solo me", "Mi ascolti", "Perché ascolti solo me", "Chi può darti comandi", "Possono darti comandi gli altri",
        "E possono parlare tutti", "E gli altri possono darti comandi", "Quindi possono parlare tutti", "Posso darti comandi solo io",
        "Can everyone talk to you?", "Can you listen only to me", "Do you listen only to me", "Who can give you commands",
    ])
    func question(_ utterance: String) {
        #expect(grammar.speakerMode(utterance) == nil)
    }

    @Test("nil: told, quoted or said to somebody", arguments: [
        "Gli ho detto ascolta solo me", "Ho detto ascolta solo me", "Marco dice ascolta solo me", "Mi ha detto: ascolta solo me", "Ascolta solo me, ha detto Marco", "Dice che gli altri non possono darti comandi",
        "«Ascolta solo me»", "\"Ascolta solo me\"", "“Ascolta tutti”", "'Ascolta solo me'", "‘Ascolta tutti’", "Scrivi ascolta solo me", "Cerca ascolta solo me", "Clicca su Ascolta tutti", "Si chiama ascolta solo me",
        "Marco, ascolta solo me", "Ascolta solo me, Marco", "Amore, ascolta solo me", "Ascoltate solo me", "Ascoltate tutti", "Ascolto tutti", "Ascolti solo me", "Ascoltava solo me", "Lui ascolta solo me", "Il cane ascolta solo me",
        "Dovresti ascoltare solo me", "He listens only to me", "I told him listen only to me", "She said everyone can talk", "Tell him to listen only to me",
        // What OnlySky itself says.
        "Da ora ascolto solo te.", "Da ora ascolto tutti.", "Ignorato: ora ascolto solo te.",
    ])
    func toldOrQuoted(_ utterance: String) {
        #expect(grammar.speakerMode(utterance) == nil)
    }

    @Test("nil: a condition, another time, or cut in the middle", arguments: [
        "Se c'è gente ascolta solo me", "Ascolta solo me se c'è gente", "Ascolta solo me quando siamo in tanti", "Quando arriva Marco, ascolta tutti", "Ascolta solo me fino alle cinque", "Da domani ascolta solo me", "Ascolta solo me per un'ora", "Non ora, ascolta solo me",
        "Ascolta tutti tranne Marco", "Ascolta solo me per dieci minuti", "Prima ascolta solo me", "Poi ascolta tutti", "Ascolta solo me e", "Ascolta solo", "Non ascoltare più solo", "Gli altri non possono",
        "Ascolta solo me, non adesso", "Listen only to me when I shout", "If it rains, listen to everyone", "Listen only to", "Tomorrow listen to everyone",
    ])
    func condition(_ utterance: String) {
        #expect(grammar.speakerMode(utterance) == nil)
    }

    @Test("nil: a second task, or the two together", arguments: [
        "Ascolta solo me e apri Safari", "Apri Safari e ascolta solo me", "Ascolta solo me, poi chiudi la scheda", "Ascolta tutti. Apri Spotify.", "Metti la musica, ascolta tutti", "Ascolta solo me e Marco",
        "Ascolta solo me e mia moglie", "Ascolta solo me, ascolta tutti", "Ascolta tutti e non ascoltare gli altri", "Ascolta solo me, anzi no, ascolta tutti", "Ascolta solo me, no", "Listen only to me and open Safari",
    ])
    func secondTask(_ utterance: String) {
        #expect(grammar.speakerMode(utterance) == nil)
    }

    @Test("nil: other things with the same words", arguments: [
        "Ascoltami", "Ascolta me", "Ascolta", "Ascolta la mia voce", "Ascoltami solo un attimo", "Ascolta un attimo solo me", "Ascolta anche me", "Ascolta gli altri", "Ascolta solo gli altri", "Ascolta solo la musica", "Ascolta solo Marco",
        "Ascolta tutto", "Ascolta tutti i messaggi", "Ascolta tutti i brani di Mina", "Ascolta solo me stesso", "Ascolta, tutti", "Ascolta, solo me", "Ascolta tutti gli altri", "Solo me", "Solo io", "Tutti", "Gli altri", "Nessun altro",
        // Mail's own «Rispondi a tutti», and an instruction about messages.
        "Rispondi a tutti", "Rispondi a me", "Rispondi anche agli altri", "Rispondi solo a Marco", "Rispondi solo a mia madre", "Non rispondere agli altri", "Non rispondere a nessun altro", "Reply to everyone", "Reply all", "Answer everyone",
        "Don't respond to the others", "Ignora gli altri", "Chiudi solo gli altri", "Leggi solo i miei messaggi", "Dai retta a tutti", "Parla solo con me", "Fai solo quello che ti dico io", "Accetta tutti", "Accetta solo me", "Accetta",
        // Orders of a shop.
        "Segui solo i miei ordini", "Esegui solo i miei ordini", "Accetta gli ordini di tutti", "Only follow my orders",
        "Gli altri non possono parlare", "Gli altri non possono venire", "Gli altri possono parlare", "Tutti possono entrare", "Tutti devono darti comandi", "Solo io posso parlare", "Possono venire tutti", "Chiunque può parlare",
        "Listen", "Listen to me", "Just listen to me", "Listen everyone", "Listen, everyone", "Listen to the others", "Listen to the music only", "Listen to everything", "Everyone can come", "Others can't talk",
        "", "...", "OnlySky", "Per favore", "Da ora in poi", "Ciao OnlySky, grazie",
    ])
    func somethingElse(_ utterance: String) {
        #expect(grammar.speakerMode(utterance) == nil)
    }

    @Test("nil: a negation that turns the meaning round, or leaves nobody", arguments: [
        "Non ascoltare", "Non ascoltare più", "Non ascoltarmi", "Non ascoltare me", "Non ascoltare più me", "Non ascoltare tutti", "Non ascoltare più tutti", "Non ascoltare nessuno", "Non ascoltare anche gli altri",
        "Non ascolta solo me", "Non è vero che ascolti solo me", "Non possono parlare tutti", "Non tutti possono darti comandi", "Tutti non possono darti comandi", "Non solo io posso darti comandi", "Non smettere di ascoltare solo me",
        "Non ascoltare me e nessun altro", "Non ascoltare me e basta", "Smetti di ascoltare", "Smetti di ascoltare tutti", "Smetti di ascoltarmi", "Non ascoltare, gli altri dormono", "Non ascoltare più. Solo me.",
        "Nessuno può darti comandi", "Nessun altro non può darti comandi", "Non gli altri", "Don't listen", "Don't listen to me", "Don't listen to everyone", "Stop listening", "Stop listening to me", "Not everyone can give you commands",
        "No one can give you commands", "Don't listen to me and no one else",
    ])
    func negation(_ utterance: String) {
        #expect(grammar.speakerMode(utterance) == nil)
    }

    @Test("a long sentence costs nothing: words that may stand around are read once each")
    func long() {
        #expect(grammar.speakerMode(String(repeating: "ok ", count: 39)) == nil)
        #expect(grammar.speakerMode(String(repeating: "ok ", count: 20) + "ascolta solo me" + String(repeating: " grazie", count: 5)) == .onlyOwner)
        #expect(grammar.speakerMode(String(repeating: "ascolta solo me ", count: 2_000)) == nil)
    }

    /// One in `step` of some 17,000 phrases, always the same ones.
    private static func sample(_ phrases: Set<String>, step: Int = 7) -> [String] {
        phrases.sorted().enumerated().filter { $0.offset.isMultiple(of: step) }.map(\.element)
    }

    @Test("the table: a phrase alone gives its own answer, and none gives both")
    func table() {
        #expect(SpeakerModeTables.onlyOwner.isDisjoint(with: SpeakerModeTables.everyone))
        for (phrases, mode) in [(SpeakerModeTables.onlyOwner, SpeakerMode.onlyOwner), (SpeakerModeTables.everyone, .everyone)] {
            let wrong = Self.sample(phrases).filter { grammar.speakerMode($0) != mode }
            #expect(wrong.isEmpty, "\(wrong.prefix(5))")
        }
    }

    // MARK: - The rest of Core

    @Test("nothing else in Core takes these sentences first: no command, stop, pause, search, or stop-listening phrase", arguments: onlyOwner + everyone)
    func onlyHere(_ utterance: String) {
        #expect(grammar.match(utterance) == nil)
        #expect(grammar.trailingCommand(utterance) == nil)
        #expect(grammar.webSearch(utterance) == nil)
        #expect(!grammar.isStop(utterance, whileRunning: true))
        #expect(!filter.isStopListening(utterance))
        #expect(!filter.isPauseRequest(utterance))
        #expect(filter.replacement(in: utterance) == nil)
        #expect(Router().route(utterance, snapshot: nil) == .planner)
    }

    @Test("the same for the whole table: «non ascoltare gli altri» is not «non ascoltare più»")
    func tableOnlyHere() {
        let taken = Self.sample(SpeakerModeTables.onlyOwner.union(SpeakerModeTables.everyone)).filter {
            grammar.match($0) != nil || grammar.isStop($0, whileRunning: true) || filter.isStopListening($0) || filter.isPauseRequest($0)
        }
        #expect(taken.isEmpty, "\(taken.prefix(5))")
    }

    @Test("stop words and stop-listening phrases are never a choice of who may command", arguments: [
        "Ferma", "Stop", "Basta", "Lascia stare", "Annulla", "Smetti di ascoltare", "Non ascoltare più", "Non ascoltarmi più", "Smettila di ascoltare", "Stop listening", "Stop listening to me", "Spegni il microfono",
    ])
    func stops(_ utterance: String) {
        #expect(grammar.isStop(utterance, whileRunning: true) || filter.isStopListening(utterance))
        #expect(grammar.speakerMode(utterance) == nil)
    }
}
