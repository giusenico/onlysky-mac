// The owner changes their mind while a task runs: their words end a wait, drop the request in flight (or, when it
// has already given something usable, let it end) and stop the rest of a batch; nothing is lost, spun on,
// approved or cut in the middle.
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyModels

private let task = "cerca un volo per Lisbona"
private let model = "claude-sonnet-5-6"
private let click = ScriptedCall("c1", "left_click", #"{"coordinate":[640,400]}"#)
private let typing = ScriptedCall("t1", "type", #"{"text":"Lisbona"}"#)
private let enter = ScriptedCall("k1", "key", #"{"text":"Return"}"#)
private let longWait = ScriptedCall("w1", "wait", #"{"duration":5}"#)
private let words = "lascia stare, apri Spotify"
private let clicked = Action.clickPoint(x: 720, y: 450)

private func confirmCall(_ id: String = "y1") -> ScriptedCall {
    ScriptedCall(id, "request_confirmation", #"{"summary":"Sto per premere «Invia»: il messaggio verrà inviato."}"#, toolset: nil)
}

private func screen() -> PlannerObservation {
    PlannerObservation(frame: CapturedFrame(
        jpeg: Data("screen".utf8), pixelWidth: 1280, pixelHeight: 800, pointsPerPixel: 1.125, takenAt: Date(timeIntervalSince1970: 0)
    ))
}

/// The start of a response: the message, then the thinking block and the first characters of a text block.
private let started = SSE.messageStart(model: model, input: 700, cacheRead: 5_000)
private let halfText = started + SSE.textBlockStart() + SSE.textDelta("Cerco i vo")
private func toolCall(_ call: ScriptedCall, index: Int = 0) -> String { PlannerSSE.toolUse(call, index: index) }
private func ending(_ stop: String) -> String { SSE.messageDelta(stop: stop, output: 40) + SSE.messageStop }

/// Suspends until the task is cancelled, at most 5 s.
private func untilCancelled() async { try? await Task.sleep(for: .seconds(5)) }

private func isInterrupted(_ result: [String: Any]) -> Bool {
    result["is_error"] as? Bool == true && resultTexts(result) == [PlannerMessages.notExecutedUserSpoke]
}

/// The run in its own task, so that a test can speak while it goes on.
private func start(_ http: FakeHTTP, _ host: FakeHost, observation: PlannerObservation? = screen(), usage: UsageRecorder? = nil,
                   mode: PlannerMode = .act) -> Task<PlannerReport, Never> {
    let planner = makePlanner(http, usage: usage)
    return Task { await planner.runReport(goal: task, host: host, observation: observation, mode: mode) }
}

private struct BareHost: PlannerHost {
    func captureFrame() async throws -> CapturedFrame { throw CaptureFailure() }
    func perform(_ action: Action) async -> PlannerActionResult { .performed(.ok) }
}

@Suite("Change of mind: the host's defaults and which came first")
struct ChangeOfMindBasicsTests {
    @Test("the default waitForInstruction suspends until its task is cancelled; the default tell does nothing")
    func defaults() async {
        let returned = LockedFlag()
        let waiting = Task {
            await BareHost().waitForInstruction()
            returned.set()
        }
        try? await Task.sleep(for: .milliseconds(30))
        #expect(!returned.isSet)
        waiting.cancel()
        await waiting.value
        #expect(returned.isSet)
        await BareHost().tell("Ciao.")
    }

    @Test("a response is used or dropped, never both: whoever comes first wins, for good")
    func gate() {
        let used = ResponseGate()
        #expect(used.use())
        #expect(!used.drop())
        #expect(used.use())
        let dropped = ResponseGate()
        #expect(dropped.drop())
        #expect(!dropped.use())
        #expect(dropped.drop())
    }
}

@Suite("Change of mind: a wait ends when the owner speaks")
struct ChangeOfMindWaitTests {
    @Test("words during a wait: it ends at once, the calls after it are not run, and the next request holds the words and the screen")
    func waitCut() async throws {
        let http = FakeHTTP([PlannerSSE.calls(longWait, click, enter), PlannerSSE.done("Apro Spotify.")])
        let host = FakeHost()
        host.duringPerform = { action in
            guard case .wait = action else { return }
            host.say(words)
            await untilCancelled()
        }
        let begun = ContinuousClock.now
        let report = await start(http, host).value
        #expect(ContinuousClock.now - begun < .seconds(2))
        #expect(host.performed == [.wait(ms: 5000)])
        #expect(report.ending == .replied && report.instructionsReceived == 1 && report.undeliveredInstructions.isEmpty)
        let last = try sentRequest(http, 1).content(-1)
        try #require(last.map { $0["type"] as? String } == ["tool_result", "tool_result", "tool_result", "text"])
        #expect(last[0]["is_error"] == nil)
        #expect(resultTexts(last[0]) == [PlannerMessages.waitCut])
        #expect(resultImages(last[0]) == [FakeHost.base64(1)])
        #expect(isInterrupted(last[1]) && isInterrupted(last[2]))
        #expect(last[3]["text"] as? String == PlannerPrompt.ownerUpdate([words]))
        #expect(host.waitersActive == 0)
    }

    @Test("words the host refuses (an approval panel is up) end no wait and are not asked for in a loop; the calls after it run")
    func refusedWords() async throws {
        let http = FakeHTTP([PlannerSSE.calls(longWait, click), PlannerSSE.done()])
        let host = FakeHost()
        host.refusesWords = true
        host.duringPerform = { action in
            guard case .wait = action else { return }
            host.say(words)
            try? await Task.sleep(for: .milliseconds(100))
            #expect(!Task.isCancelled)
        }
        let report = await start(http, host).value
        #expect(host.performed == [.wait(ms: 5000), clicked])
        #expect(report.ending == .replied && report.instructionsReceived == 0)
        #expect(host.wordsLeft == [words])
        #expect(host.pendingChecks.count <= 8, "\(host.pendingChecks)")
        #expect(host.waitersStarted <= 4)
        #expect(host.waitersActive == 0)
    }

    @Test("a host that answers a cut wait with stopped does not end the run by it; a real stop is met at the next request")
    func stoppedAfterCut() async {
        for refused in [false, true] {
            let http = FakeHTTP([PlannerSSE.calls(longWait), PlannerSSE.done("Apro Spotify.")])
            let host = FakeHost(results: [.stopped("Turno finito.")])
            if refused { host.refuseRequestAt = 2 }
            host.duringPerform = { _ in
                host.say(words)
                await untilCancelled()
            }
            let report = await start(http, host).value
            #expect(report.ending == (refused ? .hostStopped : .replied))
            #expect(report.undeliveredInstructions == (refused ? [words] : []))
        }
    }

    @Test("whatever the host makes of a cut wait, the screen may have changed meanwhile: a fresh screenshot goes with the words", arguments: [
        PlannerActionResult.performed(.ok), .stopped("Turno finito."), .performed(.failed("Interrotta.")),
    ])
    func screenAfterCut(answer: PlannerActionResult) async throws {
        let http = FakeHTTP([PlannerSSE.calls(longWait, click), PlannerSSE.done()])
        let host = FakeHost(results: [answer])
        host.duringPerform = { _ in
            host.say(words)
            await untilCancelled()
        }
        _ = await start(http, host).value
        let last = try sentRequest(http, 1).content(-1)
        try #require(last.count == 3)
        #expect(last[0]["is_error"] == nil)
        #expect(resultTexts(last[0]) == [PlannerMessages.waitCut])
        #expect(resultImages(last[0]) == [FakeHost.base64(1)])
        #expect(isInterrupted(last[1]))
    }

    @Test("a wait nobody interrupts is performed once, and its watch ends with it")
    func quietWait() async throws {
        let http = FakeHTTP([PlannerSSE.calls(longWait), PlannerSSE.done()])
        let host = FakeHost()
        _ = await start(http, host).value
        #expect(host.performed == [.wait(ms: 5000)])
        #expect(resultTexts(try #require(try sentRequest(http, 1).content(-1).first)) == [PlannerMessages.ok])
        #expect(host.waitersActive == 0)
    }

    @Test("guide mode: words end the planner's own wait too")
    func guideWait() async throws {
        let http = FakeHTTP([PlannerSSE.calls(longWait), PlannerSSE.done()])
        let host = FakeHost()
        let begun = ContinuousClock.now
        let run = start(http, host, mode: .guide)
        #expect(await eventually { host.waitersActive == 1 && host.waitersStarted == 2 })
        host.say("non lo trovo")
        let report = await run.value
        #expect(ContinuousClock.now - begun < .seconds(3))
        #expect(report.instructionsReceived == 1)
        let last = try sentRequest(http, 1).content(-1)
        #expect(resultTexts(try #require(last.first)) == [PlannerMessages.waitCut])
        #expect(last.last?["text"] as? String == PlannerPrompt.ownerUpdate(["non lo trovo"]))
        #expect(host.performed.isEmpty)
    }

    @Test("cancelling the run during a wait ends it as cancelled, with no watch left")
    func cancelledWait() async {
        let http = FakeHTTP([PlannerSSE.calls(longWait), PlannerSSE.done()])
        let host = FakeHost()
        host.duringPerform = { _ in await untilCancelled() }
        let run = start(http, host)
        #expect(await eventually { !host.performed.isEmpty })
        run.cancel()
        #expect(await run.value.ending == .cancelled)
        #expect(host.waitersActive == 0)
        #expect(http.requests.count == 1)
    }
}

@Suite("Change of mind: the request in flight")
struct ChangeOfMindRequestTests {
    @Test("words before anything is complete: the request is cancelled and sent again with them; the dropped response leaves no trace; its spend is recorded")
    func dropped() async throws {
        let http = FakeHTTP([.open(halfText), PlannerSSE.done("Apro Spotify.")])
        let host = FakeHost()
        let meter = UsageRecorder()
        let run = start(http, host, usage: meter)
        #expect(await eventually { host.replyEvents.contains("delta:Cerco i vo") })
        host.say(words)
        let report = await run.value
        #expect(report.essentials == PlannerReport(outcome: .done(summary: "Apro Spotify."), ending: .replied, finalText: "Apro Spotify."))
        #expect(report.modelRequests == 2 && report.instructionsReceived == 1 && report.undeliveredInstructions.isEmpty)
        try #require(http.requests.count == 2)
        #expect(http.cancelledBodies == 1)

        // Append-only: the same messages, the words after the last block of the last one, nothing echoed.
        let first = try sentRequest(http, 0), second = try sentRequest(http, 1)
        #expect(second.messages.count == first.messages.count)
        #expect((0..<second.messages.count).map { second.role($0) } == ["user", "assistant", "user"])
        let last = second.content(-1)
        #expect(last.map { $0["type"] as? String } == ["tool_result", "text"])
        #expect(last[1]["text"] as? String == PlannerPrompt.ownerUpdate([words]))
        #expect(second.texts.allSatisfy { !$0.contains("Cerco i vo") })
        #expect(host.replyEvents == ["start", "delta:Cerco i vo", "start", "delta:Apro Spotify."])

        // The client's meter: the cancelled request with what was known, then the finished one.
        #expect(await eventually { meter.usages.count == 2 })
        #expect(meter.usages.contains(Usage(model: model, inputTokens: 700, cacheReadTokens: 5_000, cacheWriteTokens: 0, outputTokens: 1)))
        #expect(meter.usages.contains(Usage(model: model, inputTokens: 100, cacheReadTokens: 0, cacheWriteTokens: 0, outputTokens: 20)))
        #expect(host.waitersActive == 0)
    }

    @Test("thinking that has ended is not something to use: the words still drop the response")
    func droppedAfterThinking() async throws {
        let http = FakeHTTP([.open(started + SSE.thinkingBlock(index: 0)), PlannerSSE.done()])
        let host = FakeHost()
        let run = start(http, host)
        #expect(await eventually { host.waitersActive == 1 })
        try await Task.sleep(for: .milliseconds(50)) // let the thinking block arrive
        host.say(words)
        _ = await run.value
        let second = try sentRequest(http, 1)
        #expect(second.messages.count == 3)
        #expect(http.cancelledBodies == 1)
    }

    @Test("words after the first complete tool call: the response is read to its end, but no call after the first is run; the words ride after their results")
    func usedInFull() async throws {
        let http = FakeHTTP([.open(started + toolCall(click)), PlannerSSE.done("Apro Spotify.")])
        let host = FakeHost()
        let meter = UsageRecorder()
        let run = start(http, host, usage: meter)
        #expect(await eventually { host.performed == [clicked] })
        host.say(words)
        try await Task.sleep(for: .milliseconds(50))
        #expect(http.requests.count == 1 && http.cancelledBodies == 0 && host.waitersActive == 0)
        http.finish(toolCall(typing, index: 1) + ending("tool_use"))
        let report = await run.value
        #expect(host.performed == [clicked])
        #expect(http.cancelledBodies == 0)
        #expect(report.ending == .replied && report.instructionsReceived == 1)
        let second = try sentRequest(http, 1)
        #expect(second.content(-2).compactMap { $0["id"] as? String } == ["c1", "t1"])
        let last = second.content(-1)
        try #require(last.count == 3)
        #expect(resultTexts(last[0]) == [PlannerMessages.ok] && isInterrupted(last[1]))
        #expect(last[2]["text"] as? String == PlannerPrompt.ownerUpdate([words]))
        #expect(meter.usages.count == 2)
        #expect(meter.usages.first?.outputTokens == 40) // the final count: nothing was cancelled
    }

    @Test("words after the reply's text is complete: the reply stands and one more round answers them")
    func afterReplyText() async throws {
        let reply = SSE.textBlockStart() + SSE.textDelta("Ecco i voli.") + SSE.blockStop()
        let http = FakeHTTP([.open(started + reply), PlannerSSE.done("Apro Spotify.")])
        let host = FakeHost()
        let run = start(http, host)
        #expect(await eventually { host.replyEvents.contains("delta:Ecco i voli.") })
        try await Task.sleep(for: .milliseconds(50)) // let the block's end arrive
        host.say(words)
        #expect(await eventually { host.waitersActive == 0 })
        #expect(http.requests.count == 1)
        http.finish(ending("end_turn"))
        let report = await run.value
        #expect(report.finalText == "Apro Spotify.")
        // Written for good before the extra round clears the live line.
        #expect(host.told == ["Ecco i voli."] && host.toldAfter == [1])
        let second = try sentRequest(http, 1)
        #expect(second.content(-2).map { $0["text"] as? String } == ["Ecco i voli."])
        #expect(second.content(-1).map { $0["text"] as? String } == [PlannerPrompt.ownerUpdate([words])])
    }

    /// The first response of a run whose reply has a complete block (the next one has begun) when the owner speaks;
    /// `then` are the next ones.
    private func lateWords(_ then: [FakeResponse], refuseRequestAt: Int? = nil, during: (FakeHTTP, FakeHost) async -> Void = { _, _ in }) async -> (PlannerReport, FakeHost, FakeHTTP) {
        let reply = SSE.textBlockStart() + SSE.textDelta("Ecco") + SSE.blockStop()
            + SSE.textBlockStart(index: 1) + SSE.textDelta(" i voli.", index: 1)
        let http = FakeHTTP([.open(started + reply)] + then)
        let host = FakeHost()
        host.refuseRequestAt = refuseRequestAt
        let run = start(http, host)
        #expect(await eventually { host.replyEvents.contains("delta: i voli.") })
        host.say(words)
        #expect(await eventually { host.waitersActive == 0 })
        http.finish(SSE.blockStop(index: 1) + ending("end_turn"))
        await during(http, host)
        return (await run.value, host, http)
    }

    @Test("the reply is written for good once, also when the extra round is sent again for more words")
    func replyCommittedOnce() async {
        let (report, host, _) = await lateWords([.open(started), PlannerSSE.done("Apro Spotify.")]) { http, host in
            #expect(await eventually { http.requests.count == 2 && host.waitersActive == 1 })
            host.say("anzi, Musica")
        }
        #expect(report.finalText == "Apro Spotify." && report.modelRequests == 3)
        #expect(host.told == ["Ecco i voli."])
    }

    @Test("an extra round that is refused clears nothing: the reply is the run's own, not written twice")
    func replyKeptByRefusal() async {
        let (report, host, http) = await lateWords([PlannerSSE.done()], refuseRequestAt: 2)
        #expect(report.essentials == PlannerReport(outcome: .done(summary: "Ecco i voli."), ending: .replied, finalText: "Ecco i voli."))
        #expect(report.stopAfterReply != nil && report.undeliveredInstructions == [words])
        #expect(host.told.isEmpty && http.requests.count == 1)
    }

    @Test("the same moment, response first: it completes while the words are being taken → used, none of its calls run, the words once on the next request")
    func sameMomentResponseFirst() async throws {
        let http = FakeHTTP([.open(started), PlannerSSE.done("Apro Spotify.")])
        let host = FakeHost()
        let once = LockedFlag()
        host.duringPending = {
            guard once.setFirst() else { return }
            // The planner is asking for the words: the whole response arrives now.
            http.finish(toolCall(click) + ending("tool_use"))
            try? await Task.sleep(for: .milliseconds(100))
        }
        let run = start(http, host)
        #expect(await eventually { host.waitersActive == 1 })
        host.say(words)
        let report = await run.value
        #expect(host.performed.isEmpty)
        #expect(http.requests.count == 2 && report.modelRequests == 2)
        #expect(report.instructionsReceived == 1 && report.undeliveredInstructions.isEmpty)
        let second = try sentRequest(http, 1)
        #expect(second.content(-2).compactMap { $0["id"] as? String } == ["c1"])
        #expect(isInterrupted(try #require(second.content(-1).first)))
        #expect(second.texts.filter { $0.contains(words) }.count == 1)
        #expect(host.waitersActive == 0)
    }

    @Test("the same moment, words first: the response completes just after they were taken → dropped in full, nothing of it runs")
    func sameMomentWordsFirst() async throws {
        let http = FakeHTTP([.open(started), PlannerSSE.done("Apro Spotify.")])
        let host = FakeHost()
        let run = start(http, host)
        #expect(await eventually { host.waitersActive == 1 })
        host.say(words)
        #expect(await eventually { http.cancelledBodies == 1 })
        http.finish(toolCall(click) + ending("tool_use")) // too late
        let report = await run.value
        #expect(host.performed.isEmpty)
        #expect(report.ending == .replied)
        let second = try sentRequest(http, 1)
        #expect(second.messages.count == 3)
        #expect(second.content(-1).last?["text"] as? String == PlannerPrompt.ownerUpdate([words]))
    }

    @Test("at most three restarts of the same request: the fourth runs to its end, and its calls still yield to the words")
    func atMostThreeRestarts() async throws {
        let http = FakeHTTP([.open(started), .open(started), .open(started), .open(started), PlannerSSE.done("Ecco.")])
        let host = FakeHost()
        let run = start(http, host)
        for number in 1...3 {
            #expect(await eventually { http.requests.count == number && host.waitersActive == 1 })
            host.say("parola \(number)")
            #expect(await eventually { http.cancelledBodies == number })
        }
        #expect(await eventually { http.requests.count == 4 && host.waitersActive == 1 })
        host.say("parola 4")
        #expect(await eventually { host.waitersActive == 0 })
        try await Task.sleep(for: .milliseconds(50))
        #expect(http.cancelledBodies == 3 && http.requests.count == 4)
        http.finish(toolCall(click) + ending("tool_use"), open: 3)
        let report = await run.value
        #expect(host.performed.isEmpty)
        #expect(report.ending == .replied && report.modelRequests == 5 && report.instructionsReceived == 4)
        let fourth = try sentRequest(http, 3)
        #expect(fourth.messages.count == 3)
        #expect(fourth.content(-1).compactMap { $0["text"] as? String } == (1...3).map { PlannerPrompt.ownerUpdate(["parola \($0)"]) })
        #expect(try sentRequest(http, 4).content(-1).last?["text"] as? String == PlannerPrompt.ownerUpdate(["parola 4"]))
    }

    @Test("a used response starts the count again")
    func restartsPerRequest() async throws {
        let http = FakeHTTP([
            .open(started), .open(started), .open(started), PlannerSSE.calls(click), .open(started), PlannerSSE.done(),
        ])
        let host = FakeHost()
        let run = start(http, host)
        for number in 1...3 {
            #expect(await eventually { http.cancelledBodies == number - 1 && host.waitersActive == 1 })
            host.say("parola \(number)")
            #expect(await eventually { http.cancelledBodies == number })
        }
        #expect(await eventually { http.requests.count == 5 && host.waitersActive == 1 })
        host.say(words)
        let report = await run.value
        #expect(http.cancelledBodies == 4)
        #expect(host.performed == [clicked])
        #expect(report.ending == .replied && report.modelRequests == 6)
    }

    @Test("words the host refuses: the request is not cancelled, nothing spins, the response is used as usual")
    func refusedWords() async throws {
        let http = FakeHTTP([.open(started), PlannerSSE.done()])
        let host = FakeHost()
        host.refusesWords = true
        let run = start(http, host)
        #expect(await eventually { host.waitersActive == 1 })
        host.say(words)
        try await Task.sleep(for: .milliseconds(80))
        #expect(http.cancelledBodies == 0 && http.requests.count == 1)
        #expect(host.waitersStarted == 1 && host.pendingChecks.count == 2) // before the request, and once woken
        http.finish(toolCall(click) + ending("tool_use"))
        let report = await run.value
        #expect(host.performed == [clicked])
        #expect(report.ending == .replied && report.instructionsReceived == 0)
        #expect(host.wordsLeft == [words])
    }

    @Test("the host refuses the request that would carry the words: the run ends with them undelivered")
    func resendRefused() async {
        let http = FakeHTTP([.open(started), PlannerSSE.done()])
        let host = FakeHost()
        host.refuseRequestAt = 2
        let run = start(http, host)
        #expect(await eventually { host.waitersActive == 1 })
        host.say(words)
        let report = await run.value
        #expect(report.ending == .hostStopped)
        #expect(report.undeliveredInstructions == [words])
        #expect(http.requests.count == 1)
    }

    @Test("the re-sent first request is rejected with HTTP 400: the run starts again without the observation and still holds the words")
    func observationRejectedAfterRestart() async throws {
        let body = #"{"type":"error","error":{"type":"invalid_request_error","message":"bad image"}}"#
        let http = FakeHTTP([.open(started), .error(status: 400, body: body), PlannerSSE.done("Apro Spotify.")])
        let host = FakeHost()
        let run = start(http, host)
        #expect(await eventually { host.waitersActive == 1 })
        host.say(words)
        let report = await run.value
        #expect(report.ending == .replied && report.observationRejected)
        #expect(report.instructionsReceived == 1 && report.undeliveredInstructions.isEmpty)
        #expect(report.modelRequests == 3)
        let third = try sentRequest(http, 2)
        #expect(third.messages.count == 1 && third.imageData.isEmpty)
        #expect(third.content(0).last?["text"] as? String == PlannerPrompt.ownerUpdate([words]))
    }

    @Test("a request that fails while the owner speaks is reported as the error it is, never sent again; the words come back or stay with the host")
    func failureIsNotRetried() async {
        let http = FakeHTTP([.open(started), PlannerSSE.done()])
        let host = FakeHost()
        let once = LockedFlag()
        host.duringPending = {
            guard once.setFirst() else { return }
            http.finish(SSE.error(type: "api_error", message: "boom"))
            try? await Task.sleep(for: .milliseconds(100))
        }
        let run = start(http, host)
        #expect(await eventually { host.waitersActive == 1 })
        host.say(words)
        let report = await run.value
        #expect(report.ending == .failed)
        #expect(http.requests.count == 1)
        #expect(report.undeliveredInstructions + host.wordsLeft == [words])
    }

    @Test("the run cancelled with a request in flight: cancelled, no watch left, and the words that request carried come back")
    func cancelledInFlight() async {
        let http = FakeHTTP([.open(started), .open(halfText), PlannerSSE.done()])
        let host = FakeHost()
        let run = start(http, host)
        #expect(await eventually { host.waitersActive == 1 })
        host.say(words)
        #expect(await eventually { host.replyEvents.contains("delta:Cerco i vo") })
        run.cancel()
        let report = await run.value
        #expect(report.ending == .cancelled)
        #expect(report.undeliveredInstructions == [words])
        #expect(host.waitersActive == 0)
        #expect(await eventually { http.cancelledBodies == 2 })
        #expect(http.requests.count == 2)
    }

    @Test("a run with nobody speaking watches once per request and leaves nothing behind")
    func quietRun() async {
        let http = FakeHTTP([PlannerSSE.look(), PlannerSSE.calls(click, typing), PlannerSSE.done()])
        let host = FakeHost()
        let report = await start(http, host, observation: nil).value
        #expect(report.ending == .replied)
        #expect(host.waitersStarted == 3 && host.waitersActive == 0)
        #expect(host.performed.count == 2)
    }
}

@Suite("Change of mind: the rest of a batch, approvals and limits")
struct ChangeOfMindBatchTests {
    @Test("words during an action: that action finishes, the rest is not run, one screenshot comes back, the words follow")
    func restNotRun() async throws {
        let http = FakeHTTP([PlannerSSE.calls(click, typing, enter), PlannerSSE.done("Apro Spotify.")])
        let host = FakeHost()
        host.duringPerform = { _ in
            host.say(words)
            try? await Task.sleep(for: .milliseconds(50))
            #expect(!Task.isCancelled) // never cut in the middle
        }
        let report = await start(http, host).value
        #expect(host.performed == [clicked])
        #expect(report.actionsPerformed == 1 && report.instructionsReceived == 1)
        let last = try sentRequest(http, 1).content(-1)
        try #require(last.count == 4)
        #expect(resultTexts(last[0]) == [PlannerMessages.ok])
        #expect(resultImages(last[0]) == [FakeHost.base64(1)])
        #expect(isInterrupted(last[1]) && isInterrupted(last[2]))
        #expect(last[3]["text"] as? String == PlannerPrompt.ownerUpdate([words]))
        #expect(host.captures == 1)
    }

    @Test("an action of several events (scroll at a point) is one call: it finishes")
    func wholeCall() async {
        let scroll = ScriptedCall("s1", "scroll", #"{"coordinate":[640,400],"scroll_direction":"down","scroll_amount":3}"#)
        let http = FakeHTTP([PlannerSSE.calls(scroll, enter), PlannerSSE.done()])
        let host = FakeHost()
        host.duringPerform = { action in if case .movePointer = action { host.say(words) } }
        _ = await start(http, host).value
        #expect(host.performed == [.movePointer(x: 720, y: 450), .scroll(.down, amount: 3)])
    }

    @Test("words after an approval in the same batch: the approved action is not run and the approval no longer holds")
    func approvalDropped() async throws {
        let http = FakeHTTP([PlannerSSE.calls(confirmCall(), click), PlannerSSE.done()])
        let host = FakeHost(confirmations: [.approved])
        host.duringConfirm = { host.say("sì fallo") }
        _ = await start(http, host).value
        #expect(host.performed.isEmpty)
        #expect(host.confirmSummaries.count == 1)
        let last = try sentRequest(http, 1).content(-1)
        try #require(last.count == 3)
        #expect(last[0]["is_error"] as? Bool == true)
        #expect(resultTexts(last[0]) == [PlannerMessages.confirmationDropped])
        #expect(isInterrupted(last[1]))
        #expect(last[2]["text"] as? String == PlannerPrompt.ownerUpdate(["sì fallo"]))
    }

    @Test("words after an approval the model already knows about: the update says it no longer holds, once")
    func approvalDroppedLater() async throws {
        let http = FakeHTTP([PlannerSSE.calls(confirmCall()), .open(started), PlannerSSE.calls(click), PlannerSSE.done()])
        let host = FakeHost(confirmations: [.approved])
        let run = start(http, host)
        #expect(await eventually { http.requests.count == 2 && host.waitersActive == 1 })
        host.say("aspetta, guarda prima il prezzo")
        _ = await run.value
        let third = try sentRequest(http, 2).content(-1)
        #expect(resultTexts(third[0]) == [PlannerMessages.confirmationApproved]) // already sent: never altered
        let update = try #require(third.last?["text"] as? String)
        #expect(update == PlannerPrompt.ownerUpdate(["aspetta, guarda prima il prezzo"], approvalDropped: true))
        #expect(update.contains("no longer holds"))
        #expect(PlannerPrompt.ownerUpdate(["x"])?.contains("no longer holds") == false)
    }

    @Test("a wait uses up no approval: words that end it void the approval before it, whether the model knows of it or not")
    func approvalThenWait() async throws {
        for sameBatch in [true, false] {
            let turns = sameBatch
                ? [PlannerSSE.calls(confirmCall(), longWait, click)]
                : [PlannerSSE.calls(confirmCall()), PlannerSSE.calls(longWait, click)]
            let http = FakeHTTP(turns + [PlannerSSE.done()])
            let host = FakeHost(confirmations: [.approved])
            host.duringPerform = { _ in
                host.say("aspetta")
                await untilCancelled()
            }
            _ = await start(http, host).value
            #expect(host.performed == [.wait(ms: 5_000)])
            let last = try sentRequest(http, turns.count).content(-1)
            if sameBatch { #expect(resultTexts(last[0]) == [PlannerMessages.confirmationDropped]) }
            #expect(last.last?["text"] as? String == PlannerPrompt.ownerUpdate(["aspetta"], approvalDropped: !sameBatch))
        }
    }

    @Test("an approval already used by its action is not mentioned again")
    func approvalUsed() async throws {
        let http = FakeHTTP([PlannerSSE.calls(confirmCall(), click), .open(started), PlannerSSE.done()])
        let host = FakeHost(confirmations: [.approved])
        let run = start(http, host)
        #expect(await eventually { http.requests.count == 2 && host.waitersActive == 1 })
        host.say(words)
        _ = await run.value
        #expect(host.performed == [clicked])
        #expect(try sentRequest(http, 2).content(-1).last?["text"] as? String == PlannerPrompt.ownerUpdate([words]))
    }

    @Test("a confirmation being asked is never ended or answered by words: its own answer counts, a denial included")
    func confirmationUntouched() async throws {
        let http = FakeHTTP([PlannerSSE.calls(confirmCall(), click), PlannerSSE.done()])
        let host = FakeHost(confirmations: [.denied])
        host.duringConfirm = {
            host.say("sì fallo")
            try? await Task.sleep(for: .milliseconds(50))
            #expect(!Task.isCancelled)
        }
        _ = await start(http, host).value
        #expect(host.performed.isEmpty)
        let last = try sentRequest(http, 1).content(-1)
        #expect(resultTexts(last[0]) == [PlannerMessages.confirmationDenied])
        #expect(resultTexts(last[1]) == [PlannerMessages.notExecuted])
        #expect(last.last?["text"] as? String == PlannerPrompt.ownerUpdate(["sì fallo"]))
    }

    @Test("a question the model wanted to ask gives way to words that came first")
    func askGivesWay() async throws {
        let ask = ScriptedCall("q1", "ask_user", #"{"question":"Quale volo?"}"#, toolset: nil)
        let http = FakeHTTP([PlannerSSE.calls(click, ask), PlannerSSE.done("Apro Spotify.")])
        let host = FakeHost()
        host.duringPerform = { _ in host.say(words) }
        let report = await start(http, host).value
        #expect(report.ending == .replied)
        #expect(isInterrupted(try sentRequest(http, 1).content(-1)[1]))
    }

    @Test("turns interrupted before anything ran are not idle turns; a stream of speech still meets the host's own limits")
    func streamOfSpeech() async {
        let http = FakeHTTP(PlannerSSE.calls(click, typing))
        let host = FakeHost()
        host.refuseRequestAt = 7
        // Someone speaks every time the planner starts to listen: the first call of a response never runs.
        let talker = Task {
            while !Task.isCancelled {
                if host.wordsLeft.isEmpty { host.say("ancora") }
                await Task.yield()
            }
        }
        let report = await start(http, host).value
        talker.cancel()
        #expect(report.ending == .hostStopped && report.outcome == .stopped(host.refusal))
        #expect(host.waitersActive == 0)
    }

    @Test("every word said at any point is answered or handed back, once")
    func nothingLost() async throws {
        let http = FakeHTTP([.open(started), PlannerSSE.calls(click, longWait, typing), PlannerSSE.done("Fatto."), PlannerSSE.done("Ok.")])
        let host = FakeHost()
        host.duringPerform = { action in
            if action == clicked { host.say("uno") }
        }
        let run = start(http, host)
        #expect(await eventually { host.waitersActive == 1 })
        host.say("zero")
        let report = await run.value
        #expect(report.instructionsReceived == 2 && report.undeliveredInstructions.isEmpty && host.wordsLeft.isEmpty)
        let lastRequest = try SentRequest(try #require(http.requests.last))
        for word in ["zero", "uno"] {
            #expect(lastRequest.texts.filter { $0.contains("<owner_update>\n\(word)\n</owner_update>") }.count == 1, "\(word)")
        }
    }
}

/// A flag shared between a test and the closures it hands to the fakes.
final class LockedFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var isSet: Bool { lock.withLock { value } }
    func set() { lock.withLock { value = true } }
    /// Sets it; true only for the first caller.
    func setFirst() -> Bool {
        lock.withLock {
            defer { value = true }
            return !value
        }
    }
}

@Suite("Change of mind: an action the host held because the owner spoke")
struct ChangeOfMindHeldTests {
    /// The host holds the first action it is given, the words then waiting; the next ones run.
    private func holding(_ said: String? = words, confirmations: [PlannerConfirmation] = [], results: [PlannerActionResult] = [.ownerSpoke]) -> FakeHost {
        let host = FakeHost(results: results, confirmations: confirmations)
        let once = LockedFlag()
        host.onPerform = { _ in if let said, once.setFirst() { host.say(said) } }
        return host
    }

    @Test("it was not performed: nothing counted, the calls after it not run, the words with the next request")
    func notPerformed() async throws {
        let http = FakeHTTP([PlannerSSE.calls(click, typing), PlannerSSE.done("Apro Spotify.")])
        let report = await start(http, holding()).value
        #expect(report.ending == .replied && report.instructionsReceived == 1)
        #expect(report.actionsPerformed == 0 && report.isPureAnswer)
        let last = try sentRequest(http, 1).content(-1)
        try #require(last.count == 3)
        #expect(isInterrupted(last[0]) && isInterrupted(last[1]))
        #expect(resultImages(last[0]).isEmpty)
        #expect(last[2]["text"] as? String == PlannerPrompt.ownerUpdate([words]))
    }

    @Test("open_app the same")
    func openApp() async throws {
        let open = ScriptedCall("o1", "open_app", #"{"name":"Spotify"}"#, toolset: nil)
        let http = FakeHTTP([PlannerSSE.calls(open, click), PlannerSSE.done()])
        let host = holding()
        let report = await start(http, host).value
        #expect(host.performed == [.open(app: "Spotify")] && report.actionsPerformed == 0)
        let last = try sentRequest(http, 1).content(-1)
        #expect(isInterrupted(last[0]) && isInterrupted(last[1]))
        #expect(host.captures == 0)
    }

    @Test("it is not in the log an escalation carries over, nor an empty ending's reason to go on")
    func notLogged() async throws {
        let http = FakeHTTP([PlannerSSE.calls(click), PlannerSSE.done()])
        let host = holding()
        _ = await makePlanner(http, models: PlannerModels(escalateAfterSteps: 1)).runReport(goal: task, host: host, observation: screen())
        #expect(try sentRequest(http, 1).texts.contains { $0.contains("No action has been performed so far.") })

        let quiet = FakeHTTP([PlannerSSE.calls(click), .sse(PlannerSSE.response())])
        let report = await start(quiet, holding()).value
        #expect(report.ending == .endedWithoutReply && report.modelRequests == 2)
    }

    @Test("it is neither a declined action nor one that clears the count of those")
    func denials() async throws {
        let http = FakeHTTP([PlannerSSE.calls(click), PlannerSSE.calls(click), PlannerSSE.calls(click), PlannerSSE.done()])
        let report = await start(http, holding(nil, results: [.denied("no"), .ownerSpoke, .denied("no")])).value
        #expect(report.ending == .twoDenials)
        #expect(http.requests.count == 3)
    }

    @Test("an approval given for it no longer holds, whether the model knows of it or not, words or no words")
    func approval() async throws {
        for (sameBatch, said) in [(true, words), (false, words), (true, nil), (false, nil)] as [(Bool, String?)] {
            let turns = sameBatch ? [PlannerSSE.calls(confirmCall(), click)] : [PlannerSSE.calls(confirmCall()), PlannerSSE.calls(click)]
            let http = FakeHTTP(turns + [PlannerSSE.done()])
            _ = await start(http, holding(said, confirmations: [.approved])).value
            let last = try sentRequest(http, turns.count).content(-1)
            #expect(last.count == (sameBatch ? 2 : 1) + (said == nil ? 0 : 1))
            if sameBatch {
                #expect(resultTexts(last[0]) == [PlannerMessages.confirmationDropped])
                #expect(isInterrupted(last[1]))
            } else {
                #expect(last[0]["is_error"] as? Bool == true)
                #expect(resultTexts(last[0]) == [PlannerMessages.notExecutedApprovalVoid])
                // What the model was already sent is never altered.
                #expect(resultTexts(try sentRequest(http, 2).content(2 * 2)[0]) == [PlannerMessages.confirmationApproved])
            }
            if let said { #expect(last.last?["text"] as? String == PlannerPrompt.ownerUpdate([said])) }
        }
    }

    @Test("an approval used by an action that ran is not called void when the next one is held")
    func usedApproval() async throws {
        let http = FakeHTTP([PlannerSSE.calls(confirmCall(), click, enter), PlannerSSE.done()])
        let host = FakeHost(results: [.performed(.ok), .ownerSpoke], confirmations: [.approved])
        let report = await start(http, host).value
        #expect(report.actionsPerformed == 1)
        let last = try sentRequest(http, 1).content(-1)
        #expect(resultTexts(last[0]) == [PlannerMessages.confirmationApproved])
        #expect(isInterrupted(last[2]))
    }

    @Test("a host that holds every action meets its own limits")
    func bounded() async {
        let http = FakeHTTP(PlannerSSE.calls(click))
        let host = holding(nil, results: Array(repeating: .ownerSpoke, count: 20))
        host.refuseRequestAt = 6
        let report = await start(http, host).value
        #expect(report.ending == .hostStopped && report.actionsPerformed == 0 && http.requests.count == 5)
    }

    @Test("the fresh conversation of an escalation knows of no approval: the host is told to forget its own, once, before the next request")
    func escalationDropsApproval() async throws {
        let http = FakeHTTP([PlannerSSE.calls(confirmCall()), PlannerSSE.calls(click), PlannerSSE.done()])
        let host = FakeHost(confirmations: [.approved])
        _ = await makePlanner(http, models: PlannerModels(escalateAfterSteps: 1)).runReport(goal: task, host: host, observation: screen())
        #expect(host.approvalDrops == [1])
        #expect(try sentRequest(http, 1).texts.allSatisfy { !$0.contains(PlannerMessages.confirmationApproved) })
        await BareHost().dropApproval()
    }
}
