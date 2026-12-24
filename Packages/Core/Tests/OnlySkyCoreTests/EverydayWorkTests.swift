// The owner wants to be asked only when it really matters: everyday actions, in the profile the app starts with, that must go on without a question
// and without a model's opinion. A new rule of the gate that stops one of these is too wide.
import CoreGraphics
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyCore

private final class NoScorer: RiskScoring, @unchecked Sendable {
    var asked = 0
    func risk(of action: Action, target: UIElement?, context: GateContext) async throws -> Double { asked += 1; return 1 }
}

@Suite struct EverydayWorkTests {
    private typealias App = (name: String, id: String)
    private static let safari: App = ("Safari", "com.apple.Safari"), chrome: App = ("Google Chrome", "com.google.Chrome"), firefox: App = ("Firefox", "org.mozilla.firefox")
    private static let finder: App = ("Finder", "com.apple.finder"), mail: App = ("Mail", "com.apple.mail"), notes: App = ("Notes", "com.apple.Notes")
    private static let music: App = ("Music", "com.apple.Music"), calendar: App = ("Calendar", "com.apple.iCal"), code: App = ("Code", "com.microsoft.VSCode")
    private static let excel: App = ("Microsoft Excel", "com.microsoft.Excel"), word: App = ("Microsoft Word", "com.microsoft.Word")

    private func asks(_ action: Action, _ target: UIElement?, in app: App, said: String = "fallo tu", run: String = "", draft: Bool = false, host: String? = nil,
                      texts: [String] = [], all: Bool = false) async -> String? {
        let scorer = NoScorer()
        let context = GateContext(utterance: said, appName: app.name, bundleID: app.id, windowTexts: texts, typedRun: run, holdsDraft: draft, pageHost: host, selectsAll: all)
        let decision = await SafetyGate(policy: SafetyPolicy(profile: .relaxed), scorer: scorer).decide(action, target: target, context: context)
        if case .allow = decision.verdict { return scorer.asked == 0 ? nil : "a model was asked" }
        return decision.reasonCode
    }

    private static let labels: [(App, [String])] = [
        (safari, ["Indietro", "Avanti", "Ricarica", "Nuovo pannello", "Preferiti", "Mostra altro", "Leggi tutto", "Accetta", "Rifiuta tutti", "Cerca", "Home", "Accedi", "Carrello", "Aggiungi al carrello",
                  "Pagina successiva", "Traduci", "Riproduci", "Salta annuncio", "Iscriviti", "Mi piace", "Commenti", "Continua a leggere", "Chiudi"]),
        (chrome, ["Back", "Forward", "Reload", "New Tab", "Bookmarks", "Show more", "Read more", "Accept all", "Reject all", "Search", "Home", "Sign in", "Cart", "Add to cart", "Next page",
                  "Translate", "Play", "Skip ad", "Like", "Comments", "Continue reading", "Close", "Maps", "Images", "News", "Settings", "Download", "Open menu", "Next", "Previous", "Filters"]),
        (finder, ["Documenti", "Scrivania", "Download", "Nuova cartella", "Vista come elenco", "Ordina per data", "Apri", "Duplica", "Rinomina", "Ottieni informazioni", "Comprimi", "Applicazioni"]),
        (mail, ["Nuovo messaggio", "Rispondi", "Entrata", "Archivia", "Bozze", "Segna come già letto", "Cerca", "Reply", "New Message", "Inbox", "Flag", "Drafts"]),
        (notes, ["Nuova nota", "Grassetto", "Elenco puntato", "Aggiungi tabella", "New Note", "Bold", "Checklist"]),
        (music, ["Riproduci", "Pausa", "Successivo", "Playlist", "Aggiungi alla libreria", "Play", "Pause", "Next", "Shuffle", "Repeat", "Album"]),
        (calendar, ["Oggi", "Settimana", "Mese", "Nuovo evento", "Today", "Week", "Month", "New Event", "Aggiungi invitati"]),
        (code, ["Explorer", "Search", "Source Control", "Extensions", "New File", "Save", "Split Editor", "main.swift"]),
        (excel, ["Inserisci", "Formule", "Somma automatica", "Grafico", "Grassetto", "Insert", "Formulas", "AutoSum", "Chart", "Foglio 2"]),
        (word, ["Layout", "Riferimenti", "Titolo 1", "Interlinea", "Review", "Insert", "Heading 1"]),
    ]

    @Test func clicksOnOrdinaryLabels() async {
        for (app, names) in Self.labels {
            for name in names {
                for draft in [false, true] {
                    let reason = await asks(.clickPoint(x: 50, y: 30), element(1, name), in: app, draft: draft, host: app.id == Self.chrome.id ? "x.com" : nil)
                    #expect(reason == nil, "\(app.name): \(name), draft \(draft): \(reason ?? "")")
                }
            }
        }
    }

    @Test func sitesAndSearchesInTheBar() async {
        let query = "quali sono i migliori ristoranti di pesce a Napoli vicino al lungomare aperti la domenica sera con tavoli all'aperto e parcheggio"
        let bars: [(App, UIElement?)] = [
            (Self.safari, element(1, "Campo di ricerca smart", role: "AXTextField", focused: true)), (Self.chrome, element(1, "Barra di ricerca e degli indirizzi", role: "AXTextField", focused: true)),
            (Self.firefox, element(1, "Cerca con Google o inserisci l'indirizzo", role: "AXComboBox", focused: true)), (Self.chrome, nil),
        ]
        for (app, bar) in bars {
            for text in ["youtube.com", "https://www.repubblica.it", "gmail.com", "amazon.it", "github.com/apple/swift", "https://x.com", "web.whatsapp.com", "linkedin.com/feed", "facebook.com",
                         "https://docs.google.com/document/u/0/", "meteo Bologna domani", "ricetta tiramisù", "https://www.google.com/search?q=meteo+Bologna", "https://it.wikipedia.org/wiki/Bologna"] {
                #expect(await asks(.type(element: nil, text: text), bar, in: app, host: "x.com") == nil, "\(app.name): \(text)")
                #expect(await asks(.key(KeyChord(modifiers: [], key: "return")), bar, in: app, run: text, host: "example.com") == nil, "\(app.name): \(text), Return")
            }
            #expect(await asks(.type(element: nil, text: query), bar, in: app, said: "cerca \(query)") == nil)
            #expect(await asks(.key(KeyChord(modifiers: [], key: "return")), bar, in: app, said: "cerca \(query)", run: query) == nil)
        }
    }

    @Test func writingAndKeys() async {
        let area = element(1, "Corpo", role: "AXTextArea", focused: true), search = element(2, "Cerca", role: "AXSearchField", focused: true)
        func key(_ key: String, _ modifiers: Set<Modifier> = []) -> Action { .key(KeyChord(modifiers: modifiers, key: key)) }
        for app in [Self.notes, Self.word, Self.code, Self.chrome, Self.safari] {
            for action in [Action.type(element: nil, text: "Cara Marta,\nti scrivo per dirti che arrivo alle otto.\n"), key("return"), key("a", [.cmd]), key("c", [.cmd]), key("z", [.cmd]), key("b", [.cmd]),
                           key("s", [.cmd]), key("f", [.cmd]), key("t", [.cmd]), key("tab"), key("escape"), key("down"), key("space")] {
                #expect(await asks(action, area, in: app, draft: true) == nil, "\(app.name): \(action)")
            }
            #expect(await asks(key("delete"), area, in: app, draft: true, all: true) == nil)
            #expect(await asks(key("delete"), area, in: app) == nil)
        }
        for app in [Self.finder, Self.mail, Self.music, Self.notes, Self.chrome] {
            #expect(await asks(key("return"), search, in: app, run: "fattura luce", host: "web.whatsapp.com") == nil, "\(app.name)")
        }
        for text in ["import SwiftUI", "let x = items.map { $0.id }", "// make sure it is sorted", "return true"] {
            #expect(await asks(key("return"), nil, in: Self.code, run: text) == nil, "\(text)")
        }
        #expect(await asks(.type(element: nil, text: "=SOMMA(A1:A9)"), element(3, "B10", role: "AXCell", focused: true), in: Self.excel) == nil)
    }

    @Test("A click on an icon with no name, on the pages of a chat, with nothing written there")
    func iconsWithoutAName() async {
        for host in ["x.com", "www.linkedin.com", "www.facebook.com", "discord.com"] {
            for role in ["AXButton", "AXImage", "AXGroup"] { #expect(await asks(.clickPoint(x: 9, y: 9), element(1, "", role: role), in: Self.chrome, host: host) == nil) }
        }
    }
}
