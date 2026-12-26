// Fakes for every dependency of a session. None of them touches the system.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import OnlySkySpeech
@testable import OnlySkyKit

/// A value behind a lock.
final class Locked<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Value

    init(_ value: Value) {
        self.value = value
    }

    @discardableResult
    func withLock<Result>(_ body: (inout Value) -> Result) -> Result {
        lock.lock()
        defer { lock.unlock() }
        return body(&value)
    }

    var current: Value { withLock { $0 } }
}

/// One-shot signal. `wait()` returns once signalled, or when the waiting task is cancelled.
final class Latch: @unchecked Sendable {
    private let lock = NSLock()
    private var open = false
    private var nextID = 0
    private var waiters: [Int: CheckedContinuation<Void, Never>] = [:]

    var isOpen: Bool { lock.withLock { open } }

    func signal() {
        let pending: [CheckedContinuation<Void, Never>] = lock.withLock {
            guard !open else { return [] }
            open = true
            defer { waiters = [:] }
            return Array(waiters.values)
        }
        pending.forEach { $0.resume() }
    }

    func wait() async {
        let id: Int = lock.withLock {
            nextID += 1
            return nextID
        }
        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                let resumeNow: Bool = lock.withLock {
                    if open || Task.isCancelled { return true }
                    waiters[id] = continuation
                    return false
                }
                if resumeNow { continuation.resume() }
            }
        } onCancel: {
            let continuation: CheckedContinuation<Void, Never>? = lock.withLock { waiters.removeValue(forKey: id) }
            continuation?.resume()
        }
    }
}

struct FakeError: Error, LocalizedError, Equatable {
    let message: String
    var errorDescription: String? { message }
}

// MARK: - Screen

final class FakeReader: UIReading, WindowTextReading, @unchecked Sendable {
    /// What `windowText` gives, and the apps it was asked for.
    let text = Locked<WindowText?>(nil)
    let textAsked = Locked<[String]>([])

    func windowText(of bundleID: String, maxCharacters: Int) async throws -> WindowText? {
        textAsked.withLock { $0.append(bundleID) }
        return text.current
    }

    private let handler: @Sendable (Int) async throws -> UISnapshot
    private let count = Locked(0)

    /// Always the same snapshot.
    convenience init(_ snapshot: UISnapshot) {
        self.init { _ in snapshot }
    }

    /// `sequence[i]` for the i-th call; the last one repeats.
    convenience init(sequence: [UISnapshot]) {
        self.init { index in sequence[min(index, sequence.count - 1)] }
    }

    /// Every call throws.
    convenience init(error: Error) {
        self.init { _ in throw error }
    }

    init(handler: @escaping @Sendable (Int) async throws -> UISnapshot) {
        self.handler = handler
    }

    var calls: Int { count.current }

    func snapshot(maxElements: Int) async throws -> UISnapshot {
        let index = count.withLock { value -> Int in
            defer { value += 1 }
            return value
        }
        return try await handler(index)
    }
}

/// The front window as the window server would list it: `sequence[i]` for the i-th call, the last one repeats.
final class FakeFrontWindow: FrontWindowLocating, @unchecked Sendable {
    private let sequence: [FrontWindow?]
    private let count = Locked(0)

    init(_ sequence: FrontWindow?...) { self.sequence = sequence }

    var calls: Int { count.current }

    func frontWindow() async -> FrontWindow? {
        let index = count.withLock { value -> Int in
            defer { value += 1 }
            return value
        }
        return sequence[min(index, sequence.count - 1)]
    }
}

final class FakeActor: UIActing, @unchecked Sendable {
    struct Call {
        let action: Action
        let snapshot: UISnapshot?
    }

    private let calls = Locked<[Call]>([])
    private let outcome: @Sendable (Action, Int, UISnapshot?) -> ActionOutcome
    private let holdFromCall: Int
    private let concurrency = Locked((active: 0, max: 0))
    /// Signalled when the first `perform` that holds (with `holdUntilReleased`, the call `holdFromCall`) is
    /// entered; without holding, when `perform` is first entered.
    let entered = Latch()
    /// When set, `perform` calls from index `holdFromCall` on wait for it (or for cancellation).
    let release: Latch?
    /// What the live hit-test answers (`PointHitTesting`), in order; the last one repeats.
    let liveAnswers = Locked<[UIElement?]>([])
    /// The stretches of a scroll that goes on (`SteadyScrolling`), and what each does; nil: another app is in front.
    let steadyCalls = Locked<[(direction: ScrollDirection, pointsPerSecond: Int)]>([])
    let steady = Locked<(@Sendable (_ index: Int, _ ms: Int) async -> ActionOutcome)?>(nil)
    /// Why the last action was refused as stale (`PointHitTesting.lastRefusal`).
    let refusal = Locked<String?>(nil)
    /// Its failures did nothing (`PointHitTesting.lastFailureDidNothing`).
    let didNothing = Locked(false)
    /// The same, asked each time (instead of `refusal`).
    let refusalNow = Locked<(@Sendable () -> String?)?>(nil)
    /// Every point the live hit-test was asked about.
    let liveCalls = Locked<[CGPoint]>([])
    /// What each point-checked click expected at its point (nil: nothing identifiable).
    let pointExpectations = Locked<[UIElement?]>([])
    /// What each drag performed with the four-argument `perform` expected at its drop point.
    let dropExpectations = Locked<[UIElement?]>([])
    /// Whose window a drag would end on (`PointHitTesting.dropPlace`), in order; the last one repeats, none: the app in front.
    let dropPlaces = Locked<[DropPlace]>([])
    let dropPlaceCalls = Locked<[CGPoint]>([])
    /// The drags performed on another app.
    let crossDrops = Locked<[(spot: DropSpot, anywhereInWindow: Bool)]>([])
    /// The hit-test side in order: "points" (`hitTestPoints`), "live" (`liveElement`), "perform"; a
    /// `FakeOverlays` given this log adds "clear".
    let order = Locked<[String]>([])

    init(
        holdUntilReleased: Bool = false, holdFromCall: Int = 0,
        outcome: @escaping @Sendable (Action, Int) -> ActionOutcome = { _, _ in .ok }
    ) {
        self.release = holdUntilReleased ? Latch() : nil
        self.holdFromCall = holdFromCall
        self.outcome = { action, index, _ in outcome(action, index) }
    }

    /// The outcome depends on the table the action was performed against (as Platform resolves `#N`).
    init(resolving outcome: @escaping @Sendable (Action, UISnapshot?) -> ActionOutcome) {
        self.release = nil
        self.holdFromCall = 0
        self.outcome = { action, _, snapshot in outcome(action, snapshot) }
    }

    var performed: [Action] { calls.current.map(\.action) }
    var snapshots: [UISnapshot?] { calls.current.map(\.snapshot) }
    /// The most `perform` calls that were running at the same time.
    var maxConcurrent: Int { concurrency.current.max }

    func perform(_ action: Action, snapshot: UISnapshot?) async -> ActionOutcome {
        order.withLock { $0.append("perform") }
        let index = calls.withLock { list -> Int in
            list.append(Call(action: action, snapshot: snapshot))
            return list.count - 1
        }
        concurrency.withLock { state in
            state.active += 1
            state.max = Swift.max(state.max, state.active)
        }
        defer { concurrency.withLock { $0.active -= 1 } }
        let holds = release != nil && index >= holdFromCall
        if holds || release == nil { entered.signal() }
        if holds, let release { await release.wait() }
        return outcome(action, index, snapshot)
    }
}

extension FakeActor: SteadyScrolling {
    func scrollSteadily(_ direction: ScrollDirection, pointsPerSecond: Int, forMs ms: Int, snapshot: UISnapshot?) async -> ActionOutcome {
        let index = steadyCalls.withLock { list -> Int in
            list.append((direction, pointsPerSecond))
            return list.count - 1
        }
        return await steady.current?(index, ms) ?? .staleTarget
    }
}

/// The live hit-test (`PointHitTesting`): `liveAnswers[i]` for the i-th `liveElement` call, the last one
/// repeating (none: nil, nothing identifiable). Every point-checked click records what it expected.
extension FakeActor: PointHitTesting {
    func lastFailureDidNothing() async -> Bool { didNothing.current }
    func lastRefusal() async -> String? { refusalNow.current?() ?? refusal.current }

    func liveElement(at point: CGPoint) async -> UIElement? {
        order.withLock { $0.append("live") }
        let index = liveCalls.withLock { list -> Int in
            list.append(point)
            return list.count - 1
        }
        let answers = liveAnswers.current
        return answers.isEmpty ? nil : answers[min(index, answers.count - 1)]
    }

    func perform(_ action: Action, snapshot: UISnapshot?, expectedAtPoint: UIElement?) async -> ActionOutcome {
        pointExpectations.withLock { $0.append(expectedAtPoint) }
        return await perform(action, snapshot: snapshot)
    }

    func perform(_ action: Action, snapshot: UISnapshot?, expectedAtPoint: UIElement?, expectedAtDrop: UIElement?) async -> ActionOutcome {
        pointExpectations.withLock { $0.append(expectedAtPoint) }
        dropExpectations.withLock { $0.append(expectedAtDrop) }
        return await perform(action, snapshot: snapshot)
    }

    func dropPlace(at point: CGPoint) async -> DropPlace {
        let index = dropPlaceCalls.withLock { list -> Int in
            list.append(point)
            return list.count - 1
        }
        let places = dropPlaces.current
        return places.isEmpty ? .inFront : places[min(index, places.count - 1)]
    }

    func perform(_ action: Action, snapshot: UISnapshot?, expectedAtPoint: UIElement?, drop: DropSpot, anywhereInWindow: Bool) async -> ActionOutcome {
        pointExpectations.withLock { $0.append(expectedAtPoint) }
        crossDrops.withLock { $0.append((drop, anywhereInWindow)) }
        return await perform(action, snapshot: snapshot)
    }

    /// As Platform: the point of a coordinate action, both ends of a drag, the centre of element N; none for
    /// a click count outside 1–3 and for actions with no hit-test.
    func hitTestPoints(for action: Action, snapshot: UISnapshot?) async -> [CGPoint] {
        order.withLock { $0.append("points") }
        switch action {
        case .clickPoint(let x, let y), .movePointer(let x, let y):
            return [CGPoint(x: x, y: y)]
        case .pointerClick(let x, let y, _, let count, _):
            return (1...3).contains(count) ? [CGPoint(x: x, y: y)] : []
        case .drag(let fromX, let fromY, let toX, let toY, _):
            return [CGPoint(x: fromX, y: fromY), CGPoint(x: toX, y: toY)]
        case .stroke(let points, _, _, _):
            return (points.count > 1 ? [points[0], points[points.count - 1]] : points).map { CGPoint(x: $0.x, y: $0.y) }
        case .press(let id), .clickElement(let id), .type(let id?, _):
            guard let element = snapshot?.element(id) else { return [] }
            return [CGPoint(x: element.frame.midX, y: element.frame.midY)]
        default:
            return []
        }
    }
}

/// The app's overlays (`OverlayClearing`): records every call (and "clear" in `order`); with `hangs`, never
/// answers until `release` opens or the call is cancelled.
final class FakeOverlays: OverlayClearing, @unchecked Sendable {
    let calls = Locked<[[CGPoint]]>([])
    let release = Latch()
    private let order: Locked<[String]>?
    private let hangs: Bool

    init(order: Locked<[String]>? = nil, hangs: Bool = false) {
        self.order = order
        self.hangs = hangs
    }

    func clear(points: [CGPoint]) async {
        calls.withLock { $0.append(points) }
        order?.withLock { $0.append("clear") }
        if hangs { await release.wait() }
    }
}

final class FakeSettler: ScreenSettling, @unchecked Sendable {
    private let count = Locked(0)
    private let hold: Latch?
    var waits: Int { count.current }

    /// `hold`: the screen settles only once it opens.
    init(hold: Latch? = nil) { self.hold = hold }

    func waitForSettle(timeoutMs: Int) async -> Bool {
        count.withLock { $0 += 1 }
        await hold?.wait()
        return true
    }
}

/// A settler that also sees the screen change (`FrameSettler`): each wait is logged, moves the session clock by what it
/// is said to have taken, and answers as scripted. With `hold` a change is waited for until it, or a cancellation.
final class FakeScreen: ScreenSettling, ScreenChangeWaiting, @unchecked Sendable {
    enum Wait: Equatable { case settle(Int), change(Int), still(Int, Int) }

    private let log = Locked<[Wait]>([])
    private let clock: Locked<Date>
    private let takesMs: Int
    private let settles: Bool
    private let change: ScreenChange
    private let hold: Latch?
    let waiting = Latch()

    init(clock: Locked<Date>, takesMs: Int = 100, settles: Bool = true, change: ScreenChange = .changedAndSettled, hold: Latch? = nil) {
        (self.clock, self.takesMs, self.settles, self.change, self.hold) = (clock, takesMs, settles, change, hold)
    }

    var waits: [Wait] { log.current }

    func waitForSettle(timeoutMs: Int) async -> Bool {
        log.withLock { $0.append(.settle(timeoutMs)) }
        clock.withLock { $0 = $0.addingTimeInterval(Double(takesMs) / 1_000) }
        return settles
    }

    func waitForStillness(ms: Int, timeoutMs: Int) async -> ScreenChange {
        log.withLock { $0.append(.still(ms, timeoutMs)) }
        clock.withLock { $0 = $0.addingTimeInterval(Double(ms) / 1_000) }
        return .changedAndSettled
    }

    func waitForChange(timeoutMs: Int) async -> ScreenChange {
        log.withLock { $0.append(.change(timeoutMs)) }
        waiting.signal()
        if let hold {
            await hold.wait()
            if Task.isCancelled { return .unavailable }
        }
        clock.withLock { $0 = $0.addingTimeInterval(Double(takesMs) / 1_000) }
        return change
    }
}

class FakeCapturer: ScreenCapturing, @unchecked Sendable {
    private let edges = Locked<[Int]>([])
    private let frame: CapturedFrame?
    private let error: Error

    /// Without a frame every capture throws `error`.
    init(frame: CapturedFrame? = nil, error: Error = FakeError(message: "no capture in tests")) {
        self.frame = frame
        self.error = error
    }

    var captures: Int { edges.current.count }
    /// The `maxLongEdge` of every capture, in order.
    var longEdges: [Int] { edges.current }

    func captureFrame(maxLongEdge: Int) async throws -> CapturedFrame {
        edges.withLock { $0.append(maxLongEdge) }
        guard let frame else { throw error }
        return frame
    }
}

// MARK: - Voice

final class FakeTranscriber: SpeechTranscribing, SpeechRestarting, @unchecked Sendable {
    enum Preparation {
        case immediate
        case held(Latch)
        case fails(Error)
    }

    private let preparation: Preparation
    private let text: String
    private let hold: Latch?
    private let script: (@Sendable ([Float]) async -> String)?
    private let failure: (any Error)?
    private let prepares = Locked(0)
    private let transcriptions = Locked(0)

    /// `holdTranscription`: every `transcribe` waits for it before answering. `script`: answers from the
    /// samples instead of `text` (continuous-listening tests). `failure`: every `transcribe` throws it.
    init(
        preparation: Preparation = .immediate, text: String = "scorri giù", holdTranscription: Latch? = nil,
        script: (@Sendable ([Float]) async -> String)? = nil, failure: (any Error)? = nil
    ) {
        self.preparation = preparation
        self.text = text
        self.hold = holdTranscription
        self.script = script
        self.failure = failure
    }

    var prepareCalls: Int { prepares.current }
    var transcribeCalls: Int { transcriptions.current }

    /// Thrown by every `transcribe` while it is there.
    let error = Locked<(any Error)?>(nil)
    /// Called at every `transcribe`, before it answers.
    let onTranscribe = Locked<(@Sendable () -> Void)?>(nil)
    private let restarted = Locked(0)
    /// `restart()` calls this, then waits for `restartHold`.
    let onRestart = Locked<(@Sendable () -> Void)?>(nil)
    let restartHold = Locked<Latch?>(nil)
    var restarts: Int { restarted.current }

    func restart() async throws {
        restarted.withLock { $0 += 1 }
        onRestart.current?()
        await restartHold.current?.wait()
    }

    func prepare() async throws {
        prepares.withLock { $0 += 1 }
        switch preparation {
        case .immediate: return
        case .held(let latch): await latch.wait()
        case .fails(let error): throw error
        }
    }

    func transcribe(samples: [Float]) async throws -> Transcript {
        transcriptions.withLock { $0 += 1 }
        onTranscribe.current?()
        if let failure = failure ?? error.current { throw failure }
        if let hold { await hold.wait() }
        if let script { return Transcript(text: await script(samples), language: nil, isFinal: true) }
        return Transcript(text: text, language: nil, isFinal: true)
    }
}

final class FakeSpeaker: SpeechSynthesizing, @unchecked Sendable {
    private let texts = Locked<[String]>([])
    private let stops = Locked(0)
    /// Called with each text as it is spoken (to order speech against other fakes' calls).
    let onSpeak = Locked<(@Sendable (String) -> Void)?>(nil)

    var spoken: [String] { texts.current }
    var stopCount: Int { stops.current }

    func speak(_ text: String) async {
        onSpeak.current?(text)
        texts.withLock { $0.append(text) }
    }

    func stop() {
        stops.withLock { $0 += 1 }
    }
}

final class FakeAudio: AudioCapturing, @unchecked Sendable {
    private struct State {
        var starts = 0
        var stops = 0
        var continuation: AsyncStream<[Float]>.Continuation?
    }

    private let state = Locked(State())

    var startCount: Int { state.current.starts }
    var stopCount: Int { state.current.stops }

    func start() throws -> AsyncStream<[Float]> {
        let (stream, continuation) = AsyncStream.makeStream(of: [Float].self, bufferingPolicy: .unbounded)
        state.withLock {
            $0.starts += 1
            $0.continuation = continuation
        }
        return stream
    }

    func push(_ samples: [Float]) {
        _ = state.withLock { $0.continuation?.yield(samples) }
    }

    func stop() {
        let continuation = state.withLock { state -> AsyncStream<[Float]>.Continuation? in
            state.stops += 1
            defer { state.continuation = nil }
            return state.continuation
        }
        continuation?.finish()
    }
}

final class FakeInput: InputMonitoring, @unchecked Sendable {
    private let continuation = Locked<AsyncStream<InputEvent>.Continuation?>(nil)
    private let stops = Locked(0)

    var stopCount: Int { stops.current }

    func start() throws -> AsyncStream<InputEvent> {
        let (stream, continuation) = AsyncStream.makeStream(of: InputEvent.self, bufferingPolicy: .unbounded)
        self.continuation.withLock { $0 = continuation }
        return stream
    }

    func send(_ event: InputEvent) {
        _ = continuation.withLock { $0?.yield(event) }
    }

    func stop() {
        stops.withLock { $0 += 1 }
        let continuation = self.continuation.withLock { value -> AsyncStream<InputEvent>.Continuation? in
            defer { value = nil }
            return value
        }
        continuation?.finish()
    }
}

final class FakeConfirmer: ConfirmationAsking, @unchecked Sendable {
    private let answer: Bool
    private let requests = Locked<[ConfirmationRequest]>([])
    /// Nobody answers: the panel closes by itself.
    let isAway = Locked(false)
    /// Signalled when `confirm` is entered.
    let entered = Latch()
    /// With `holdUntilReleased`, the panel stays up until this is signalled.
    let release: Latch?

    init(answer: Bool, holdUntilReleased: Bool = false) {
        self.answer = answer
        self.release = holdUntilReleased ? Latch() : nil
    }

    var asked: [ConfirmationRequest] { requests.current }

    func confirm(_ request: ConfirmationRequest) async -> ConfirmationReply {
        requests.withLock { $0.append(request) }
        entered.signal()
        if let release { await release.wait() }
        return isAway.current ? .unanswered : answer ? .approved : .denied
    }
}

// MARK: - Models and safety

enum Chunk {
    case text(String)
    case fail(Error)
    /// Recorded into the cost meter when the stream is created (before any line is consumed).
    case usage(Usage)
}

final class FakeExecutor: ActionLineStreaming, @unchecked Sendable {
    private let scripts: [[Chunk]]
    private let costMeter: CostMeter?
    private let received = Locked<[ExecutorTurn]>([])

    /// `scripts[i]` answers the i-th call; the last one repeats.
    init(_ scripts: [[Chunk]], costMeter: CostMeter? = nil) {
        self.scripts = scripts
        self.costMeter = costMeter
    }

    /// One answer: each string is one yielded element.
    convenience init(lines: [String]) {
        self.init([lines.map(Chunk.text)])
    }

    var turns: [ExecutorTurn] { received.current }
    var calls: Int { received.current.count }

    func lines(for turn: ExecutorTurn) -> AsyncThrowingStream<String, Error> {
        let index = received.withLock { list -> Int in
            list.append(turn)
            return list.count - 1
        }
        let script = scripts[min(index, scripts.count - 1)]
        let meter = costMeter
        return AsyncThrowingStream { continuation in
            for chunk in script {
                switch chunk {
                case .text(let text): continuation.yield(text)
                case .usage(let usage): meter?.record(usage)
                case .fail(let error):
                    continuation.finish(throwing: error)
                    return
                }
            }
            continuation.finish()
        }
    }
}

final class FakeScorer: RiskScoring, @unchecked Sendable {
    struct Call {
        let action: Action
        let target: UIElement?
        var context: GateContext? = nil
    }

    /// One answer of the decider.
    enum Answer: Sendable {
        case risk(Double)
        case fail
        /// Never answers (until cancelled, e.g. by the gate's timeout).
        case hang
    }

    private let answers: [Answer]
    private let calls = Locked<[Call]>([])

    init(risk: Double = 0.0) {
        self.answers = [.risk(risk)]
    }

    /// `answers[i]` for the i-th call; the last one repeats.
    init(answers: [Answer]) {
        self.answers = answers
    }

    var received: [Call] { calls.current }

    func risk(of action: Action, target: UIElement?, context: GateContext) async throws -> Double {
        let index = calls.withLock { list -> Int in
            list.append(Call(action: action, target: target, context: context))
            return list.count - 1
        }
        switch answers[min(index, answers.count - 1)] {
        case .risk(let risk):
            return risk
        case .fail:
            throw FakeError(message: "decider non raggiungibile")
        case .hang:
            await Latch().wait()
            throw CancellationError()
        }
    }
}

final class FakeJournal: ReasonedJournalWriting, @unchecked Sendable {
    private let list = Locked<[(record: TurnRecord, details: JournalDetails?)]>([])
    var records: [TurnRecord] { list.current.map(\.record) }
    /// `outcomeReasons` of each record; nil for a record appended without them.
    var reasons: [[String]?] { list.current.map { $0.details?.outcomeReasons } }
    /// Everything else Kit journals with each record; nil for a record appended without it.
    var details: [JournalDetails?] { list.current.map(\.details) }

    func append(_ record: TurnRecord) {
        list.withLock { $0.append((record, nil)) }
    }

    func append(_ record: TurnRecord, outcomeReasons: [String]) {
        list.withLock { $0.append((record, JournalDetails(outcomeReasons: outcomeReasons))) }
    }

    func append(_ record: TurnRecord, details: JournalDetails) {
        list.withLock { $0.append((record, details)) }
    }
}

final class FakeEscalation: SessionEscalationHandling, @unchecked Sendable {
    private let actions: [Action]
    private let requests = Locked<[EscalationRequest]>([])
    private let outcomes = Locked<[EscalationStep]>([])
    let canPlan = true

    init(performing actions: [Action]) {
        self.actions = actions
    }

    var received: [EscalationRequest] { requests.current }
    var results: [EscalationStep] { outcomes.current }

    func run(_ request: EscalationRequest, in context: EscalationContext) async {
        requests.withLock { $0.append(request) }
        for action in actions {
            let outcome = await context.perform(action, .nothing)
            outcomes.withLock { $0.append(outcome) }
        }
    }
}

/// A hook whose behaviour is the closure: keep `perform` for later, call it concurrently, …
final class ScriptedEscalation: SessionEscalationHandling, @unchecked Sendable {
    typealias Perform = @Sendable (Action) async -> EscalationStep
    private let body: @Sendable (@escaping Perform) async -> Void
    let canPlan = true

    init(_ body: @escaping @Sendable (@escaping Perform) async -> Void) {
        self.body = body
    }

    func run(_ request: EscalationRequest, in context: EscalationContext) async {
        await body { await context.perform($0, .nothing) }
    }
}

// MARK: - Secrets and HTTP

final class FakeSecrets: SecretStoring, SecretPresenceChecking, @unchecked Sendable {
    private let value: String?
    private let reads = Locked(0)

    init(value: String?) {
        self.value = value
    }

    var readCount: Int { reads.current }

    func contains(_ name: String) -> Bool {
        name == LiveComposition.apiKeyName && value != nil
    }

    func read(_ name: String) throws -> String? {
        reads.withLock { $0 += 1 }
        return name == LiveComposition.apiKeyName ? value : nil
    }

    func write(_ name: String, value: String) throws {}

    func delete(_ name: String) throws {}
}

/// Answers every request with one status and body, and remembers the requests.
final class FakeHTTP: HTTPStreaming, @unchecked Sendable {
    private let status: Int
    private let body: Data
    private let requests = Locked<[URLRequest]>([])

    init(status: Int, body: String) {
        self.status = status
        self.body = Data(body.utf8)
    }

    var sent: [URLRequest] { requests.current }

    func send(_ request: URLRequest) async throws -> (HTTPURLResponse, AsyncThrowingStream<Data, Error>) {
        requests.withLock { $0.append(request) }
        let response = HTTPURLResponse(
            url: request.url!, statusCode: status, httpVersion: "HTTP/2",
            headerFields: ["content-type": "application/json"]
        )!
        let body = self.body
        let stream = AsyncThrowingStream<Data, Error> { continuation in
            continuation.yield(body)
            continuation.finish()
        }
        return (response, stream)
    }
}
