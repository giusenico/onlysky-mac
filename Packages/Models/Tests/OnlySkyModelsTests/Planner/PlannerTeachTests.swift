// Showing and teaching in act mode: the planner that operates the Mac can also point at a control and wait for the
// owner to do the step (Guida's own tools), and go on acting in the same run when they say «fallo tu».
import CoreGraphics
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyModels

private let goal = "insegnami a mettere la modalità scura"

private func screen() -> PlannerObservation {
    PlannerObservation(frame: CapturedFrame(
        jpeg: Data("screen".utf8), pixelWidth: 1280, pixelHeight: 800, pointsPerPixel: 1, takenAt: Date(timeIntervalSince1970: 0)
    ))
}

private func point(_ id: String = "p1", x: Int = 100, y: Int = 50) -> ScriptedCall {
    ScriptedCall(id, "point_at", #"{"x":\#(x),"y":\#(y),"note":"Clicca qui"}"#, toolset: nil)
}

private func waitUser(_ id: String = "w1") -> ScriptedCall { ScriptedCall(id, "wait_for_user", "{}", toolset: nil) }

private func click(_ id: String = "c1") -> ScriptedCall { ScriptedCall(id, "left_click", #"{"coordinate":[10,20]}"#) }

private func confirm(_ id: String = "k1") -> ScriptedCall {
    ScriptedCall(id, "request_confirmation", #"{"summary":"Sto per inviare il messaggio."}"#, toolset: nil)
}

private func act(_ http: FakeHTTP, _ host: FakeHost, models: PlannerModels = .init()) async -> PlannerReport {
    await makePlanner(http, models: models).runReport(goal: goal, host: host, observation: screen())
}

@Suite("Teaching in act mode")
struct PlannerTeachTests {
    @Test("a step: the mark, the wait, a fresh screenshot once the owner has done it, and the reply; nothing is performed")
    func step() async throws {
        let http = FakeHTTP([PlannerSSE.calls(point(), waitUser()), PlannerSSE.done("Ecco: ora scegli «Aspetto».")])
        let host = FakeHost(pointsPerPixel: 1)
        let report = await act(http, host)
        #expect(host.points == [FakeHost.ShownPoint(point: CGPoint(x: 100, y: 50), note: "Clicca qui")])
        #expect(host.events == ["point", "wait", "capture"])
        #expect(host.performed.isEmpty)
        let results = try sentRequest(http, 1).content(-1)
        try #require(results.count == 2)
        #expect(resultTexts(results[0]) == [PlannerMessages.pointShown])
        #expect(resultTexts(results[1]) == [PlannerMessages.userActed])
        #expect(resultImages(results[1]) == [FakeHost.base64(1)])
        #expect(report.mode == .act && report.ending == .replied)
        #expect(report.pointsShown == 1 && report.actionsPerformed == 0)
    }

    @Test("«dov'è …»: it points and answers, without a click")
    func onlyWhere() async {
        let http = FakeHTTP([PlannerSSE.calls(point()), PlannerSSE.done("È qui, in alto a destra.")])
        let host = FakeHost(pointsPerPixel: 1)
        let report = await act(http, host)
        #expect(host.points.count == 1 && host.performed.isEmpty && host.waitsForUser == 0)
        #expect(report.finalText == "È qui, in alto a destra.")
        #expect(!report.isPureAnswer)
    }

    @Test("«fallo tu» while it waits: the words reach the model, and it goes on acting in the same run")
    func handedOver() async throws {
        let http = FakeHTTP([PlannerSSE.calls(point(), waitUser()), PlannerSSE.calls(click()), PlannerSSE.done()])
        let host = FakeHost(pointsPerPixel: 1)
        host.instructionQueue = [[], ["fallo tu"]]
        let report = await act(http, host)
        #expect(try sentRequest(http, 1).content(-1).last?["text"] as? String == PlannerPrompt.ownerUpdate(["fallo tu"]))
        #expect(host.performed.count == 1)
        #expect(report.actionsPerformed == 1 && report.pointsShown == 1 && report.instructionsReceived == 1)
    }

    @Test("two unanswered waits in a row end the run; an action of its own in between starts the count again")
    func timeouts() async {
        let twice = FakeHTTP([PlannerSSE.calls(waitUser()), PlannerSSE.calls(waitUser()), PlannerSSE.done()])
        let report = await act(twice, FakeHost(waits: [.timedOut, .timedOut]))
        #expect(report.outcome == .stopped(PlannerMessages.guidanceNoResponse) && report.ending == .hostStopped)
        let between = FakeHTTP([PlannerSSE.calls(waitUser()), PlannerSSE.calls(click()), PlannerSSE.calls(waitUser()), PlannerSSE.done("Fine.")])
        #expect(await act(between, FakeHost(waits: [.timedOut, .timedOut])).ending == .replied)
    }

    @Test("a mark chosen before an action of the same response changed the screen is refused: it would point at the wrong place")
    func staleMark() async throws {
        let http = FakeHTTP([PlannerSSE.calls(click(), point(), waitUser()), PlannerSSE.done()])
        let host = FakeHost(pointsPerPixel: 1)
        _ = await act(http, host)
        #expect(host.performed.count == 1 && host.points.isEmpty && host.waitsForUser == 0)
        let results = try sentRequest(http, 1).content(-1)
        try #require(results.count == 3)
        #expect(resultTexts(results[1]) == [PlannerMessages.markAfterAction])
        #expect(resultImages(results[0]).count == 1) // the screen as it is now, for the next mark
    }

    @Test("an approval nobody used does not outlive the owner's own step: dropped, in this response or from an earlier one")
    func approvalVoid() async throws {
        let same = FakeHTTP([PlannerSSE.calls(confirm(), waitUser()), PlannerSSE.done()])
        let host = FakeHost(confirmations: [.approved])
        _ = await act(same, host)
        #expect(host.approvalDrops.count == 1)
        #expect(resultTexts(try sentRequest(same, 1).content(-1)[1]) == [PlannerMessages.userActed + PlannerMessages.approvalGone])

        let earlier = FakeHTTP([PlannerSSE.calls(confirm()), PlannerSSE.calls(waitUser()), PlannerSSE.done()])
        let other = FakeHost(confirmations: [.approved])
        _ = await act(earlier, other)
        #expect(other.approvalDrops.count == 1)
        #expect(resultTexts(try sentRequest(earlier, 2).content(-1)[0]) == [PlannerMessages.userActed + PlannerMessages.approvalGone])
    }

    @Test("the prompt says when: only if the owner asks to be shown or taught, otherwise act; the tools say it too")
    func prompt() throws {
        let system = PlannerPrompt.system
        for line in [
            "Showing, teaching and marking", "«insegnami a …»", "«Fallo tu»", "do not wait again", "Click nothing", "Otherwise act.",
            "app's own formatting or drawing",
        ] {
            #expect(system.contains(line), "\(line)")
        }
        for name in ["point_at", "wait_for_user"] {
            let tool = try #require(PlannerPrompt.tools.first { $0["name"]?.stringValue == name })
            let guided = try #require(PlannerPrompt.guideTools.first { $0["name"]?.stringValue == name })
            #expect(tool["description"]?.stringValue?.contains("Only when the user asks to be shown") == true)
            #expect(guided["description"]?.stringValue?.contains("Only when") == false)
            #expect(tool["input_schema"] == guided["input_schema"])
        }
    }
}
