// What a locked Mac must not do, what a paused task waits for and keeps, words about OnlySky after «lascia stare», what is said for
// the task and not for good, a drawing that comes after Esc, a board that says it is listening.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

private func still() async { try? await Task.sleep(for: .milliseconds(60)) }

private let frontWindow = FrontWindow(bundleID: Sample.bundleID, appName: Sample.appName, frame: CGRect(x: 0, y: 0, width: 520, height: 320))

/// A planner that stands still at its first step until `go`.
private func standing(_ started: Latch, _ go: Latch, _ steps: [FakePlanner.Step] = []) -> FakePlanner {
    FakePlanner([.capture, .call { if !started.isOpen { started.signal(); await go.wait() } }] + steps, outcome: .done(summary: "Fatto."))
}

private func escalation(_ planner: any VisionPlanning) -> some SessionEscalationHandling {
    testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot()))
}

@Suite("A locked Mac: a stop is obeyed, nothing else is")
struct LockedMacTests {
    @Test("The request that follows a stop word is not done, nor are words about OnlySky", arguments: [
        "Lascia stare, apri Spotify", "Lascia stare, cosa ti ricordi di me?", "Lascia stare, ascolta tutti",
    ])
    func afterItsStop(_ text: String) async throws {
        let (started, go, locked) = (Latch(), Latch(), Locked(false))
        let store = OwnerPreferences(["Uso Outlook"])
        let rig = try await ListeningRig.make(
            [text], judge: FakeJudge([.forAssistant]), mode: .act, reader: FakeReader(PlannerSample.snapshot()), escalation: escalation(standing(started, go)),
            spokenReplies: false, capturer: FakeCapturer(frame: PlannerSample.frame), screenIsLocked: { locked.current }, wiring: { $0.ownerPreferences = store }
        )
        let turn = Task { await rig.session.handle(utterance: Sample.modelUtterance) }
        #expect(await eventually { started.isOpen })
        locked.withLock { $0 = true }
        rig.listener.sayPartial("Lascia stare", segment: 1)
        #expect(await finishes(turn))
        rig.listener.hear(0)
        #expect(await eventually { rig.events.ignoredSpeech.count == 1 })
        go.signal()
        #expect(rig.harness.actor.performed.isEmpty && rig.harness.journal.records.count == 1)
        #expect(!rig.events.all.contains { if case .aside = $0 { true } else { false } })
    }

    @Test("What is said while the board draws does not reach its model")
    func board() async throws {
        let (locked, received) = (Locked(false), Locked<[String]>([]))
        let rig = try await ListeningRig.make(
            ["OnlySky, fammi uno schema mentre parlo."], mode: .act, spokenReplies: false, drafter: NotingDrafter(received), screenIsLocked: { locked.current }
        )
        #expect(await rig.hearTurn(0))
        #expect(await eventually { rig.session.shared.withLock { $0.board?.isDrawing == true } })
        locked.withLock { $0 = true }
        rig.listener.sayPartial("il signor Rossi ha firmato il contratto di vendita della casa", segment: 2, covers: true)
        await still()
        #expect(received.current.isEmpty && rig.session.shared.withLock { $0.board?.open == nil })
    }

    private struct NotingDrafter: BoardDrafting {
        let received: Locked<[String]>
        init(_ received: Locked<[String]>) { self.received = received }
        func lines(for draft: BoardDraft) -> AsyncThrowingStream<String, Error> {
            received.withLock { $0.append("\(draft.words)") }
            return AsyncThrowingStream { $0.finish() }
        }
    }
}

@Suite("A task paused by the owner's hands")
struct PausedTaskTests {
    private struct Paused {
        let rig: ListeningRig
        let planner: FakePlanner
        var stays: Bool { rig.events.all.contains(.voiceNotice(Messages.staysPaused)) }
    }

    /// `meanwhile` runs once, in the second and a half of rest that comes before the task goes on.
    private func pause(
        _ utterance: String = Sample.modelUtterance, steps: [FakePlanner.Step] = [.capture, .perform(PlannerSample.onSalva)], heard: [String] = [], talkKey: String = "",
        store: OwnerPreferences? = nil, meanwhile: @escaping @Sendable (ListeningRig) async -> Void
    ) async throws -> Paused {
        let actor = FakeActor(holdUntilReleased: true)
        let hook = Locked<(@Sendable () async -> Void)?>(nil)
        let planner = FakePlanner(steps, outcome: .done(summary: "Fatto."))
        let rig = try await ListeningRig.make(
            heard, mode: .act, reader: FakeReader(PlannerSample.snapshot()), actor: actor, escalation: escalation(planner), pushToTalkText: talkKey, spokenReplies: false,
            capturer: FakeCapturer(frame: PlannerSample.frame), frontWindow: FakeFrontWindow(frontWindow),
            wiring: { $0.ownMenuIsInUse = { false }; $0.ownerPreferences = store }, onSleep: { if $0 == 1_500 { await hook.current?() } }
        )
        let turn = Task { await rig.session.handle(utterance: utterance) }
        await actor.entered.wait()
        let done = Locked(false)
        hook.withLock { $0 = { if !done.withLock({ was in defer { was = true }; return was }) { await meanwhile(rig) } } }
        rig.session.receive(.userActivity)
        #expect(await finishes(turn))
        actor.release?.signal()
        return Paused(rig: rig, planner: planner)
    }

    @Test("The talk key, whatever comes of it, leaves the task to the owner's word", arguments: ["", "OnlySky, vai più piano", "ricorda che per la posta uso Outlook"])
    func talkKey(_ text: String) async throws {
        let paused = try await pause(talkKey: text, store: OwnerPreferences([])) { rig in
            rig.session.receive(.talkDown)
            _ = await eventually { rig.session.shared.withLock { $0.capture != nil } }
            rig.session.receive(.talkUp)
            _ = await eventually { rig.session.shared.withLock { $0.pending == nil && $0.capture == nil } }
        }
        #expect(await eventually { paused.stays })
        #expect(paused.planner.runs.count == 1)
    }

    @Test("So does a hold that was typing")
    func talkKeyTyping() async throws {
        let paused = try await pause { rig in
            rig.session.receive(.talkDown)
            _ = await eventually { rig.session.shared.withLock { $0.capture != nil } }
            rig.session.receive(.talkCancelled)
        }
        #expect(await eventually { paused.stays })
        #expect(paused.planner.runs.count == 1)
    }

    @Test("So does something said that could not be read: it may have been «no, fermo»")
    func unread() async throws {
        struct Broken: Error {}
        let paused = try await pause(heard: ["OnlySky, no, fermo"]) { rig in
            let transcriber = rig.harness.transcriber
            transcriber.error.withLock { $0 = Broken() }
            let before = transcriber.transcribeCalls
            rig.listener.hear(0)
            _ = await eventually { transcriber.transcribeCalls > before && rig.session.shared.withLock { !$0.openMic.processing } }
        }
        #expect(await eventually { paused.stays })
        #expect(paused.planner.runs.count == 1)
    }

    private static let long = "Rispondi a Luca dicendo ci vediamo domani alle nove davanti alla stazione, porta anche i documenti della casa e le chiavi del garage, "
        + "e se piove prendi l'ombrello grande che sta in cantina, poi andiamo insieme dal notaio in via Garibaldi"

    @Test("When it goes on it has the whole request, and what was dictated is still typed as it was said")
    func goesOnWithAllOfIt() async throws {
        let reworded = Action.type(element: 6, text: "Ciao Luca, a domani allora!")
        let paused = try await pause(Self.long, steps: [.capture, .perform(PlannerSample.onSalva), .perform(reworded)]) { _ in }
        #expect(await eventually { paused.planner.runs.count == 2 })
        #expect(await paused.rig.events.waitForTurns(2))
        #expect(paused.planner.contexts.last??.contains("dal notaio in via Garibaldi") == true)
        #expect(!paused.rig.harness.actor.performed.contains(reworded))
    }
}

@Suite("«Continua» after a long dictated request")
struct LongContinuationTests {
    @Test("The latest task's request is remembered whole, the others in brief; its dictated words still count")
    func whole() {
        let long = "Scrivi a Marta dicendo " + String(repeating: "parola ", count: 60) + "fine"
        let now = Date(timeIntervalSince1970: 1_000_000)
        func note(_ utterance: String) -> TurnNote {
            TurnNote(utterance: utterance, route: "planner", actions: [], ending: .stopped("Limite"), stoppedByLimit: true, endedAt: now)
        }
        var memory = TurnMemory()
        memory.append(note(long))
        #expect(memory.context(now: now)?.contains("parola fine»") == true)
        memory.append(note("continua"))
        #expect(memory.context(now: now)?.contains("parola fine»") == true && memory.taskGoingOn(now: now) == long)
        memory.append(note("apri Note"))
        #expect(memory.context(now: now)?.contains("parola fine»") == false && memory.taskGoingOn(now: now) == "apri Note")
    }
}

@Suite("Words about OnlySky after «lascia stare»")
struct OwnWordsAfterDropTests {
    private static let words = [
        "lascia stare, ricorda che per la posta uso Outlook", "lascia stare, spostati in alto a destra", "lascia stare, vai più piano", "lascia stare, ricordati che per la posta uso Outlook",
    ]

    @Test("Typed or said in one breath: the task ends, and no other takes its place", arguments: words, [true, false])
    func dropped(_ text: String, isTyped: Bool) async throws {
        let (started, go) = (Latch(), Latch())
        let store = OwnerPreferences([])
        let planner = standing(started, go)
        let rig = try await ListeningRig.make(
            [text], judge: FakeJudge([.forAssistant]), mode: .act, reader: FakeReader(PlannerSample.snapshot()), confirm: true, escalation: escalation(planner),
            spokenReplies: false, capturer: FakeCapturer(frame: PlannerSample.frame), wiring: { $0.ownerPreferences = store }
        )
        let turn = Task { await rig.session.handle(utterance: Sample.modelUtterance) }
        #expect(await eventually { started.isOpen })
        if isTyped { await rig.session.handle(utterance: text) } else { rig.listener.hear(0) }
        #expect(await finishes(turn))
        go.signal()
        #expect(await eventually { rig.session.shared.withLock { !$0.openMic.processing } })
        #expect(await eventually {
            text.contains("Outlook") ? store.lines == ["Per la posta uso Outlook"] : rig.events.all.contains { event in
                switch event {
                case .bar, .pace: true
                default: false
                }
            }
        })
        #expect(planner.runs.count == 1 && !rig.harness.journal.records.contains { $0.utterance.contains(text.suffix(8)) })
    }
}

@Suite("Said for the task, not for good")
struct ForTheTaskTests {
    @Test("«Tieni presente che…» while a task runs is an instruction for it", arguments: [
        "tieni presente che il cliente è francese", "tieni conto che la mail deve essere formale", "non dimenticare che serve anche l'allegato",
    ])
    func instruction(_ text: String) async throws {
        let (started, go) = (Latch(), Latch())
        let store = OwnerPreferences([])
        let planner = standing(started, go, [.instructions])
        let harness = Harness(
            mode: .act, reader: FakeReader(PlannerSample.snapshot()), escalation: escalation(planner), capturer: FakeCapturer(frame: PlannerSample.frame),
            wiring: { $0.ownerPreferences = store }
        )
        let turn = Task { await harness.session.handle(utterance: Sample.modelUtterance) }
        #expect(await eventually { started.isOpen })
        await harness.session.handle(utterance: text)
        go.signal()
        await turn.value
        #expect(store.lines.isEmpty && planner.instructionBatches == [[text]])
        // With nothing running it is for good.
        await harness.session.handle(utterance: text)
        #expect(store.lines.count == 1)
    }
}

@Suite("On the way when the owner says no")
struct OnTheWayTests {
    private final class HeldWindow: FrontWindowLocating, @unchecked Sendable {
        let (asked, go) = (Latch(), Latch())
        func frontWindow() async -> FrontWindow? {
            asked.signal()
            await go.wait()
            return OnlySkyKitTests.frontWindow
        }
    }

    @Test("A drawing not yet up when Esc is pressed does not come up")
    func drawing() async throws {
        let front = HeldWindow()
        let card = ScreenDrawing(card: ScreenDrawing.Card(title: "Spesa", rows: [.init("Pane")]))
        let planner = FakePlanner([.capture, .draw(.add(card))], outcome: .done(summary: "Ecco."))
        let harness = Harness(
            mode: .act, reader: FakeReader(PlannerSample.snapshot()), escalation: escalation(planner), capturer: FakeCapturer(frame: PlannerSample.frame), frontWindow: front
        )
        try harness.session.start(preparingVoice: false)
        let turn = Task { await harness.session.handle(utterance: "tieni qui la checklist della spesa") }
        #expect(await eventually { front.asked.isOpen })
        for event in [InputEvent.userActivity, .escapePressed, .userActivity, .escapePressed, .doubleEscape] { harness.session.receive(event) }
        front.go.signal()
        #expect(await finishes(turn))
        await still()
        #expect(!harness.session.hasDrawings)
    }

    @Test("The board does not say that it listens while the microphone is gone")
    func boardWithNoMicrophone() async throws {
        struct NoDrafter: BoardDrafting {
            func lines(for draft: BoardDraft) -> AsyncThrowingStream<String, Error> { AsyncThrowingStream { $0.finish() } }
        }
        let rig = try await ListeningRig.make([], mode: .act, spokenReplies: false, drafter: NoDrafter(), hints: MicrophoneHints())
        rig.listener.startError.withLock { $0 = MicrophoneRecoveryTests.gone }
        rig.listener.endOnItsOwn()
        #expect(await rig.events.waitUntil { _ in rig.events.voiceNotices == [Messages.listeningLost] })
        await rig.session.handle(utterance: "fammi uno schema mentre parlo")
        #expect(await rig.events.waitForTurns(1))
        #expect(rig.events.failures == [Messages.listeningLost] && rig.session.openBoard == nil)
    }
}
