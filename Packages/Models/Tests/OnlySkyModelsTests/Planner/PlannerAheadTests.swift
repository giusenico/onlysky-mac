// The planner's first request sent before the run starts. Nothing of its response is used until a run takes it, and only a
// run whose own first request is the very same one does.
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyModels

private let goal = "cerca un volo per Lisbona"
private let click = ScriptedCall("c1", "left_click", #"{"coordinate":[640,400]}"#)
private let done = PlannerSSE.done("Fatto.")

private func screen(_ name: String = "screen") -> PlannerObservation {
    PlannerObservation(frame: CapturedFrame(
        jpeg: Data(name.utf8), pixelWidth: 1280, pixelHeight: 800, pointsPerPixel: 1.125, takenAt: Date(timeIntervalSince1970: 0)
    ), screenText: "App: «Note»")
}

private func soon(_ condition: @Sendable () -> Bool) async -> Bool {
    for _ in 0..<400 {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(5))
    }
    return condition()
}

@Suite("The planner's first request, sent ahead")
struct PlannerAheadTests {
    @Test("A run with the same request takes the response: asked once, and nothing acts before the run", arguments: [PlannerMode.act, .guide])
    func taken(mode: PlannerMode) async throws {
        let calls = mode == .act ? [click] : [ScriptedCall("p1", "point_at", #"{"x":640,"y":400,"note":"Qui"}"#, toolset: nil)]
        let http = FakeHTTP([.sse(PlannerSSE.response(calls: calls)), done])
        let (host, usage) = (FakeHost(), UsageRecorder())
        let planner = makePlanner(http, usage: usage)
        var observation = screen()
        observation.ahead = planner.askAhead(
            goal: goal, startEscalated: false, context: "nota", alreadyDone: nil, observation: observation, mode: mode
        )
        #expect(await soon { usage.usages.count == 1 })
        #expect(http.requests.count == 1 && host.performed.isEmpty)

        let report = await planner.runReport(goal: goal, host: host, context: "nota", observation: observation, mode: mode)
        #expect(report.outcome == .done(summary: "Fatto.") && report.modelRequests == 2)
        #expect(http.requests.count == 2 && usage.usages.count == 2)
        #expect(host.performed.count == (mode == .act ? 1 : 0) && report.pointsShown == (mode == .act ? 0 : 1))
    }

    @Test("What is sent ahead is byte for byte what the run would send")
    func sameBytes() async throws {
        let (first, second) = (FakeHTTP([done]), FakeHTTP([done]))
        let ahead = makePlanner(first).askAhead(
            goal: goal, startEscalated: true, context: nil, alreadyDone: "aperto Firefox", observation: screen(), mode: .act
        )
        #expect(await soon { first.requests.count == 1 })
        _ = await makePlanner(second).runReport(
            goal: goal, host: FakeHost(), startEscalated: true, context: nil, alreadyDone: "aperto Firefox", observation: screen(), mode: .act
        )
        #expect(first.requests.first?.httpBody == second.requests.first?.httpBody)
        ahead?.cancel()
    }

    @Test("Another goal, note, work done or model: the run asks for itself and the other is cancelled", arguments: ["goal", "context", "done", "model"])
    func notTheSame(what: String) async throws {
        let http = FakeHTTP([.open(SSE.messageStart(model: "claude-sonnet-5-6", input: 700)), done])
        let (host, usage) = (FakeHost(), UsageRecorder())
        let planner = makePlanner(http, usage: usage)
        var observation = screen()
        observation.ahead = planner.askAhead(
            goal: goal, startEscalated: false, context: nil, alreadyDone: nil, observation: observation, mode: .act
        )
        #expect(await soon { http.openCount == 1 })
        let report = await planner.runReport(
            goal: what == "goal" ? "altro" : goal, host: host, startEscalated: what == "model", context: what == "context" ? "nota" : nil,
            alreadyDone: what == "done" ? "aperto Firefox" : nil, observation: observation, mode: .act
        )
        #expect(report.outcome == .done(summary: "Fatto."))
        #expect(http.requests.count == 2)
        #expect(await soon { http.cancelledBodies == 1 && usage.usages.count == 2 })
    }

    @Test("Never taken: cancelled when let go or stopped, and what it used is counted", arguments: [true, false])
    func neverTaken(stopped: Bool) async throws {
        let http = FakeHTTP([.open(SSE.messageStart(model: "claude-sonnet-5-6", input: 700))])
        let usage = UsageRecorder()
        var ahead = makePlanner(http, usage: usage).askAhead(
            goal: goal, startEscalated: false, context: nil, alreadyDone: nil, observation: screen(), mode: .act
        )
        #expect(ahead != nil)
        #expect(await soon { http.openCount == 1 })
        if stopped { ahead?.cancel() } else { ahead = nil }
        #expect(await soon { http.cancelledBodies == 1 && usage.usages.map(\.inputTokens) == [700] })
        _ = ahead
    }

    @Test("The owner speaks before the run starts: their words change the request, which is sent again whole")
    func words() async throws {
        let http = FakeHTTP([.sse(PlannerSSE.response(calls: [click])), done])
        let host = FakeHost()
        let planner = makePlanner(http)
        var observation = screen()
        observation.ahead = planner.askAhead(goal: goal, startEscalated: false, context: nil, alreadyDone: nil, observation: observation, mode: .act)
        // On a busy Mac the run would otherwise come first and take the first answer.
        #expect(await soon { http.requests.count == 1 })
        host.say("anzi, per Porto")
        let report = await planner.runReport(goal: goal, host: host, observation: observation)
        #expect(report.outcome == .done(summary: "Fatto.") && host.performed.isEmpty)
        #expect(http.requests.count == 2 && bodyString(http.requests[1]).contains("anzi, per Porto"))
    }

    @Test("Refused with a 400: the run starts again once without the screen, as when it asks for itself")
    func refused() async throws {
        let http = FakeHTTP([.error(status: 400, body: #"{"type":"error","error":{"type":"invalid_request_error","message":"no"}}"#), done])
        let planner = makePlanner(http)
        var observation = screen()
        observation.ahead = planner.askAhead(goal: goal, startEscalated: false, context: nil, alreadyDone: nil, observation: observation, mode: .act)
        let report = await planner.runReport(goal: goal, host: FakeHost(), observation: observation)
        #expect(report.outcome == .done(summary: "Fatto.") && report.observationRejection != nil && http.requests.count == 2)
    }

    @Test("A frame that cannot be sent asks nothing")
    func unusable() {
        let http = FakeHTTP([done])
        let empty = PlannerObservation(frame: CapturedFrame(jpeg: Data(), pixelWidth: 0, pixelHeight: 0, pointsPerPixel: 1, takenAt: Date()))
        #expect(makePlanner(http).askAhead(goal: goal, startEscalated: false, context: nil, alreadyDone: nil, observation: empty, mode: .act) == nil)
        #expect(http.requests.isEmpty)
    }
}
