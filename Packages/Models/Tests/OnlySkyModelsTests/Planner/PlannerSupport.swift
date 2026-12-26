// Test doubles for the vision planner: a scripted host and hand-written SSE responses with computer-use
// member tool calls in the documented shape (tool_use blocks carrying "toolset_name": "computer").
import CoreGraphics
import Foundation
import ImageIO
import OnlySkyContract
import Testing
@testable import OnlySkyModels

/// One member call in a scripted response.
struct ScriptedCall {
    var id: String
    var name: String
    var input: String
    /// `nil` for a custom tool such as `ask_user`.
    var toolset: String?

    init(_ id: String, _ name: String, _ input: String = "{}", toolset: String? = "computer") {
        self.id = id
        self.name = name
        self.input = input
        self.toolset = toolset
    }
}

enum PlannerSSE {
    static func toolUse(_ call: ScriptedCall, index: Int) -> String {
        let toolsetField = call.toolset.map { #","toolset_name":"\#($0)""# } ?? ""
        return SSE.event("content_block_start", #"{"type":"content_block_start","index":\#(index),"content_block":{"type":"tool_use","id":"\#(call.id)","name":"\#(call.name)"\#(toolsetField),"input":{}}}"#)
            + SSE.inputJSONDelta(call.input, index: index)
            + SSE.blockStop(index: index)
    }

    /// A complete response: optional text block, then the calls (in order), then the stop.
    static func response(
        model: String = "claude-sonnet-5-6",
        text: String? = nil,
        calls: [ScriptedCall] = [],
        stop: String? = nil,
        input: Int = 100,
        cacheRead: Int = 0,
        cacheWrite: Int = 0,
        output: Int = 20,
        thinkingFirst: Bool = false
    ) -> String {
        var body = SSE.messageStart(model: model, input: input, cacheRead: cacheRead, cacheWrite: cacheWrite)
        var index = 0
        if thinkingFirst {
            body += SSE.thinkingBlockStart(index: index) + SSE.thinkingDelta(index: index) + SSE.blockStop(index: index)
            index += 1
        }
        if let text {
            body += SSE.textBlockStart(index: index) + SSE.textDelta(text, index: index) + SSE.blockStop(index: index)
            index += 1
        }
        for call in calls {
            body += toolUse(call, index: index)
            index += 1
        }
        let reason = stop ?? (calls.isEmpty ? "end_turn" : "tool_use")
        return body + SSE.messageDelta(stop: reason, output: output) + SSE.messageStop
    }

    static func calls(_ calls: ScriptedCall..., model: String = "claude-sonnet-5-6") -> FakeResponse {
        .sse(response(model: model, calls: calls))
    }

    static func calls(_ calls: [ScriptedCall]) -> FakeResponse { .sse(response(calls: calls)) }

    static func done(_ text: String = "Fatto.", model: String = "claude-sonnet-5-6") -> FakeResponse {
        .sse(response(model: model, text: text))
    }

    /// A turn that only asks for a screenshot (how every conversation starts: the first request has no image).
    static func look(_ id: String = "look", model: String = "claude-sonnet-5-6") -> FakeResponse {
        calls(ScriptedCall(id, "screenshot"), model: model)
    }

    /// A turn that shows the screen and performs nothing, and is a step for the escalation (one that only looks is not).
    static func lookAndMiss() -> FakeResponse {
        calls(ScriptedCall("look", "screenshot"), ScriptedCall("miss", "hold_key", #"{"text":"shift","duration":1}"#))
    }
}

/// Waits (up to 2 s) until `condition` holds.
func eventually(_ condition: () -> Bool) async -> Bool {
    // Long on purpose: a busy Mac with few processors can take seconds. It ends as soon as the condition holds.
    for _ in 0..<2000 {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return condition()
}

/// Scripted host: frames are numbered from 1 (`frame-1` is the first capture); `perform` answers
/// from a queue (`.performed(.ok)` once the queue is empty) and records every action it was given.
final class FakeHost: PlannerHost, @unchecked Sendable {
    private let lock = NSLock()
    private var queue: [PlannerActionResult]
    private var actions: [Action] = []
    private var captureCount = 0
    let pixelWidth: Int
    let pixelHeight: Int
    let pointsPerPixel: Double
    /// Where the captured display lies, and the displays there are.
    var origin = CGPoint.zero
    var displays = DisplayLayout()
    /// What `captureDisplay(named:)` gives for each name.
    var displayFrames: [String: CapturedFrame] = [:]
    private var displayLog: [String] = []
    var displaysLookedAt: [String] { lock.withLock { displayLog } }
    var failCaptureAt: Int?
    /// What the failing capture throws.
    var captureError: any Error = CaptureFailure()
    var onPerform: (@Sendable (Action) -> Void)?
    /// `mayRequest()` refuses the request with this number (1-based), with `refusal` as the reason.
    var refuseRequestAt: Int?
    var refusal = "Tetto di spesa per turno raggiunto."
    private var checks = 0
    /// `pendingInstructions()` answers from this queue, then with `endlessInstruction` (if set) forever, once the first
    /// request has gone out: before it only what was `say`d is there.
    var instructionQueue: [[String]] = []
    var endlessInstruction: String?
    private var pendingLog: [Int] = []
    /// What `captureFrame()` returns as JPEG data (`frame-N` text when nil).
    var frameJPEG: Data?
    /// What `captureZoom(region:)` returns (nil: the planner crops a regular frame).
    var zoomFrame: CapturedFrame?
    private var zoomLog: [CGRect] = []
    private var confirmQueue: [PlannerConfirmation]
    private var summaries: [String] = []
    private var targets: [CGPoint?] = []
    private var replyLog: [String] = []
    private var waitQueue: [GuidanceWait]
    private var pointLog: [ShownPoint] = []
    private var waitLog = 0
    private var eventLog: [String] = []

    init(
        results: [PlannerActionResult] = [],
        confirmations: [PlannerConfirmation] = [],
        waits: [GuidanceWait] = [],
        pixelWidth: Int = 1280,
        pixelHeight: Int = 800,
        pointsPerPixel: Double = 1.125
    ) {
        queue = results
        confirmQueue = confirmations
        waitQueue = waits
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.pointsPerPixel = pointsPerPixel
    }

    var performed: [Action] { lock.withLock { actions } }
    var captures: Int { lock.withLock { captureCount } }
    var requestChecks: Int { lock.withLock { checks } }
    /// Every summary `confirm(summary:)` received, in order.
    var confirmSummaries: [String] { lock.withLock { summaries } }
    /// The target of every `confirm(summary:target:)` call, in order (nil when none was given).
    var confirmTargets: [CGPoint?] { lock.withLock { targets } }
    /// `start` for each `replyStarted()`, `delta:<text>` for each `replyDelta(_:)`, in order.
    var replyEvents: [String] { lock.withLock { replyLog } }
    /// For each `pendingInstructions()` call, how many `mayRequest()` calls came before it.
    var pendingChecks: [Int] { lock.withLock { pendingLog } }
    /// Every region `captureZoom(region:)` received, in screen points.
    var zoomRegions: [CGRect] { lock.withLock { zoomLog } }
    /// Every mark `point(at:note:)` received, in order.
    var points: [ShownPoint] { lock.withLock { pointLog } }
    /// How many times `waitForUser()` was called.
    var waitsForUser: Int { lock.withLock { waitLog } }
    /// `point`, `wait` and `capture` in the order they happened.
    var events: [String] { lock.withLock { eventLog } }

    struct ShownPoint: Equatable {
        let point: CGPoint
        let note: String
    }

    func point(at point: CGPoint, note: String) async {
        lock.withLock {
            pointLog.append(ShownPoint(point: point, note: note))
            eventLog.append("point")
        }
    }

    /// Answers from the queue (`.acted` once it is empty).
    func waitForUser() async -> GuidanceWait {
        lock.withLock {
            waitLog += 1
            eventLog.append("wait")
            return waitQueue.isEmpty ? .acted : waitQueue.removeFirst()
        }
    }

    private var drawLog: [ScreenDrawingChange] = []
    private var drawing = ScreenDrawing()
    /// Every change `draw(_:)` received, in order.
    var drawn: [ScreenDrawingChange] { lock.withLock { drawLog } }
    /// This host shows no drawings.
    var refusesDrawings = false

    func draw(_ change: ScreenDrawingChange) async -> ScreenDrawingAnswer {
        lock.withLock {
            drawLog.append(change)
            eventLog.append("draw")
            if refusesDrawings { return .unavailable }
            guard let next = drawing.changed(by: change) else { return .tooMany(up: drawing.marks.count) }
            drawing = next
            return .shown(next)
        }
    }

    private var alertLog: [PlannerAlert] = []
    /// Every alert `setAlert(_:)` received, in order.
    var alerts: [PlannerAlert] { lock.withLock { alertLog } }
    var alertAnswer = PlannerAlertAnswer.set(line: "Ti avviso.", isAlreadySo: false)
    var duringAlert: (@Sendable () -> Void)?

    func setAlert(_ alert: PlannerAlert) async -> PlannerAlertAnswer {
        lock.withLock { alertLog.append(alert) }
        duringAlert?()
        return alertAnswer
    }

    /// `pendingInstructions()` cancels the run's task right after returning its words on this call (1-based).
    var cancelAtPending: Int?

    func pendingInstructions() async -> [String] {
        let inTheRun = lock.withLock { !replyLog.isEmpty }
        if inTheRun { await duringPending?() }
        let (words, number): ([String], Int) = lock.withLock {
            pendingLog.append(checks)
            let number = pendingLog.count - 1
            if refusesWords { return ([], number) }
            if !spoken.isEmpty {
                defer { spoken = [] }
                return (spoken, number)
            }
            guard inTheRun else { return ([], number) }
            if !instructionQueue.isEmpty { return (instructionQueue.removeFirst(), number) }
            return (endlessInstruction.map { [$0] } ?? [], number)
        }
        if number == cancelAtPending { withUnsafeCurrentTask { $0?.cancel() } }
        return words
    }

    // MARK: Words said at an exact moment

    /// Words said with `say(_:)` and not taken yet: `waitForInstruction()` returns while there are any.
    private var spoken: [String] = []
    /// The words are there but may not be taken now (an approval panel is up): `pendingInstructions()` gives none.
    var refusesWords = false
    /// Awaited at the start of every `pendingInstructions()`.
    var duringPending: (@Sendable () async -> Void)?
    /// Awaited inside `perform`, after the action is recorded and before it ends.
    var duringPerform: (@Sendable (Action) async -> Void)?
    /// Awaited inside `confirm`, while the panel is up.
    var duringConfirm: (@Sendable () async -> Void)?
    private var waiters: [Int: CheckedContinuation<Void, Never>] = [:]
    private var waitersStartedCount = 0
    private var waitersActiveCount = 0
    private var toldLog: [String] = []

    /// How many times `waitForInstruction()` was called, and how many of those calls have not returned.
    var waitersStarted: Int { lock.withLock { waitersStartedCount } }
    var waitersActive: Int { lock.withLock { waitersActiveCount } }
    /// Words said and not taken.
    var wordsLeft: [String] { lock.withLock { spoken } }
    /// Every text `tell(_:)` received, in order.
    var told: [String] { lock.withLock { toldLog } }

    /// The owner speaks now: the words wait for `pendingInstructions()` and whoever waits for them is woken.
    func say(_ words: String...) {
        let woken = lock.withLock {
            spoken += words
            defer { waiters = [:] }
            return Array(waiters.values)
        }
        for waiter in woken { waiter.resume() }
    }

    func waitForInstruction() async {
        let id: Int = lock.withLock {
            waitersStartedCount += 1
            waitersActiveCount += 1
            return waitersStartedCount
        }
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                let over = lock.withLock {
                    if !spoken.isEmpty || Task.isCancelled { return true }
                    waiters[id] = continuation
                    return false
                }
                if over { continuation.resume() }
            }
        } onCancel: {
            lock.withLock { waiters.removeValue(forKey: id) }?.resume()
        }
        lock.withLock { waitersActiveCount -= 1 }
    }

    /// For each `tell(_:)`, how many responses had started (`replyStarted()`).
    var toldAfter: [Int] { lock.withLock { toldAfterLog } }
    private var toldAfterLog: [Int] = []

    func tell(_ text: String) async {
        lock.withLock {
            toldLog.append(text)
            toldAfterLog.append(replyLog.count { $0 == "start" })
            eventLog.append("tell")
        }
    }

    func captureZoom(region: CGRect) async throws -> CapturedFrame? {
        lock.withLock {
            zoomLog.append(region)
            return zoomFrame
        }
    }

    func hasOtherDisplays() async -> Bool { displays.hasOthers }

    func captureDisplay(named name: String) async throws -> CapturedFrame? {
        lock.withLock {
            displayLog.append(name)
            return displayFrames[name]
        }
    }

    /// What `readText()` gives (nil: this window gives no text), or throws.
    var windowText: PlannerText?
    var readError: (any Error)?
    var textReads: Int { lock.withLock { textReadCount } }
    private var textReadCount = 0

    func readText() async throws -> PlannerText? {
        lock.withLock {
            textReadCount += 1
            eventLog.append("read")
        }
        if let readError { throw readError }
        return windowText
    }

    /// Answers from the queue (`.approved` once it is empty).
    func confirm(summary: String, target: CGPoint?) async -> PlannerConfirmation {
        await duringConfirm?()
        return lock.withLock {
            summaries.append(summary)
            targets.append(target)
            return confirmQueue.isEmpty ? .approved : confirmQueue.removeFirst()
        }
    }

    /// How many times `dropApproval()` was called, and how many requests had been asked for by then.
    var approvalDrops: [Int] { lock.withLock { dropLog } }
    private var dropLog: [Int] = []

    func dropApproval() async {
        lock.withLock { dropLog.append(checks) }
    }

    /// How many actions were done at each `actionComing()`.
    var announced: [Int] { lock.withLock { comingLog } }
    private var comingLog: [Int] = []

    func actionComing() async {
        lock.withLock { comingLog.append(actions.count) }
    }

    func replyStarted() async {
        lock.withLock { replyLog.append("start") }
    }

    func replyDelta(_ text: String) async {
        lock.withLock { replyLog.append("delta:" + text) }
    }

    /// What `modelIsAway(_:)` was told, in order.
    var away: [Bool] { lock.withLock { awayLog } }
    private var awayLog: [Bool] = []

    func modelIsAway(_ isAway: Bool) async {
        lock.withLock { awayLog.append(isAway) }
    }

    func mayRequest() async -> String? {
        let number: Int = lock.withLock {
            checks += 1
            return checks
        }
        return number == refuseRequestAt ? refusal : nil
    }

    static func jpeg(_ number: Int) -> Data { Data("frame-\(number)".utf8) }
    static func base64(_ number: Int) -> String { jpeg(number).base64EncodedString() }

    func captureFrame() async throws -> CapturedFrame {
        let number: Int = lock.withLock {
            captureCount += 1
            eventLog.append("capture")
            return captureCount
        }
        if number == failCaptureAt { throw captureError }
        return CapturedFrame(
            jpeg: frameJPEG ?? Self.jpeg(number),
            pixelWidth: pixelWidth,
            pixelHeight: pixelHeight,
            pointsPerPixel: pointsPerPixel,
            takenAt: Date(timeIntervalSince1970: 0),
            origin: origin,
            displays: displays
        )
    }

    /// The `next` of every action given to `perform(_:next:)`, in order.
    var nexts: [UpcomingAction] { lock.withLock { nextLog } }
    private var nextLog: [UpcomingAction] = []

    func perform(_ action: Action, next: UpcomingAction) async -> PlannerActionResult {
        lock.withLock { nextLog.append(next) }
        return await perform(action)
    }

    func perform(_ action: Action) async -> PlannerActionResult {
        let result: PlannerActionResult = lock.withLock {
            actions.append(action)
            return queue.isEmpty ? .performed(.ok) : queue.removeFirst()
        }
        onPerform?(action)
        await duringPerform?(action)
        return result
    }
}

struct CaptureFailure: Error {}

/// Runs `calls` as those of a response that is whole before the first of them starts (over HTTP they may start
/// earlier), on a screen the model has seen.
@discardableResult
func runWhole(_ calls: [ScriptedCall], _ host: FakeHost, seen: Bool = true) async -> PlannerBatch.Result {
    let feed = PlannerCallFeed()
    for call in calls {
        let input = try? JSONDecoder().decode(JSONValue.self, from: Data(call.input.utf8))
        feed.append(PlannerToolCall(id: call.id, name: call.name, toolset: call.toolset, input: input))
    }
    feed.finish(whole: true)
    var batch = PlannerBatch(words: OwnerWords(host: host))
    if seen {
        batch.observe(CapturedFrame(
            jpeg: Data("screen".utf8), pixelWidth: host.pixelWidth, pixelHeight: host.pixelHeight, pointsPerPixel: host.pointsPerPixel,
            takenAt: Date(timeIntervalSince1970: 0)
        ))
    }
    return await batch.run(feed)
}

// MARK: - Request inspection

struct SentRequest {
    let json: [String: Any]

    init(_ request: URLRequest) throws {
        json = try bodyJSON(request)
    }

    init(json: [String: Any]) {
        self.json = json
    }

    var model: String? { json["model"] as? String }
    var tools: [[String: Any]] { json["tools"] as? [[String: Any]] ?? [] }
    var system: [[String: Any]] { json["system"] as? [[String: Any]] ?? [] }
    var messages: [[String: Any]] { json["messages"] as? [[String: Any]] ?? [] }
    var effort: String? { (json["output_config"] as? [String: Any])?["effort"] as? String }
    var thinking: [String: Any]? { json["thinking"] as? [String: Any] }
    var maxTokens: Int? { json["max_tokens"] as? Int }

    /// The message's content blocks; empty when there is no such message.
    func content(_ messageIndex: Int) -> [[String: Any]] {
        let index = messageIndex < 0 ? messages.count + messageIndex : messageIndex
        guard messages.indices.contains(index) else { return [] }
        return messages[index]["content"] as? [[String: Any]] ?? []
    }

    /// The message's role; nil when there is no such message.
    func role(_ messageIndex: Int) -> String? {
        let index = messageIndex < 0 ? messages.count + messageIndex : messageIndex
        guard messages.indices.contains(index) else { return nil }
        return messages[index]["role"] as? String
    }

    /// Every image's base64 data, in request order, nested tool_result images included.
    var imageData: [String] {
        var found: [String] = []
        func visit(_ block: [String: Any]) {
            if block["type"] as? String == "image",
               let source = block["source"] as? [String: Any],
               let data = source["data"] as? String {
                found.append(data)
            }
            for nested in block["content"] as? [[String: Any]] ?? [] { visit(nested) }
        }
        for message in messages {
            for block in message["content"] as? [[String: Any]] ?? [] { visit(block) }
        }
        return found
    }

    /// Every text in the request (blocks and nested tool_result blocks).
    var texts: [String] {
        var found: [String] = []
        func visit(_ block: [String: Any]) {
            if let text = block["text"] as? String { found.append(text) }
            if let text = block["content"] as? String { found.append(text) }
            for nested in block["content"] as? [[String: Any]] ?? [] { visit(nested) }
        }
        for message in messages {
            for block in message["content"] as? [[String: Any]] ?? [] { visit(block) }
        }
        return found
    }
}

/// The request sent at `index` (0-based); a recorded failure, never an index crash, when fewer were sent.
func sentRequest(_ http: FakeHTTP, _ index: Int, sourceLocation: SourceLocation = #_sourceLocation) throws -> SentRequest {
    let requests = http.requests
    try #require(index < requests.count, "only \(requests.count) requests were sent", sourceLocation: sourceLocation)
    return try SentRequest(requests[index])
}

/// Texts of a tool_result block's content.
func resultTexts(_ block: [String: Any]) -> [String] {
    if let text = block["content"] as? String { return [text] }
    return (block["content"] as? [[String: Any]] ?? []).compactMap { $0["text"] as? String }
}

func resultImages(_ block: [String: Any]) -> [String] {
    (block["content"] as? [[String: Any]] ?? []).compactMap { nested in
        guard nested["type"] as? String == "image" else { return nil }
        return (nested["source"] as? [String: Any])?["data"] as? String
    }
}

func makePlanner(
    _ http: FakeHTTP,
    models: PlannerModels = .init(),
    usage: (any UsageReporting)? = nil,
    maxReplyLength: Int? = nil
) -> ComputerUsePlanner {
    // Usage has one source: the client's own meter (the planner has no usage parameter).
    let client = makeClient(http, usage: usage)
    guard let maxReplyLength else { return ComputerUsePlanner(client: client, models: models) }
    return ComputerUsePlanner(client: client, models: models, maxReplyLength: maxReplyLength)
}

extension PlannerReport {
    /// The report without its counts, for tests about the outcome, the ending and the text only.
    var essentials: PlannerReport { PlannerReport(outcome: outcome, ending: ending, finalText: finalText) }
}

// MARK: - Images

/// A JPEG of `width` × `height` whose left half is red and right half blue.
func twoColourJPEG(width: Int, height: Int) -> Data {
    let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    )!
    context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: width / 2, height: height))
    context.setFillColor(red: 0, green: 0, blue: 1, alpha: 1)
    context.fill(CGRect(x: width / 2, y: 0, width: width - width / 2, height: height))
    let data = NSMutableData()
    let destination = CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, context.makeImage()!, nil)
    CGImageDestinationFinalize(destination)
    return data as Data
}

/// The decoded image's size and the RGB of its centre pixel.
func decodedJPEG(_ data: Data) -> (width: Int, height: Int, centre: (r: Int, g: Int, b: Int))? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
    var pixel = [UInt8](repeating: 0, count: 4)
    let drawn: Bool = pixel.withUnsafeMutableBytes { buffer in
        guard let context = CGContext(
            data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return false }
        let x = -CGFloat(image.width / 2), y = -CGFloat(image.height / 2)
        context.draw(image, in: CGRect(x: x, y: y, width: CGFloat(image.width), height: CGFloat(image.height)))
        return true
    }
    guard drawn else { return nil }
    return (image.width, image.height, (Int(pixel[0]), Int(pixel[1]), Int(pixel[2])))
}
