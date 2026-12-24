// A Mac whose focus follows a Tab late, words said while the turn waits for the owner's hands, a new tab whose address field never
// got the focus, OnlySky's name in a longer sentence.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

private func key(_ name: String, _ modifiers: Set<Modifier> = []) -> Action { .key(KeyChord(modifiers: modifiers, key: name)) }
private let relaxed = SafetyGate(policy: SafetyPolicy(profile: .relaxed))
private func handler(_ planner: FakePlanner) -> PlannerEscalation {
    testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot()))
}

// MARK: - 1

/// A Mac whose focus reaches `after` only `lagMs` after a Tab. A settle shorter than what is left does not see it.
private final class SlowMac: ScreenSettling, @unchecked Sendable {
    let clock = Locked(Date(timeIntervalSince1970: 1_000_000))
    let lagMs: Int
    let after: UIElement
    let settles = Locked<[Int]>([])
    private let tabAt = Locked<Date?>(nil)

    init(lagMs: Int, after: UIElement) { (self.lagMs, self.after) = (lagMs, after) }

    private var leftMs: Int {
        guard let at = tabAt.current else { return 0 }
        return max(0, lagMs - Int((clock.current.timeIntervalSince(at) * 1_000).rounded()))
    }

    func waitForSettle(timeoutMs: Int) async -> Bool {
        settles.withLock { $0.append(timeoutMs) }
        let left = leftMs
        clock.withLock { $0 = $0.addingTimeInterval(Double(min(timeoutMs, max(left, 100))) / 1_000) }
        return left <= timeoutMs
    }

    var table: UISnapshot {
        let moved = tabAt.current != nil && leftMs == 0
        return PlannerSample.snapshot(elements: [
            UIElement(
                id: 1, role: after.role, label: after.label, value: nil, frame: CGRect(x: 100, y: 100, width: 80, height: 30), enabled: true,
                focused: moved, secure: after.secure
            ),
            element(2, "AXTextField", "Cerca", x: 300, y: 100, width: 200, height: 24, focused: !moved),
            PlannerSample.elements[2], PlannerSample.elements[3],
        ])
    }

    func run(_ actions: [Action]) async -> Harness {
        let harness = Harness(
            mode: .act, reader: FakeReader { _ in self.table },
            actor: FakeActor(outcome: { action, _ in
                if case .key(let chord) = action, chord.key == "tab" { self.tabAt.withLock { $0 = self.clock.current } }
                return .ok
            }),
            confirm: false, gate: relaxed, escalation: handler(FakePlanner([.capture, .batch(actions)], outcome: .done(summary: "Fatto."))),
            clock: clock, capturer: FakeCapturer(frame: PlannerSample.frame), screen: self
        )
        await harness.run(Sample.modelUtterance, advancingAfter: 0)
        return harness
    }
}

@Suite("A key after a Tab is judged where it lands")
struct KeyAfterTabTests {
    private static let delete = element(1, "AXButton", "Elimina", x: 0, y: 0, width: 1, height: 1)
    private static let password = element(1, "AXSecureTextField", "Password", x: 0, y: 0, width: 1, height: 1, secure: true)

    @Test("Return on «Elimina» asks, however late the focus gets there", arguments: [0, 100, 249, 600, 1_400])
    func returnAsks(lagMs: Int) async {
        let harness = await SlowMac(lagMs: lagMs, after: Self.delete).run([key("tab"), key("return")])
        #expect(harness.confirmer.asked.count == 1)
        #expect(harness.actor.performed == [key("tab")])
    }

    @Test("A letter never reaches the password field the Tab went to", arguments: [key("tab"), key("tab", [.shift])], [0, 60, 249, 600, 1_400])
    func letterIsRefused(tab: Action, lagMs: Int) async {
        let harness = await SlowMac(lagMs: lagMs, after: Self.password).run([tab, key("a")])
        #expect(harness.actor.performed == [tab])
        #expect(harness.events.denials.count == 1)
    }

    @Test("One short settle on a still screen, the whole one too on a moving one, and nothing is made up for later")
    func cost() async {
        let still = SlowMac(lagMs: 0, after: Self.password)
        _ = await still.run([key("tab"), key("down")])
        #expect(still.settles.current == [250, 1_500])
        let moving = SlowMac(lagMs: 600, after: Self.password)
        _ = await moving.run([key("tab"), key("down")])
        #expect(moving.settles.current == [250, 1_500, 1_500])
    }

    @Test("Arrows wait for nothing, as before")
    func arrows() async {
        let mac = SlowMac(lagMs: 0, after: Self.password)
        _ = await mac.run([key("down"), key("down"), key("down")])
        #expect(mac.settles.current == [1_500])
    }
}

// MARK: - 2

@Suite("Words said while the turn waits for the owner's hands")
struct WordsDuringQuietTests {
    /// `words`: said while the turn waits for a second without input.
    private func run(_ steps: [FakePlanner.Step], words: String?) async throws -> (harness: Harness, planner: FakePlanner) {
        let said = Locked(false)
        let clock = Locked(Date(timeIntervalSince1970: 1_000_000))
        let release = Latch()
        let screen = FakeScreen(clock: clock, hold: release)
        let kept = Locked<Session?>(nil)
        let planner = FakePlanner([.capture, .perform(.wait(ms: 5_000))] + steps, outcome: .done(summary: "Fatto."))
        let harness = Harness(
            mode: .act, reader: FakeReader(PlannerSample.snapshot()), confirm: false, gate: relaxed, escalation: handler(planner), clock: clock,
            capturer: FakeCapturer(frame: PlannerSample.frame), screen: screen,
            onSleep: { _ in
                guard let words, said.withLock({ said in defer { said = true }; return !said }) else { return }
                _ = kept.current?.queueInstruction(words)
            }
        )
        kept.withLock { $0 = harness.session }
        let session = harness.session
        try session.start()
        let turn = Task { await session.handle(utterance: Sample.modelUtterance) }
        #expect(await eventually { screen.waiting.isOpen })
        harness.input.send(.userActivity)
        #expect(await eventually { session.shared.withLock { ($0.ownerHands?.inputs ?? 0) > 0 } })
        release.signal()
        #expect(await finishes(turn))
        return (harness, planner)
    }

    private static let cases: [[FakePlanner.Step]] = [
        [.perform(.open(app: "Firefox"))], [.capture, .perform(PlannerSample.onSalva)], [.capture, .batch([key("down"), key("return")])],
    ]

    @Test("They are read before the action they may correct, an `open` too", arguments: 0..<3)
    func readFirst(index: Int) async throws {
        let (harness, planner) = try await run(Self.cases[index] + [.instructions], words: "no, apri Safari")
        #expect(harness.sleeps.current == [900])
        #expect(harness.actor.performed.isEmpty)
        #expect(planner.instructionBatches == [["no, apri Safari"]])
        #expect(harness.events.failures.isEmpty)
    }

    @Test("With no words the action is done once the hands rest", arguments: 0..<3)
    func noWords(index: Int) async throws {
        let (harness, _) = try await run(Self.cases[index], words: nil)
        #expect(!harness.actor.performed.isEmpty)
    }
}

// MARK: - 4

@Suite("Words said after the request take away what the request alone allowed")
struct LaterWordsTests {
    private static let quit = key("q", [.cmd])
    private static let correction = "no, Musica lasciala aperta"

    /// «Chiudi Safari e Musica» with Musica in front: ⌘Q needs no confirmation, until something else is said for the task.
    /// `words`: how the planner's run goes before ⌘Q, given what queues an instruction.
    private func run(_ before: (@escaping @Sendable (String) -> Void) -> [FakePlanner.Step]) async -> Harness {
        let kept = Locked<Session?>(nil)
        let steps = before { text in _ = kept.current?.queueInstruction(text) }
        let harness = Harness(
            mode: .act, reader: FakeReader(PlannerSample.snapshot(app: "Musica", bundleID: "com.apple.Music")), confirm: false, gate: relaxed,
            escalation: handler(FakePlanner([.capture] + steps + [.capture, .perform(Self.quit)], outcome: .done(summary: "Fatto."))),
            capturer: FakeCapturer(frame: PlannerSample.frame)
        )
        kept.withLock { $0 = harness.session }
        await harness.run("Chiudi Safari e Musica", advancingAfter: 0)
        return harness
    }

    @Test("With nothing else said ⌘Q runs without asking, as the owner decided")
    func nothingSaid() async {
        let harness = await run { _ in [.instructions] }
        #expect(harness.actor.performed == [Self.quit] && harness.confirmer.asked.isEmpty)
    }

    @Test("Said and taken by the planner: it asks")
    func taken() async {
        let harness = await run { say in [.call { say(Self.correction) }, .instructions] }
        #expect(harness.confirmer.asked.count == 1 && harness.actor.performed.isEmpty)
    }

    @Test("Said and still waiting: it asks")
    func waiting() async {
        let harness = await run { say in [.call { say(Self.correction) }] }
        // The words left waiting become the next request, which asks as well: by now it may have.
        #expect((1...2).contains(harness.confirmer.asked.count) && harness.actor.performed.isEmpty)
    }

    @Test("Taken long before, with other actions and another question in between: it still asks")
    func longBefore() async {
        let harness = await run { say in
            [.call { say(Self.correction) }, .instructions, .perform(.scroll(.down, amount: 1)), .instructions, .capture, .perform(.wait(ms: 100)), .instructions]
        }
        #expect(harness.confirmer.asked.count == 1 && !harness.actor.performed.contains(Self.quit))
    }

    @Test("Words left over from the turn before count for the one that gets them, waiting and taken")
    func leftOver() {
        let session = Harness().session
        let (control, other) = (TurnControl(), TurnControl())
        session.shared.withLock { state in
            state.turn = control
            _ = state.instructions.add(Self.correction, heardAt: session.timing.now(), owner: ObjectIdentifier(other))
        }
        #expect(session.hasLaterWords(for: control) && !session.hasLaterWords(for: other))
        #expect(session.takeInstructions(for: control) == [Self.correction])
        #expect(session.hasLaterWords(for: control))
    }

    @Test("The next request starts clean: words said for the last turn are not words said after this one")
    func nextTurn() async {
        // The planner's script is the same for both requests: said during the first only.
        let said = Locked(false)
        let harness = await run { say in
            [.call { if !said.withLock({ said in defer { said = true }; return said }) { say("e poi scorri giù") } }, .instructions]
        }
        let asked = harness.confirmer.asked.count
        await harness.run("Chiudi Musica", advancingAfter: 0)
        #expect(asked == 1 && harness.confirmer.asked.count == 1)
        #expect(harness.actor.performed == [Self.quit])
    }
}

// MARK: - 6

/// A browser with a chat open: ⌘T moves the focus as `newTab` says, `lateMs` after it.
private struct ChatInBrowser {
    enum NewTab: Equatable {
        /// The page took ⌘T, or the tab is still coming.
        case staysInTheChat
        case addressField(String)
        case field(String)
        case button
        /// Nothing in the table has the focus.
        case nothing
    }

    static let chat = element(1, "AXTextArea", "Scrivi un messaggio a Marco", x: 100, y: 500, width: 400, height: 40, focused: true)
    static let query = Action.type(element: nil, text: "voli per Roma")
    static let send = key("return")

    let harness: Harness
    let planner: FakePlanner

    /// `before`: what has the focus when ⌘T is pressed. `backAfterMs`: how long the new tab keeps it. `holdsBeforeWords`: the
    /// owner is speaking when the words are about to be typed, and what they say is not for OnlySky.
    init(
        _ newTab: NewTab, lateMs: Int = 0, before: UIElement? = chat, backAfterMs: Int = .max, holdsBeforeWords: Bool = false,
        failsAfterNewTab: Bool = false, planner steps: [FakePlanner.Step] = [], hasPlanner: Bool = true,
        after: @escaping @Sendable (Action, Locked<String>) -> Void = { _, _ in }
    ) {
        let clock = Locked(Date(timeIntervalSince1970: 1_000_000))
        let front = Locked("Mail")
        let tabAt = Locked<Date?>(nil)
        let planner = FakePlanner(steps, outcome: .done(summary: "Ecco i voli."))
        self.planner = planner
        let kept = Locked<Session?>(nil)
        harness = Harness(
            mode: .act,
            reader: FakeReader { _ in
                let app = front.current
                guard app == "Firefox" else { return PlannerSample.snapshot(app: app, bundleID: "test.\(app.lowercased())") }
                var focused = before
                if failsAfterNewTab, tabAt.current != nil { throw FakeError(message: "no table") }
                let sinceTab = tabAt.current.map { clock.current.timeIntervalSince($0) * 1_000 }
                if holdsBeforeWords, sinceTab != nil, let session = kept.current {
                    session.shared.withLock { session.noteSpeechHold(segment: 1, addressed: true, now: clock.current, in: &$0) }
                }
                if let sinceTab, sinceTab >= Double(lateMs), sinceTab < Double(backAfterMs) {
                    switch newTab {
                    case .staysInTheChat: break
                    case .addressField(let label): focused = element(5, "AXComboBox", label, x: 200, y: 40, width: 600, height: 28, focused: true)
                    case .field(let label): focused = element(5, "AXTextField", label, x: 200, y: 300, width: 600, height: 28, focused: true)
                    case .button: focused = element(5, "AXButton", "Nuova scheda", x: 900, y: 10, width: 24, height: 24, focused: true)
                    case .nothing: focused = nil
                    }
                }
                return PlannerSample.snapshot(
                    app: app, bundleID: "test.firefox", elements: (focused.map { [$0] } ?? []) + [PlannerSample.elements[2], PlannerSample.elements[3]]
                )
            },
            actor: FakeActor(resolving: { action, _ in
                if case .open(let app) = action { front.withLock { $0 = app } }
                if action == key("t", [.cmd]) { tabAt.withLock { $0 = clock.current } }
                after(action, front)
                return .ok
            }),
            confirm: false, gate: relaxed, escalation: hasPlanner ? handler(planner) : nil, clock: clock,
            capturer: FakeCapturer(frame: PlannerSample.frame), screen: FakeScreen(clock: clock, takesMs: 120), defaultBrowser: "Firefox"
        )
        kept.withLock { $0 = harness.session }
    }

    func search() async -> [Action] {
        await harness.run("cerca su google voli per Roma", advancingAfter: 0)
        return harness.actor.performed
    }

    static let opened: [Action] = [.open(app: "Firefox"), key("t", [.cmd])]
    static let whole = opened + [query, send]
}

@Suite("A search is typed only where the new tab's focus is seen")
struct SearchFocusTests {
    @Test("The focus never moved, is on nothing, or on what takes no text: nothing is typed, the planner goes on", arguments: [
        ChatInBrowser.NewTab.staysInTheChat, .nothing, .button,
    ])
    fileprivate func unknown(newTab: ChatInBrowser.NewTab) async throws {
        let rig = ChatInBrowser(newTab)
        #expect(await rig.search() == ChatInBrowser.opened)
        #expect(rig.planner.runs.map(\.goal) == ["cerca su google voli per Roma"])
        // What is done, and that the words are still to be written.
        let done = try #require(rig.planner.alreadyDone.first ?? nil)
        #expect(done.contains("Firefox") && done.contains("scheda") && done.contains("niente è stato scritto") && done.contains("«voli per Roma»"))
        #expect(rig.harness.events.failures.isEmpty)
        #expect(rig.harness.events.spoken.last == "Ecco i voli.")
    }

    @Test("The planner may then act in the browser and leave it: the rule of the search's own steps is over")
    func plannerIsFree() async {
        let rig = ChatInBrowser(.staysInTheChat, planner: [.capture, .perform(.open(app: "Safari")), .capture, .perform(PlannerSample.onSalva)])
        #expect(await rig.search() == ChatInBrowser.opened + [.open(app: "Safari"), PlannerSample.onSalva])
        #expect(rig.harness.events.failures.isEmpty)
    }

    @Test("Looked at for 1.5 s: a focus that comes in time gets the words, once", arguments: [0, 400, 1_500])
    func late(lateMs: Int) async {
        let rig = ChatInBrowser(.field("Cerca nel web"), lateMs: lateMs)
        #expect(await rig.search() == ChatInBrowser.whole)
        #expect(rig.planner.runs.isEmpty)
        #expect(rig.harness.events.spoken == ["Cerco «voli per Roma» su Firefox."])
    }

    @Test("…and no longer")
    func tooLate() async {
        let rig = ChatInBrowser(.field("Cerca nel web"), lateMs: 2_500)
        #expect(await rig.search() == ChatInBrowser.opened)
        #expect(rig.planner.runs.count == 1)
        // Two settles before ⌘T, one after it, and 1.5 s of looking.
        let tookMs = Int((rig.harness.clock.current.timeIntervalSince1970 * 1_000).rounded()) - 1_000_000_000
        #expect((1_860...2_100).contains(tookMs))
    }

    private static let addressFields = [
        "Cerca con Google o inserisci un indirizzo", "Search with Google or enter address", "Barra degli indirizzi e di ricerca", "Barra di ricerca e degli indirizzi",
        "Address and search bar", "Smart Search Field", "Campo di ricerca smart",
    ]

    @Test("The browser's address field gets the words even if it had the focus before, or nothing had", arguments: addressFields)
    func addressField(label: String) async {
        let field = element(5, "AXComboBox", label, x: 200, y: 40, width: 600, height: 28, focused: true)
        #expect(await ChatInBrowser(.addressField(label), before: field).search() == ChatInBrowser.whole)
        #expect(await ChatInBrowser(.addressField(label), before: nil).search() == ChatInBrowser.whole)
    }

    @Test("Nothing had the focus before and a field of unknown name has it now: it cannot be told", arguments: ["Indirizzo di consegna", "Email", ""])
    func unknownBefore(label: String) async {
        #expect(await ChatInBrowser(.field(label), before: nil).search() == ChatInBrowser.opened)
    }

    @Test("A page's field called like an address is not the browser's")
    func pageAddress() async {
        let field = element(5, "AXTextField", "Indirizzo", x: 200, y: 300, width: 600, height: 28, focused: true)
        #expect(await ChatInBrowser(.staysInTheChat, before: field).search() == ChatInBrowser.opened)
    }

    @Test("The chat's field moves and grows, or changes its name in place: still the same field", arguments: [
        element(1, "AXTextArea", "Scrivi un messaggio a Marco", x: 100, y: 440, width: 400, height: 100, focused: true),
        element(1, "AXTextArea", "Scrivi un messaggio a Marco, 2 nuovi", x: 100, y: 500, width: 400, height: 40, focused: true),
    ])
    func sameField(now: UIElement) {
        #expect(!SearchFocus.isInNewTab(now, before: ChatInBrowser.chat))
    }

    @Test("Never a password field, whatever it is called")
    func password() {
        let field = element(5, "AXTextField", "Address bar", x: 200, y: 40, width: 600, height: 28, focused: true)
        #expect(SearchFocus.isInNewTab(field, before: nil))
        let secret = UIElement(id: 5, role: field.role, label: field.label, value: nil, frame: field.frame, enabled: true, focused: true, secure: true)
        #expect(!SearchFocus.isInNewTab(secret, before: ChatInBrowser.chat))
    }

    @Test("The focus is back in the chat when the words are about to be typed (the owner was speaking): the planner goes on")
    func movedAgain() async {
        let rig = ChatInBrowser(.addressField("Address and search bar"), backAfterMs: 400, holdsBeforeWords: true)
        #expect(await rig.search() == ChatInBrowser.opened)
        #expect(rig.planner.runs.count == 1)
        #expect(rig.harness.events.failures.isEmpty)
    }

    @Test("The table cannot be read while it looks: the turn ends with that, no model is asked")
    func unreadable() async {
        let rig = ChatInBrowser(.staysInTheChat, failsAfterNewTab: true)
        #expect(await rig.search() == ChatInBrowser.opened)
        #expect(rig.harness.events.failures.count == 1)
        #expect(rig.planner.runs.isEmpty)
    }

    @Test("Another app takes the front while it looks: nothing is typed and the turn ends, as before")
    func anotherApp() async {
        let rig = ChatInBrowser(.staysInTheChat, after: { action, front in if action == key("t", [.cmd]) { front.withLock { $0 = "Mail" } } })
        #expect(await rig.search() == ChatInBrowser.opened)
        #expect(rig.harness.events.failures == ["«Firefox» non è più in primo piano: mi fermo."])
        #expect(rig.planner.runs.isEmpty)
    }

    @Test("With no planner it says why it stops")
    func noPlanner() async {
        let rig = ChatInBrowser(.staysInTheChat, hasPlanner: false)
        #expect(await rig.search() == ChatInBrowser.opened)
        #expect(rig.harness.events.failures == ["Firefox è aperto, ma non vedo dove scrivere la ricerca: mi fermo."])
    }

    @Test("Stopped while it looks: no word is typed and no model is asked")
    func stopped() async {
        let kept = Locked<Session?>(nil)
        let rig = ChatInBrowser(.staysInTheChat, after: { action, _ in if action == key("t", [.cmd]) { kept.current?.cancel() } })
        kept.withLock { $0 = rig.harness.session }
        #expect(await rig.search() == ChatInBrowser.opened)
        #expect(rig.planner.runs.isEmpty)
    }
}

// MARK: - 11

@Suite("A sentence with OnlySky's name is no sign of people talking")
struct NamedSentenceTests {
    private func talkingAfter(_ sentence: String, verdict: AddresseeVerdict) async throws -> Bool {
        let mac = AppsOnScreen()
        let rig = try await ListeningRig.make(
            [sentence], judge: FakeJudge([verdict]), mode: .act, reader: mac.reader, actor: mac.actor, confirm: true, escalation: handler(FakePlanner()),
            spokenReplies: false, capturer: FakeCapturer(frame: PlannerSample.frame), responder: FakeResponder([.text("Bene.")])
        )
        await rig.hear(0)
        #expect(await eventually { rig.session.state == .idle && (!rig.events.records.isEmpty || !rig.events.ignoredSpeech.isEmpty) })
        return rig.session.peopleTalking(now: rig.harness.clock.current)
    }

    @Test("Its trailing command included", arguments: ["OnlySky, sono stanco. Apri Spotify.", "OnlySky, apri Spotify.", "Only Sky, sono stanco. Apri Spotify."])
    func trailing(sentence: String) async throws {
        #expect(try await !talkingAfter(sentence, verdict: .forAssistant))
    }

    @Test("Nor when the judge says it was not for OnlySky", arguments: ["Mi ha detto Marco che OnlySky è un bel progetto", "Hai visto OnlySky ieri sera?"])
    func judgedNo(sentence: String) async throws {
        #expect(try await !talkingAfter(sentence, verdict: .notForAssistant))
    }

    @Test("Without the name it still is")
    func withoutTheName() async throws {
        #expect(try await talkingAfter("Sono stanco. Apri Spotify.", verdict: .forAssistant))
    }
}
