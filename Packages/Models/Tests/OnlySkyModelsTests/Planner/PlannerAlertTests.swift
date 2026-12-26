// `set_alert`: the user's «quando…» as a check the Mac does alone. As the last call it ends the run with the Mac's own line, and no further request.
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyModels

private let task = "quando finisce la build apri il sito"
private func alert(_ input: String, _ id: String = "a1") -> ScriptedCall { ScriptedCall(id, "set_alert", input, toolset: nil) }
private let build = alert(#"{"kind":"text_appears","app":"Xcode","text":"Build Succeeded","then":"act"}"#)

private func text(_ result: PlannerBatch.Result, _ index: Int = 0) -> (text: String, isError: Bool)? {
    guard case .results(let blocks, _, _) = result, blocks.indices.contains(index),
          case .toolResult(_, _, let content, let isError) = blocks[index], case .text(let text)? = content.first else { return nil }
    return (text, isError)
}

@Suite("Vision planner: set_alert")
struct PlannerAlertTests {
    @Test("Offered in both modes, the same tool; the prompt says when to wait and when to leave an alert")
    func definition() throws {
        let tools = try [PlannerPrompt.tools, PlannerPrompt.guideTools].map { list in try #require(list.first { $0["name"] == "set_alert" }) }
        #expect(tools[0] == tools[1])
        #expect(tools[0]["input_schema"]?["required"] == ["kind", "then"])
        #expect(PlannerPrompt.system.contains("set_alert"))
        #expect(PlannerPrompt.guideSystem.contains("set_alert"))
    }

    @Test("every kind reaches the host as it was meant", arguments: [
        (#"{"kind":"text_appears","app":"Xcode","text":" Build\nSucceeded ","then":"act"}"#, PlannerAlert(.textAppears("Build Succeeded", app: "Xcode"), acts: true)),
        (#"{"kind":"text_disappears","app":"Safari","text":"Scaricamento","then":"tell"}"#, PlannerAlert(.textDisappears("Scaricamento", app: "Safari"))),
        (#"{"kind":"app_opens","app":"Zoom","then":"tell"}"#, PlannerAlert(.appOpens("Zoom"))),
        (#"{"kind":"app_quits","app":"Zoom","then":"act"}"#, PlannerAlert(.appQuits("Zoom"), acts: true)),
        (#"{"kind":"download_finishes","then":"tell"}"#, PlannerAlert(.downloadFinishes(nil))),
        (#"{"kind":"download_finishes","text":"film","then":"tell"}"#, PlannerAlert(.downloadFinishes("film"))),
        (#"{"kind":"time","seconds":600,"then":"tell"}"#, PlannerAlert(.after(seconds: 600))),
        (#"{"kind":"time","at":"17:05","day":"today","then":"act"}"#, PlannerAlert(.at(hour: 17, minute: 5), acts: true)),
        (#"{"kind":"time","at":"09:00","day":"tomorrow","then":"tell"}"#, PlannerAlert(.at(hour: 9, minute: 0, isTomorrow: true))),
        (#"{"kind":"sound","sound":"clap","then":"act"}"#, PlannerAlert(.sound("clap"), acts: true)),
        (#"{"kind":"screen","text":"The render is finished","then":"tell"}"#, PlannerAlert(.screen("The render is finished", app: nil))),
    ])
    func kinds(_ input: String, _ expected: PlannerAlert) async {
        let host = FakeHost()
        _ = await runWhole([alert(input)], host)
        #expect(host.alerts == [expected])
    }

    @Test("what is missing is said, and nothing reaches the host", arguments: [
        "{}", #"{"kind":"text_appears","app":"Xcode","then":"tell"}"#, #"{"kind":"text_appears","text":"Fatto","then":"tell"}"#, #"{"kind":"app_opens","app":"/bin/sh","then":"tell"}"#,
        #"{"kind":"time","then":"tell"}"#, #"{"kind":"time","seconds":0,"then":"tell"}"#, #"{"kind":"time","seconds":1e30,"then":"tell"}"#, #"{"kind":"time","at":"25:00","day":"today","then":"tell"}"#,
        #"{"kind":"time","at":"17:05","then":"tell"}"#, #"{"kind":"time","at":"17:05","day":"monday","then":"tell"}"#,
        #"{"kind":"sound","sound":"thunder","then":"tell"}"#, #"{"kind":"app_opens","app":"Zoom"}"#, #"{"kind":"email","then":"tell"}"#,
    ])
    func invalid(_ input: String) async throws {
        let host = FakeHost()
        let answer = try #require(text(await runWhole([alert(input)], host)))
        #expect(answer.isError && host.alerts.isEmpty)
    }

    @Test("the last call: the run is over with the Mac's line, and no other request is made")
    func endsTheRun() async throws {
        let http = FakeHTTP([PlannerSSE.calls(build), PlannerSSE.done("Non dovrebbe servire.")])
        let host = FakeHost()
        host.alertAnswer = .set(line: "Quando compare «Build Succeeded» in Xcode, faccio quello che hai chiesto.", isAlreadySo: false)
        let report = await makePlanner(http).runReport(goal: task, host: host)
        #expect(report.outcome == .done(summary: "Quando compare «Build Succeeded» in Xcode, faccio quello che hai chiesto."))
        #expect(report.ending == .replied)
        #expect(http.requests.count == 1)
        #expect(host.captures == 0 && host.performed.isEmpty)
    }

    @Test("two in one response: both lines; one followed by other work: the work goes on")
    func others() async throws {
        let host = FakeHost()
        host.alertAnswer = .set(line: "Ti avviso.", isAlreadySo: false)
        let two = await runWhole([build, alert(#"{"kind":"app_quits","app":"Zoom","then":"tell"}"#, "a2")], host)
        guard case .finished(.done(let summary), .replied) = two else { return #expect(Bool(false)) }
        #expect(summary == "Ti avviso. Ti avviso.")

        let result = await runWhole([build, ScriptedCall("o1", "open_app", #"{"name":"Claude"}"#, toolset: nil)], host)
        #expect(try #require(text(result)).text.contains("Ti avviso."))
        #expect(host.performed == [.open(app: "Claude")])
    }

    @Test("after an action of the same response it still ends the run")
    func afterAnAction() async {
        let host = FakeHost()
        host.alertAnswer = .set(line: "Ti avviso.", isAlreadySo: false)
        let result = await runWhole([ScriptedCall("o1", "open_app", #"{"name":"Claude"}"#, toolset: nil), build], host)
        guard case .finished(.done(summary: "Ti avviso."), .replied) = result else { return #expect(Bool(false)) }
        #expect(host.performed == [.open(app: "Claude")])
    }

    @Test("not when something before it failed, nor when the user has just said something else")
    func notOver() async throws {
        let host = FakeHost(results: [.performed(.failed("no"))])
        host.alertAnswer = .set(line: "Ti avviso.", isAlreadySo: false)
        let failed = await runWhole([ScriptedCall("c1", "left_click", #"{"coordinate":[640,400]}"#), build], host)
        guard case .results = failed else { return #expect(Bool(false)) }
        #expect(host.alerts.isEmpty)

        let spoken = FakeHost()
        spoken.alertAnswer = .set(line: "Ti avviso.", isAlreadySo: false)
        spoken.duringAlert = { [weak spoken] in spoken?.say("anzi no, il terminale") }
        let result = await runWhole([build], spoken)
        guard case .results(_, _, let interrupted) = result else { return #expect(Bool(false)) }
        #expect(interrupted)
    }

    @Test("already so: the model hears of it, to tell the user")
    func alreadySo() async throws {
        let host = FakeHost()
        host.alertAnswer = .set(line: "Ti avviso.", isAlreadySo: true)
        let answer = try #require(text(await runWhole([build], host)))
        #expect(!answer.isError)
        #expect(answer.text.contains("è già così") || answer.text.contains("already so"))
    }

    @Test("a refusal is an error the model can read, and it stops nothing", arguments: [
        PlannerAlertRefusal.notAsked, .tooMany(5), .nested, .unknownApp("Pippo"), .offLimitsApp, .unreadable("Pippo"), .notThere, .downloadsClosed, .notListening, .notToday, .noLooks, .unavailable,
    ])
    func refused(_ refusal: PlannerAlertRefusal) async throws {
        let host = FakeHost()
        host.alertAnswer = .refused(refusal)
        let result = await runWhole([build, ScriptedCall("o1", "open_app", #"{"name":"Claude"}"#, toolset: nil)], host)
        let answer = try #require(text(result))
        #expect(answer.isError && answer.text == PlannerMessages.alertRefused(refusal))
        #expect(host.performed == [.open(app: "Claude")])
    }
}
