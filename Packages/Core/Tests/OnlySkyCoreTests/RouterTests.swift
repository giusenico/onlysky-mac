import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyCore

private let router = Router()

@Suite("Router — mandatory table")
struct RouterTableTests {
    @Test("stop phrase → .stop")
    func stop() {
        #expect(router.route("fermati", snapshot: snapshot(fillerButtons(20))) == .stop)
        #expect(router.route("Stop!", snapshot: nil) == .stop)
    }

    @Test("out-of-grammar sentence with 20 elements → .executor")
    func executor() {
        #expect(router.route("manda una mail a Luca", snapshot: snapshot(fillerButtons(20))) == .executor)
    }

    @Test("out-of-grammar sentence with 2 elements or no snapshot → .planner")
    func planner() {
        #expect(router.route("manda una mail a Luca", snapshot: snapshot(fillerButtons(2))) == .planner)
        #expect(router.route("manda una mail a Luca", snapshot: nil) == .planner)
    }

    @Test("background prefixes", arguments: ["in background riordina i download", "con calma riordina i download"])
    func background(_ utterance: String) {
        #expect(router.route(utterance, snapshot: snapshot(fillerButtons(20))) == .background("riordina i download"))
    }
}

@Suite("Router — behaviour")
struct RouterTests {
    @Test("instant commands route locally, with or without a snapshot")
    func instant() {
        #expect(router.route("Scorri giù.", snapshot: nil) == .instant([.scroll(.down, amount: 3)]))
        #expect(router.route("apri Safari", snapshot: snapshot(fillerButtons(20))) == .instant([.open(app: "Safari")]))
    }

    @Test("a web search routes with its query, before the screen is looked at; stop, background and the grammar come first")
    func webSearch() {
        let screen = snapshot(fillerButtons(20))
        #expect(router.route("Vai sul web e cerca 1917 il film", snapshot: nil) == .webSearch("1917 il film"))
        #expect(router.route("cerca voli per Roma su Google", snapshot: screen) == .webSearch("voli per Roma"))
        #expect(router.route("in background cerca voli per Roma su Google", snapshot: screen) == .background("cerca voli per Roma su Google"))
        #expect(router.route("cerca", snapshot: screen) == .instant([.key(chord([.cmd], "f"))]))
        #expect(router.route("cerca voli per Roma", snapshot: nil) == .planner)
    }

    @Test("a unique label routes to .element")
    func element() {
        let invia = OnlySkyCoreTests.element(7, "Invia")
        let screen = snapshot(fillerButtons(20) + [invia])
        let expected = ElementMatch(element: invia, score: 1.0, action: .press(7))
        #expect(router.route("clicca Invia", snapshot: screen) == .element(expected))
    }

    @Test("duplicate labels never pick arbitrarily: they go to the executor")
    func duplicates() {
        let screen = snapshot(fillerButtons(20) + [OnlySkyCoreTests.element(7, "Invia"), OnlySkyCoreTests.element(8, "Invia")])
        #expect(router.route("clicca Invia", snapshot: screen) == .executor)
    }

    @Test("stop wins over everything, grammar wins over element matching")
    func precedence() {
        let screen = snapshot(fillerButtons(20) + [OnlySkyCoreTests.element(7, "Copia"), OnlySkyCoreTests.element(8, "Stop")])
        #expect(router.route("stop", snapshot: screen) == .stop)
        // A key by its name is the exception (`KeyPhrasesTests`).
        #expect(router.route("copia", snapshot: screen) == .instant([.key(chord([.cmd], "c"))]))
    }

    @Test("background payload keeps the original text, trimmed of punctuation")
    func backgroundPayload() {
        #expect(router.route("In background, riordina i Download.", snapshot: nil) == .background("riordina i Download"))
        #expect(router.route("in the background: clean up my desktop", snapshot: nil) == .background("clean up my desktop"))
        #expect(router.route("in sottofondo riordina i download", snapshot: nil) == .background("riordina i download"))
    }

    @Test("At the end, «in sottofondo» and «con calma» say how, not where", arguments: [
        "metti un po' di musica in sottofondo", "scorri giù con calma", "cerca un ristorante in sottofondo",
        "Riordina i download con calma.",
    ])
    func backgroundSuffixIgnored(_ utterance: String) {
        let route = router.route(utterance, snapshot: snapshot(fillerButtons(20)))
        if case .background = route { Issue.record("\(utterance) → \(route)") }
    }

    @Test("'annulla' stops a running task, and is Undo when idle")
    func whileRunning() {
        let screen = snapshot(fillerButtons(20))
        #expect(router.route("annulla", snapshot: screen, whileRunning: true) == .stop)
        #expect(router.route("cancel", snapshot: screen, whileRunning: true) == .stop)
        #expect(router.route("annulla", snapshot: screen, whileRunning: false) == .instant([.key(chord([.cmd], "z"))]))
        #expect(router.route("annulla", snapshot: screen) == .instant([.key(chord([.cmd], "z"))]))
        #expect(router.route("cancel", snapshot: screen) != .stop)
    }

    @Test("a background prefix with nothing after it is not a background task")
    func emptyBackground() {
        #expect(router.route("in background", snapshot: nil) == .planner)
        #expect(router.route("con calma", snapshot: snapshot(fillerButtons(20))) == .executor)
    }

    @Test("a sentence that only contains the words is not a background task")
    func backgroundInside() {
        #expect(router.route("metti la musica in background e poi apri mail", snapshot: nil) == .planner)
    }

    @Test("minActionableElements threshold: 5 → executor, 4 → planner")
    func threshold() {
        #expect(router.route("manda una mail", snapshot: snapshot(fillerButtons(5))) == .executor)
        #expect(router.route("manda una mail", snapshot: snapshot(fillerButtons(4))) == .planner)
        let strict = Router(minActionableElements: 30)
        #expect(strict.route("manda una mail", snapshot: snapshot(fillerButtons(20))) == .planner)
    }

    @Test("disabled and non-interactive elements do not count as actionable")
    func actionableCount() {
        let disabled = (0..<10).map { OnlySkyCoreTests.element(200 + $0, "Off \($0)", enabled: false) }
        let statics = (0..<10).map { OnlySkyCoreTests.element(300 + $0, "Testo \($0)", role: "AXStaticText") }
        #expect(router.route("manda una mail", snapshot: snapshot(fillerButtons(2) + disabled + statics)) == .planner)
    }

    @Test("an utterance with no words does nothing (.stop) instead of calling a model", arguments: ["", "   ", "...", "\n\t"])
    func emptyUtterance(_ utterance: String) {
        #expect(router.route(utterance, snapshot: snapshot(fillerButtons(20))) == .stop)
        #expect(router.route(utterance, snapshot: nil) == .stop)
    }

    @Test("Route has a stable journal name")
    func names() {
        let invia = OnlySkyCoreTests.element(7, "Invia")
        #expect(Route.stop.name == "stop")
        #expect(Route.instant([]).name == "instant")
        #expect(Route.webSearch("x").name == "instant")
        #expect(Route.element(ElementMatch(element: invia, score: 1, action: .press(7))).name == "element")
        #expect(Route.executor.name == "executor")
        #expect(Route.planner.name == "planner")
        #expect(Route.background("x").name == "background")
    }
}
