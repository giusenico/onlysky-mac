// What the judge need not be asked about, and words that only add to the running task.
import Testing
@testable import OnlySkyCore

@Suite("Sooner, and additions")
struct AdditionWordsTests {
    private let filter = OpenMicFilter()
    private let talking = OpenMicContext(inConversation: true)
    private let owner = OpenMicContext(inConversation: true, ownerSpeaking: true)

    @Test("An app Core knows, then another order: as certain as the app alone", arguments: [
        "Apri Spotify e metti un album", "Apri Safari e cerca un volo per Roma", "Ok, apri Note e scrivi la lista della spesa", "Apri Spotify, poi metti una canzone",
    ])
    func appFirst(sentence: String) {
        #expect(filter.judge(sentence, context: OpenMicContext()) == .command)
    }

    @Test("Not when the first part is no known app, or the rest is a story or somebody's", arguments: [
        "Apri la porta e metti una canzone", "Apri la finestra e chiudi Safari", "Apri Safari e Marco viene a vedere", "Apri le note che ti ho dato e leggi", "Apri Safari e metti a posto la stanza",
    ])
    func notAppFirst(sentence: String) {
        #expect(filter.judge(sentence, context: OpenMicContext()) != .command)
    }

    @Test("In a conversation, no judge for these", arguments: [
        "Va bene, chiudi quella scheda di Firefox", "Chiudi Apple Music", "Scrolla un po' giù", "Scrolla fino in fondo",
    ])
    func sooner(sentence: String) {
        #expect(filter.judge(sentence, context: talking) == .command)
        #expect(filter.judge(sentence, context: OpenMicContext()) != .ignore(.notARequest))
    }

    @Test("In the owner's voice, in a conversation, any clear order", arguments: ["Avvialo pure.", "Va bene, fallo partire, però piano, abbassalo.", "Chiudi la finestra", "Abbassa la musica", "Metti un video divertente"])
    func ownersVoice(sentence: String) {
        #expect(filter.judge(sentence, context: owner) == .command)
        #expect(filter.judge(sentence, context: talking) == .likelyCommand)
        // The voice alone, with no conversation open, or while a task runs, changes nothing.
        #expect(filter.judge(sentence, context: OpenMicContext(ownerSpeaking: true)) == filter.judge(sentence, context: OpenMicContext()))
        #expect(filter.judge(sentence, context: OpenMicContext(inConversation: true, turnRunning: true, ownerSpeaking: true)) == .likelyCommand)
    }

    @Test("Still asked in the owner's voice: what sends, buys or deletes, talk, somebody called", arguments: [
        "Ordina una pizza", "Manda un messaggio a Giulia", "Cancella tutto", "Marco, chiudi la finestra", "Chiudi la porta", "Sono stanco oggi", "Vai a prendere il pane", "Chiudi la finestra?",
    ])
    func stillAsked(sentence: String) {
        #expect(filter.judge(sentence, context: owner) != .command)
        #expect(filter.judge(sentence, context: owner) == filter.judge(sentence, context: talking))
    }

    @Test("Additions", arguments: [
        "E aprimi il calendario.", "Poi chiudi Safari", "E poi apri Note", "E mi apri le note?", "Nel frattempo metti una canzone", "and then open Safari", "E scrivi anche ciao", "E clicca il terzo", "Dopo apri Note", "E cerca un volo per Roma",
    ])
    func additions(sentence: String) {
        #expect(filter.isAddition(sentence))
    }

    @Test("Not additions", arguments: [
        "Aprimi il calendario", "Ma cercami una ricetta su YouTube.", "E non chiudere la pagina", "E invece apri Note", "No, quello sotto", "Anche in inglese", "E quello?", "E basta", "E fermati", "E Marco?",
        "È aperta la pagina", "E prima salva il documento", "E se chiudi la scheda", "E chiudi quella sotto", "Poi vediamo", "E", "", "Lascia stare e apri Spotify", "E allora?",
        "E torna indietro", "And go back", "E riprova", "E cambia pagina", "E togli la spunta", "E cancella tutto", "E chiudila", "E cancellalo", "E annullalo", "E aprilo in Chrome", "E fallo partire",
        "E apri Note al posto di Safari", "E apri Note anziché Safari",
    ])
    func notAdditions(sentence: String) {
        #expect(!filter.isAddition(sentence))
    }
}
