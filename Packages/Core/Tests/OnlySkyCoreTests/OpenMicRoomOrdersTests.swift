// «Puoi chiudere la finestra?», «puoi attivare il microfono?» are asked of people in the room and in a call too: only the judge is sure.
import Testing
@testable import OnlySkyCore

@Suite("Open microphone — the window, and a call's microphone and camera, asked of somebody")
struct OpenMicRoomOrdersTests {
    private let filter = OpenMicFilter()

    /// The judge is asked.
    private func isAsked(_ said: String, _ context: OpenMicContext) -> Bool { [.likelyCommand, .unsure].contains(filter.judge(said, context: context)) }

    /// A plain order in the owner's own voice, in a conversation, needs no judge.
    @Test("Never certain with nobody named, in a conversation either; a polite question not even in the owner's voice", arguments: [
        "Puoi chiudere la finestra?", "Potresti chiudere la finestra per favore?", "Mi chiudi la finestra?", "Per favore chiudi la finestra", "Chiudi la finestra", "Chiudi questa finestra", "Can you close the window?",
        "Please close the window", "Please close this window", "Close the window", "Puoi attivare il microfono?", "Puoi spegnere il microfono?", "Attiva il microfono", "Puoi accendere la videocamera?", "Mi accendi la videocamera?",
        "Potresti accendere la telecamera per favore?", "Can you turn on the camera?", "Could you mute your mic?", "Please unmute the mic", "Turn on the camera",
        "Can you turn your camera on?", "Puoi attivare il tuo microfono?", "Puoi chiudere tutte le finestre?", "Can you close all the windows?", "Puoi aprire la finestra?", "Can you open the window?", "Puoi chiudere la chiamata?",
        "Can you leave the meeting?", "Puoi condividere lo schermo?", "Mi condividi lo schermo?", "Puoi condividere la finestra?", "Puoi presentare lo schermo?", "Puoi mostrare lo schermo?", "Condividi lo schermo", "Condividi il tuo schermo",
        "Can you share your screen?", "Could you share the screen?", "Can you present your screen?", "Can you show your screen?", "Please share your tab", "Share my screen", "Puoi condividere?", "Can you share?",
        "Puoi disattivare l'audio?", "Puoi togliere l'audio?", "Can you mute the audio?",
        "Can you show us your screen?", "Puoi mostrarci lo schermo?", "Puoi avviare la condivisione?", "Can you start sharing your screen?", "Could you start presenting?", "Puoi condividere di nuovo lo schermo?",
        "Puoi condividere tu lo schermo?", "Puoi condividere un attimo lo schermo?", "Can you share the slides?", "Puoi condividere la presentazione?",
    ])
    func asked(_ said: String) {
        #expect(isAsked(said, OpenMicContext()) && isAsked(said, OpenMicContext(inConversation: true)))
        if said.hasSuffix("?") { #expect(isAsked(said, OpenMicContext(inConversation: true, ownerSpeaking: true))) }
    }

    @Test("What a Mac alone does, and would be missed: certain only in a conversation", arguments: [
        "Puoi chiudere la scheda?", "Mi chiudi questa scheda?", "Can you close the tab?", "Puoi chiudere la mail?", "Puoi tornare indietro?", "Potresti tornare alla pagina di prima?", "Can you go back?", "Puoi ricaricare la pagina?",
        "Can you refresh?", "Puoi premere invio?", "Can you press enter?", "Can you cut that?", "Puoi tagliare tutto?",
    ])
    func missed(_ said: String) {
        #expect(isAsked(said, OpenMicContext()))
        #expect(filter.judge(said, context: OpenMicContext(inConversation: true)) == .command)
    }

    @Test("What can be taken back at once, and the plain order, stay as certain as they were", arguments: [
        "Puoi aprire Safari?", "Puoi scorrere giù?", "Can you scroll down?", "Puoi alzare il volume?", "Puoi mettere in pausa?", "Puoi stampare?", "Puoi aprire una nuova scheda?", "Can you go to the next tab?",
        "Puoi condividere il documento?", "Can you share the document?", "Puoi aprire il file audio?", "Can you open the audio settings?", "Puoi aprire la presentazione?", "Mostrami lo schermo", "Show me the screen",
        "Puoi mostrare la scrivania?", "Mostrami cosa c'è sullo schermo", "Show me what's on the screen", "OnlySky, puoi condividere lo schermo?", "OnlySky, can you mute the audio?", "Torna indietro", "Chiudi la scheda", "Premi invio", "Go back", "Spegni il microfono", "Smetti di ascoltare",
    ])
    func unchanged(_ said: String) { #expect(filter.judge(said, context: OpenMicContext()) == .command) }

    @Test("To see something bigger shows it to nobody")
    func fullScreen() { #expect(!filter.isAskedOfPeople("Mostra a schermo intero") && filter.isAskedOfPeople("Mostra lo schermo")) }

    @Test("Said to OnlySky it is", arguments: ["OnlySky, chiudi la finestra", "OnlySky, puoi chiudere la finestra?", "Puoi chiudere la finestra, OnlySky?", "OnlySky, attiva il microfono", "OnlySky, can you turn on the camera?"])
    func named(_ said: String) { for talks in [false, true] { #expect(filter.judge(said, context: OpenMicContext(inConversation: talks)) == .command) } }
}
