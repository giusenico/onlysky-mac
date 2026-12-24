// A session wired to fakes, with its events collected as they arrive.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import OnlySkySpeech
import Testing
@testable import OnlySkyKit

/// `task` finished within `seconds` of real time. A task still running then (a regression, e.g. a wait that
/// ignores cancellation) is left behind instead of hanging the test run.
func finishes(_ task: Task<Void, Never>, within seconds: Double = 3) async -> Bool {
    let answered = LockedState(false)
    return await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
        let answer: @Sendable (Bool) -> Void = { value in
            let first = answered.withLock { done -> Bool in
                defer { done = true }
                return !done
            }
            if first { continuation.resume(returning: value) }
        }
        Task { await task.value; answer(true) }
        Task { try? await Task.sleep(for: .seconds(seconds)); answer(false) }
    }
}

func element(
    _ id: Int, _ role: String, _ label: String,
    x: Double, y: Double, width: Double, height: Double,
    value: String? = nil, focused: Bool = false, secure: Bool = false, enabled: Bool = true
) -> UIElement {
    UIElement(
        id: id, role: role, label: label, value: value,
        frame: CGRect(x: x, y: y, width: width, height: height),
        enabled: enabled, focused: focused, secure: secure
    )
}

enum Sample {
    static let bundleID = "com.apple.TextEdit"
    static let appName = "TextEdit"

    /// 20 elements: enough actionable ones that an utterance outside the grammar goes to the executor.
    /// #1 Avanti, #2 Password (secure), #3 Salva, #4 Indietro, #5 Invia, #6 Nome (focused text field),
    /// #7 a group covering the window, #8…#20 "Voce N" buttons.
    static let elements: [UIElement] = {
        var list = [
            element(1, "AXButton", "Avanti", x: 10, y: 10, width: 80, height: 30),
            element(2, "AXSecureTextField", "Password", x: 10, y: 50, width: 200, height: 24, secure: true),
            element(3, "AXButton", "Salva", x: 100, y: 10, width: 80, height: 30),
            element(4, "AXButton", "Indietro", x: 190, y: 10, width: 80, height: 30),
            element(5, "AXButton", "Invia", x: 280, y: 10, width: 80, height: 30),
            element(6, "AXTextField", "Nome", x: 10, y: 100, width: 300, height: 24, value: "Mario", focused: true),
            element(7, "AXGroup", "Contenuto", x: 0, y: 0, width: 800, height: 600),
        ]
        for id in 8...20 {
            list.append(element(id, "AXButton", "Voce \(id)", x: 10, y: Double(150 + 30 * (id - 8)), width: 120, height: 24))
        }
        return list
    }()

    static func snapshot(
        app: String = appName, bundleID: String = bundleID, title: String? = "Documento",
        elements: [UIElement] = elements, takenAt: TimeInterval = 1_000
    ) -> UISnapshot {
        UISnapshot(appName: app, bundleID: bundleID, windowTitle: title, elements: elements, takenAt: Date(timeIntervalSince1970: takenAt))
    }

    /// The same table with one element replaced.
    static func snapshot(replacing replacement: UIElement, takenAt: TimeInterval) -> UISnapshot {
        snapshot(elements: elements.map { $0.id == replacement.id ? replacement : $0 }, takenAt: takenAt)
    }

    /// An utterance no grammar rule matches and no label matcher understands.
    static let modelUtterance = "compila il modulo con i miei dati"
}

/// Collects a session's events in the background.
final class EventLog: @unchecked Sendable {
    private let list = Locked<[SessionEvent]>([])
    private var task: Task<Void, Never>?
    /// Signalled when the session finishes its event stream.
    let ended = Latch()

    init(_ stream: AsyncStream<SessionEvent>) {
        let list = self.list
        let ended = self.ended
        task = Task {
            for await event in stream {
                list.withLock { $0.append(event) }
            }
            ended.signal()
        }
    }

    var heard: [String] {
        all.compactMap { event in
            if case .heard(let text) = event { return text }
            return nil
        }
    }

    var routes: [Route] {
        all.compactMap { event in
            if case .routed(let route) = event { return route }
            return nil
        }
    }

    deinit {
        task?.cancel()
    }

    var all: [SessionEvent] { list.current }

    var records: [TurnRecord] {
        all.compactMap { event in
            if case .finished(let record) = event { return record }
            return nil
        }
    }

    var failures: [String] {
        all.compactMap { event in
            if case .failed(let message) = event { return message }
            return nil
        }
    }

    var skips: [String] {
        all.compactMap { event in
            if case .skipped(let message) = event { return message }
            return nil
        }
    }

    var denials: [(Action, String)] {
        all.compactMap { event in
            if case .denied(let action, let reason) = event { return (action, reason) }
            return nil
        }
    }

    var willPerform: [Action] {
        all.compactMap { event in
            if case .willPerform(let action, _) = event { return action }
            return nil
        }
    }

    var spoken: [String] {
        all.compactMap { event in
            if case .spoke(let text) = event { return text }
            return nil
        }
    }

    var states: [SessionState] {
        all.compactMap { event in
            if case .state(let state) = event { return state }
            return nil
        }
    }

    var performed: [(Action, ActionOutcome)] {
        all.compactMap { event in
            if case .performed(let action, let outcome) = event { return (action, outcome) }
            return nil
        }
    }

    /// Waits until `predicate` holds (polling), at most `timeout`.
    func waitUntil(timeout: Duration = .seconds(3), _ predicate: ([SessionEvent]) -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        while ContinuousClock.now < deadline {
            if predicate(all) { return true }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return predicate(all)
    }

    /// Waits until `count` turns have finished.
    func waitForTurns(_ count: Int, timeout: Duration = .seconds(3)) async -> Bool {
        await waitUntil(timeout: timeout) { events in
            events.filter { if case .finished = $0 { return true } else { return false } }.count >= count
        }
    }
}

/// Polls `condition` until it holds, at most `timeout`.
func eventually(timeout: Duration = .seconds(3), _ condition: () -> Bool) async -> Bool {
    let deadline = ContinuousClock.now + timeout
    while ContinuousClock.now < deadline {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(5))
    }
    return condition()
}

/// Sleeps of at least `minimum` ms that last until they are cancelled or released, with the session clock
/// standing still: what is in progress can be interrupted at a known point.
final class HeldSleeps: Sendable {
    let minimum: Int
    /// Signalled when the first one starts.
    let started = Latch()
    private let release_ = Latch()
    private let cancelledCount = Locked(0)

    init(atLeast minimum: Int) { self.minimum = minimum }

    /// How many were ended by a cancellation.
    var cancelled: Int { cancelledCount.current }

    func release() { release_.signal() }

    func hold() async {
        started.signal()
        await release_.wait()
        if Task.isCancelled { cancelledCount.withLock { $0 += 1 } }
    }
}

final class Harness: @unchecked Sendable {
    let session: Session
    let reader: FakeReader
    let actor: FakeActor
    let settler: FakeSettler
    let capturer: FakeCapturer
    let transcriber: FakeTranscriber
    let speaker: FakeSpeaker
    let audio: FakeAudio
    let input: FakeInput
    let confirmer: FakeConfirmer
    let executor: (any ActionLineStreaming)?
    let journal: FakeJournal
    let costMeter: CostMeter
    let events: EventLog
    /// Every `sleep` the session asked for, in milliseconds.
    let sleeps: Locked<[Int]>
    /// The session's clock; tests move it forward.
    let clock: Locked<Date>

    init(
        mode: ExecutionMode = .dryRun,
        reader: FakeReader = FakeReader(Sample.snapshot()),
        actor: FakeActor = FakeActor(),
        executor: (any ActionLineStreaming)? = nil,
        confirm: Bool = false,
        scorer: RiskScoring? = nil,
        gate: SafetyGate? = nil,
        transcriber: FakeTranscriber = FakeTranscriber(),
        limits: RunLimits = RunLimits(),
        escalation: (any SessionEscalationHandling)? = nil,
        costMeter: CostMeter = CostMeter(),
        settler: FakeSettler = FakeSettler(),
        clock: Locked<Date> = Locked(Date(timeIntervalSince1970: 1_000_000)),
        capturer: FakeCapturer = FakeCapturer(),
        holdConfirmation: Bool = false,
        modelUnavailableMessage: String? = nil,
        collectsEvents: Bool = true,
        monthlyLedger: MonthlyLedger? = nil,
        monthlyCapUSD: Double? = nil,
        secureInput: SecureInputProbe = SecureInputProbe { false },
        prewarm: (@Sendable () async -> Void)? = nil,
        continuousListener: (any ContinuousListening)? = nil,
        addresseeJudge: (any AddresseeJudging)? = nil,
        models: LiveComposition.ModelServices? = nil,
        spokenReplies: Bool = true,
        plannerObservations: Bool = false,
        overlays: (any OverlayClearing)? = nil,
        workArea: (@Sendable (WorkArea) -> Void)? = nil,
        overlayClearTimeoutMs: Int? = nil,
        settlerOverride: FakeSettler? = nil,
        screen: (any ScreenSettling)? = nil,
        quickReaction: Bool = true,
        heldSleeps: HeldSleeps? = nil,
        responder: (any ConversationResponding)? = nil,
        drafter: (any BoardDrafting)? = nil,
        frontWindow: (any FrontWindowLocating)? = nil,
        defaultBrowser: String? = "Firefox",
        openApps: [OpenApp]? = nil,
        speakerIdentifier: (any SpeakerIdentifying)? = nil,
        watchesScreen: Bool = false,
        screenIsOn: (@Sendable () -> Bool)? = nil,
        screenIsLocked: (@Sendable () -> Bool)? = nil,
        writesJournalTo journalFolder: URL? = nil,
        hints: MicrophoneHints? = nil,
        wiring: (@Sendable (inout SessionDependencies) -> Void)? = nil,
        onSleep: (@Sendable (Int) async -> Void)? = nil,
        tuning: (@Sendable (inout SessionTiming) -> Void)? = nil
    ) {
        let settler = settlerOverride ?? settler
        let confirmer = FakeConfirmer(answer: confirm, holdUntilReleased: holdConfirmation)
        let speaker = FakeSpeaker()
        let audio = FakeAudio()
        let input = FakeInput()
        let journal = FakeJournal()
        let sleeps = Locked<[Int]>([])
        self.reader = reader
        self.actor = actor
        self.settler = settler
        self.capturer = capturer
        self.transcriber = transcriber
        self.speaker = speaker
        self.audio = audio
        self.input = input
        self.confirmer = confirmer
        self.executor = executor
        self.journal = journal
        self.costMeter = costMeter
        self.sleeps = sleeps
        self.clock = clock
        var deps = SessionDependencies(
            ui: reader, actor: actor, settler: screen ?? settler, capturer: capturer, transcriber: transcriber,
            speaker: speaker, audio: audio, input: input, confirmer: confirmer, executor: executor,
            gate: gate ?? SafetyGate(scorer: scorer), journal: journalFolder.map { ReasonedJSONLJournal(directory: $0) } ?? journal, costMeter: costMeter, escalation: escalation
        )
        if let modelUnavailableMessage { deps.modelUnavailableMessage = modelUnavailableMessage }
        deps.monthlyLedger = monthlyLedger
        if let monthlyCapUSD { deps.monthlyCapUSD = monthlyCapUSD }
        // Never the machine's real secure-input state.
        deps.secureInput = secureInput
        deps.prewarm = prewarm
        deps.continuousListener = continuousListener
        deps.addresseeJudge = addresseeJudge
        deps.conversationResponder = responder
        deps.boardDrafter = drafter
        deps.speakerIdentifier = speakerIdentifier
        // Most tests count table reads and captures: nothing looks at the screen by itself, unless a test turns it on.
        deps.watchesScreen = watchesScreen
        deps.screenIsOn = screenIsOn
        deps.screenIsLocked = screenIsLocked
        if let hints { deps.microphoneMayBeBack = { hints.stream() } }
        // Never the machine's real windows: without a fake no window is known.
        deps.frontWindow = frontWindow
        deps.defaultBrowser = { defaultBrowser }
        if let openApps { deps.openApps = { openApps } }
        // The speech tests predate written replies: they keep the voice on unless a test turns it off.
        deps.spokenReplies = spokenReplies
        // The planner tests predate the first screen sent with the request: they count captures and table reads
        // without it, unless a test turns it on.
        deps.plannerObservations = plannerObservations
        deps.overlays = overlays
        deps.workArea = workArea
        deps.quickReaction = quickReaction
        // The live model side (executor, gate and its scorer, judge, the key messages), wired as
        // `makeDependencies` wires it; the planner goes in `escalation`.
        if let models { LiveComposition.applyModelServices(models, to: &deps) }
        wiring?(&deps)
        var timing = SessionTiming.live
        // The watchdog reads the session clock; tests move that clock, so a short real poll suffices.
        timing.watchdogPollMs = 2
        if let overlayClearTimeoutMs { timing.overlayClearTimeoutMs = overlayClearTimeoutMs }
        // The guided wait reads the session clock too: a short real poll suffices.
        timing.guidancePollMs = 2
        timing.voicePrunePollMs = 2
        tuning?(&timing)
        // A sleep moves the session clock forward by its length, so deadlines behave as in real time.
        timing.sleep = { milliseconds in
            sleeps.withLock { $0.append(milliseconds) }
            if let heldSleeps, milliseconds >= heldSleeps.minimum {
                await heldSleeps.hold()
                return
            }
            clock.withLock { $0 = $0.addingTimeInterval(Double(milliseconds) / 1_000) }
            await onSleep?(milliseconds)
            await Task.yield()
        }
        timing.now = { clock.current }
        let session = Session(deps: deps, mode: mode, limits: limits, timing: timing)
        self.session = session
        // `session.events` has a single consumer: a test that hands it to the code under test (the CLI's
        // printer) collects nothing here.
        self.events = EventLog(collectsEvents ? session.events : AsyncStream { $0.finish() })
    }

    /// Moves the session clock forward.
    func advance(seconds: Double) {
        clock.withLock { $0 = $0.addingTimeInterval(seconds) }
    }

    /// Holds the talk key, feeds some audio and releases it.
    func speak() async {
        input.send(.talkDown)
        _ = await eventually { self.session.state == .listening }
        audio.push([Float](repeating: 0.1, count: 8_000))
        input.send(.talkUp)
    }

    /// Runs one text turn and waits until its `finished` event has been collected. Then the clock moves on
    /// by `advancingAfter` seconds, so consecutive turns are not inside the "recently interrupted" window
    /// by accident; tests about that window pass the gap they mean. Bounded: a turn still running after 10 s of
    /// real time is a recorded issue, its held panel is released and the session cancelled (it never hangs).
    func run(_ utterance: String, advancingAfter seconds: Double = 5) async {
        let before = events.records.count
        let session = self.session
        let turn = Task { await session.handle(utterance: utterance) }
        if !(await finishes(turn, within: 10)) {
            Issue.record("«\(utterance)» did not finish within 10 s: the session was cancelled")
            confirmer.release?.signal()
            session.cancel()
            _ = await finishes(turn, within: 3)
        }
        _ = await events.waitForTurns(before + 1)
        advance(seconds: seconds)
    }
}

/// A spend limit for tests that need a task stopped half-way: by default there is none.
let halfDollar = RunLimits(maxUSD: 0.50)
