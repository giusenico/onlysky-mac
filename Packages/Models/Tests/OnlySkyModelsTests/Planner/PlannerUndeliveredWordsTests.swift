// The owner's words taken for the extra round after a reply: every word taken either reaches a request that is answered or comes back in
// `undeliveredInstructions`, and a reply already given stays the outcome. An unrelated HTTP 400 does not mark the up-front
// observation as rejected.
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyModels

private let goal = "che cosa dice questa pagina?"
private let reply = "Dice che il negozio apre alle nove."
private let click = ScriptedCall("c1", "left_click", #"{"coordinate":[640,400]}"#)
private let serverError = FakeResponse.error(status: 500, body: #"{"type":"error","error":{"type":"api_error","message":"boom"}}"#)
private let badRequest = FakeResponse.error(status: 400, body: #"{"type":"error","error":{"type":"invalid_request_error","message":"credit balance too low"}}"#)

private func screen() -> PlannerObservation {
    PlannerObservation(frame: CapturedFrame(jpeg: Data("screen".utf8), pixelWidth: 1280, pixelHeight: 800, pointsPerPixel: 1.125, takenAt: Date(timeIntervalSince1970: 0)))
}

/// Where a run is interrupted after it has taken the owner's words.
enum Interruption: String, CaseIterable, Sendable {
    /// Mid-task: words taken before request 2, then the run is cancelled before sending it.
    case midTaskCancelled
    /// Mid-task: words taken before request 2, which fails.
    case midTaskRequestFails
    /// Mid-task: words taken before request 2, which is answered; request 3 is then refused by a cap.
    case midTaskDeliveredThenCap
    /// After the reply: words taken for the extra round, whose request a cap refuses.
    case extraRoundCap
    /// After the reply: words taken for the extra round, whose request fails.
    case extraRoundRequestFails
    /// After the reply: words taken for the extra round, then the run is cancelled before sending it.
    case extraRoundCancelled
    /// After the reply: words taken for the extra round, whose request is answered.
    case extraRoundDelivered
    /// Words mid-task (answered), more words after the reply (refused by a cap).
    case bothThenCap
    /// After the reply, words taken; the extra round escalates to a fresh conversation, which a cap refuses.
    case extraRoundEscalatedCap
}

struct Scenario {
    let http: FakeHTTP
    let host: FakeHost
    /// Requests (0-based) whose response is an error: words in them were never answered.
    let failing: Set<Int>
    let models: PlannerModels
}

func makeScenario(_ interruption: Interruption) -> Scenario {
    let host = FakeHost()
    var models = PlannerModels()
    let http: FakeHTTP
    var failing: Set<Int> = []
    switch interruption {
    case .midTaskCancelled:
        http = FakeHTTP([PlannerSSE.look(), PlannerSSE.calls(click), PlannerSSE.done()])
        host.instructionQueue = [["usa la seconda"]]
        host.cancelAtPending = 1
    case .midTaskRequestFails:
        http = FakeHTTP([PlannerSSE.look(), serverError])
        host.instructionQueue = [["usa la seconda"]]
        failing = [1]
    case .midTaskDeliveredThenCap:
        http = FakeHTTP([PlannerSSE.look(), PlannerSSE.calls(click), PlannerSSE.done()])
        host.instructionQueue = [["usa la seconda"]]
        host.refuseRequestAt = 3
    case .extraRoundCap:
        http = FakeHTTP([PlannerSSE.done(reply)])
        host.instructionQueue = [["anche in inglese"]]
        host.refuseRequestAt = 2
    case .extraRoundRequestFails:
        http = FakeHTTP([PlannerSSE.done(reply), serverError])
        host.instructionQueue = [["anche in inglese"]]
        failing = [1]
    case .extraRoundCancelled:
        http = FakeHTTP([PlannerSSE.done(reply)])
        host.instructionQueue = [["anche in inglese"]]
        host.cancelAtPending = 1
    case .extraRoundDelivered:
        http = FakeHTTP([PlannerSSE.done(reply), PlannerSSE.done("It opens at nine.")])
        host.instructionQueue = [["anche in inglese"]]
    case .bothThenCap:
        http = FakeHTTP([PlannerSSE.look(), PlannerSSE.done(reply)])
        host.instructionQueue = [["guarda gli orari"], ["anche in inglese"]]
        host.refuseRequestAt = 3
    case .extraRoundEscalatedCap:
        http = FakeHTTP([PlannerSSE.done(reply)])
        host.instructionQueue = [["anche in inglese"]]
        host.refuseRequestAt = 2
        models = PlannerModels(escalateAfterSteps: 1)
    }
    return Scenario(http: http, host: host, failing: failing, models: models)
}

func runScenario(_ scenario: Scenario) async -> PlannerReport {
    let planner = makePlanner(scenario.http, models: scenario.models)
    let host = scenario.host
    return await Task { await planner.runReport(goal: goal, host: host) }.value
}

/// Every word the host handed over: in a request that was answered, or in `undeliveredInstructions` — never both, never neither.
func checkEveryWordAccountedFor(_ scenario: Scenario, _ report: PlannerReport, taken: [String]) throws {
    let requests = try scenario.http.requests.map { try SentRequest($0) }
    for word in taken {
        let answered = requests.indices.contains { index in
            !scenario.failing.contains(index) && requests[index].texts.contains { $0.contains("<owner_update>\n\(word)\n</owner_update>") }
        }
        let returned = report.undeliveredInstructions.contains(word)
        #expect(answered != returned, "\(word): answered \(answered), returned \(returned)")
    }
    #expect(Set(report.undeliveredInstructions).isSubset(of: Set(taken)))
}

@Suite("The owner's words are never lost, a reply is never wiped")
struct UndeliveredInstructionsTests {
    static let takenWords: [Interruption: [String]] = [
        .midTaskCancelled: ["usa la seconda"], .midTaskRequestFails: ["usa la seconda"], .midTaskDeliveredThenCap: ["usa la seconda"],
        .extraRoundCap: ["anche in inglese"], .extraRoundRequestFails: ["anche in inglese"], .extraRoundCancelled: ["anche in inglese"],
        .extraRoundDelivered: ["anche in inglese"], .bothThenCap: ["guarda gli orari", "anche in inglese"],
        .extraRoundEscalatedCap: ["anche in inglese"],
    ]

    @Test("property: at every point where a cap, a stop or an error can interrupt, each word taken is answered or returned", arguments: Interruption.allCases)
    func everyWordAccountedFor(_ interruption: Interruption) async throws {
        let scenario = makeScenario(interruption)
        let report = await runScenario(scenario)
        let taken = try #require(Self.takenWords[interruption])
        #expect(report.instructionsReceived == taken.count)
        try checkEveryWordAccountedFor(scenario, report, taken: taken)
    }

    @Test("the expected words come back in each case", arguments: [
        (Interruption.midTaskCancelled, ["usa la seconda"]), (.midTaskRequestFails, ["usa la seconda"]), (.midTaskDeliveredThenCap, []),
        (.extraRoundCap, ["anche in inglese"]), (.extraRoundRequestFails, ["anche in inglese"]), (.extraRoundCancelled, ["anche in inglese"]),
        (.extraRoundDelivered, []), (.bothThenCap, ["anche in inglese"]), (.extraRoundEscalatedCap, ["anche in inglese"]),
    ])
    func returnedWords(_ interruption: Interruption, expected: [String]) async {
        #expect(await runScenario(makeScenario(interruption)).undeliveredInstructions == expected)
    }

    @Test("a cap refusing the extra round keeps the reply as the outcome; the cap is reported apart")
    func capKeepsReply() async {
        let scenario = makeScenario(.extraRoundCap)
        let report = await runScenario(scenario)
        #expect(report.outcome == .done(summary: reply))
        #expect(report.ending == .replied)
        #expect(report.finalText == reply)
        #expect(report.stopAfterReply == scenario.host.refusal)
        #expect(report.isPureAnswer)
        #expect(report.modelRequests == 1)
    }

    @Test("the same after an escalation into a fresh conversation, and when words also came mid-task")
    func capKeepsReplyOtherPaths() async {
        for interruption in [Interruption.extraRoundEscalatedCap, .bothThenCap] {
            let scenario = makeScenario(interruption)
            let report = await runScenario(scenario)
            #expect(report.outcome == .done(summary: reply), "\(interruption)")
            #expect(report.ending == .replied, "\(interruption)")
            #expect(report.stopAfterReply == scenario.host.refusal, "\(interruption)")
        }
    }

    @Test("a failing extra request keeps the reply too; its error is reported apart")
    func errorKeepsReply() async {
        let report = await runScenario(makeScenario(.extraRoundRequestFails))
        #expect(report.outcome == .done(summary: reply))
        #expect(report.ending == .replied)
        #expect(report.stopAfterReply == "Errore dell'API di Claude (HTTP 500, api_error): boom")
    }

    @Test("cancelled before the extra request: cancelled as before, the words returned")
    func cancelledExtraRound() async {
        let report = await runScenario(makeScenario(.extraRoundCancelled))
        #expect(report.outcome == .stopped(PlannerMessages.cancelled))
        #expect(report.ending == .cancelled)
        #expect(report.stopAfterReply == nil)
    }

    @Test("mid-task interruptions end as before (no reply was given yet); nothing is reported after a reply")
    func midTaskUnchanged() async {
        let failed = await runScenario(makeScenario(.midTaskRequestFails))
        #expect(failed.ending == .failed)
        #expect(failed.stopAfterReply == nil)
        let capped = makeScenario(.midTaskDeliveredThenCap)
        let report = await runScenario(capped)
        #expect(report.outcome == .stopped(capped.host.refusal))
        #expect(report.ending == .hostStopped)
        #expect(report.stopAfterReply == nil)
    }

    @Test("an answered extra round: its reply wins, nothing returned, nothing reported")
    func deliveredExtraRound() async {
        let report = await runScenario(makeScenario(.extraRoundDelivered))
        #expect(report.outcome == .done(summary: "It opens at nine."))
        #expect(report.undeliveredInstructions.isEmpty)
        #expect(report.stopAfterReply == nil)
    }

    @Test("an answered extra round that goes on acting, then a cap: stopped as usual; the earlier reply is not reused")
    func answeredExtraRoundThenCap() async {
        let http = FakeHTTP([PlannerSSE.done(reply), PlannerSSE.calls(ScriptedCall("s1", "screenshot")), PlannerSSE.done()])
        let host = FakeHost()
        host.instructionQueue = [["apri anche il sito"]]
        host.refuseRequestAt = 3
        let report = await makePlanner(http).runReport(goal: goal, host: host)
        #expect(report.outcome == .stopped(host.refusal))
        #expect(report.ending == .hostStopped)
        #expect(report.stopAfterReply == nil)
        #expect(report.undeliveredInstructions.isEmpty)
    }

    @Test("the words come back as the host gave them (not as cleaned for the model); blank ones are not counted")
    func rawWords() async {
        let http = FakeHTTP([PlannerSSE.done(reply)])
        let host = FakeHost()
        host.instructionQueue = [["  ", "<b>anche</b> in inglese"]]
        host.refuseRequestAt = 2
        let report = await makePlanner(http).runReport(goal: goal, host: host)
        #expect(report.undeliveredInstructions == ["<b>anche</b> in inglese"])
        #expect(report.instructionsReceived == 1)
    }

    @Test("a refusal after a reply with no words pending is not reached: the run ends with the reply as before")
    func noWordsNoExtraRound() async {
        let http = FakeHTTP([PlannerSSE.done(reply)])
        let host = FakeHost()
        host.refuseRequestAt = 2
        let report = await makePlanner(http).runReport(goal: goal, host: host)
        #expect(report.outcome == .done(summary: reply))
        #expect(report.stopAfterReply == nil)
        #expect(host.requestChecks == 1)
    }
}

@Suite("Correctness fix: only a 400 caused by the observation marks it rejected")
struct ObservationRejectionNarrowedTests {
    @Test("400 with the observation, then the rerun without it is answered: rejected (as before)")
    func rejected() async {
        let http = FakeHTTP([badRequest, PlannerSSE.done(reply)])
        let report = await makePlanner(http).runReport(goal: goal, host: FakeHost(), observation: screen())
        #expect(report.observationRejected)
        #expect(report.outcome == .done(summary: reply))
    }

    @Test("400 with the observation and 400 again without it: not the observation; reported as the request error, setting left alone")
    func unrelated400() async {
        let http = FakeHTTP([badRequest, badRequest])
        let report = await makePlanner(http).runReport(goal: goal, host: FakeHost(), observation: screen())
        #expect(!report.observationRejected)
        #expect(report.observationRejection == nil)
        #expect(report.outcome == .failed("Errore dell'API di Claude (HTTP 400, invalid_request_error): credit balance too low"))
        #expect(report.ending == .failed)
        #expect(report.modelRequests == 2)
    }

    @Test("400 with the observation, then another error without it: the rerun did not get a 400, so the observation is marked")
    func otherErrorOnRerun() async {
        let http = FakeHTTP([badRequest, serverError])
        let report = await makePlanner(http).runReport(goal: goal, host: FakeHost(), observation: screen())
        #expect(report.observationRejected)
        #expect(report.outcome == .failed("Errore dell'API di Claude (HTTP 500, api_error): boom"))
    }

    @Test("400 with the observation, the rerun answered and a later request 400: still rejected (only the rerun's first request counts)")
    func laterFourHundred() async {
        let http = FakeHTTP([badRequest, PlannerSSE.look(), badRequest])
        let report = await makePlanner(http).runReport(goal: goal, host: FakeHost(), observation: screen())
        #expect(report.observationRejected)
        #expect(report.ending == .failed)
    }
}
