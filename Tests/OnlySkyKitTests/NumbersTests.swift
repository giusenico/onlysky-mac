// «Mostra i numeri», then «dodici» (`Session+Numbers`, `TurnRun+Numbers`): the number belongs to the control it was drawn on, is judged as a click by
// name, and is gone as soon as it may be wrong.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import OnlySkySpeech
import Testing
@testable import OnlySkyKit

extension EventLog {
    var numbers: [ShownNumbers] { all.compactMap { if case .numbers(let shown) = $0 { shown } else { nil } } }
    /// How many were up, each time it changed.
    var numbersUp: [Int] { numbers.map(\.controls.count) }
}

/// The window in front, changed by the test.
final class NumbersScreen: FrontWindowLocating, EveryControlReading, UIReading, @unchecked Sendable {
    let table: Locked<UISnapshot>
    let front: Locked<FrontWindow?>
    /// What the ordinary table leaves out is only in `everyControl`.
    struct Reads: Equatable { var ordinary = 0, every = 0 }
    let reads = Locked(Reads())

    init(_ elements: [UIElement], app: String = "com.example.app", title: String = "Uno") {
        table = Locked(UISnapshot(appName: "Esempio", bundleID: app, windowTitle: title, elements: elements, takenAt: Date(timeIntervalSince1970: 1)))
        front = Locked(FrontWindow(bundleID: app, appName: "Esempio", frame: CGRect(x: 0, y: 0, width: 800, height: 600)))
    }

    func frontWindow() async -> FrontWindow? { front.current }

    func everyControl(maxElements: Int) async throws -> UISnapshot {
        reads.withLock { $0.every += 1 }
        return table.current
    }

    func snapshot(maxElements: Int) async throws -> UISnapshot {
        reads.withLock { $0.ordinary += 1 }
        return table.withLock { table in
            Self.with(table, elements: table.elements.filter { !$0.label.isEmpty || $0.role == "AXTextField" })
        }
    }

    func show(_ elements: [UIElement]? = nil, title: String? = nil, app: String? = nil) {
        table.withLock { table in
            table = UISnapshot(
                appName: "Esempio", bundleID: app ?? table.bundleID, windowTitle: title ?? table.windowTitle, elements: elements ?? table.elements, takenAt: table.takenAt
            )
        }
        if let app { front.withLock { $0 = FrontWindow(bundleID: app, appName: "Esempio", frame: CGRect(x: 0, y: 0, width: 800, height: 600)) } }
    }

    static func with(_ table: UISnapshot, elements: [UIElement]) -> UISnapshot {
        UISnapshot(appName: table.appName, bundleID: table.bundleID, windowTitle: table.windowTitle, elements: elements, takenAt: table.takenAt)
    }
}

/// 1 Avanti, 2 an icon with no name, 3 a field, 4 Elimina account, 5 an icon with no name; the text is no control.
let numbered: [UIElement] = [
    element(1, "AXButton", "Avanti", x: 10, y: 10, width: 80, height: 30),
    element(2, "AXButton", "", x: 100, y: 10, width: 30, height: 30),
    element(3, "AXTextField", "Cerca", x: 300, y: 10, width: 200, height: 24),
    element(4, "AXStaticText", "Riga uno", x: 10, y: 100, width: 100, height: 20),
    element(5, "AXButton", "Elimina account", x: 200, y: 100, width: 120, height: 30),
    element(6, "AXButton", "", x: 10, y: 200, width: 30, height: 30),
]

struct NumbersRig {
    let screen: NumbersScreen
    let harness: Harness
    var events: EventLog { harness.events }

    init(_ screen: NumbersScreen = NumbersScreen(numbered), actor: FakeActor = FakeActor(), confirm: Bool = false, profile: SafetyProfile = .relaxed, secure: Locked<Bool> = Locked(false), holdConfirmation: Bool = false) throws {
        self.screen = screen
        harness = Harness(
            mode: .act, actor: actor, confirm: confirm, gate: SafetyGate(policy: SafetyPolicy(profile: profile)), holdConfirmation: holdConfirmation, secureInput: SecureInputProbe { secure.current }, frontWindow: screen,
            wiring: { $0.ui = screen }, tuning: { $0.numbersPollMs = 10 }
        )
        try harness.session.start(preparingVoice: false)
    }

    func show(_ said: String = "mostra i numeri", _ count: Int = 5) async {
        await harness.session.handle(utterance: said)
        #expect(await eventually { events.numbersUp.last == count })
    }
}

@Suite("Numbers over the controls")
struct NumbersTests {
    @Test("«Mostra i numeri»: a number on every control, those with no name too, in reading order; no turn, nothing pressed, no screenshot")
    func shows() async throws {
        let rig = try NumbersRig()
        await rig.show()
        let shown = try #require(rig.events.numbers.last)
        #expect(shown.controls.map(\.number) == [1, 2, 3, 4, 5])
        #expect(shown.controls.map(\.frame) == [1, 2, 3, 5, 6].map { id in numbered.first { $0.id == id }!.frame })
        #expect(shown.controls.map(\.textLength) == [6, 0, 5, 15, 0])
        #expect(shown.texts == [numbered[3].frame])
        #expect(rig.harness.journal.records.isEmpty && rig.harness.actor.performed.isEmpty && rig.harness.capturer.captures == 0)
        #expect(rig.screen.reads.current == .init(ordinary: 0, every: 1))
    }

    @Test("Then the number presses it: a control with no name, a field, twice, with the right button, one dragged onto another; the numbers go before it", arguments: [
        ("dodici", nil), ("due", Action.press(2)), ("il 3", .clickElement(3)), ("doppio clic sul 2", .pointerClick(x: 115, y: 25, button: .left, count: 2, modifiers: [])),
        ("clic destro sul due", .pointerClick(x: 115, y: 25, button: .right, count: 1, modifiers: [])), ("trascina il due sull'uno", .drag(fromX: 115, fromY: 25, toX: 50, toY: 25, modifiers: [])),
    ])
    func presses(_ said: String, _ action: Action?) async throws {
        let rig = try NumbersRig()
        await rig.show()
        await rig.harness.session.handle(utterance: said)
        #expect(rig.harness.actor.performed == [action].compactMap { $0 })
        guard let action else {
            #expect(await eventually { rig.events.asides.last?.text == "Non c'è il numero 12." })
            #expect(rig.events.numbersUp == [5] && rig.harness.journal.records.isEmpty)
            return
        }
        #expect(await rig.events.waitForTurns(1))
        #expect(rig.events.numbersUp == [5, 0])
        let gone = try #require(rig.events.all.firstIndex(of: .numbers(ShownNumbers())))
        let pressed = try #require(rig.events.all.firstIndex(of: .performed(action, .ok)))
        #expect(gone < pressed && rig.harness.journal.records.map(\.route) == ["instant"])
        #expect(rig.screen.reads.current.ordinary == 0)
    }

    @Test("With no numbers up «dodici» is no order for them, and «clicca 12» is about a label")
    func noNumbers() async throws {
        let label = element(7, "AXButton", "12", x: 400, y: 200, width: 40, height: 30)
        let rig = try NumbersRig(NumbersScreen(numbered + [label]))
        #expect(!rig.harness.session.isForNumbers("dodici"))
        await rig.harness.run("clicca 12")
        #expect(rig.harness.actor.performed == [.press(7)])
    }

    @Test("Judged as a click on its name: the same questions, the same denials", arguments: [SafetyProfile.relaxed, .strict], ["Avanti", "Elimina account", "Invia", "Acquista ora"])
    func sameJudgement(_ profile: SafetyProfile, _ label: String) async throws {
        let elements = [element(1, "AXButton", label, x: 10, y: 10, width: 80, height: 30), element(2, "AXButton", "", x: 100, y: 10, width: 30, height: 30)]
        for answer in [true, false] {
            let byName = try NumbersRig(NumbersScreen(elements), confirm: answer, profile: profile)
            await byName.harness.run("clicca \(label)")
            let byNumber = try NumbersRig(NumbersScreen(elements), confirm: answer, profile: profile)
            await byNumber.show("mostra i numeri", 2)
            await byNumber.harness.run("uno")
            #expect(byNumber.harness.actor.performed == byName.harness.actor.performed)
            #expect(byNumber.harness.confirmer.asked == byName.harness.confirmer.asked)
            #expect(byNumber.events.denials.map(\.1) == byName.events.denials.map(\.1))
        }
    }

    @Test("What a number is on is gone, renamed, another window's or beside another name: nothing is pressed, the numbers are drawn again and it is said", arguments: [0, 1, 2, 3])
    func gone(_ change: Int) async throws {
        let rig = try NumbersRig()
        await rig.show()
        // Before the watch looks again.
        switch change {
        case 0: rig.screen.show(numbered.filter { $0.id != 6 })
        case 1: rig.screen.show(numbered.map { $0.id == 6 ? element(6, "AXButton", "Archivia", x: 10, y: 200, width: 30, height: 30) : $0 })
        case 2: rig.screen.show(title: "Due")
        default: rig.screen.show(numbered.map { $0.id == 4 ? element(4, "AXStaticText", "Riga due", x: 10, y: 100, width: 100, height: 20) : $0 })
        }
        await rig.harness.session.handle(utterance: "cinque")
        #expect(rig.harness.actor.performed.isEmpty)
        #expect(await eventually { rig.events.numbersUp == [5, 0, change == 0 ? 4 : 5] })
        #expect(rig.events.spoken == ["Quello che hai scelto non c'è più: ecco i numeri nuovi."])
    }

    @Test("What it is on moved, and its name is the only one like it: it is pressed where it is now")
    func moved() async throws {
        let rig = try NumbersRig()
        await rig.show()
        // With all that is in its row: something came in above it.
        rig.screen.show(numbered.map { $0.frame.minY > 50 ? $0 : element($0.id, $0.role, $0.label, x: $0.frame.minX, y: 300, width: $0.frame.width, height: $0.frame.height) })
        await rig.harness.session.handle(utterance: "doppio clic sull'uno")
        #expect(rig.harness.actor.performed == [.pointerClick(x: 50, y: 315, button: .left, count: 2, modifiers: [])])
    }

    @Test("«Tieni i numeri»: drawn again after each press, until «nascondi i numeri»")
    func kept() async throws {
        let rig = try NumbersRig()
        await rig.show("tieni i numeri")
        await rig.harness.session.handle(utterance: "uno")
        #expect(await eventually { rig.events.numbersUp == [5, 0, 5] })
        await rig.harness.session.handle(utterance: "due")
        #expect(await eventually { rig.events.numbersUp == [5, 0, 5, 0, 5] })
        await rig.harness.session.handle(utterance: "nascondi i numeri")
        #expect(await eventually { rig.events.numbersUp == [5, 0, 5, 0, 5, 0] })
        #expect(rig.harness.actor.performed == [.press(1), .press(2)])
        #expect(!rig.harness.session.shared.withLock { $0.numbers.keeps })
    }

    @Test("Kept, and the press opened another app: they do not follow it there")
    func keptElsewhere() async throws {
        let screen = NumbersScreen(numbered)
        let rig = try NumbersRig(screen, actor: FakeActor(outcome: { _, _ in
            screen.show(app: "com.example.other")
            return .ok
        }))
        await rig.show("tieni i numeri")
        await rig.harness.session.handle(utterance: "uno")
        #expect(await eventually { !rig.harness.session.shared.withLock { $0.numbers.keeps } })
        #expect(rig.events.numbersUp == [5, 0])
    }

    @Test("They go with the owner's click or scroll, with Esc, a stop word, «nascondi i numeri», another app in front, a password field, OnlySky's own next action, the end of the session", arguments: 0..<8)
    func goAway(_ what: Int) async throws {
        let secure = Locked(false)
        let rig = try NumbersRig(secure: secure)
        await rig.show("tieni i numeri")
        switch what {
        case 0: rig.harness.input.send(.userActivity)
        case 1: rig.harness.input.send(.escapePressed)
        case 2: rig.harness.input.send(.doubleEscape)
        case 3: await rig.harness.session.handle(utterance: "basta")
        case 4: await rig.harness.session.handle(utterance: "hide the numbers")
        case 5: rig.screen.show(app: "com.example.other")
        case 6: secure.withLock { $0 = true }
        default: rig.harness.session.stop()
        }
        #expect(await eventually { rig.events.numbersUp == [5, 0] })
        #expect(!rig.harness.session.shared.withLock { $0.numbers.keeps || $0.numbers.isDue })
    }

    @Test("OnlySky does something else on the Mac: they go before it")
    func ownAction() async throws {
        let rig = try NumbersRig()
        await rig.show()
        await rig.harness.run("scorri giù")
        let all = rig.events.all
        let gone = try #require(all.firstIndex(of: .numbers(ShownNumbers())))
        let scrolled = try #require(all.firstIndex { if case .performed(.scroll, _) = $0 { true } else { false } })
        #expect(gone < scrolled && rig.events.numbersUp == [5, 0])
    }

    @Test("The click that answers OnlySky's panel does not take back «tieni i numeri»")
    func panelClick() async throws {
        let rig = try NumbersRig(confirm: true)
        await rig.show("tieni i numeri")
        await rig.harness.session.handle(utterance: "quattro")
        #expect(rig.harness.confirmer.asked.count == 1 && rig.harness.actor.performed == [.press(5)])
        #expect(await eventually { rig.events.numbersUp == [5, 0, 5] })
    }

    @Test("Twenty seconds without a word and they go, two minutes when the owner asked to keep them; a word keeps them")
    func time() async throws {
        let rig = try NumbersRig()
        await rig.show()
        rig.harness.advance(seconds: 15)
        rig.harness.session.noteWordOverNumbers()
        rig.harness.advance(seconds: 15)
        #expect(await eventually { rig.screen.reads.current.every >= 2 })
        #expect(rig.events.numbersUp == [5])
        rig.harness.advance(seconds: 6)
        #expect(await eventually { rig.events.numbersUp == [5, 0] })
        let kept = try NumbersRig()
        await kept.show("tieni i numeri")
        kept.harness.advance(seconds: 100)
        #expect(await eventually { kept.screen.reads.current.every >= 2 })
        #expect(kept.events.numbersUp == [5])
        kept.harness.advance(seconds: 21)
        #expect(await eventually { kept.events.numbersUp == [5, 0] })
    }

    @Test("The window changes under them: drawn again; for a small change they stay as they are")
    func watched() async throws {
        let rig = try NumbersRig()
        await rig.show()
        rig.screen.show(numbered.map { $0.id == 1 ? element(1, "AXButton", "Indietro", x: 10, y: 10, width: 80, height: 30) : $0 })
        rig.harness.advance(seconds: 2)
        #expect(await eventually { rig.screen.reads.current.every >= 2 })
        // By the next look the first is over.
        rig.harness.advance(seconds: 2)
        #expect(await eventually { rig.screen.reads.current.every >= 3 })
        #expect(rig.events.numbersUp == [5])
        rig.screen.show(Array(numbered.prefix(3)))
        rig.harness.advance(seconds: 2)
        #expect(await eventually { rig.events.numbersUp == [5, 3] })
    }

    @Test("Not over an excluded app, OnlySky's own window or with a password field active: said why, and nothing is read", arguments: [
        ("com.apple.keychainaccess", false, "Niente numeri qui: questa app è esclusa."), (CaptureGuard.ownBundleID, false, "Niente numeri sulla mia finestra."),
        ("com.example.app", true, "Niente numeri: c'è un campo password attivo."),
    ])
    func refused(_ app: String, _ secure: Bool, _ why: String) async throws {
        let rig = try NumbersRig(NumbersScreen(numbered, app: app), secure: Locked(secure))
        await rig.harness.session.handle(utterance: "mostra i numeri")
        #expect(await eventually { rig.events.asides.map(\.text) == [why] })
        #expect(rig.events.numbers.isEmpty && rig.screen.reads.current == .init())
    }

    @Test("Nothing to press: said")
    func empty() async throws {
        let rig = try NumbersRig(NumbersScreen([numbered[3]]))
        await rig.harness.session.handle(utterance: "mostra i numeri")
        #expect(await eventually { rig.events.asides.map(\.text) == ["Qui non trovo niente da premere."] })
    }

    @Test("While a task runs they wait for its end; a stop takes that back")
    func whileRunning() async throws {
        for stops in [false, true] {
            let rig = try NumbersRig(actor: FakeActor(holdUntilReleased: true))
            let turn = beginTurn(rig.harness, "scorri giù")
            await rig.harness.actor.entered.wait()
            await rig.harness.session.handle(utterance: "mostra i numeri")
            #expect(await eventually { rig.events.asides.map(\.text) == ["Finisco, poi mostro i numeri."] })
            if stops { rig.harness.session.cancel() }
            rig.harness.actor.release?.signal()
            #expect(await turnFinished(turn, rig.harness))
            if stops {
                #expect(!rig.harness.session.shared.withLock { $0.numbers.isDue } && rig.events.numbers.isEmpty)
            } else {
                #expect(await eventually { rig.events.numbersUp == [5] })
            }
        }
    }

    @Test("The log says how many, never where or what")
    func logLine() {
        #expect(SessionEventText.line(for: .numbers(ShownNumbers()), mode: .act) == "numeri: tolti")
        #expect(SessionEventText.line(for: .numbers(ShownNumbers(controls: [.init(number: 1, frame: .zero, textLength: 4)])), mode: .act) == "numeri: 1")
    }
}
