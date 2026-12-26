// What the app and the README tell people to say is understood, in both languages: a hint that does nothing is worse than none.
import OnlySkyContract
import OnlySkyCore
import Testing
@testable import OnlySkyKit

@Suite("What OnlySky suggests to say is understood")
struct SuggestedPhrasesTests {
    private let grammar = InstantGrammar()
    private let router = Router()

    @Test("where it writes, and how big", arguments: [
        ("spostati in alto a destra", "move to the top right", [BarCommand.move(row: .top, side: .right)]), ("torna al tuo posto", "go back to your place", [.back]),
    ])
    func bar(_ italian: String, _ english: String, _ expected: [BarCommand]) {
        #expect(BarPhrases.commands(italian) == expected)
        #expect(BarPhrases.commands(english) == expected)
    }

    @Test("bigger replies")
    func size() {
        #expect(!BarPhrases.commands("make your replies bigger").isEmpty)
        #expect(BarPhrases.commands("make your replies bigger") == BarPhrases.commands("ingrandisci le risposte"))
    }

    @Test("how fast", arguments: [("vai più veloce", "go faster", PaceCommand.faster), ("vai più piano", "go slower", .slower)])
    func pace(_ italian: String, _ english: String, _ expected: PaceCommand) {
        #expect(PacePhrases.command(italian) == expected)
        #expect(PacePhrases.command(english) == expected)
    }

    @Test("what to remember")
    func preferences() {
        #expect(PreferencePhrases.command("remember that I use Spotify for music") == .remember("I use Spotify for music"))
        #expect(PreferencePhrases.command("forget that I use Spotify") != nil)
        #expect(PreferencePhrases.command("ricorda che uso Spotify per la musica") != nil)
        #expect(PreferencePhrases.command("dimentica che uso Spotify") != nil)
    }

    @Test("who may command", arguments: [("ascolta solo me", "only listen to me", SpeakerMode.onlyOwner), ("ascolta tutti", "listen to everyone", .everyone)])
    func speaker(_ italian: String, _ english: String, _ expected: SpeakerMode) {
        #expect(grammar.speakerMode(italian) == expected)
        #expect(grammar.speakerMode(english) == expected)
    }

    @Test("microphone, stop and going on")
    func control() {
        let filter = OpenMicFilter()
        for phrase in ["smetti di ascoltare", "stop listening"] { #expect(filter.isStopListening(phrase), "\(phrase)") }
        for phrase in ["ferma", "stop"] { #expect(grammar.isStop(phrase), "\(phrase)") }
        for phrase in ["continua", "continue"] { #expect(TurnMemory.isContinuation(phrase), "\(phrase)") }
        for phrase in ["continua a leggere", "keep reading"] { #expect(ReadOnPhrases.asks(phrase) && !TurnMemory.isContinuation(phrase), "\(phrase)") }
    }

    @Test("at once, with no model", arguments: [
        ("apri Safari", "open Safari"), ("scorri giù", "scroll down"), ("nuova scheda", "new tab"), ("apri una nuova scheda in Safari", "open a new tab in Safari"),
    ])
    func instant(_ italian: String, _ english: String) {
        guard case .instant(let actions) = router.route(english, snapshot: nil) else { return #expect(Bool(false), "\(english)") }
        #expect(router.route(italian, snapshot: nil) == .instant(actions))
    }

    @Test("a search, a background task, a board, a change of mind")
    func others() {
        #expect(router.route("cerca su Google voli per Roma", snapshot: nil) == .webSearch("voli per Roma"))
        #expect(router.route("search the web for flights to Rome", snapshot: nil) == .webSearch("flights to Rome"))
        #expect(router.route("in the background, tidy my downloads", snapshot: nil) == .background("tidy my downloads"))
        #expect(BoardPhrases.opening("draw me a diagram while I talk") != nil)
        #expect(BoardPhrases.opening("disegnami uno schema mentre parlo") != nil)
        #expect(OpenMicFilter().replacement(in: "never mind, open Spotify") == "open Spotify")
    }
}
