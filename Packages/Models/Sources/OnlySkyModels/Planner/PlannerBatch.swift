// OnlySkyModels — runs one response's tool calls through the host, in order, pulling each from the feed the
// response's reader fills (`PlannerCallFeed`): the response may still be being written (computer-use docs,
// "batch actions"): stop at the first failure, answer every later call with the documented
// "Not executed" text, answer every call (a missing tool_result is an invalid request), and attach a
// fresh screenshot when the screen may have changed. A result with `is_error: true` is always text only (the API takes
// no image there), so an action that was tried and failed goes back as a plain result that says so, with the screenshot:
// as an error it would cost one more request only to look. Otherwise the screenshot goes on the last result that is not
// an error; when there is none (or the look at a failed action fails too) none is attached — the model's latest
// screenshot is then stale, and input waits for a new one. `open_app` (a custom tool) runs `.open(app:)` through the host like any
// action; it needs no screenshot, and once it succeeds another app is in front: a frame of it is attached like
// after any action, so the next request can act, while input later in the same batch, chosen before the model saw
// the app, is refused. `mouse_path` (a custom tool) is one action like a toolset member's (`PlannerPath.swift`). If that frame cannot be captured the run goes on: the model takes its own screenshot first.
// `request_confirmation` (a custom tool) asks the host; a denial halts the batch and counts toward the
// two-denial rule like a declined action. `zoom` is read-only: it needs a screenshot already seen (its
// region is in that screenshot's pixels), returns an image and changes neither the screen nor the geometry.
//
// Showing and teaching, in both modes: `point_at` needs a screenshot already seen and goes to
// `host.point(at:note:)`; `wait_for_user` asks `host.waitForUser()` and, when the owner has acted, returns
// a fresh screenshot in its own result (never an error result). Two timed-out waits in a row, with no action of the
// model's in between, end the run. An approval no action has used does not outlive a `wait_for_user`.
// `draw_on_screen` goes to `host.draw(_:)`: a picture, which performs nothing; its marks need a screenshot as `point_at` does,
// a card or a clear does not, and a refused one stops nothing. In act mode neither may follow an action of the same
// response: the screen it was placed on may be gone.
//
// Guide mode: only looking, pointing and drawing run. `wait` is timed here, then a screenshot is
// attached. Every other member, `open_app` and `request_confirmation` get an error result before any host
// call: `perform` and `confirm` are never called.
//
// `set_alert` (a custom tool, both modes) leaves an alert through `host.setAlert(_:)`: it needs no screenshot, a refused one stops
// nothing, and one that is set as the last call, with nothing gone wrong before it, ends the run (`PlannerAlert.swift`).
//
// `tell_user` (a custom tool, both modes) writes a sentence to the owner through `host.tell(_:)`: it performs
// nothing, needs no screenshot, is no progress for the idle limit, and an invalid one stops nothing.
//
// The owner's words (`OwnerWords`): asked for between two calls, once the next one is complete (and before the first
// when they spoke while it was being written), and between two actions of a `type` of several lines, which is what
// separate calls would have been. Once there are any, no later call of the batch runs, `ask_user` included, and
// each one's result says so; a `wait` is raced against them. The call being performed always finishes. A call the
// host held because they were speaking (`.ownerSpoke`) was not performed: it counts for nothing, and the batch
// ends there the same way; the next request takes their words. An approval no action has used yet is dropped with
// them: its result says it no longer holds, or, when the model already has that result, the held call's result or
// the block with the words does (`takeUnusedApproval`).
import Foundation
import OnlySkyContract

struct PlannerBatch {
    enum Result {
        /// tool_result blocks for every call, in order: send them and continue. `progressed`: an action
        /// was performed or a screenshot returned (false when every call ended in an error result).
        /// `interrupted`: the owner's words stopped it (in `OwnerWords`, or still with the host: they are sent after
        /// the results).
        case results([PlannerBlock], progressed: Bool, interrupted: Bool)
        /// The run ends here, and which way.
        case finished(PlannerOutcome, PlannerEnding)
        /// The response did not end as one whose calls may run, or the run was cancelled: no further call was started
        /// and there is nothing to send. Whoever read the response knows why.
        case unfinished
    }

    let host: any PlannerHost
    let mode: PlannerMode
    let words: OwnerWords
    /// The most characters of a `tell_user` text (a reply's own limit).
    let maxReplyLength: Int
    /// Geometry of the latest screenshot captured in this conversation; nil before the first.
    private(set) var geometry: ComputerUseMapping.Geometry?
    /// That screenshot, for the conversation of a model that takes over.
    private var latest: CapturedFrame?
    /// Whether the newest screenshot sent to the model shows the screen as it is now. False before the
    /// first one is returned, after escalation, and after a batch that changed the screen without
    /// returning a screenshot (its last results were errors).
    private(set) var screenSeen = false
    /// Declined actions with no performed action in between. Two end the run (escalation included).
    private(set) var consecutiveDenials = 0
    /// Actions refused because their target changed (`.staleTarget`), with none done in between.
    private var consecutiveStale = 0
    /// The newest performed actions with their outcome, oldest first (for the escalation progress note).
    private(set) var performedLog: [(Action, ActionOutcome)] = []
    /// Every action the host ran (`.performed`, whatever the outcome), escalation included.
    private(set) var performedCount = 0
    /// Marks shown with `point_at`, escalation included.
    private(set) var pointsShown = 0
    /// Sentences written to the owner with `tell_user`, escalation included.
    private(set) var toldCount = 0
    /// Everything done so far that the owner can see, escalation included: actions performed (a wait is none), marks,
    /// drawings, sentences.
    private(set) var deeds = 0
    /// The newest of those sentences, while nothing was performed or pointed at since and the owner said nothing more
    /// (`heardMore`): an empty ending then has nothing to add to it.
    private(set) var lastTold: String?
    /// `wait_for_user` calls that timed out with no `.acted`, and no action of the model's, in between.
    private(set) var consecutiveTimeouts = 0
    /// The last `request_confirmation` was approved and no action has run since.
    private var approvalUnused = false

    static let maxConsecutiveDenials = 2
    static let maxConsecutiveTimeouts = 2
    static let maxLoggedActions = 10
    static let maxAppNameLength = 80

    /// The summary of a `request_confirmation` call: format characters removed, control characters and
    /// line breaks turned into spaces, whitespace collapsed, 1–200 characters; nil otherwise.
    static func confirmationSummary(_ input: JSONValue?) -> String? {
        guard case .object(let fields) = input ?? .null, case .string(let raw) = fields["summary"] else { return nil }
        return cleanedModelText(raw, maxLength: PlannerPrompt.maxSummaryLength)
    }

    enum ConfirmationCoordinate: Equatable {
        /// No `coordinate`, or null.
        case none
        /// Present but not a pair of numbers.
        case invalid
        /// Screenshot pixels, not yet checked against the screenshot.
        case pixels(x: Double, y: Double)
    }

    /// The optional `coordinate` of a `request_confirmation` call.
    static func confirmationCoordinate(_ input: JSONValue?) -> ConfirmationCoordinate {
        guard case .object(let fields) = input ?? .null, let value = fields["coordinate"], value != .null else { return .none }
        guard let pair = ComputerUseMapping.pixels(value) else { return .invalid }
        return .pixels(x: pair.x, y: pair.y)
    }

    /// A `point_at` call's position (screenshot pixels, numbers) and note (cleaned as a summary, 1–80
    /// characters); nil when any is missing or invalid.
    static func pointInput(_ input: JSONValue?) -> (x: Double, y: Double, note: String)? {
        guard case .object(let fields) = input ?? .null,
              let x = fields["x"].flatMap(ComputerUseMapping.number), let y = fields["y"].flatMap(ComputerUseMapping.number),
              case .string(let raw) = fields["note"],
              let note = cleanedModelText(raw, maxLength: PlannerPrompt.maxPointNoteLength) else { return nil }
        return (x, y, note)
    }

    /// Model text shown to the user in a fixed place: format characters removed, control characters and
    /// line breaks turned into spaces, whitespace collapsed, 1–`maxLength` characters; nil otherwise.
    static func cleanedModelText(_ raw: String, maxLength: Int) -> String? {
        let visible = String(String.UnicodeScalarView(raw.unicodeScalars.filter { $0.properties.generalCategory != .format }))
        let text = ScreenText.flatten(visible).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard (1...maxLength).contains(text.count) else { return nil }
        return text
    }

    /// The app name of an `open_app` call: trimmed, 1–80 characters, no control characters, no path or
    /// URL (`/`, `\`, `://`, a leading `~` or `.`); nil otherwise.
    static func appName(_ input: JSONValue?) -> String? {
        guard case .object(let fields) = input ?? .null, case .string(let raw) = fields["name"] else { return nil }
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...maxAppNameLength).contains(name.count),
              !name.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) || CharacterSet.newlines.contains($0) }),
              !name.contains("/"), !name.contains("\\"), !name.contains("://"),
              !name.hasPrefix("~"), !name.hasPrefix(".") else { return nil }
        return name
    }

    init(words: OwnerWords, mode: PlannerMode = .act, maxReplyLength: Int = PlannerMessages.defaultMaxReplyLength) {
        host = words.host
        self.mode = mode
        self.words = words
        self.maxReplyLength = maxReplyLength
    }

    /// Whether the model holds an approval no action has used; it no longer counts from now on.
    mutating func takeUnusedApproval() -> Bool {
        defer { approvalUnused = false }
        return approvalUnused
    }

    /// The owner's new words are about to be sent, or a fresh conversation starts: what was told before is no reply.
    mutating func heardMore() {
        lastTold = nil
    }

    /// A fresh conversation has seen no screenshot: coordinates need a new one first.
    mutating func forgetScreen() {
        geometry = nil
        latest = nil
        screenSeen = false
    }

    /// The screen as it is now, when the newest screenshot shows it.
    var screenNow: CapturedFrame? { screenSeen && geometry != nil ? latest : nil }

    /// The host's initial observation goes back in the first request: the model sees that screen before
    /// it chooses any action, so its geometry maps the first coordinates.
    mutating func observe(_ frame: CapturedFrame) {
        geometry = ComputerUseMapping.Geometry(frame: frame)
        latest = frame
        screenSeen = true
    }

    /// Runs the calls of one response, each as soon as `feed` has it and the one before has ended. Returns when the
    /// response has ended too: the results, and the closing screenshot, are for all of it. `ownerSpoke`: words were
    /// waiting, or taken, before its first call was complete.
    mutating func run(_ feed: PlannerCallFeed, ownerSpoke: Bool = false) async -> Result {
        var calls: [PlannerToolCall] = []
        var results: [PlannerBlock] = []
        var halted = false
        var screenChanged = false
        var progressed = false
        // A screenshot was captured in this batch since the screen was last known to the model.
        var capturedHere = false
        // Where the result of the last successful open_app since the last capture of this batch is: another app
        // is in front.
        var switchedAt: Int?
        // The model has seen the screen only once a result holding a current screenshot went back in an
        // earlier request: one taken earlier in this same batch does not count, and an app switch makes
        // even that one stale.
        var seen = screenSeen
        // The owner's words were taken: nothing more of this batch runs.
        var interrupted = false
        // Where the result of an approval given in this batch is.
        var approvalAt: Int?
        // The action that was tried and failed (the last one of the batch to run): what its result says with a screenshot.
        var failedAt: (index: Int, shown: String)?
        // What the user was told of the alerts set, and where the last of them is: as the last call it ends the run.
        var alertLines: [String] = []
        var alertAt: Int?

        while let call = await feed.call(calls.count) {
            let index = calls.count
            calls.append(call)
            if halted {
                results.append(Self.result(call, PlannerMessages.notExecuted, isError: true))
                continue
            }
            if !interrupted, index > 0 || ownerSpoke {
                if words.hasUnsent { interrupted = true } else { interrupted = await words.take() }
            }
            if interrupted {
                results.append(Self.result(call, PlannerMessages.notExecutedUserSpoke, isError: true))
                continue
            }
            if call.isAskUser {
                // Model text spoken to the user: flattened and bounded.
                guard case .object(let fields) = call.input ?? .null, case .string(let text) = fields["question"],
                      case let question = PlannerMessages.spoken(text), !question.isEmpty else {
                    results.append(Self.result(call, PlannerMessages.missingQuestion, isError: true))
                    halted = true
                    continue
                }
                return .finished(.ask(question), .askedUser)
            }
            if Task.isCancelled { return .finished(.stopped(PlannerMessages.cancelled), .cancelled) }

            if call.isTellUser {
                guard case .object(let fields) = call.input ?? .null, case .string(let raw) = fields["text"],
                      case let text = PlannerMessages.spoken(raw, maxLength: maxReplyLength), !text.isEmpty else {
                    results.append(Self.result(call, PlannerMessages.missingTellText, isError: true))
                    continue // nothing depends on it: the calls after it run
                }
                await host.tell(text)
                toldCount += 1
                deeds += 1
                lastTold = text
                results.append(Self.result(call, PlannerMessages.told, isError: false))
                continue
            }

            if call.isSetAlert {
                do {
                    switch await host.setAlert(try PlannerPrompt.alert(call.input)) {
                    case .set(let line, let isAlreadySo):
                        deeds += 1
                        progressed = true
                        lastTold = line
                        alertLines.append(line)
                        alertAt = isAlreadySo ? nil : index
                        results.append(Self.result(call, PlannerMessages.alertSet(line, isAlreadySo: isAlreadySo), isError: false))
                    case .refused(let refusal):
                        results.append(Self.result(call, PlannerMessages.alertRefused(refusal), isError: true))
                    }
                } catch {
                    results.append(Self.result(call, PlannerMessages.invalidAlert((error as? PlannerAlertError)?.reason ?? ""), isError: true))
                }
                continue
            }

            if call.isReadText {
                // Needs no screenshot, and gives none: the coordinates stay those of the last one seen.
                let text: PlannerText?
                do {
                    text = try await host.readText()
                } catch {
                    if error is CancellationError || Task.isCancelled { return .finished(.stopped(PlannerMessages.cancelled), .cancelled) }
                    text = nil
                }
                let answer = text.flatMap { PlannerPrompt.readTextResult($0, part: PlannerPrompt.readTextPart(call.input)) }
                progressed = progressed || answer != nil
                results.append(Self.result(call, answer ?? PlannerMessages.noWindowText, isError: false))
                continue
            }

            if call.isLookAtDisplay {
                // As a screenshot: it shows the screen and changes nothing.
                let frame: CapturedFrame?
                do {
                    frame = try await host.captureDisplay(named: PlannerPrompt.displayName(call.input))
                } catch {
                    let (outcome, ending) = Self.ended(by: error)
                    return .finished(outcome, ending)
                }
                guard let frame else {
                    results.append(Self.result(call, PlannerMessages.noSuchDisplay, isError: true))
                    halted = true
                    continue
                }
                seen = seen && geometry == ComputerUseMapping.Geometry(frame: frame)
                results.append(.toolResult(toolUseID: call.id, toolset: call.toolset, content: show(frame), isError: false))
                screenChanged = false
                capturedHere = true
                switchedAt = nil
                progressed = true
                continue
            }

            if call.isPointAt || (call.isDraw && PlannerPrompt.drawingHasMarks(call.input)) {
                // A mark goes where the model has seen something, on the screen as it still is. (Guida acts on nothing: only time passes there.)
                var refusal: String?
                if !seen || geometry == nil {
                    refusal = switchedAt != nil ? PlannerMessages.appNotSeenYet
                        : capturedHere ? PlannerMessages.screenshotNotSeenYet : PlannerMessages.noScreenshotYet
                } else if screenChanged, mode == .act {
                    refusal = PlannerMessages.markAfterAction
                }
                if let refusal {
                    results.append(Self.result(call, refusal, isError: true))
                    halted = call.isPointAt // nothing depends on a drawing: the calls after it run
                    continue
                }
            }
            if call.isDraw {
                do {
                    switch await host.draw(try PlannerPrompt.drawingChange(call.input, geometry: geometry)) {
                    case .shown(let drawing):
                        deeds += 1
                        progressed = true
                        results.append(Self.result(call, PlannerMessages.drawn(drawing), isError: false))
                    case .tooMany(let up):
                        results.append(Self.result(call, PlannerMessages.tooManyMarks(up: up), isError: true))
                    case .unavailable:
                        results.append(Self.result(call, PlannerMessages.drawingUnavailable, isError: true))
                    }
                } catch {
                    let reason = (error as? PlannerDrawingError)?.reason ?? ""
                    results.append(Self.result(call, PlannerMessages.invalidDrawing(reason), isError: true))
                }
                continue
            }
            if call.isPointAt, let geometry {
                guard let input = Self.pointInput(call.input) else {
                    results.append(Self.result(call, PlannerMessages.invalidPoint, isError: true))
                    halted = true
                    continue
                }
                guard let point = try? ComputerUseMapping.screenPoint(x: input.x, y: input.y, in: geometry) else {
                    results.append(Self.result(call, PlannerMessages.pointOutOfBounds, isError: true))
                    halted = true
                    continue
                }
                await host.point(at: CGPoint(x: point.x, y: point.y), note: input.note)
                pointsShown += 1
                deeds += 1
                lastTold = nil
                progressed = true
                results.append(Self.result(call, PlannerMessages.pointShown, isError: false))
                continue
            }
            if call.isWaitForUser {
                // What the owner does now was not what they approved: an approval no action has used ends here.
                var gone = ""
                if takeUnusedApproval() {
                    await host.dropApproval()
                    gone = PlannerMessages.approvalGone
                }
                switch await host.waitForUser() {
                case .acted:
                    consecutiveTimeouts = 0
                    switch await capture() {
                    case .ended(let outcome, let ending):
                        return .finished(outcome, ending)
                    case .image(let image):
                        results.append(.toolResult(
                            toolUseID: call.id, toolset: call.toolset, content: [.text(PlannerMessages.userActed + gone)] + image, isError: false
                        ))
                    }
                    // The model sees this screen only in the next request.
                    seen = false
                    capturedHere = true
                    switchedAt = nil
                    screenChanged = false
                    progressed = true
                case .timedOut:
                    consecutiveTimeouts += 1
                    if consecutiveTimeouts >= Self.maxConsecutiveTimeouts {
                        return .finished(.stopped(PlannerMessages.guidanceNoResponse), .hostStopped)
                    }
                    results.append(Self.result(call, PlannerMessages.userDidNotAct + gone, isError: true))
                    halted = true
                case .stopped:
                    return .finished(.stopped(PlannerMessages.guidanceStopped), .hostStopped)
                }
                continue
            }
            if mode == .guide {
                // Defence in depth (the toolset already withholds them): nothing that would act reaches the host.
                if call.isConfirmation || call.isOpenApp || call.isPath || (call.isComputerAction && !ComputerUseMapping.guideMembers.contains(call.name)) {
                    results.append(Self.result(call, PlannerMessages.notInGuideMode, isError: true))
                    halted = true
                    continue
                }
            }

            if call.isConfirmation {
                // Needs no screenshot. The host shows the summary and waits for the user's answer.
                guard let summary = Self.confirmationSummary(call.input) else {
                    results.append(Self.result(call, PlannerMessages.invalidConfirmation, isError: true))
                    halted = true
                    continue
                }
                // The control the next action will use, when the model names it: so the host can show the
                // real control and bind the approval to it. It must be on a screen the model has seen.
                var target: CGPoint?
                switch Self.confirmationCoordinate(call.input) {
                case .none:
                    break
                case .invalid:
                    results.append(Self.result(call, PlannerMessages.invalidConfirmationTarget, isError: true))
                    halted = true
                    continue
                case .pixels(let x, let y):
                    guard seen, let geometry else {
                        results.append(Self.result(call, PlannerMessages.confirmationTargetNeedsScreenshot, isError: true))
                        halted = true
                        continue
                    }
                    guard let point = try? ComputerUseMapping.screenPoint(x: x, y: y, in: geometry) else {
                        results.append(Self.result(call, PlannerMessages.confirmationTargetOutOfBounds, isError: true))
                        halted = true
                        continue
                    }
                    target = CGPoint(x: point.x, y: point.y)
                }
                approvalUnused = false // a new request replaces an approval no action used
                switch await host.confirm(summary: summary, target: target) {
                case .approved:
                    approvalUnused = true
                    approvalAt = index
                    results.append(Self.result(call, PlannerMessages.confirmationApproved, isError: false))
                case .denied:
                    consecutiveDenials += 1
                    if consecutiveDenials >= Self.maxConsecutiveDenials {
                        return .finished(.stopped(PlannerMessages.twoDenials), .twoDenials)
                    }
                    results.append(Self.result(call, PlannerMessages.confirmationDenied, isError: true))
                    halted = true
                case .timedOut:
                    results.append(Self.result(call, PlannerMessages.confirmationTimedOut, isError: true))
                    halted = true
                case .stopped:
                    return .finished(.stopped(PlannerMessages.confirmationStopped), .hostStopped)
                }
                continue
            }

            if call.isOpenApp {
                // Needs no screenshot. The host applies the gate, exclusions and limits as for «apri …».
                guard let app = Self.appName(call.input) else {
                    results.append(Self.result(call, PlannerMessages.invalidAppName, isError: true))
                    halted = true
                    continue
                }
                switch await perform([.open(app: app)], then: { [geometry] in Self.following(index, in: feed, seen: false, geometry: geometry) }) {
                case .finished(let outcome, let ending):
                    return .finished(outcome, ending)
                case .performed(let failure, let changed, _):
                    screenChanged = screenChanged || changed
                    progressed = progressed || changed
                    if let failure {
                        results.append(Self.result(call, failure.text, isError: true))
                        failedAt = failure.shown.map { (index, $0) }
                        halted = true
                    } else {
                        results.append(Self.result(call, PlannerMessages.appOpened, isError: false))
                        seen = false
                        capturedHere = false
                        switchedAt = index
                    }
                case .held:
                    interrupted = true
                    results.append(heldResult(call, written: nil, approvedHere: approvalAt != nil))
                }
                continue
            }

            let mapped: ComputerUseMapping.Call
            do {
                // Only a block that names the computer toolset is a computer action (never decided by name); a path is a tool of ours.
                guard call.isComputerAction || call.isPath else { throw ComputerUseMappingError.unsupported(call.name) }
                guard let input = call.input else { throw ComputerUseMappingError.invalidInput(call.name) }
                // No blind input: until the model has seen a screenshot of this conversation only
                // `screenshot` and `wait` run. Unsupported members fall through to their own error below.
                if !seen, call.isPath || (ComputerUseMapping.enabledMembers.contains(call.name)
                    && !ComputerUseMapping.membersWithoutScreenshot.contains(call.name)) {
                    let message = switchedAt != nil ? PlannerMessages.appNotSeenYet
                        : capturedHere ? PlannerMessages.screenshotNotSeenYet : PlannerMessages.noScreenshotYet
                    results.append(Self.result(call, message, isError: true))
                    halted = true
                    continue
                }
                // Only `screenshot` and `wait` (and unsupported members) get here without a screenshot; none
                // of them reads the geometry.
                mapped = try ComputerUseMapping.call(call, input: input, geometry: geometry ?? Self.noScreen)
            } catch {
                let message = (error as? ComputerUseMappingError)?.message ?? PlannerMessages.unexpected
                results.append(Self.result(call, message, isError: true))
                halted = true
                continue
            }

            switch mapped {
            case .screenshot:
                let before = geometry
                switch await capture() {
                case .ended(let outcome, let ending):
                    return .finished(outcome, ending)
                case .image(let image):
                    results.append(.toolResult(toolUseID: call.id, toolset: call.toolset, content: image, isError: false))
                }
                // Another display: the coordinates written beside this call are of the picture before it.
                if geometry != before { seen = false }
                screenChanged = false
                capturedHere = true
                switchedAt = nil
                progressed = true
            case .zoom(let region):
                switch await zoom(region) {
                case .ended(let outcome, let ending):
                    return .finished(outcome, ending)
                case .image(let image):
                    results.append(.toolResult(toolUseID: call.id, toolset: call.toolset, content: [image], isError: false))
                    progressed = true
                case .failed:
                    results.append(Self.result(call, PlannerMessages.zoomFailed, isError: true))
                    halted = true
                }
            case .actions(let actions, let note) where mode == .guide:
                // Only `wait` gets here in guide mode: timed here, never through `host.perform`.
                let waits = actions.compactMap { action -> Int? in
                    if case .wait(let ms) = action { return ms }
                    return nil
                }
                guard waits.count == actions.count else {
                    results.append(Self.result(call, PlannerMessages.notInGuideMode, isError: true))
                    halted = true
                    continue
                }
                let wait = waits.reduce(0, +)
                let cut = await words.race { try? await Task.sleep(for: .milliseconds(wait)) }.cut
                if Task.isCancelled { return .finished(.stopped(PlannerMessages.cancelled), .cancelled) }
                screenChanged = true
                progressed = true
                results.append(Self.result(call, Self.doneText(note: note, waitCut: cut), isError: false))
            case .actions(let actions, let note):
                let typesLines = call.name == "type" && actions.count > 1
                switch await perform(actions, then: { [geometry, seen] in Self.following(index, in: feed, seen: seen, geometry: geometry) }, typesLines: typesLines) {
                case .finished(let outcome, let ending):
                    return .finished(outcome, ending)
                case .performed(let failure, let changed, let waitCut):
                    screenChanged = screenChanged || changed
                    progressed = progressed || changed
                    if let failure {
                        results.append(Self.result(call, failure.text, isError: true))
                        failedAt = failure.shown.map { (index, $0) }
                        halted = true
                    } else {
                        results.append(Self.result(call, Self.doneText(note: note, waitCut: waitCut), isError: false))
                    }
                case .held(let changed, let written):
                    screenChanged = screenChanged || changed
                    progressed = progressed || changed
                    interrupted = true
                    results.append(heldResult(call, written: written, approvedHere: approvalAt != nil))
                }
            }
        }

        // Cancelled while waiting for the next call, or during the last one: whatever the feed says now, nothing is sent.
        guard feed.endedWhole, !Task.isCancelled else { return .unfinished }
        if words.hasUnsent { interrupted = true } // taken during the last call (a wait they ended)
        if let alertAt, alertAt == calls.count - 1, !interrupted, results.allSatisfy({ !$0.isErrorResult }) {
            // What they said while it was being set is for this run.
            if await words.take() { interrupted = true } else { return .finished(.done(summary: alertLines.joined(separator: " ")), .replied) }
        }
        if interrupted, approvalUnused, let approvalAt {
            // The model learns of the approval and of its end in the same place.
            approvalUnused = false
            results[approvalAt] = Self.result(calls[approvalAt], PlannerMessages.confirmationDropped, isError: true)
        }
        if screenChanged {
            if let target = failedAt?.index ?? results.lastIndex(where: { !$0.isErrorResult }) {
                switch await capture() {
                case .ended(_, .failed) where failedAt != nil && switchedAt == nil:
                    screenSeen = false // the error alone, as it is: the model looks first
                case .ended(_, .failed) where switchedAt != nil:
                    // The app is open all the same: the model takes its own screenshot first.
                    if let switchedAt { results[switchedAt] = Self.result(calls[switchedAt], PlannerMessages.appOpenedNotSeen, isError: false) }
                    geometry = nil
                    screenSeen = false
                case .ended(let outcome, let ending):
                    return .finished(outcome, ending)
                case .image(let image):
                    if let switchedAt { results[switchedAt] = Self.result(calls[switchedAt], PlannerMessages.appOpenedWithScreenshot, isError: false) }
                    if let failedAt { results[target] = Self.result(calls[target], failedAt.shown, isError: false) }
                    results[target] = Self.appending(image, to: results[target])
                    screenSeen = true
                }
            } else {
                screenSeen = false // nothing to attach it to: the model asks for a screenshot
            }
        } else if capturedHere {
            screenSeen = true
        }
        return .results(results, progressed: progressed, interrupted: interrupted)
    }

    /// Placeholder for members that do not use coordinates, before any screenshot.
    private static let noScreen = ComputerUseMapping.Geometry(pixelWidth: 1, pixelHeight: 1, pointsPerPixel: 1)

    /// A call that was not done, or not whole.
    private struct Failure {
        /// The error, for a result with no screenshot.
        let text: String
        /// What a result with the screenshot says; nil when none is due (declined: the screen is as it was).
        var shown: String?
    }

    private enum Performed {
        case finished(PlannerOutcome, PlannerEnding)
        /// `failure`: why the call was not done, if it was not; `changed` whether anything ran; `waitCut`: the
        /// owner's words ended a wait (they are taken).
        case performed(failure: Failure?, changed: Bool, waitCut: Bool)
        /// The host did not perform it: the owner spoke first. `changed`: an earlier action of the call ran.
        /// `written`: how far a text of several lines got, when some of it was written.
        case held(changed: Bool, written: String?)
    }

    /// The action that comes right after call `index` when that one succeeds, as far as the response is written:
    /// `.nothing` when it ends there, or goes on with something that shows the screen, asks the owner, or will be
    /// refused. A sentence to the owner in between changes nothing. `seen`: as in `run`, once that call has run.
    private static func following(
        _ index: Int, in feed: PlannerCallFeed, seen: Bool, geometry: ComputerUseMapping.Geometry?
    ) -> UpcomingAction {
        let known = feed.known(after: index)
        guard let call = known.calls.first(where: { !$0.isTellUser }) else { return known.more ? .unknown : .nothing }
        if call.isOpenApp { return appName(call.input).map { .action(.open(app: $0)) } ?? .nothing }
        guard call.isComputerAction || call.isPath, seen || ComputerUseMapping.membersWithoutScreenshot.contains(call.name), let input = call.input,
              case .actions(let actions, _)? = try? ComputerUseMapping.call(call, input: input, geometry: geometry ?? noScreen),
              let first = actions.first
        else { return .nothing }
        return .action(first)
    }

    /// How far a `type` of several lines got when only the first `done` of its actions ran.
    private static func linesWritten(_ actions: [Action], done: Int) -> String {
        func lines(_ actions: ArraySlice<Action>) -> (count: Int, returned: Bool) {
            let returns = actions.count { if case .key = $0 { true } else { false } }
            guard case .type? = actions.last else { return (returns, true) }
            return (returns + 1, false)
        }
        let written = lines(actions.prefix(done))
        return PlannerMessages.linesWritten(written.count, of: lines(actions[...]).count, returned: written.returned)
    }

    /// `following`: what comes after the last of these, asked when that one starts (more of the response may be written by
    /// then). `typesLines`: they are the lines and Returns of one `type`.
    private mutating func perform(_ actions: [Action], then following: () -> UpcomingAction, typesLines: Bool = false) async -> Performed {
        var changed = false
        var waitCut = false
        for (index, action) in actions.enumerated() {
            if typesLines, index > 0, await words.take() {
                return .held(changed: changed, written: Self.linesWritten(actions, done: index))
            }
            let written = typesLines ? " " + Self.linesWritten(actions, done: index) : ""
            let next: UpcomingAction = index + 1 == actions.count ? following()
                : typesLines ? .sameText(actions[index + 1]) : .action(actions[index + 1])
            if Task.isCancelled { return .finished(.stopped(PlannerMessages.cancelled), .cancelled) }
            var answer: PlannerActionResult
            if case .wait = action {
                let host = host
                let wait = await words.race { await host.perform(action, next: next) }
                answer = wait.value
                if wait.cut {
                    waitCut = true
                    changed = true // the screen had time to change: the words go with a fresh frame
                    // Its task was cancelled to end the wait: what a host makes of that is neither a failure nor
                    // a stop of the run.
                    switch answer {
                    case .stopped where !Task.isCancelled: continue
                    case .performed(.failed): answer = .performed(.ok)
                    default: break
                    }
                }
            } else {
                answer = await host.perform(action, next: next)
                if answer != .ownerSpoke { approvalUnused = false } // whatever happened to it, it used the approval up
            }
            switch answer {
            case .performed(let outcome):
                consecutiveDenials = 0
                changed = true
                performedCount += 1
                if case .wait = action {} else {
                    deeds += 1
                    consecutiveTimeouts = 0 // it goes on by itself: a later wait is another step
                }
                lastTold = nil
                performedLog.append((action, outcome))
                if performedLog.count > Self.maxLoggedActions { performedLog.removeFirst() }
                switch outcome {
                case .ok:
                    consecutiveStale = 0
                    continue
                case .staleTarget:
                    consecutiveStale += 1
                    let again = consecutiveStale > 1
                    func told(_ shown: Bool) -> String { PlannerMessages.staleTarget(again: again, written: written, shown: shown) }
                    return .performed(failure: Failure(text: told(false), shown: told(true)), changed: true, waitCut: waitCut)
                case .failed(let message):
                    func told(_ shown: Bool) -> String { PlannerMessages.actionFailed(message, written: written, shown: shown) }
                    return .performed(failure: Failure(text: told(false), shown: told(true)), changed: true, waitCut: waitCut)
                }
            case .denied(let reason):
                consecutiveDenials += 1
                if consecutiveDenials >= Self.maxConsecutiveDenials {
                    return .finished(.stopped(PlannerMessages.twoDenials), .twoDenials)
                }
                return .performed(failure: Failure(text: PlannerMessages.declined(reason) + written), changed: changed, waitCut: waitCut)
            case .stopped(let reason):
                return .finished(.stopped(reason), .hostStopped)
            case .ownerSpoke:
                return .held(changed: changed, written: typesLines && index > 0 ? Self.linesWritten(actions, done: index) : nil)
            }
        }
        return .performed(failure: nil, changed: changed, waitCut: waitCut)
    }

    /// The result of a call the host held because the owner spoke. An approval the model already has the result of
    /// (`approvedHere`: not one of this batch, whose result is rewritten) is declared void here. `written`: the part of
    /// its text that was written before; the first line used up any approval.
    private mutating func heldResult(_ call: PlannerToolCall, written: String?, approvedHere: Bool) -> PlannerBlock {
        if let written { return Self.result(call, PlannerMessages.typingInterrupted(written), isError: true) }
        let void = !approvedHere && takeUnusedApproval()
        return Self.result(call, void ? PlannerMessages.notExecutedApprovalVoid : PlannerMessages.notExecutedUserSpoke, isError: true)
    }

    /// The result text of a call that ran.
    private static func doneText(note: String?, waitCut: Bool) -> String {
        if waitCut { return PlannerMessages.waitCut }
        return note.map { "\(PlannerMessages.ok). \($0)" } ?? PlannerMessages.ok
    }

    private enum Capture {
        case image([PlannerBlock])
        /// The capture failed (`failed`) or was cancelled (`stopped`).
        case ended(PlannerOutcome, PlannerEnding)
    }

    /// A fresh frame as a result shows it; updates the geometry.
    private mutating func capture() async -> Capture {
        do {
            return .image(show(try await host.captureFrame()))
        } catch {
            let (outcome, ending) = Self.ended(by: error)
            return .ended(outcome, ending)
        }
    }

    /// `frame` becomes the latest screenshot: coordinates are its pixels from now on.
    private mutating func show(_ frame: CapturedFrame) -> [PlannerBlock] {
        geometry = ComputerUseMapping.Geometry(frame: frame)
        latest = frame
        return PlannerPrompt.shown(frame)
    }

    /// How a run ends when a capture throws: `failed`, or `stopped` when it was cancelled.
    private static func ended(by error: any Error) -> (PlannerOutcome, PlannerEnding) {
        error is CancellationError || Task.isCancelled
            ? (.stopped(PlannerMessages.cancelled), .cancelled) : (.failed(PlannerMessages.captureFailed), .failed)
    }

    private enum Zoom {
        case image(PlannerBlock)
        /// No image of the region: an error result.
        case failed
        /// The capture failed (`failed`) or was cancelled (`stopped`).
        case ended(PlannerOutcome, PlannerEnding)
    }

    /// The region from the host's own capture when it has one, else cropped from a fresh frame. The
    /// geometry stays the latest screenshot's: the model keeps using its coordinates.
    private func zoom(_ region: ComputerUseMapping.Region) async -> Zoom {
        guard let geometry, let displays = latest?.displays else { return .failed }
        do {
            if let frame = try await host.captureZoom(region: geometry.area(of: region)) {
                // Once the displays have changed the same place may be another one's.
                return frame.jpeg.isEmpty || frame.displays != displays ? .failed : .image(.image(base64: frame.jpeg.base64EncodedString()))
            }
            let frame = try await host.captureFrame()
            // The window in front may be on another display by now: that picture has nothing of the region.
            guard frame.origin == geometry.origin, frame.displays == displays,
                  let jpeg = PlannerZoom.crop(jpeg: frame.jpeg, region: region, geometry: geometry) else { return .failed }
            return .image(.image(base64: jpeg.base64EncodedString()))
        } catch {
            let (outcome, ending) = Self.ended(by: error)
            return .ended(outcome, ending)
        }
    }

    private static func result(_ call: PlannerToolCall, _ text: String, isError: Bool) -> PlannerBlock {
        .toolResult(toolUseID: call.id, toolset: call.toolset, content: [.text(text)], isError: isError)
    }

    private static func appending(_ image: [PlannerBlock], to block: PlannerBlock) -> PlannerBlock {
        guard case .toolResult(let id, let toolset, let content, let isError) = block else { return block }
        return .toolResult(toolUseID: id, toolset: toolset, content: content + image, isError: isError)
    }
}
