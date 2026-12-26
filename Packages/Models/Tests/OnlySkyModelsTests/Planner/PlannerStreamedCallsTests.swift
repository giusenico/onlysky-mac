// The calls of a response run while it is still being written: each as soon as it is complete and the one before has
// ended, in order, once. The conversation, the results and the way a run ends are those of a response read whole.
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyModels

private let task = "scrivi una mail a Marta"
private let model = "claude-sonnet-5-6"
private let click = ScriptedCall("c1", "left_click", #"{"coordinate":[640,400]}"#)
private let typing = ScriptedCall("t1", "type", #"{"text":"Ciao"}"#)
private let enter = ScriptedCall("k1", "key", #"{"text":"Return"}"#)
private let look = ScriptedCall("s1", "screenshot")
private let ask = ScriptedCall("q1", "ask_user", #"{"question":"Quale Marta?"}"#, toolset: nil)
private let confirm = ScriptedCall("y1", "request_confirmation", #"{"summary":"Sto per inviare la mail."}"#, toolset: nil)
private let clicked = Action.clickPoint(x: 720, y: 450)
private let typed = Action.type(element: nil, text: "Ciao")
private let entered = Action.key(KeyChord(modifiers: [], key: "return"))
private let words = "no, a Maria"

private let started = SSE.messageStart(model: model, input: 700)
private func toolCall(_ call: ScriptedCall, _ index: Int = 0) -> String { PlannerSSE.toolUse(call, index: index) }
private func ending(_ stop: String = "tool_use") -> String { SSE.messageDelta(stop: stop, output: 40) + SSE.messageStop }
/// The start of a call whose input is still being written.
private func half(_ index: Int) -> String {
    SSE.event("content_block_start", #"{"type":"content_block_start","index":\#(index),"content_block":{"type":"tool_use","id":"half","name":"type","toolset_name":"computer","input":{}}}"#)
        + SSE.inputJSONDelta(#"{"text":"Cara Mar"#, index: index)
}

private func screen() -> PlannerObservation {
    PlannerObservation(frame: CapturedFrame(
        jpeg: Data("screen".utf8), pixelWidth: 1280, pixelHeight: 800, pointsPerPixel: 1.125, takenAt: Date(timeIntervalSince1970: 0)
    ))
}

private func start(_ http: FakeHTTP, _ host: FakeHost, usage: UsageRecorder? = nil, models: PlannerModels = .init(), mode: PlannerMode = .act) -> Task<PlannerReport, Never> {
    let planner = makePlanner(http, models: models, usage: usage)
    return Task { await planner.runReport(goal: task, host: host, observation: screen(), mode: mode) }
}

/// Time for what was just written to be read.
private func letItArrive() async { try? await Task.sleep(for: .milliseconds(100)) }

/// Until the client has read a response to its end, good or bad (it counts its usage then), and the planner after it.
private func letItEnd(_ meter: UsageRecorder) async {
    _ = await eventually { !meter.usages.isEmpty }
    await letItArrive()
}

private func isInterrupted(_ result: [String: Any]) -> Bool {
    result["is_error"] as? Bool == true && resultTexts(result) == [PlannerMessages.notExecutedUserSpoke]
}

@Suite("Calls as they are written: one at a time, in order, while the response goes on")
struct StreamedCallsTests {
    @Test("the first action is performed before the second block exists; the second as soon as it is complete; one closing screenshot, once the response has ended")
    func firstBeforeSecond() async throws {
        let http = FakeHTTP([.open(started + toolCall(click)), PlannerSSE.done()])
        let host = FakeHost()
        let meter = UsageRecorder()
        let run = start(http, host, usage: meter)
        #expect(await eventually { host.performed == [clicked] })
        http.write(half(1))
        await letItArrive()
        #expect(host.performed == [clicked]) // half a call is not a call
        http.write(SSE.inputJSONDelta(#"ta"}"#, index: 1) + SSE.blockStop(index: 1))
        #expect(await eventually { host.performed == [clicked, .type(element: nil, text: "Cara Marta")] })
        await letItArrive()
        #expect(host.captures == 0 && http.requests.count == 1)
        http.finish(ending())
        let report = await run.value
        #expect(report.ending == .replied && report.actionsPerformed == 2 && report.modelRequests == 2)
        #expect(host.captures == 1)
        let second = try sentRequest(http, 1)
        #expect(second.content(-2).compactMap { $0["id"] as? String } == ["c1", "half"])
        let last = second.content(-1)
        try #require(last.count == 2)
        #expect(last.compactMap { $0["tool_use_id"] as? String } == ["c1", "half"])
        #expect(resultImages(last[0]).isEmpty && resultImages(last[1]) == [FakeHost.base64(1)])
        #expect(meter.usages.count == 2 && meter.usages.first?.outputTokens == 40)
        #expect(http.cancelledBodies == 0 && host.waitersActive == 0)
    }

    @Test("the host is told that an action is coming as soon as its call begins, once for each; not for what only looks, waits or talks, nor for a text")
    func actionComing() async {
        func begun(_ name: String, _ toolset: String?, _ index: Int) -> String {
            let set = toolset.map { #""toolset_name":"\#($0)","# } ?? ""
            return SSE.event("content_block_start", #"{"type":"content_block_start","index":\#(index),"content_block":{"type":"tool_use","id":"b\#(index)","name":"\#(name)",\#(set)"input":{}}}"#)
        }
        let http = FakeHTTP([.open(started + begun("left_click", "computer", 0)), PlannerSSE.done()])
        let host = FakeHost()
        let run = start(http, host)
        #expect(await eventually { host.announced == [0] })
        #expect(host.performed.isEmpty)
        http.write(SSE.inputJSONDelta(#"{"coordinate":[640,400]}"#, index: 0) + SSE.blockStop(index: 0))
        #expect(await eventually { host.performed == [clicked] })
        http.write(begun("key", "computer", 1))
        #expect(await eventually { host.announced == [0, 1] })
        http.finish(SSE.inputJSONDelta(#"{"text":"Return"}"#, index: 1) + SSE.blockStop(index: 1) + ending())
        _ = await run.value
        #expect(host.performed == [clicked, entered])

        let quiet = FakeHost()
        let others = [
            look, ScriptedCall("w1", "wait", #"{"duration":1}"#), ScriptedCall("z1", "zoom", #"{"region":[0,0,100,100]}"#), typing,
            ScriptedCall("u1", "tell_user", #"{"text":"Scrivo."}"#, toolset: nil), ScriptedCall("r1", "read_text", toolset: nil),
        ]
        _ = await start(FakeHTTP([PlannerSSE.calls(others), PlannerSSE.done()]), quiet).value
        #expect(quiet.announced.isEmpty)
    }

    @Test("a slow action with the response already ended: the rest follows it, one at a time, in order")
    func slowAction() async throws {
        let http = FakeHTTP([PlannerSSE.calls(click, typing, enter), PlannerSSE.done()])
        let host = FakeHost()
        let running = LockedCounter()
        host.duringPerform = { action in
            #expect(running.add(1) == 1)
            try? await Task.sleep(for: .milliseconds(action == clicked ? 100 : 5))
            running.add(-1)
        }
        let report = await start(http, host).value
        #expect(host.performed == [clicked, typed, entered])
        #expect(report.actionsPerformed == 3 && host.captures == 1)
    }

    @Test("a slow action with the response still arriving: the calls that come meanwhile wait for it, and none runs twice")
    func callsQueueUp() async {
        let http = FakeHTTP([.open(started + toolCall(click)), PlannerSSE.done()])
        let host = FakeHost()
        host.duringPerform = { action in
            guard action == clicked else { return }
            http.write(toolCall(typing, 1))
            http.finish(toolCall(enter, 2) + ending())
            await letItArrive()
            #expect(host.performed == [clicked])
        }
        let report = await start(http, host).value
        #expect(host.performed == [clicked, typed, entered])
        #expect(report.ending == .replied && host.captures == 1)
    }

    @Test("however the bytes arrive, the same actions run in the same order and the same conversation is sent")
    func sameAsWhole() async throws {
        let calls = [
            look, click, typing, ScriptedCall("u1", "tell_user", #"{"text":"Scrivo."}"#, toolset: nil),
            ScriptedCall("t2", "type", #"{"text":"uno\ndue"}"#), ScriptedCall("k2", "key", #"{"text":"Down","repeat":3}"#),
            ScriptedCall("x1", "hold_key", #"{"text":"shift","duration":1}"#), enter,
        ]
        let body = PlannerSSE.response(text: "Ecco.", calls: calls, thinkingFirst: true)
        let wholeHost = FakeHost()
        let whole = FakeHTTP([.sse(body), PlannerSSE.done()])
        let expected = await start(whole, wholeHost).value
        for pieces in [3, 17, 60] {
            let parts = Data(body.utf8).split(into: pieces)
            var first = FakeResponse(chunks: [parts[0]])
            first.holdsOpen = true
            let http = FakeHTTP([first, PlannerSSE.done()])
            let host = FakeHost()
            host.duringPerform = { _ in await Task.yield() }
            let run = start(http, host)
            #expect(await eventually { http.requests.count == 1 && http.openCount == 1 })
            for part in parts.dropFirst() {
                http.write(data: part)
                await Task.yield()
            }
            http.finish()
            #expect(await run.value == expected, "\(pieces)")
            #expect(host.performed == wholeHost.performed && host.told == wholeHost.told, "\(pieces)")
            #expect(host.captures == wholeHost.captures)
            #expect(try sentRequest(http, 1).json as NSDictionary == sentRequest(whole, 1).json as NSDictionary, "\(pieces)")
        }
    }

    @Test("guide mode the same: the mark is there before the rest is written")
    func guide() async {
        let point = ScriptedCall("p1", "point_at", #"{"x":100,"y":100,"note":"Clicca qui"}"#, toolset: nil)
        let wait = ScriptedCall("w1", "wait_for_user", "{}", toolset: nil)
        let http = FakeHTTP([.open(started + toolCall(point)), PlannerSSE.done()])
        let host = FakeHost()
        let run = start(http, host, mode: .guide)
        #expect(await eventually { host.points.count == 1 })
        #expect(host.waitsForUser == 0)
        http.finish(toolCall(wait, 1) + ending())
        #expect(await run.value.ending == .replied)
        #expect(host.waitsForUser == 1 && host.performed.isEmpty)
    }

    @Test("a third screenshot-only turn ends the run as before, whether or not it took its screenshot first")
    func screenshotLoop() async {
        let http = FakeHTTP([PlannerSSE.look("a"), PlannerSSE.look("b"), .open(started + toolCall(look)), PlannerSSE.done()])
        let host = FakeHost()
        let run = start(http, host)
        #expect(await eventually { host.captures == 3 })
        http.finish(ending())
        let report = await run.value
        #expect(report.ending == .screenshotLoop && report.outcome == .stopped(PlannerMessages.screenshotLoop))
        #expect(http.requests.count == 3)
    }
}

@Suite("Calls as they are written: the response ends badly after some have run")
struct StreamedCallsBadEndTests {
    /// The first call runs; while it does, a second complete one and `rest` arrive.
    private func cut(_ rest: String, results: [PlannerActionResult] = [], first: [ScriptedCall] = [click]) async -> (PlannerReport, FakeHost, FakeHTTP) {
        let head = first.enumerated().map { toolCall($0.element, $0.offset) }.joined()
        let http = FakeHTTP([.open(started + head), PlannerSSE.done()])
        let host = FakeHost(results: results)
        let once = LockedFlag()
        let meter = UsageRecorder()
        host.duringPerform = { action in
            guard action == clicked, once.setFirst() else { return }
            http.finish(toolCall(typing, first.count) + rest)
            await letItEnd(meter)
        }
        return (await start(http, host, usage: meter).value, host, http)
    }

    @Test("any stop reason but tool_use: the call in progress ends, no other starts, the run ends as that reason says", arguments: [
        ("max_tokens", PlannerEnding.truncated, PlannerMessages.truncated), ("refusal", .refused, PlannerMessages.refusal),
        ("pause_turn", .paused, PlannerMessages.paused), ("model_context_window_exceeded", .contextFull, PlannerMessages.contextFull),
        ("end_turn", .unexpectedStop, PlannerMessages.unexpectedStop),
    ])
    func badStop(stop: String, expected: PlannerEnding, text: String) async {
        let (report, host, http) = await cut(ending(stop))
        #expect(report.outcome == .failed(text) && report.ending == expected)
        #expect(host.performed == [clicked] && report.actionsPerformed == 1)
        #expect(host.captures == 0 && http.requests.count == 1)
    }

    @Test("an error, or a stream that just stops: failed with that error, never sent again")
    func error() async {
        for (rest, text) in [
            (SSE.error(type: "overloaded_error", message: "busy"), "Claude è sovraccarico in questo momento: riprova tra poco."),
            ("", "La risposta di Claude si è interrotta prima della fine."),
        ] {
            let (report, host, http) = await cut(rest)
            #expect(report.outcome == .failed(text) && report.ending == .failed)
            #expect(host.performed == [clicked] && report.actionsPerformed == 1)
            #expect(http.requests.count == 1 && host.captures == 0)
        }
    }

    @Test("an invalid request reported in the stream after an action has run does not start the run again: nothing is done twice")
    func notStartedAgain() async {
        let (report, host, http) = await cut(SSE.error(type: "invalid_request_error", message: "bad"))
        #expect(report.ending == .failed && !report.observationRejected)
        #expect(host.performed == [clicked] && http.requests.count == 1)
    }

    @Test("nor after a call that did nothing on the Mac: an approval given in it would outlive the conversation that asked for it")
    func notStartedAgainAfterApproval() async {
        let http = FakeHTTP([.open(started + toolCall(confirm)), PlannerSSE.done()])
        let host = FakeHost(confirmations: [.approved])
        let run = start(http, host)
        #expect(await eventually { host.confirmSummaries.count == 1 })
        http.finish(SSE.error(type: "invalid_request_error", message: "bad"))
        let report = await run.value
        #expect(report.ending == .failed && !report.observationRejected && http.requests.count == 1)
    }

    @Test("a text of several lines being typed is one call: it is written to its end")
    func callInProgressEnds() async {
        let http = FakeHTTP([.open(started + toolCall(ScriptedCall("t2", "type", #"{"text":"uno\ndue"}"#))), PlannerSSE.done()])
        let host = FakeHost()
        let once = LockedFlag()
        let meter = UsageRecorder()
        host.duringPerform = { _ in
            guard once.setFirst() else { return }
            http.finish(toolCall(click, 1) + ending("max_tokens"))
            await letItEnd(meter)
        }
        let report = await start(http, host, usage: meter).value
        #expect(host.performed == [.type(element: nil, text: "uno"), entered, .type(element: nil, text: "due")])
        #expect(report.ending == .truncated && report.actionsPerformed == 3)
    }

    @Test("the host's own refusals keep their meaning, whatever the end of the response")
    func hostRefusals() async {
        let (stopped, _, _) = await cut(ending("max_tokens"), results: [.stopped("Limite di tempo.")])
        #expect(stopped.outcome == .stopped("Limite di tempo.") && stopped.ending == .hostStopped)

        let http = FakeHTTP([PlannerSSE.calls(click), .open(started + toolCall(click)), PlannerSSE.done()])
        let host = FakeHost(results: [.denied("no"), .denied("no")])
        host.duringPerform = { _ in
            guard host.performed.count == 2 else { return }
            http.finish(ending("max_tokens"))
            await letItArrive()
        }
        #expect(await start(http, host).value.ending == .twoDenials)
    }

    @Test("a question of a response that ends badly is not asked: the run ends as the reason says")
    func questionNotAsked() async {
        let http = FakeHTTP([.open(started + toolCall(ask)), PlannerSSE.done()])
        let run = start(http, FakeHost())
        await letItArrive()
        http.finish(ending("refusal"))
        #expect(await run.value.ending == .refused)
    }

    @Test("words the request carried count as answered once something of its response was done; before that, a wait included, they come back")
    func wordsOfTheRequest() async {
        let wait = ScriptedCall("w1", "wait", #"{"duration":1}"#)
        for (first, acted) in [(toolCall(click), true), (toolCall(wait), false), (half(0), false)] {
            let http = FakeHTTP([.open(started), .open(started + first), PlannerSSE.done()])
            let host = FakeHost()
            let run = start(http, host)
            #expect(await eventually { host.waitersActive == 1 })
            host.say(words)
            #expect(await eventually { http.openCount == 2 && host.performed.count == (first == half(0) ? 0 : 1) })
            http.finish(SSE.error(type: "api_error", message: "boom"), open: 1)
            let report = await run.value
            #expect(report.ending == .failed && report.instructionsReceived == 1)
            #expect(report.undeliveredInstructions == (acted ? [] : [words]))
        }
    }

    @Test("the round after a reply acts and then fails: that is a failure, not the reply again")
    func afterReply() async {
        let http = FakeHTTP([PlannerSSE.done("Ecco la mail."), .open(started + toolCall(click)), PlannerSSE.done()])
        let host = FakeHost()
        host.instructionQueue = [[words]]
        let run = start(http, host)
        #expect(await eventually { host.performed == [clicked] })
        http.finish(SSE.error(type: "api_error", message: "boom"))
        let report = await run.value
        #expect(report.ending == .failed && report.actionsPerformed == 1)
        #expect(report.stopAfterReply == nil && report.undeliveredInstructions.isEmpty)
        #expect(host.told == ["Ecco la mail."])
    }
}

@Suite("Calls as they are written: the owner's words, cancellation, a run that ends in the middle")
struct StreamedCallsInterruptionTests {
    @Test("words while the next call is being written: the response is read to its end, that call is not run, the words follow its results")
    func wordsBetween() async throws {
        let http = FakeHTTP([.open(started + toolCall(click) + half(1)), PlannerSSE.done("Scrivo a Maria.")])
        let host = FakeHost()
        let meter = UsageRecorder()
        let run = start(http, host, usage: meter)
        #expect(await eventually { host.performed == [clicked] })
        await letItArrive()
        host.say(words)
        await letItArrive()
        #expect(http.cancelledBodies == 0 && http.requests.count == 1)
        http.finish(SSE.inputJSONDelta(#"ta"}"#, index: 1) + SSE.blockStop(index: 1) + toolCall(enter, 2) + ending())
        let report = await run.value
        #expect(host.performed == [clicked])
        #expect(report.ending == .replied && report.instructionsReceived == 1 && report.undeliveredInstructions.isEmpty)
        let last = try sentRequest(http, 1).content(-1)
        try #require(last.count == 4)
        #expect(resultTexts(last[0]) == [PlannerMessages.ok] && resultImages(last[0]) == [FakeHost.base64(1)])
        #expect(isInterrupted(last[1]) && isInterrupted(last[2]))
        #expect(last[3]["text"] as? String == PlannerPrompt.ownerUpdate([words]))
        #expect(meter.usages.first?.outputTokens == 40)
    }

    @Test("words between a complete text and the first call: nothing of the response runs")
    func wordsBeforeTheFirst() async throws {
        let text = SSE.textBlockStart() + SSE.textDelta("Clicco.") + SSE.blockStop()
        let http = FakeHTTP([.open(started + text), PlannerSSE.done("Scrivo a Maria.")])
        let host = FakeHost()
        let run = start(http, host)
        #expect(await eventually { host.replyEvents.contains("delta:Clicco.") })
        await letItArrive()
        host.say(words)
        #expect(await eventually { host.waitersActive == 0 })
        http.finish(toolCall(click, 1) + ending())
        #expect(await run.value.ending == .replied)
        #expect(host.performed.isEmpty)
        #expect(isInterrupted(try #require(try sentRequest(http, 1).content(-1).first)))
    }

    @Test("words after an approval, while the approved action is being written: it is not run and the approval no longer holds")
    func approval() async throws {
        let http = FakeHTTP([.open(started + toolCall(confirm)), PlannerSSE.done()])
        let host = FakeHost(confirmations: [.approved])
        let run = start(http, host)
        #expect(await eventually { host.confirmSummaries.count == 1 })
        host.say(words)
        http.finish(toolCall(click, 1) + ending())
        _ = await run.value
        #expect(host.performed.isEmpty)
        let last = try sentRequest(http, 1).content(-1)
        try #require(last.count == 3)
        #expect(resultTexts(last[0]) == [PlannerMessages.confirmationDropped])
        #expect(last[2]["text"] as? String == PlannerPrompt.ownerUpdate([words]))
    }

    @Test("cancelled while the next call is being written: the run and the request end at once, no watch left")
    func cancelledBetween() async {
        let http = FakeHTTP([.open(started + toolCall(click) + half(1)), PlannerSSE.done()])
        let host = FakeHost()
        let run = start(http, host)
        #expect(await eventually { host.performed == [clicked] })
        await letItArrive()
        run.cancel()
        let report = await run.value
        #expect(report.outcome == .stopped(PlannerMessages.cancelled) && report.ending == .cancelled)
        #expect(report.actionsPerformed == 1 && host.captures == 0)
        #expect(await eventually { http.cancelledBodies == 1 })
        #expect(http.requests.count == 1 && host.waitersActive == 0)
    }

    @Test("cancelled during an action, with more calls ready and the stream open: that action ends, nothing else runs")
    func cancelledDuring() async {
        let http = FakeHTTP([.open(started + toolCall(click) + toolCall(typing, 1)), PlannerSSE.done()])
        let host = FakeHost()
        host.duringPerform = { _ in
            await letItArrive()
            withUnsafeCurrentTask { $0?.cancel() }
        }
        let report = await start(http, host).value
        #expect(report.ending == .cancelled && report.actionsPerformed == 1)
        #expect(host.performed == [clicked])
        #expect(await eventually { http.cancelledBodies == 1 })
    }

    @Test("cancelled during the last action, the response already ended: no closing screenshot")
    func cancelledAtTheEnd() async {
        let http = FakeHTTP([PlannerSSE.calls(click), PlannerSSE.done()])
        let host = FakeHost()
        host.duringPerform = { _ in
            await letItArrive()
            withUnsafeCurrentTask { $0?.cancel() }
        }
        let report = await start(http, host).value
        #expect(report.ending == .cancelled && report.actionsPerformed == 1)
        #expect(host.captures == 0 && http.requests.count == 1)
    }

    @Test("a run that ends in the middle (a question, a stop, two refusals) reads the response to its end: its usage is counted whole")
    func drained() async {
        for (calls, results, expected) in [
            ([ask], [], PlannerEnding.askedUser), ([click], [.stopped("Limite di tempo.")], .hostStopped),
            ([confirm, click], [.denied("no")], .twoDenials),
        ] as [([ScriptedCall], [PlannerActionResult], PlannerEnding)] {
            let head = calls.enumerated().map { toolCall($0.element, $0.offset) }.joined()
            // For the two refusals: the first is an action's, in a response of its own.
            let before = expected == .twoDenials ? [PlannerSSE.calls(typing)] : []
            let http = FakeHTTP(before + [.open(started + head), PlannerSSE.done()])
            let host = FakeHost(results: results + results, confirmations: [.approved])
            let meter = UsageRecorder()
            let ended = LockedFlag()
            let run = start(http, host, usage: meter)
            let watch = Task {
                _ = await run.value
                ended.set()
            }
            #expect(await eventually { http.openCount == 1 })
            await letItArrive()
            #expect(!ended.isSet, "\(expected)")
            http.finish(toolCall(enter, calls.count) + ending())
            let report = await run.value
            await watch.value
            #expect(report.ending == expected)
            #expect(!host.performed.contains(entered))
            #expect(meter.usages.last?.outputTokens == 40, "\(expected)")
            #expect(http.cancelledBodies == 0)
        }
    }

    @Test("the same with a stream that never ends: cancellation ends both")
    func neverEnding() async {
        for (call, results, expected) in [
            (ask, [], PlannerEnding.cancelled), (click, [.stopped("Limite di tempo.")], .hostStopped),
        ] as [(ScriptedCall, [PlannerActionResult], PlannerEnding)] {
            let http = FakeHTTP([.open(started + toolCall(call)), PlannerSSE.done()])
            let host = FakeHost(results: results)
            let run = start(http, host)
            #expect(await eventually { http.openCount == 1 && (results.isEmpty || host.performed == [clicked]) })
            await letItArrive()
            run.cancel()
            #expect(await run.value.ending == expected)
            #expect(await eventually { http.cancelledBodies == 1 })
        }
    }
}

@Suite("Calls as they are written: what comes next, as far as it is known")
struct StreamedCallsNextTests {
    @Test("unknown while the next call is being written, even with a sentence to the owner in between; the action itself once it is complete; nothing at the end")
    func next() async {
        let tell = ScriptedCall("u1", "tell_user", #"{"text":"Scrivo."}"#, toolset: nil)
        let http = FakeHTTP([.open(started + toolCall(click) + half(1)), PlannerSSE.done()])
        let host = FakeHost()
        let isWritten = LockedFlag()
        host.duringPerform = { action in
            switch action {
            case clicked: _ = await eventually { isWritten.isSet }
            case typed: http.write(toolCall(tell, 3)) // while it is typed: known only to be a sentence
            case entered: http.finish(ending())
            default: break
            }
            await letItArrive()
        }
        let run = start(http, host)
        #expect(await eventually { host.performed == [clicked] })
        #expect(host.nexts == [.unknown])
        http.write(SSE.inputJSONDelta(#"ta"}"#, index: 1) + SSE.blockStop(index: 1) + toolCall(typing, 2))
        isWritten.set()
        #expect(await eventually { host.performed.count == 3 && host.told == ["Scrivo."] })
        http.write(toolCall(enter, 4))
        #expect(await run.value.ending == .replied)
        #expect(host.nexts == [.unknown, .action(typed), .unknown, .unknown])
    }

    @Test("asked anew for each action of a call: what is written while a text is typed is known by its last line")
    func duringACall() async {
        let http = FakeHTTP([.open(started + toolCall(ScriptedCall("t2", "type", #"{"text":"uno\ndue"}"#))), PlannerSSE.done()])
        let host = FakeHost()
        let meter = UsageRecorder()
        host.duringPerform = { action in
            guard action == .type(element: nil, text: "uno") else { return }
            http.finish(toolCall(click, 1) + ending())
            await letItEnd(meter)
        }
        _ = await start(http, host, usage: meter).value
        #expect(host.nexts == [.sameText(entered), .sameText(.type(element: nil, text: "due")), .action(clicked), .nothing])
    }

    @Test("a complete call that will be refused is nothing, not unknown; after a bad end nothing follows")
    func refusedOrOver() async {
        let http = FakeHTTP([.open(started + toolCall(ScriptedCall("k0", "key", #"{"text":"Down","repeat":2}"#))), PlannerSSE.done()])
        let host = FakeHost()
        let once = LockedFlag()
        host.duringPerform = { _ in
            guard once.setFirst() else { return }
            http.write(toolCall(ScriptedCall("x", "left_click", #"{"coordinate":[5000,5]}"#), 1))
            await letItArrive()
        }
        let run = start(http, host)
        #expect(await eventually { host.performed.count == 2 })
        let down = Action.key(KeyChord(modifiers: [], key: "down"))
        #expect(host.nexts == [.action(down), .nothing])
        http.finish(ending())
        _ = await run.value

        let cut = FakeHTTP([.open(started + toolCall(ScriptedCall("k0", "key", #"{"text":"Down","repeat":2}"#))), PlannerSSE.done()])
        let other = FakeHost()
        let first = LockedFlag()
        let meter = UsageRecorder()
        other.duringPerform = { _ in
            guard first.setFirst() else { return }
            cut.finish(toolCall(typing, 1) + ending("max_tokens"))
            await letItEnd(meter)
        }
        _ = await start(cut, other, usage: meter).value
        #expect(other.nexts == [.action(down), .nothing])
    }
}

@Suite("The feed between the reader of a response and its batch")
struct PlannerCallFeedTests {
    private func call(_ id: String) -> PlannerToolCall { PlannerToolCall(id: id, name: "key", toolset: "computer", input: nil) }

    @Test("each call by its place, waited for when it is not there yet; nil after the last")
    func order() async {
        let feed = PlannerCallFeed()
        let reader = Task {
            var ids: [String] = []
            while let next = await feed.call(ids.count) { ids.append(next.id) }
            return ids
        }
        for number in 0..<200 {
            feed.append(call("\(number)"))
            if number % 7 == 0 { await Task.yield() }
        }
        #expect(!feed.endedWhole)
        feed.finish(whole: true)
        feed.finish(whole: false) // the first end stands
        #expect(await reader.value == (0..<200).map(String.init))
        #expect(feed.endedWhole)
    }

    @Test("a bad end hands out nothing more, not even what was complete; whoever waits is woken")
    func broken() async {
        let feed = PlannerCallFeed()
        feed.append(call("a"))
        feed.append(call("b"))
        #expect(await feed.call(0)?.id == "a")
        #expect(feed.known(after: 0).calls.map(\.id) == ["b"] && feed.known(after: 0).more)
        async let waiting = feed.call(2)
        await letItArrive()
        feed.finish(whole: false)
        #expect(await waiting == nil)
        #expect(await feed.call(1) == nil)
        #expect(feed.known(after: 0).calls.isEmpty && !feed.known(after: 0).more && !feed.endedWhole)
    }

    @Test("a cancelled wait ends at once, before or after it began; the next one works")
    func cancelled() async {
        let feed = PlannerCallFeed()
        for early in [true, false] {
            let waiting = Task {
                if early { withUnsafeCurrentTask { $0?.cancel() } }
                return await feed.call(0)
            }
            if !early {
                await letItArrive()
                waiting.cancel()
            }
            #expect(await waiting.value == nil)
        }
        feed.append(call("a"))
        #expect(await feed.call(0)?.id == "a")
    }

    @Test("cancelling and handing over at the same moment never leaves anyone waiting")
    func race() async {
        for _ in 0..<500 {
            let feed = PlannerCallFeed()
            let waiting = Task { await feed.call(0) }
            async let given: Void = feed.append(call("a"))
            waiting.cancel()
            _ = await waiting.value
            await given
        }
    }
}

/// A count shared between a test and the closures it hands to the fakes.
final class LockedCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0
    @discardableResult
    func add(_ amount: Int) -> Int {
        lock.withLock {
            value += amount
            return value
        }
    }
}
