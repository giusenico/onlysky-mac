import OnlySkyContract
import Testing
@testable import OnlySkyCore

private func key(_ name: String, _ modifiers: Set<Modifier> = [.cmd]) -> Action { .key(KeyChord(modifiers: modifiers, key: name)) }
private let (mail, notes, safari) = ("com.apple.mail", "com.apple.Notes", "com.apple.Safari")

@Suite("Words to find in what is open")
struct FindInPageTests {
    @Test("⌘F and the words, never Return", arguments: [
        ("Cerca pasta in questa pagina", "pasta"), ("cerca nella pagina offerte", "offerte"), ("Trova Mario Rossi nel documento.", "Mario Rossi"), ("Cerca la parola prezzo in questa pagina", "prezzo"),
        ("OnlySky, cerca «pasta al forno» nella pagina", "pasta al forno"), ("puoi cercare pasta in questa pagina?", "pasta"), ("Find pasta on this page", "pasta"), ("search this page for shipping costs", "shipping costs"),
        ("Find the word price in the document", "price"),
    ])
    func words(_ said: String, _ words: String) {
        for app in [safari, "com.apple.Preview", "com.apple.TextEdit", notes, "com.apple.iWork.Pages", "com.microsoft.Word", "com.google.Chrome"] {
            #expect(Router().route(said, snapshot: appInFront(app)) == .instant([key("f"), .type(element: nil, text: words)]))
        }
        #expect(Router().route(said, snapshot: appInFront(mail)) == .planner && Router().route(said, snapshot: nil) == .planner)
        #expect(FindInPage.words(of: [key("f"), .type(element: nil, text: words)]) == words)
    }

    @Test("What is described, or is elsewhere, needs somebody who reads", arguments: [
        "Cerca il prezzo in questa pagina", "Trova gli errori nel documento", "trova errori in questo documento", "Trova dove si paga in questa pagina", "Cerca informazioni sui voli in questa pagina",
        "Cerca pasta e pane nella pagina", "Cerca pasta in cucina", "Find the price on this page", "find where to pay on this page", "look for pasta in the kitchen", "Find mistakes in this document",
    ])
    func described(_ said: String) {
        #expect(FindInPage.words(in: said) == nil)
        #expect(FindInPage.words(of: Router().route(said, snapshot: appInFront(safari)).actions) == nil)
    }
}

private extension Route {
    var actions: [Action] { if case .instant(let actions) = self { actions } else { [] } }
}
