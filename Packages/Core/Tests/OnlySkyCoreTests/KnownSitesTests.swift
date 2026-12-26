// Websites opened by name, and the tabs of a browser by number.
import OnlySkyContract
import Testing
@testable import OnlySkyCore

private let grammar = InstantGrammar()
private let filter = OpenMicFilter()

@Suite("Websites by name, tabs by number")
struct KnownSitesTests {
    @Test("a site is opened like an app: one of that name comes first", arguments: [
        ("Apri YouTube", "YouTube"), ("apri youtube", "YouTube"), ("Vai su YouTube", "YouTube"), ("vai su youtube", "YouTube"), ("Vai un attimo su Gmail", "Gmail"), ("Mi apri YouTube?", "YouTube"),
        ("Puoi aprirmi Google?", "Google"), ("Ora apri Gmail", "Gmail"), ("Puoi andare su Amazon?", "Amazon"), ("Portami su Wikipedia", "Wikipedia"), ("Apri il sito di Booking", "Booking"), ("Mi apri il sito di Booking?", "Booking"), ("Vai su Google Maps", "Google Maps"),
        ("Apri Google Traduttore", "Google Translate"), ("Torna su GitHub", "GitHub"),
        ("Open YouTube", "YouTube"), ("Go to YouTube", "YouTube"), ("go to gmail", "Gmail"), ("Can you open Gmail for me?", "Gmail"), ("Take me to Wikipedia", "Wikipedia"), ("Pull up Google Maps", "Google Maps"),
        ("Could you go to Amazon", "Amazon"), ("Go to the YouTube website", "YouTube"), ("Open Google Translate", "Google Translate"),
        // Apps whose name is no word of every day.
        ("Vai su WhatsApp", "WhatsApp"), ("Vai su Safari", "Safari"),
    ])
    func sites(_ utterance: String, _ name: String) {
        guard case .open(let app)? = grammar.match(utterance)?.first else { Issue.record("not opened"); return }
        #expect(app == name || KnownSites.address(of: app) != nil && KnownSites.address(of: app) == KnownSites.address(of: name))
    }

    @Test("«vai su …» is said to people as well: it is still judged, and never dropped in a conversation", arguments: ["Vai su YouTube", "Go to YouTube", "Mi apri YouTube?", "Vai su WhatsApp"])
    func judged(_ utterance: String) {
        #expect(!grammar.isPlainCommand(utterance))
        #expect([.command, .likelyCommand].contains(filter.judge(utterance, context: OpenMicContext(inConversation: true))))
    }

    @Test("the addresses", arguments: [("YouTube", "youtube.com"), ("Gmail", "mail.google.com"), ("gmail", "mail.google.com"), ("Google Maps", "maps.google.com"), ("Twitter", "x.com")])
    func addresses(_ name: String, _ address: String) {
        #expect(KnownSites.address(of: name) == address)
    }

    @Test("a shop and an encyclopaedia in the owner's language")
    func languages() {
        #expect(AppLanguage.$forced.withValue(.italian) { KnownSites.address(of: "Amazon") } == "amazon.it")
        #expect(AppLanguage.$forced.withValue(.english) { KnownSites.address(of: "Amazon") } == "amazon.com")
        #expect(AppLanguage.$forced.withValue(.english) { KnownSites.address(of: "Wikipedia") } == "en.wikipedia.org")
    }

    @Test("no address is guessed", arguments: ["Repubblica", "Safari", "la mia banca", "YouTube Kids", "Amazon Prime", "", "Google Chrome"])
    func unknown(_ name: String) {
        #expect(KnownSites.address(of: name) == nil)
    }

    @Test("more than a site, a place in it, or no site: not from here", arguments: [
        "Vai su YouTube e cerca i Nirvana", "Vai su YouTube, metti una canzone", "Vai su repubblica.it", "Vai su", "Vai su in camera", "Vai su per le scale", "Vai su dalla nonna", "Vai su, YouTube è acceso", "Mi apri una scheda su YouTube",
        "Apri il sito della banca", "Vai sul sito di Marco", "Apri l'Amazon che è arrivato", "Vai su Marte", "Vai su Internet",
        "Go to YouTube and play a song", "Go to the bank", "Go to school", "Go to bed", "Take me to Rome", "Open the Amazon package", "Go to my booking", "Is Amazon open", "Start Google",
    ])
    func refused(_ utterance: String) {
        #expect(grammar.match(utterance)?.contains { if case .open(let app) = $0 { KnownSites.address(of: app) != nil } else { false } } != true)
    }

    @Test("tabs by number, only with a browser in front", arguments: [
        ("Vai alla terza scheda", 3), ("vai alla scheda 3", 3), ("Scheda numero due", 2), ("La prima scheda", 1), ("Passa al secondo tab", 2), ("Puoi andare alla quarta scheda?", 4), ("Vai un attimo alla quinta scheda", 5),
        ("Go to the third tab", 3), ("Switch to tab 2", 2), ("Tab three", 3), ("Can you go to the 4th tab?", 4), ("Go to tab number eight please", 8),
    ])
    func tabs(_ utterance: String, _ number: Int) {
        let step = Action.key(chord([.cmd], "\(number)"))
        #expect(grammar.numberedTab(utterance) == step)
        #expect(grammar.match(utterance) == nil, "nobody knows yet what is in front")
        let router = Router()
        #expect(router.route(utterance, snapshot: snapshot(fillerButtons(8), appName: "Safari", bundleID: "com.apple.Safari")) == .instant([step]))
        #expect(router.route(utterance, snapshot: snapshot(fillerButtons(8), appName: "Xcode", bundleID: "com.apple.dt.Xcode")) == .executor)
        #expect(router.route(utterance, snapshot: nil) == .planner)
    }

    @Test("no such tab, or no tab", arguments: ["Vai all'ultima scheda", "Vai alla nona scheda", "La terza finestra", "Terza media", "Vai alla terza riga", "Chiudi la terza scheda", "The last tab", "Tab ten", "Close the second tab", "The second one"])
    func noTab(_ utterance: String) {
        #expect(grammar.numberedTab(utterance) == nil)
    }

    @Test("the tab before and after stay what they were")
    func unchanged() {
        #expect(grammar.match("scheda prima") == [.key(chord([.ctrl, .shift], "tab"))])
        #expect(grammar.match("prossima scheda") == [.key(chord([.ctrl], "tab"))])
    }
}
