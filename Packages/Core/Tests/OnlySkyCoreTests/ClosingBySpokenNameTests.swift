// Closing an app by the name people use, words that only approve, addresses inside a text.
import OnlySkyContract
import Testing
@testable import OnlySkyCore

private func gate() -> SafetyGate { SafetyGate(policy: SafetyPolicy(profile: .relaxed)) }

@Suite("Closing an app by the name the owner uses")
struct ClosingBySpokenNameTests {
    private func decide(_ utterance: String, app: String, id: String, names: [String] = []) async -> GateDecision {
        let context = GateContext(utterance: utterance, appName: app, bundleID: id, appNames: names)
        return await gate().decide(.key(chord([.cmd], "q")), target: nil, context: context)
    }

    @Test("The app's other names count: the one of its own language, the one of the owner's")
    func otherNames() async {
        #expect(await decide("Chiudi subito forbici.", app: "Scissors", id: "com.example.Scissors", names: ["Scissors", "Forbici"]) == .allow)
        #expect(await decide("Chiudi subito forbici.", app: "Scissors", id: "com.example.Scissors").code == .shortcut)
        #expect(await decide("Chiudi Safari", app: "Scissors", id: "com.example.Scissors", names: ["Scissors", "Forbici"]).code == .shortcut)
    }

    @Test("«Nel senso» before the order is no other order")
    func inTheSense() async {
        #expect(await decide("Nel senso chiudi subito Spotify.", app: "Spotify", id: "com.spotify.client") == .allow)
        #expect(await decide("Nel senso di Spotify, chiudi", app: "Spotify", id: "com.spotify.client").code == .shortcut)
    }
}

@Suite("Words that only approve, while the panel is up")
struct OnlyApprovesTests {
    @Test("They approve and ask nothing else", arguments: [
        "Invia pure", "Invia.", "Invialo", "Ok, invia", "Sì, invia pure", "Mandalo pure", "Manda", "Sì sì, manda", "Vai, invia", "Procedi", "Confermo",
        "Vai pure", "Elimina pure", "Eliminalo", "Fallo", "Clicca invia", "Go ahead", "Send it", "Puoi inviarlo",
    ])
    func approves(text: String) {
        #expect(OpenMicFilter().onlyApproves(text))
    }

    @Test("They say something else too, or refuse", arguments: [
        "Invialo a Marco", "Invia a Marco il file", "No, non inviarlo", "Non inviare", "Aggiungi un saluto e invia", "Annulla", "Aspetta", "Elimina la bozza",
        "Elimina", "Cancella", "Chiudi", "Invia dopo", "Scrivi anche ciao", "", "Mandalo domani",
    ])
    func doesNot(text: String) {
        #expect(!OpenMicFilter().onlyApproves(text))
    }
}

@Suite("An address inside a text")
struct AddressInTextTests {
    private let firefox = "org.mozilla.firefox"
    private func decide(_ text: String, id: String, run: String = "", said: String = "metti tutte le informazioni che trovi") async -> GateDecision {
        await gate().decide(.type(element: nil, text: text), target: nil, context: GateContext(utterance: said, appName: "App", bundleID: id, typedRun: run))
    }

    @Test("Written among other words it is content: a drawing, a document", arguments: ["org.mozilla.firefox", "com.apple.Notes"])
    func content(id: String) async {
        #expect(await decide("Permessi per riprodurre i dati: scrivere a press@example.org", id: id) == .allow)
        #expect(await decide("Le condizioni complete sono su www.example.org/it/termini", id: id) == .allow)
        #expect(await decide("press@example.org", id: id, run: "Permessi per riprodurre i dati: scrivere a ") == .allow)
    }

    @Test("Alone it may be a recipient or a destination: asked as before")
    func alone() async {
        #expect(await decide("press@example.org", id: firefox).code == .addressUnspoken)
        #expect(await decide("A: press@example.org", id: firefox).code == .addressUnspoken)
        #expect(await decide("example.org", id: "com.apple.Notes").code == .addressUnspoken)
    }

    @Test("Where a text is sent, run or looked up, and with an address that hides something, nothing changes")
    func stillAsks() async {
        let text = "Permessi per riprodurre i dati: scrivere a press@example.org"
        for id in ["com.apple.mail", "net.whatsapp.WhatsApp", "com.apple.Terminal", "com.apple.Spotlight"] {
            #expect(await decide(text, id: id).verdict != .allow, "\(id)")
        }
        #expect(await decide("Tutte le informazioni si trovano su https://mario:segreto@evil.com", id: firefox).code == .addressUnspoken)
        let long = "example.com/?q=" + String(repeating: "x", count: 50)
        #expect(await decide(long, id: firefox).code == .addressLongParameters)
        #expect(await decide(long + " e tutte le altre informazioni", id: firefox).code == .addressLongParameters)
        // Behind other words nothing opens it: a browser's bar looks for the words, a page only holds them.
        #expect(await decide("Tutte le informazioni si trovano su " + long, id: firefox).verdict == .allow)
        #expect(await decide("Tutte le informazioni si trovano su \u{0435}vil.com", id: firefox).code == .addressConfusable)
        #expect(await decide("Tutte le informazioni si trovano su file:///etc/passwd", id: firefox).code == .addressUnspoken)
    }
}
