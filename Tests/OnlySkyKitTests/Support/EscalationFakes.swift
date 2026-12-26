// Test doubles for the vision planner and background tasks. No test captures the screen, talks to the
// Anthropic API or launches a process: frames are fixed bytes, the planner is scripted (or the real one
// over a scripted SSE transport), and every launch goes to `TestLauncher`.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
@testable import OnlySkyKit

// MARK: - Screen

enum PlannerSample {
    /// 1280×800 frame of a 1280×800-point screen: image pixels are screen points.
    static let frame = CapturedFrame(
        jpeg: Data("frame".utf8), pixelWidth: 1280, pixelHeight: 800, pointsPerPixel: 1.0,
        takenAt: Date(timeIntervalSince1970: 0)
    )

    /// Few actionable elements, so an utterance outside the grammar routes to the planner.
    /// #1 Elimina (100,100 80×30), #2 Cerca (focused field), #3 a group, #4 Salva (200,200 80×30).
    static let elements = [
        element(1, "AXButton", "Elimina", x: 100, y: 100, width: 80, height: 30),
        element(2, "AXTextField", "Cerca", x: 300, y: 100, width: 200, height: 24, focused: true),
        element(3, "AXGroup", "Contenuto", x: 0, y: 0, width: 520, height: 320),
        element(4, "AXButton", "Salva", x: 200, y: 200, width: 80, height: 30),
    ]

    static func snapshot(
        app: String = Sample.appName, bundleID: String = Sample.bundleID, elements: [UIElement] = elements, takenAt: TimeInterval = 1_000
    ) -> UISnapshot {
        Sample.snapshot(app: app, bundleID: bundleID, elements: elements, takenAt: takenAt)
    }

    /// A point inside #1 Elimina, one inside #4 Salva, and one no element contains.
    static let onElimina = Action.clickPoint(x: 130, y: 115)
    static let onSalva = Action.clickPoint(x: 230, y: 215)
    static let nowhere = Action.clickPoint(x: 900, y: 600)

    /// The main display of every test: 1280×800 points at the global origin (never the real one).
    static let mainDisplay = CGRect(x: 0, y: 0, width: 1280, height: 800)
}

/// The session's escalation handler with the test display, or `displays`.
func testEscalation(
    _ planner: (any VisionPlanning)?, runner: any BackgroundTaskRunning,
    displays: @escaping @Sendable () -> DisplayLayout = { DisplayLayout([PlannerSample.mainDisplay]) }
) -> PlannerEscalation {
    PlannerEscalation(planner: planner, runner: runner, displays: displays)
}

// MARK: - Planner

/// A scripted planner that behaves like `ComputerUsePlanner` towards its host: it stops at the first
/// `.stopped`, at a failed capture or when cancelled (unless `honoursStops` is false, to prove that Kit
/// refuses further actions by itself).
final class FakePlanner: VisionPlanning, @unchecked Sendable {
    enum Step: Sendable {
        case capture
        case perform(Action)
        /// Actions of one response, as the real planner sends them: each with the one after it as `next`. An action that
        /// is not done ends the response.
        case batch([Action])
        /// `host.perform(_:next:)` with a `next` that never comes.
        case performPlanning(Action, next: Action)
        /// `host.perform(_:next:)` with this, whatever comes then.
        case performUpcoming(Action, UpcomingAction)
        /// `host.actionComing()`: a call is being written.
        case coming
        /// Spend recorded into `meter` (as the client would after a response).
        case spend(Usage)
        case call(@Sendable () async -> Void)
        /// `request_confirmation` with this summary; the answer is kept in `confirmations`.
        case confirm(String)
        /// `request_confirmation` with a summary and the control's point (`confirm(summary:target:)`, nil: none
        /// given); the answer is kept in `confirmations`.
        case confirmAt(String, CGPoint?)
        /// One model response streaming: `replyStarted`, then each piece as `replyDelta`.
        case reply([String])
        /// `host.mayRequest()` before a model request; a refusal ends the run (when stops are honoured).
        case request
        /// `host.pendingInstructions()` (as before every request but the first); the answers are kept in
        /// `instructionBatches`.
        case instructions
        /// `host.captureZoom(region:)`; what it gave is kept in `zooms` ("frame", "nil", "cancelled", "error").
        case zoom(CGRect)
        /// `host.captureDisplay(named:)`; what it gave is kept in `looks`, as for `.zoom`.
        case look(String)
        /// `host.readText()`; what it gave is kept in `texts`.
        case read
        /// Guide mode's `point_at`: `host.point(at:note:)`, counted in the report's `pointsShown`.
        case point(CGPoint, String)
        /// Guide mode's `wait_for_user`: `host.waitForUser()`, the answer kept in `waits`. `.stopped` ends the
        /// run like the real planner (when stops are honoured).
        case waitForUser
        /// `draw_on_screen`: `host.draw(_:)`, the answer kept in `drawn`.
        case draw(ScreenDrawingChange)
        /// `host.modelIsAway(_:)`: Claude cannot be reached, or answers again.
        case away(Bool)
        /// `host.tell(_:)` (`tell_user`).
        case tell(String)
        /// `set_alert`: `host.setAlert(_:)`, the answer kept in `alertAnswers`. As with the real planner, one that is set by the last step ends the
        /// run with its line.
        case setAlert(PlannerAlert)
        /// A `wait` as the real planner runs it (`OwnerWords`): raced against `host.waitForInstruction()`; when
        /// that wakes it, the words are taken (kept in `instructionBatches`) and, if there were any, the wait's
        /// task is cancelled. Its result is kept in `results`; a cut wait never ends the run.
        case racedWait(Int)
    }

    struct Run: Equatable {
        let goal: String
        let startEscalated: Bool
    }

    private let steps: [Step]
    /// What the runs after the first do; nil: the same.
    private let laterSteps: [Step]?
    private let outcome: PlannerOutcome
    private let meter: CostMeter?
    private let honoursStops: Bool
    private let runList = Locked<[Run]>([])
    private let resultList = Locked<[PlannerActionResult]>([])
    private let contextList = Locked<[String?]>([])
    private let doneList = Locked<[String?]>([])
    private let keptHost = Locked<(any PlannerHost)?>(nil)
    private let ending: PlannerEnding?
    private let finalText: String?
    private let confirmationList = Locked<[PlannerConfirmation]>([])
    private let observationList = Locked<[PlannerObservation?]>([])
    private let instructionList = Locked<[[String]]>([])
    private let zoomList = Locked<[String]>([])
    private let lookList = Locked<[String]>([])
    private let textList = Locked<[PlannerText?]>([])
    private let modeList = Locked<[PlannerMode]>([])
    private let toldList = Locked<[[String]]>([])
    private let waitList = Locked<[GuidanceWait]>([])
    private let pointCount = Locked(0)
    private let drawnList = Locked<[ScreenDrawingAnswer]>([])
    private let alertList = Locked<[PlannerAlertAnswer]>([])
    private let observationRejection: String?
    /// Signalled when a run returns.
    let ended = Latch()

    /// `ending`/`finalText`: what `runReport` reports. Without `ending` it is derived so that Kit handles the
    /// outcome as before endings existed: done → `.replied` (even without a summary: the real planner then
    /// says `.endedWithoutReply`, which tests pass explicitly), ask → `.askedUser`, stopped →
    /// `.hostStopped`, failed → `.failed`.
    init(
        _ steps: [Step] = [], later laterSteps: [Step]? = nil, outcome: PlannerOutcome = .done(summary: nil), meter: CostMeter? = nil, honoursStops: Bool = true,
        ending: PlannerEnding? = nil, finalText: String? = nil, observationRejection: String? = nil
    ) {
        self.steps = steps
        self.laterSteps = laterSteps
        self.outcome = outcome
        self.meter = meter
        self.honoursStops = honoursStops
        self.ending = ending
        self.finalText = finalText
        self.observationRejection = observationRejection
    }

    /// The `observation:` of every run, in order.
    var observations: [PlannerObservation?] { observationList.current }
    /// What every `.instructions` step received, in order.
    var instructionBatches: [[String]] { instructionList.current }
    /// What every `.zoom` step got, in order.
    var zooms: [String] { zoomList.current }
    /// What every `.look` step got, in order.
    var looks: [String] { lookList.current }
    /// What every `.read` step got, in order.
    var texts: [PlannerText?] { textList.current }
    /// The preferences given before every run and every request ahead, in order.
    var preferences: [[String]] { toldList.current }
    func told(_ preferences: [String]) -> any VisionPlanning {
        toldList.withLock { $0.append(preferences) }
        return self
    }
    /// The `mode:` of every run, in order.
    var modes: [PlannerMode] { modeList.current }
    /// What every `.waitForUser` step got, in order.
    var waits: [GuidanceWait] { waitList.current }
    /// What every `.draw` step got, in order.
    var drawn: [ScreenDrawingAnswer] { drawnList.current }
    /// What every `.setAlert` step got, in order.
    var alertAnswers: [PlannerAlertAnswer] { alertList.current }

    /// The answers to every `.confirm` step, in order.
    var confirmations: [PlannerConfirmation] { confirmationList.current }

    func runReport(
        goal: String, host: any PlannerHost, startEscalated: Bool, context: String?, alreadyDone: String?,
        observation: PlannerObservation?, mode: PlannerMode
    ) async -> PlannerReport {
        observationList.withLock { $0.append(observation) }
        doneList.withLock { $0.append(alreadyDone) }
        modeList.withLock { $0.append(mode) }
        let pointsBefore = pointCount.current
        let performedBefore = results.count(where: { if case .performed(.ok) = $0 { true } else { false } })
        let outcome = await run(goal: goal, host: host, startEscalated: startEscalated, context: context)
        let performed = results.count(where: { if case .performed(.ok) = $0 { true } else { false } }) - performedBefore
        let derived: PlannerEnding
        switch outcome {
        case .done: derived = .replied
        case .ask: derived = .askedUser
        case .stopped: derived = .hostStopped
        case .failed: derived = .failed
        }
        // A run cut short by the host or a cancellation reports that, whatever was scripted.
        let scripted = outcome == self.outcome ? (ending ?? derived) : derived
        return PlannerReport(
            outcome: outcome, ending: scripted, finalText: outcome == self.outcome ? finalText : nil,
            actionsPerformed: performed, observationRejection: observation == nil ? nil : observationRejection,
            pointsShown: pointCount.current - pointsBefore, mode: mode
        )
    }

    var runs: [Run] { runList.current }
    var results: [PlannerActionResult] { resultList.current }
    /// The `context:` of every run, in order (the session's note on its recent turns).
    var contexts: [String?] { contextList.current }
    /// The `alreadyDone:` of every run, in order.
    var alreadyDone: [String?] { doneList.current }
    var host: (any PlannerHost)? { keptHost.current }

    func run(goal: String, host: any PlannerHost, startEscalated: Bool, context: String?) async -> PlannerOutcome {
        runList.withLock { $0.append(Run(goal: goal, startEscalated: startEscalated)) }
        contextList.withLock { $0.append(context) }
        keptHost.withLock { $0 = host }
        defer { ended.signal() }
        var alertLine: String?
        for step in runs.count > 1 ? laterSteps ?? steps : steps {
            if honoursStops, Task.isCancelled { return .stopped("Annullato.") }
            alertLine = nil
            switch step {
            case .capture:
                do {
                    _ = try await host.captureFrame()
                } catch {
                    if honoursStops { return error is CancellationError ? .stopped("Annullato.") : .failed("Non riesco a catturare lo schermo.") }
                }
            case .perform(let action):
                let result = await host.perform(action)
                resultList.withLock { $0.append(result) }
                if honoursStops, case .stopped(let reason) = result { return .stopped(reason) }
            case .batch(let actions):
                for (index, action) in actions.enumerated() {
                    let result = await host.perform(action, next: index + 1 < actions.count ? .action(actions[index + 1]) : .nothing)
                    resultList.withLock { $0.append(result) }
                    if honoursStops, case .stopped(let reason) = result { return .stopped(reason) }
                    guard result == .performed(.ok) else { break }
                }
            case .performPlanning(let action, let next):
                let result = await host.perform(action, next: .action(next))
                resultList.withLock { $0.append(result) }
                if honoursStops, case .stopped(let reason) = result { return .stopped(reason) }
            case .performUpcoming(let action, let next):
                let result = await host.perform(action, next: next)
                resultList.withLock { $0.append(result) }
                if honoursStops, case .stopped(let reason) = result { return .stopped(reason) }
            case .coming:
                await host.actionComing()
            case .spend(let usage):
                meter?.record(usage)
            case .call(let body):
                await body()
            case .confirm(let summary):
                let answer = await host.confirm(summary: summary)
                confirmationList.withLock { $0.append(answer) }
                if honoursStops, answer == .stopped { return .stopped("Annullato.") }
            case .confirmAt(let summary, let target):
                let answer = await host.confirm(summary: summary, target: target)
                confirmationList.withLock { $0.append(answer) }
                if honoursStops, answer == .stopped { return .stopped("Annullato.") }
            case .reply(let pieces):
                await host.replyStarted()
                for piece in pieces { await host.replyDelta(piece) }
            case .request:
                if let refusal = await host.mayRequest(), honoursStops { return .stopped(refusal) }
            case .instructions:
                let words = await host.pendingInstructions()
                instructionList.withLock { $0.append(words) }
            case .zoom(let region):
                do {
                    let frame = try await host.captureZoom(region: region)
                    zoomList.withLock { $0.append(frame == nil ? "nil" : "frame") }
                } catch {
                    let cancelled = error is CancellationError
                    zoomList.withLock { $0.append(cancelled ? "cancelled" : "error") }
                    if honoursStops { return cancelled ? .stopped("Annullato.") : .failed("Non riesco a catturare lo schermo.") }
                }
            case .look(let name):
                do {
                    let frame = try await host.captureDisplay(named: name)
                    lookList.withLock { $0.append(frame == nil ? "nil" : "frame") }
                } catch {
                    let cancelled = error is CancellationError
                    lookList.withLock { $0.append(cancelled ? "cancelled" : "error") }
                    if honoursStops { return cancelled ? .stopped("Annullato.") : .failed("Non riesco a catturare lo schermo.") }
                }
            case .read:
                do {
                    let text = try await host.readText()
                    textList.withLock { $0.append(text) }
                } catch {
                    if honoursStops { return .stopped("Annullato.") }
                }
            case .point(let point, let note):
                await host.point(at: point, note: note)
                pointCount.withLock { $0 += 1 }
            case .waitForUser:
                let answer = await host.waitForUser()
                waitList.withLock { $0.append(answer) }
                if honoursStops, answer == .stopped { return .stopped("Guida interrotta mentre aspettavo il tuo passo.") }
            case .draw(let change):
                let answer = await host.draw(change)
                drawnList.withLock { $0.append(answer) }
            case .away(let isAway):
                await host.modelIsAway(isAway)
            case .tell(let text):
                await host.tell(text)
            case .setAlert(let alert):
                let answer = await host.setAlert(alert)
                alertList.withLock { $0.append(answer) }
                if case .set(let line, isAlreadySo: false) = answer { alertLine = line }
            case .racedWait(let milliseconds):
                let (result, cut) = await racedWait(milliseconds, host: host)
                resultList.withLock { $0.append(result) }
                if honoursStops, !cut, case .stopped(let reason) = result { return .stopped(reason) }
            }
        }
        return alertLine.map { .done(summary: $0) } ?? outcome
    }

    private func racedWait(_ milliseconds: Int, host: any PlannerHost) async -> (PlannerActionResult, cut: Bool) {
        await withTaskGroup(of: PlannerActionResult?.self) { group in
            group.addTask { await host.perform(.wait(ms: milliseconds)) }
            group.addTask {
                await host.waitForInstruction()
                return nil
            }
            var result: PlannerActionResult?
            var cut = false
            while let racer = await group.next() {
                if let racer {
                    result = racer
                    group.cancelAll()
                } else if result == nil, !Task.isCancelled {
                    let words = await host.pendingInstructions()
                    guard !words.isEmpty else { continue }
                    instructionList.withLock { $0.append(words) }
                    cut = true
                    group.cancelAll()
                }
            }
            return (result!, cut)
        }
    }
}

/// Sonnet input tokens worth `usd` dollars ($2 per million).
func sonnetSpend(usd: Double) -> Usage {
    Usage(model: "claude-sonnet-5-6", inputTokens: Int(usd * 500_000), cacheReadTokens: 0, cacheWriteTokens: 0, outputTokens: 0)
}

/// A decider that spends `usd` into `meter` on every call and answers `risk`.
final class MeteredScorer: RiskScoring, @unchecked Sendable {
    private let meter: CostMeter
    private let usd: Double
    private let risk: Double
    private let count = Locked(0)

    init(meter: CostMeter, usd: Double, risk: Double = 0.0) {
        self.meter = meter
        self.usd = usd
        self.risk = risk
    }

    var calls: Int { count.current }

    func risk(of action: Action, target: UIElement?, context: GateContext) async throws -> Double {
        count.withLock { $0 += 1 }
        meter.record(sonnetSpend(usd: usd))
        return risk
    }
}

// MARK: - Scripted SSE transport for the real planner

/// Hand-written Messages API streams in the documented shape; computer-use member calls carry
/// `"toolset_name":"computer"` as the API sends them.
enum PlannerSSE {
    struct Call {
        let id: String
        let name: String
        let input: String
        /// "computer" for computer-use members; nil for OnlySky's custom tools (`open_app`, `ask_user`).
        var toolset: String? = "computer"
    }

    static func openApp(_ id: String, _ name: String) -> Call {
        Call(id: id, name: "open_app", input: #"{"name":\#(jsonString(name))}"#, toolset: nil)
    }

    static func click(_ id: String, x: Int, y: Int) -> Call {
        Call(id: id, name: "left_click", input: #"{"coordinate":[\#(x),\#(y)]}"#)
    }

    static func wait(_ id: String, seconds: Int) -> Call {
        Call(id: id, name: "wait", input: #"{"duration":\#(seconds)}"#)
    }

    static func tell(_ id: String, _ text: String) -> Call {
        Call(id: id, name: "tell_user", input: #"{"text":\#(jsonString(text))}"#, toolset: nil)
    }

    private static func event(_ name: String, _ json: String) -> String {
        "event: \(name)\ndata: \(json)\n\n"
    }

    private static func jsonString(_ text: String) -> String {
        String(decoding: try! JSONEncoder().encode(text), as: UTF8.self)
    }

    private static func start(input: Int) -> String {
        event("message_start", #"{"type":"message_start","message":{"id":"msg_test","type":"message","role":"assistant","content":[],"model":"claude-sonnet-5-6","stop_reason":null,"stop_sequence":null,"usage":{"input_tokens":\#(input),"cache_creation_input_tokens":0,"cache_read_input_tokens":0,"output_tokens":1}}}"#)
    }

    private static func end(_ reason: String) -> String {
        event("message_delta", #"{"type":"message_delta","delta":{"stop_reason":"\#(reason)","stop_sequence":null},"usage":{"output_tokens":20}}"#)
            + event("message_stop", #"{"type":"message_stop"}"#)
    }

    /// A response whose only content is these member calls, in order.
    static func calls(_ calls: [Call], input: Int = 100) -> String {
        var body = start(input: input)
        for (index, call) in calls.enumerated() {
            let toolset = call.toolset.map { #","toolset_name":"\#($0)""# } ?? ""
            body += event("content_block_start", #"{"type":"content_block_start","index":\#(index),"content_block":{"type":"tool_use","id":"\#(call.id)","name":"\#(call.name)"\#(toolset),"input":{}}}"#)
            body += event("content_block_delta", #"{"type":"content_block_delta","index":\#(index),"delta":{"type":"input_json_delta","partial_json":\#(jsonString(call.input))}}"#)
            body += event("content_block_stop", #"{"type":"content_block_stop","index":\#(index)}"#)
        }
        return body + end("tool_use")
    }

    /// A closing text response (end_turn).
    static func done(_ text: String) -> String { done([text]) }

    /// The same in several text blocks: once the text of one shows, the ones before it are complete.
    static func done(_ blocks: [String]) -> String {
        var body = start(input: 100)
        for (index, text) in blocks.enumerated() {
            body += event("content_block_start", #"{"type":"content_block_start","index":\#(index),"content_block":{"type":"text","text":""}}"#)
            body += event("content_block_delta", #"{"type":"content_block_delta","index":\#(index),"delta":{"type":"text_delta","text":\#(jsonString(text))}}"#)
            body += event("content_block_stop", #"{"type":"content_block_stop","index":\#(index)}"#)
        }
        return body + end("end_turn")
    }
}

/// Replays one SSE body per request (the last one repeats) and records every request.
final class ScriptedHTTP: HTTPStreaming, @unchecked Sendable {
    private let bodies: [String]
    private let holds: [Int: Latch]
    private let requests = Locked<[URLRequest]>([])

    /// `holds`: the response to that request (by index) waits for the latch, or for its task's cancellation.
    init(_ bodies: [String], holds: [Int: Latch] = [:]) {
        self.bodies = bodies
        self.holds = holds
    }

    var sent: [URLRequest] { requests.current }

    /// The request bodies as text.
    var sentBodies: [String] { sent.map { String(data: $0.httpBody ?? Data(), encoding: .utf8) ?? "" } }

    func send(_ request: URLRequest) async throws -> (HTTPURLResponse, AsyncThrowingStream<Data, Error>) {
        let index = requests.withLock { list -> Int in
            list.append(request)
            return list.count - 1
        }
        if let hold = holds[index] {
            await hold.wait()
            try Task.checkCancellation()
        }
        let body = Data(bodies[min(index, bodies.count - 1)].utf8)
        let response = HTTPURLResponse(
            url: request.url!, statusCode: 200, httpVersion: "HTTP/2",
            headerFields: ["content-type": "text/event-stream"]
        )!
        let stream = AsyncThrowingStream<Data, Error> { continuation in
            continuation.yield(body)
            continuation.finish()
        }
        return (response, stream)
    }
}

/// The real planner on a scripted transport, with `meter` on its client (as the live composition does).
func scriptedPlanner(_ http: any HTTPStreaming, meter: CostMeter) -> ComputerUsePlanner {
    ComputerUsePlanner(client: ClaudeClient(keyProvider: { "test-key" }, http: http, usage: meter))
}

// MARK: - Background processes

/// A child process that never existed: stdout lines and the exit are driven by the test.
final class TestProcess: LaunchedProcess, @unchecked Sendable {
    let lines: AsyncStream<String>
    private let continuation: AsyncStream<String>.Continuation
    private let state = Locked((code: Int32?.none, waiters: [CheckedContinuation<Int32, Never>](), terminations: 0))

    init() {
        (lines, continuation) = AsyncStream.makeStream(of: String.self)
    }

    var terminateCount: Int { state.current.terminations }

    func emit(_ line: String) {
        continuation.yield(line)
    }

    /// Closes stdout and reports the exit status (once).
    func exit(_ status: Int32) {
        let waiters = state.withLock { state -> [CheckedContinuation<Int32, Never>] in
            guard state.code == nil else { return [] }
            state.code = status
            defer { state.waiters = [] }
            return state.waiters
        }
        continuation.finish()
        waiters.forEach { $0.resume(returning: status) }
    }

    func waitForExit() async -> Int32 {
        await withCheckedContinuation { waiter in
            let code = state.withLock { state -> Int32? in
                if let code = state.code { return code }
                state.waiters.append(waiter)
                return nil
            }
            if let code { waiter.resume(returning: code) }
        }
    }

    /// Like SIGTERM to the process group: exits with 143.
    func terminate() {
        state.withLock { $0.terminations += 1 }
        exit(143)
    }
}

/// Records every launch request and hands back a `TestProcess`. Launches nothing.
final class TestLauncher: ProcessLaunching, @unchecked Sendable {
    private let state = Locked((requests: [ProcessLaunchRequest](), processes: [TestProcess]()))

    var requests: [ProcessLaunchRequest] { state.current.requests }
    var processes: [TestProcess] { state.current.processes }

    func launch(_ request: ProcessLaunchRequest) throws -> any LaunchedProcess {
        let process = TestProcess()
        state.withLock {
            $0.requests.append(request)
            $0.processes.append(process)
        }
        return process
    }
}

/// A throwaway tasks folder under the temporary directory; remove it with `removeTasksRoot`.
func makeTasksRoot() -> URL {
    FileManager.default.temporaryDirectory
        .appendingPathComponent("OnlySkyKitTests-\(UUID().uuidString)", isDirectory: true)
        .appendingPathComponent("tasks", isDirectory: true)
}

func removeTasksRoot(_ root: URL) {
    try? FileManager.default.removeItem(at: root.deletingLastPathComponent())
}

/// The real runner over `launcher`, a fake `claude` path (or none) and a fixed safe environment.
func testRunner(_ launcher: TestLauncher, tasksRoot: URL, binary: URL? = URL(fileURLWithPath: "/Users/test/.local/bin/claude")) -> ClaudeCodeRunner {
    ClaudeCodeRunner(
        locator: { binary },
        tasksRoot: tasksRoot,
        launcher: launcher,
        environment: ["HOME": "/Users/test", "PATH": "/usr/bin:/bin", "USER": "test", "LANG": "it_IT.UTF-8"],
        sleep: { _ in try await Task.sleep(for: .seconds(3_600)) }
    )
}

/// Claude Code's final stream-json line for a successful task.
func claudeResultLine(_ result: String) -> String {
    let escaped = String(decoding: try! JSONEncoder().encode(result), as: UTF8.self)
    return #"{"type":"result","subtype":"success","is_error":false,"result":\#(escaped),"session_id":"s1"}"#
}

/// Claude Code's final stream-json line for a failed task.
func claudeErrorLine(_ message: String) -> String {
    let escaped = String(decoding: try! JSONEncoder().encode([message]), as: UTF8.self)
    return #"{"type":"result","subtype":"error_during_execution","is_error":true,"errors":\#(escaped),"session_id":"s1"}"#
}
