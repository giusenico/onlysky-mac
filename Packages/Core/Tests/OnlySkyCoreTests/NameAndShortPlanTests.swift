// The name written "open sky", orders with no mark at the end, short plans.
import Testing
@testable import OnlySkyCore

@Suite("The name, orders with no mark at the end, short plans")
struct NameAndShortPlanTests {
    private let filter = OpenMicFilter()
    private let grammar = InstantGrammar()

    // MARK: The name

    @Test("«Open sky» is OnlySky's name too", arguments: ["Mi ascolti open sky?", "Open Sky, mi senti?", "OnlySky, ci sei?", "Only sky mi ascolti"])
    func presence(sentence: String) {
        for context in [OpenMicContext(), OpenMicContext(inConversation: true)] {
            #expect(filter.judge(sentence, context: context) == .command)
        }
    }

    @Test("…with an order after it, as after «OnlySky»", arguments: ["scorri giù", "cerca un volo per Roma", "apri Safari"])
    func namedOrder(order: String) {
        #expect(filter.judge("Open sky, \(order)", context: OpenMicContext()) == filter.judge("OnlySky, \(order)", context: OpenMicContext()))
        #expect(OnlySkyName.dropped(from: "Open sky, \(order)") == ", \(order)")
    }

    @Test("Alone it opens nothing; other apps of that name still open")
    func alone() {
        #expect(grammar.match("Open sky") == nil)
        #expect(grammar.match("open sky.") == nil)
        #expect(grammar.match("Open Sky Go") == [.open(app: "Sky Go")])
        #expect(grammar.match("Apri Sky") == [.open(app: "Sky")])
        #expect(!OnlySkyName.isSaid(in: "Open Sky Go"))
        #expect(!OnlySkyName.isSaid(in: "Guarda che bel cielo, skyline aperto"))
        #expect(OnlySkyName.isSaid(in: "ma mi ascolti open sky"))
    }

    @Test("Without the name «mi senti?» is still for anyone")
    func anyone() {
        #expect(filter.judge("Mi senti?", context: OpenMicContext()) != .command)
        #expect(filter.judge("Marco, mi senti?", context: OpenMicContext()) != .command)
    }

    // MARK: Orders with no mark at the end

    @Test("An order that says on what to act sounds whole", arguments: [
        "Prendi il secondo risultato", "Cerca sul web zefiro e dai un'occhiata", "Vai nella pagina dei download", "Mi trovi su Firefox Zefiro",
        "Cerca un regalo su Amazon", "Allora apri la seconda scheda", "Metti il video a schermo intero",
    ])
    func whole(sentence: String) {
        #expect(filter.soundsWhole(sentence))
    }

    @Test("Something may still come", arguments: [
        "", "Apri", "Cerca un volo", "Cerca su YouTube", "Cercami un volo per", "Apri la pagina di", "Prendi il secondo risultato e", "Prendi il secondo risultato e apri",
        "Scrivi a Marco che arrivo tardi", "Rispondi a Giulia che va bene", "Crea un documento con tre capitoli", "Fammi uno schema del progetto",
        "Disegna un cerchio con dentro", "Manda questo schema a Marco", "Il secondo risultato era bello", "Prendi il secondo risultato.", "Prendi il secondo risultato, quello rosso",
        "Vorrei capire come funziona questa cosa qui dentro", "Apri la pagina del sito che ti dicevo prima quando parlavamo del progetto nuovo di ieri",
    ])
    func notWhole(sentence: String) {
        #expect(!filter.soundsWhole(sentence))
    }

    // MARK: Plans that stop short

    @Test("Opening the app was not all", arguments: [
        ("Mi trovi su Firefox Zefiro", "Firefox"), ("Apri Firefox e vai su Wikipedia", "Firefox"), ("Apri una nota nuova nelle Note", "Notes"),
        ("Vai su Chrome e cerca un volo", "Google Chrome"), ("OnlySky, su Spotify metti Battisti", "Spotify"),
    ])
    func more(request: String, app: String) {
        #expect(PlanCheck.asksForMore(than: [app], in: request))
    }

    @Test("…or it was", arguments: [
        ("Mi apri subito Safari per piacere", "Safari"), ("Allora vai su Firefox", "Firefox"), ("Torna su Google Chrome", "Google Chrome"),
        ("Mi fai vedere le Note", "Notes"), ("Open sky, apri il browser Firefox", "Firefox"), ("Puoi aprirmi l'app Spotify, grazie", "Spotify"),
    ])
    func notMore(request: String, app: String) {
        #expect(!PlanCheck.asksForMore(than: [app], in: request))
    }

    @Test("A search has a text to write")
    func search() {
        for asked in ["Cerca Paolo Rossi", "Mi cerchi un volo", "OnlySky, cerca Marta", "Puoi cercare le foto di Roma"] { #expect(PlanCheck.asksToSearch(asked), "\(asked)") }
        for asked in ["Cerca", "Premi cerca", "Clicca sul campo di ricerca", "Apri Safari"] { #expect(!PlanCheck.asksToSearch(asked), "\(asked)") }
    }

    // MARK: The live board

    @Test("«…che ti dico» opens the live board like «mentre parlo»", arguments: [
        "Fammi un diagramma nel frattempo che parlo", "Fai un diagramma mentre ti dico come funziona", "Disegna uno schema intanto che ti parlo",
    ])
    func board(sentence: String) {
        #expect(BoardPhrases.opening(sentence) != nil)
    }
}
