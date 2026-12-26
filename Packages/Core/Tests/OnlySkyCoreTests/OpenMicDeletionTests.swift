// «Puoi cancellare tutto?» may be asked of whoever holds the pen: politeness makes nobody but the judge sure of whom it is for.
import Testing
@testable import OnlySkyCore

@Suite("Open microphone — what deletes or closes an app, asked politely")
struct OpenMicDeletionTests {
    private let filter = OpenMicFilter()
    private let idle = OpenMicContext(), talking = OpenMicContext(inConversation: true, ownerSpeaking: true)

    @Test("The text around the cursor goes at once: never certain with nobody named, in a conversation either", arguments: [
        "Puoi cancellare tutto?", "Puoi cancellare tutto il testo?", "Potresti cancellare tutto?", "Per favore cancella tutto", "Per favore, cancella tutto.", "Cancella tutto",
        "Puoi cancellare la riga?", "Puoi cancellare l'ultima parola?", "Please delete everything", "Can you delete everything?", "Could you erase everything?", "Can you delete that line?",
    ])
    func deletes(_ said: String) {
        #expect(filter.judge(said, context: idle) == .likelyCommand)
        #expect(filter.judge(said, context: talking) == .likelyCommand)
    }

    @Test("What else is deleted is as certain as it was in a conversation, and not before one", arguments: ["Puoi eliminare quella mail?", "Per favore elimina il file", "Mi cancelli questo file?", "Can you delete this email?"])
    func deletesOther(_ said: String) {
        #expect(filter.judge(said, context: idle) == .likelyCommand)
        #expect(filter.judge(said, context: talking) == .command)
    }

    @Test("Said to OnlySky it is", arguments: ["OnlySky, cancella tutto", "OnlySky, puoi cancellare tutto?", "Puoi cancellare tutto, OnlySky?", "OnlySky, can you delete everything?", "Puoi chiudere Safari, OnlySky?"])
    func named(_ said: String) { #expect(filter.judge(said, context: idle) == .command) }

    @Test("An app is closed as «chiudi Safari» is: certain only in a conversation", arguments: [
        "Puoi chiudere Safari?", "Per favore chiudi Safari", "Mi chiudi Safari?", "Puoi chiudere questa app?", "Puoi chiudere la musica?", "Puoi chiudere tutto?", "Can you close Safari?", "Please close Safari", "Could you close this app?",
    ])
    func closes(_ said: String) {
        #expect(filter.judge(said, context: idle) == .likelyCommand)
        #expect(filter.judge(said, context: talking) == .command)
    }

    @Test("The rest is as certain as it was", arguments: ["Puoi aprire Safari?", "Per favore chiudi questa scheda", "Puoi scorrere giù?", "Puoi stampare?", "Can you open Safari?", "Puoi aprire la finestra dei download?"])
    func others(_ said: String) { #expect(filter.judge(said, context: idle) == .command) }
}
