// Claude cannot be reached for a while in the middle of a task: a request that came to nothing goes out again, never one of
// whose response something was run.
import Foundation
import OnlySkyContract
import Synchronization
import Testing
@testable import OnlySkyModels

private let model = "claude-sonnet-5-6"
private let started = SSE.messageStart(model: model, input: 700)
private let click = PlannerSSE.calls(ScriptedCall("c1", "left_click", #"{"coordinate":[640,400]}"#))
private let clicked = Action.clickPoint(x: 720, y: 450)
private let lost = URLError(.networkConnectionLost)

private func cut(after text: String) -> FakeResponse { FakeResponse(chunks: [Data(text.utf8)], endError: lost) }

/// The waits a run asked for, which end at once unless `during` does something else.
private final class Waits: Sendable {
    private let log = Mutex<[TimeInterval]>([])
    private let during: @Sendable (Int) async throws -> Void
    init(during: @escaping @Sendable (Int) async throws -> Void = { _ in }) { self.during = during }
    var all: [TimeInterval] { log.withLock { $0 } }
    func wait(_ seconds: TimeInterval) async throws {
        let number = log.withLock { log in
            log.append(seconds)
            return log.count
        }
        try await during(number)
    }
}

/// Two clicks done, then `outage`, then a reply.
private func run(_ outage: [FakeResponse], _ host: FakeHost, _ waits: Waits, _ http: FakeHTTP? = nil) async -> (PlannerReport, FakeHTTP) {
    let http = http ?? FakeHTTP([PlannerSSE.look(), click, click] + outage + [PlannerSSE.done("Fatto.")])
    let planner = ComputerUsePlanner(
        client: ClaudeClient(keyProvider: { testKey }, http: http), outageDelays: ComputerUsePlanner.usualOutageDelays, wait: { try await waits.wait($0) }
    )
    return (await planner.runReport(goal: "compila il modulo", host: host), http)
}

@Suite("Claude cannot be reached in the middle of a task")
struct PlannerOutageTests {
    enum Outage: String, CaseIterable, Sendable {
        case overloaded, offline, serverError, tooMany, cutWhileThinking, cutInItsWords, cutInACall, endedEarly
        var response: FakeResponse {
            switch self {
            case .overloaded: .error(status: 529)
            case .offline: FakeResponse(sendError: URLError(.notConnectedToInternet))
            case .serverError: .error(status: 503)
            case .tooMany: .error(status: 429)
            case .cutWhileThinking: cut(after: started + SSE.thinkingBlockStart() + SSE.thinkingDelta())
            case .cutInItsWords: cut(after: started + SSE.textBlockStart() + SSE.textDelta("Ora premo"))
            case .cutInACall: cut(after: started + SSE.toolUseStart(id: "half", name: "type", index: 0) + SSE.inputJSONDelta(#"{"te"#, index: 0))
            case .endedEarly: .sse(started + SSE.textBlockStart() + SSE.textDelta("Ora"))
            }
        }
    }

    @Test("It passes: the same request goes out again and the task goes on, with nothing done twice", arguments: Outage.allCases)
    func goesOn(outage: Outage) async throws {
        let (host, waits) = (FakeHost(), Waits())
        let (report, http) = await run([outage.response, outage.response, outage.response], host, waits)
        #expect(report.outcome == .done(summary: "Fatto.") && report.ending == .replied)
        #expect(host.performed == [clicked, clicked] && report.actionsPerformed == 2)
        #expect(waits.all == [2, 5, 10])
        #expect(host.away == [true, false])
        let bodies = http.requests.suffix(4).map(\.httpBody)
        #expect(bodies.allSatisfy { $0 == bodies.first })
        #expect(host.requestChecks == http.requests.count)
    }

    @Test("It lasts: the run ends, says why, and can be taken up again")
    func lasts() async {
        let (host, waits) = (FakeHost(), Waits())
        let (report, http) = await run(Array(repeating: .error(status: 529), count: 9), host, waits)
        #expect(report.outcome == .failed("Claude è sovraccarico in questo momento: riprova tra poco.") && report.ending == .unreachable)
        #expect(waits.all == [2, 5, 10, 20] && http.requests.count == 8)
        #expect(host.performed.count == 2 && host.away == [true])
    }

    @Test("Another outage later has its own waits")
    func again() async {
        let (host, waits) = (FakeHost(), Waits())
        let busy = FakeResponse.error(status: 529)
        let (report, _) = await run([busy, busy, click, busy], host, waits)
        #expect(report.ending == .replied && waits.all == [2, 5, 2] && host.away == [true, false, true, false])
    }

    @Test("A stop ends the wait at once: nothing more is sent")
    func stopped() async {
        let host = FakeHost()
        let waits = Waits { _ in
            withUnsafeCurrentTask { $0?.cancel() }
            try await Task.sleep(for: .seconds(60))
        }
        let (report, http) = await run([.error(status: 529)], host, waits)
        #expect(report.ending == .cancelled && http.requests.count == 4 && waits.all == [2])
    }

    @Test("What the owner says meanwhile goes with the next request")
    func words() async throws {
        let host = FakeHost()
        let waits = Waits { number in if number == 2 { host.say("no, solo il nome") } }
        let (report, http) = await run([.error(status: 529), .error(status: 529)], host, waits)
        #expect(report.ending == .replied && report.instructionsReceived == 1 && report.undeliveredInstructions.isEmpty)
        let sent = http.requests.compactMap { $0.httpBody.map { String(decoding: $0, as: UTF8.self) } }
        #expect(sent.map { $0.contains("no, solo il nome") } == [false, false, false, false, false, true])
    }

    @Test("The host's limits are asked before it goes out again")
    func limit() async {
        let (host, waits) = (FakeHost(), Waits())
        host.refuseRequestAt = 5
        let (report, http) = await run([.error(status: 529)], host, waits)
        #expect(report.ending == .hostStopped && http.requests.count == 4)
    }

    @Test("Never once a call of that response was run")
    func ran() async {
        let (host, waits) = (FakeHost(), Waits())
        let half = FakeResponse.open(started + PlannerSSE.toolUse(ScriptedCall("c2", "left_click", #"{"coordinate":[640,400]}"#), index: 0))
        let http = FakeHTTP([PlannerSSE.look(), click, click, half, PlannerSSE.done("Fatto.")])
        // Broken off once its click has begun: before that nothing of it would run, and it would go out again.
        host.onPerform = { [weak host] _ in if host?.performed.count == 3 { http.finish() } }
        let (report, _) = await run([], host, waits, http)
        #expect(report.ending == .failed && http.requests.count == 4 && waits.all.isEmpty)
        #expect(host.performed.count == 3)
    }

    @Test("Nor for what waiting does not mend", arguments: [
        FakeResponse.error(status: 401), .error(status: 400), .error(status: 429, headers: ["retry-after": "600"]),
    ])
    func hopeless(response: FakeResponse) async {
        let (host, waits) = (FakeHost(), Waits())
        let (report, http) = await run([response], host, waits)
        #expect(report.ending == .failed && http.requests.count == 4 && waits.all.isEmpty && host.away.isEmpty)
    }

    @Test("A longer wait asked by the server is kept to")
    func retryAfter() async {
        let (host, waits) = (FakeHost(), Waits())
        _ = await run([.error(status: 429, headers: ["retry-after": "15"])], host, waits)
        #expect(waits.all == [15])
    }
}
