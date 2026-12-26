// «Cosa posso dire?» (`Session+Help`): the list at once, on what is in front, with no turn and nobody asked; its pages; and a command said while it
// is up, which runs.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import OnlySkySpeech
import Testing
@testable import OnlySkyKit

private extension EventLog {
    var help: [HelpStep] { all.compactMap { if case .help(let step) = $0 { step } else { nil } } }
}

/// A page with a field that has the cursor, or not.
private func page(writing: Bool = false) -> [UIElement] {
    [
        element(1, "AXButton", "Cerca", x: 10, y: 10, width: 80, height: 30),
        element(2, "AXTextField", "Indirizzo", x: 100, y: 10, width: 300, height: 24, focused: writing),
    ]
}

private func make(
    _ texts: [String] = [], judge: FakeJudge = FakeJudge([]), screen: NumbersScreen = NumbersScreen(page()), isUp: Locked<Bool> = Locked(false), pushToTalk: String = "cosa posso dire?",
    wiring: (@Sendable (inout SessionDependencies) -> Void)? = nil, tuning: (@Sendable (inout SessionTiming) -> Void)? = nil
) async throws -> ListeningRig {
    try await ListeningRig.make(
        texts, judge: judge, mode: .act, pushToTalkText: pushToTalk, spokenReplies: false, frontWindow: screen,
        wiring: {
            $0.ui = screen
            $0.gate = SafetyGate(policy: SafetyPolicy(profile: .relaxed))
            $0.helpIsUp = { isUp.current }
            wiring?(&$0)
        }, tuning: tuning
    )
}

@Suite("«Cosa posso dire?»")
struct HelpTests {
    @Test("Typed: the list, on what is in front; no turn, nothing done", arguments: [
        ("com.apple.Safari", true, HelpScene(app: .browser, isWriting: true, hasControls: true)), ("com.apple.finder", false, HelpScene(app: .finder, hasControls: true)),
        ("com.example.app", false, HelpScene(hasControls: true)),
    ])
    func typed(_ app: String, _ writing: Bool, _ scene: HelpScene) async throws {
        let rig = try await make(screen: NumbersScreen(page(writing: writing), app: app))
        await rig.session.handle(utterance: "Cosa posso dire?")
        #expect(await eventually { rig.events.help == [.open(scene)] })
        #expect(rig.harness.journal.records.isEmpty && rig.events.heard.isEmpty && rig.harness.actor.performed.isEmpty && rig.harness.capturer.captures == 0)
    }

    @Test("Nothing of an excluded app is read, nor while a password is written")
    func closedApps() async throws {
        for isSecure in [false, true] {
            let screen = NumbersScreen(page(), app: isSecure ? "com.apple.Safari" : "com.apple.keychainaccess")
            let rig = try await make(screen: screen, wiring: { if isSecure { $0.secureInput = SecureInputProbe { true } } })
            rig.session.showHelp()
            #expect(await eventually { rig.events.help == [.open(HelpScene(app: isSecure ? .browser : .other))] })
            #expect(screen.reads.current == .init())
        }
    }

    @Test("Something selected is told, never what it is; not of an excluded app", arguments: [("com.apple.Safari", true), ("com.apple.Safari", false), ("com.apple.keychainaccess", true)])
    func selection(_ app: String, _ isSelected: Bool) async throws {
        let screen = SelectionScreen(NumbersScreen(page(), app: app), isSelected: isSelected), isOpen = app == "com.apple.Safari"
        let rig = try await make(wiring: { ($0.ui, $0.frontWindow) = (screen, screen) })
        rig.session.showHelp()
        #expect(await eventually { rig.events.help == [.open(isOpen ? HelpScene(app: .browser, hasSelection: isSelected, hasControls: true) : HelpScene())] })
        #expect(screen.asked.current == (isOpen ? [1] : []))
    }

    @Test("An app that is slow to answer is not waited for; its answer changes nothing")
    func slowApp() async throws {
        let answer = Latch()
        let slow = SlowScreen(NumbersScreen(page(), app: "com.apple.Safari"), until: answer)
        let rig = try await make(wiring: { ($0.ui, $0.frontWindow) = (slow, slow) }, tuning: { $0.helpReadMaxMs = 20 })
        rig.session.showHelp()
        #expect(await eventually { rig.events.help == [.open(HelpScene(app: .browser, hasControls: true))] })
        answer.signal()
        #expect(await eventually { slow.hasAnswered.current })
        #expect(rig.events.help.count == 1)
    }

    @Test("Said to the open microphone: at once, and nobody is asked", arguments: ["Cosa posso dire?", "Cosa sai fare?", "OnlySky, aiuto!", "What can you do?", "Show the commands"])
    func said(_ text: String) async throws {
        let judge = FakeJudge([.notForAssistant])
        let rig = try await make([text], judge: judge)
        await rig.hear(0)
        #expect(await eventually { rig.events.help.count == 1 })
        #expect(judge.calls.isEmpty && rig.harness.journal.records.isEmpty && rig.events.ignoredSpeech.isEmpty)
    }

    @Test("«Aiuto!» from the room opens nothing; in a conversation with OnlySky it does", arguments: [false, true])
    func cry(_ inConversation: Bool) async throws {
        let rig = try await make(["Aiuto!"], judge: FakeJudge([.notForAssistant]))
        if inConversation {
            let until = rig.session.timing.now().addingTimeInterval(20)
            rig.session.shared.withLock { $0.conversationUntil = until }
        }
        await rig.hear(0)
        if inConversation {
            #expect(await eventually { rig.events.help.count == 1 })
        } else {
            #expect(await eventually { rig.events.ignoredSpeech.count == 1 })
            #expect(rig.events.help.isEmpty)
        }
    }

    @Test("People who talk to each other are not shown it, unless the judge says so", arguments: [(AddresseeVerdict.forAssistant, 1), (.notForAssistant, 0)])
    func peopleTalk(_ verdict: AddresseeVerdict, _ count: Int) async throws {
        let judge = FakeJudge([verdict])
        let rig = try await make(["Cosa puoi fare?"], judge: judge)
        let now = rig.session.timing.now()
        rig.session.shared.withLock { $0.openMic.peopleTalkingAt = now }
        await rig.hear(0)
        #expect(await eventually { rig.events.help.count == count && judge.calls.count == 1 })
    }

    @Test("With the talk key")
    func talkKey() async throws {
        let rig = try await make()
        rig.harness.input.send(.talkDown)
        #expect(await eventually { rig.session.state == .listening && rig.harness.audio.startCount == 1 })
        rig.harness.audio.push([Float](repeating: 0.1, count: 8_000))
        rig.harness.input.send(.talkUp)
        #expect(await eventually { rig.events.help.count == 1 })
        #expect(rig.harness.journal.records.isEmpty)
    }

    @Test("While it is up: the next page, and its end; otherwise «avanti» and «chiudi» are what they were")
    func pages() async throws {
        let isUp = Locked(true)
        let rig = try await make(["Avanti.", "Continua a leggere", "Chiudi."], isUp: isUp)
        for index in 0..<3 { await rig.hear(index) }
        #expect(await eventually { rig.events.help == [.turn, .turn, .close] })
        #expect(rig.harness.journal.records.isEmpty)
        isUp.withLock { $0 = false }
        await rig.session.handle(utterance: "chiudi")
        #expect(await eventually { rig.harness.journal.records.count == 1 })
        #expect(rig.events.help.count == 3)
    }

    @Test("Another command runs, and it goes", arguments: ["scorri giù", "vai più veloce", "mostra i numeri", "ascolta tutti", "basta"])
    func otherCommands(_ text: String) async throws {
        let rig = try await make([text], isUp: Locked(true), wiring: { $0.speakerIdentifier = FakeVoices() })
        await rig.session.handle(utterance: text)
        #expect(await eventually { rig.events.help.first == .close })
        #expect(!rig.events.help.contains { if case .open = $0 { true } else { false } })
        if text == "scorri giù" { #expect(rig.harness.actor.performed.count == 1) }
        if text == "mostra i numeri" { #expect(await eventually { rig.events.numbersUp.last == 2 }) }
    }

    @Test("Esc takes it away; the owner's click is told, and only while it is up")
    func ownerInput() async throws {
        let isUp = Locked(true)
        let rig = try await make(isUp: isUp)
        rig.harness.input.send(.userActivity)
        #expect(await eventually { rig.events.help == [.ownerActs] })
        rig.harness.input.send(.escapePressed)
        #expect(await eventually { rig.events.help == [.ownerActs, .close] })
        isUp.withLock { $0 = false }
        rig.harness.input.send(.userActivity)
        rig.harness.input.send(.escapePressed)
        #expect(await eventually { rig.events.all.count { $0 == .escapePressed } == 2 })
        #expect(rig.events.help.count == 2)
    }

    @Test("Esc while it is coming: it does not come")
    func escapeBefore() async throws {
        let answer = Latch()
        let slow = SlowScreen(NumbersScreen(page()), until: answer)
        let rig = try await make(wiring: { ($0.ui, $0.frontWindow) = (slow, slow) }, tuning: { $0.helpReadMaxMs = 60_000 })
        rig.session.showHelp()
        #expect(await eventually { slow.isAsked.current })
        rig.harness.input.send(.escapePressed)
        #expect(await eventually { rig.events.all.contains(.escapePressed) })
        answer.signal()
        #expect(await eventually { slow.hasAnswered.current })
        #expect(rig.events.help.isEmpty)
    }

    @Test("Where nothing can show it, it is a question like any other")
    func nowhere() async throws {
        let rig = try await make(wiring: { $0.helpIsUp = nil })
        await rig.session.handle(utterance: "cosa puoi fare?")
        #expect(await eventually { rig.harness.journal.records.count == 1 })
        #expect(rig.events.help.isEmpty)
    }
}

/// An app that says what its window holds when it likes.
private final class SlowScreen: FrontWindowLocating, UIReading, Sendable {
    private let screen: NumbersScreen
    private let answer: Latch
    let isAsked = Locked(false)
    let hasAnswered = Locked(false)

    init(_ screen: NumbersScreen, until answer: Latch) { (self.screen, self.answer) = (screen, answer) }

    func frontWindow() async -> FrontWindow? { await screen.frontWindow() }

    func snapshot(maxElements: Int) async throws -> UISnapshot {
        isAsked.withLock { $0 = true }
        await answer.wait()
        defer { hasAnswered.withLock { $0 = true } }
        return try await screen.snapshot(maxElements: maxElements)
    }
}

/// An app that tells whether something is selected.
private final class SelectionScreen: FrontWindowLocating, UIReading, FocusedFieldReading, Sendable {
    private let screen: NumbersScreen
    private let isSelected: Bool
    /// How many characters were asked for, each time.
    let asked = Locked<[Int]>([])

    init(_ screen: NumbersScreen, isSelected: Bool) { (self.screen, self.isSelected) = (screen, isSelected) }

    func frontWindow() async -> FrontWindow? { await screen.frontWindow() }

    func snapshot(maxElements: Int) async throws -> UISnapshot { try await screen.snapshot(maxElements: maxElements) }

    func focusedField(of bundleID: String, maxCharacters: Int) async -> FocusedFieldRead {
        asked.withLock { $0.append(maxCharacters) }
        return isSelected ? .selectionTooLong : .field(FocusedField(role: "AXWebArea", selection: ""))
    }
}
