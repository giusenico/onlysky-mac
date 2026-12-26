import CoreGraphics
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyCore

/// A screen with `labels` for buttons.
func appInFront(_ bundleID: String, title: String? = nil, host: String? = nil, _ labels: [String] = []) -> UISnapshot {
    UISnapshot(
        appName: "App", bundleID: bundleID, windowTitle: title,
        elements: labels.enumerated().map { index, label in
            UIElement(id: index + 1, role: "AXButton", label: label, value: nil, frame: CGRect(x: 0, y: index * 30, width: 100, height: 20), enabled: true, focused: false, secure: false)
        }, takenAt: Date(timeIntervalSince1970: 0), pageHost: host
    )
}
private func key(_ name: String, _ modifiers: Set<Modifier> = [.cmd]) -> Action { .key(KeyChord(modifiers: modifiers, key: name)) }
private let (mail, notes, safari) = ("com.apple.mail", "com.apple.Notes", "com.apple.Safari")

@Suite("What is certain only in the app in front")
struct FrontAppPhrasesTests {
    private func route(_ said: String, _ screen: UISnapshot?) -> Route { Router().route(said, snapshot: screen) }

    @Test("The window is closed by its own button, in any app", arguments: [
        "Chiudi la finestra", "chiudi questa finestra", "Puoi chiudere la finestra?", "OnlySky, chiudi la finestra per favore", "Close the window", "Can you close this window?", "please close the window",
    ])
    func window(_ said: String) {
        #expect(route(said, appInFront(safari)) == .instant([WindowButton.close.action]))
        // With no screen read it is nothing certain: whoever hears it is asked first whom it is for.
        #expect(route(said, nil) == .planner)
        #expect(!InstantGrammar().isPlainCommand(said) && InstantGrammar().match(said) == nil)
    }

    @Test("Anything else about windows is as it was", arguments: [
        "Chiudi la finestra del bagno", "Chiudi la finestra che fa freddo", "Chiudi tutte le finestre", "Chiudi la finestra?", "Hai chiuso la finestra?", "Close the kitchen window", "Close all windows", "Riduci tutto a icona",
    ])
    func otherWindows(_ said: String) { #expect(route(said, appInFront(safari)) == .planner) }

    @Test("⌘N where it writes a new one", arguments: [
        ("Nuova mail", mail), ("crea una nuova mail", mail), ("Scrivi una nuova email", mail), ("nuovo messaggio", mail), ("New email", mail), ("Can you write a new email?", mail),
        ("Nuova nota", notes), ("puoi creare una nuova nota?", notes), ("New note", notes), ("make a new note", notes),
    ])
    func new(_ said: String, _ app: String) {
        #expect(route(said, appInFront(app)) == .instant([key("n")]))
        #expect(route(said, appInFront(safari)) == .planner && route(said, appInFront(app == mail ? notes : mail)) == .planner)
        #expect(route(said, nil) == .planner)
    }

    @Test("A mail to somebody, one that came, a note about something: the planner's", arguments: [
        "Nuova mail a Marco", "Nuova mail?", "New mail?", "Apri nuova mail", "open new mail", "Nuova nota con la spesa", "Leggi la nuova mail",
    ])
    func notNew(_ said: String) { #expect(route(said, appInFront(mail)) == .planner && route(said, appInFront(notes)) == .planner) }

    @Test("The app of before", arguments: [
        ("Torna all'app di prima", true), ("app precedente", true), ("Torna all'app precedente", true), ("vai all'applicazione di prima", true), ("Go back to the previous app", true), ("switch to the previous app", true),
        ("previous app", true), ("Torna alla pagina precedente", false), ("Torna a come era prima", false), ("Torna all'app di Marco", false), ("go back to the previous page", false),
    ])
    func previous(_ said: String, _ asks: Bool) { #expect(FrontAppPhrases.asksForPreviousApp(said) == asks) }
}
