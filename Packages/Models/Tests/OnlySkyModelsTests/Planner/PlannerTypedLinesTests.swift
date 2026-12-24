// A `type` of several lines: the host gets, one by one, the very actions of separate type and key calls; whatever
// stops it in the middle stops the rest of it, and the model is told how far the text got.
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyModels

private let recipe = ScriptedCall("t1", "type", #"{"text":"uova\npepe\nguanciale"}"#)
private let click = ScriptedCall("c1", "left_click", #"{"coordinate":[640,400]}"#)
private let save = ScriptedCall("k9", "key", #"{"text":"cmd+s"}"#)
private let enter = Action.key(KeyChord(modifiers: [], key: "return"))
private func line(_ text: String) -> Action { .type(element: nil, text: text) }
private let wholeRecipe = [line("uova"), enter, line("pepe"), enter, line("guanciale")]

private func screen() -> PlannerObservation {
    PlannerObservation(frame: CapturedFrame(
        jpeg: Data("screen".utf8), pixelWidth: 1280, pixelHeight: 800, pointsPerPixel: 1.125, takenAt: Date(timeIntervalSince1970: 0)
    ))
}

/// One response with `calls`, then a reply; the results the model was sent for them.
private func results(_ calls: [ScriptedCall], _ host: FakeHost) async throws -> [[String: Any]] {
    let http = FakeHTTP([PlannerSSE.calls(calls), PlannerSSE.done()])
    _ = await makePlanner(http).runReport(goal: "scrivi una ricetta", host: host, observation: screen())
    return try sentRequest(http, 1).content(-1)
}

@Suite("Vision planner: a text on several lines in one type")
struct PlannerTypedLinesTests {
    @Test("the host sees exactly what separate calls would give it: same actions, same announced next ones (said to be of one text), no text with a break")
    func sameAsSeparateCalls() async throws {
        let one = FakeHost(), many = FakeHost()
        await runWhole([click, recipe, save], one)
        let separate = [
            click, ScriptedCall("a", "type", #"{"text":"uova"}"#), ScriptedCall("b", "key", #"{"text":"Return"}"#),
            ScriptedCall("c", "type", #"{"text":"pepe"}"#), ScriptedCall("d", "key", #"{"text":"Return"}"#),
            ScriptedCall("e", "type", #"{"text":"guanciale"}"#), save,
        ]
        await runWhole(separate, many)
        #expect(one.performed == many.performed)
        #expect(one.nexts.map { if case .sameText(let action) = $0 { .action(action) } else { $0 } } == many.nexts)
        #expect(one.nexts.map { if case .sameText = $0 { true } else { false } } == [false, true, true, true, true, false, false])
        #expect(Array(one.performed.dropFirst().dropLast()) == wholeRecipe)
        #expect(one.performed.allSatisfy { action in
            guard case .type(_, let text) = action else { return true }
            return !text.contains(where: \.isNewline)
        })
        let last = try await results([click, recipe, save], FakeHost())
        #expect(last.count == 3 && resultTexts(last[1]) == [PlannerMessages.ok])
    }

    @Test("each action counts: the report has as many as the host ran")
    func counted() async {
        let http = FakeHTTP([PlannerSSE.calls(recipe), PlannerSSE.done()])
        let report = await makePlanner(http).runReport(goal: "ricetta", host: FakeHost(), observation: screen())
        #expect(report.actionsPerformed == 5)
    }

    @Test("a refused action stops the rest of the text and the calls after it; the result says which lines are written", arguments: [
        (0, "Righe già scritte: nessuna su 3."),
        (1, "Righe già scritte: 1 su 3, senza l'a capo dopo l'ultima. Non riscriverle."),
        (2, "Righe già scritte: 1 su 3, a capo compreso. Non riscriverle."),
        (4, "Righe già scritte: 2 su 3, a capo compreso. Non riscriverle."),
    ])
    func refused(done: Int, progress: String) async throws {
        let host = FakeHost(results: Array(repeating: .performed(.ok), count: done) + [.denied("no")])
        let last = try await results([recipe, save], host)
        #expect(host.performed == Array(wholeRecipe.prefix(done + 1)))
        #expect(last[0]["is_error"] as? Bool == true)
        #expect(resultTexts(last[0]) == [PlannerMessages.declined("no") + " " + progress])
        #expect(resultTexts(last[1]) == [PlannerMessages.notExecuted])
    }

    @Test("a failure and a changed screen the same")
    func failed() async throws {
        let progress = " Righe già scritte: 1 su 3, senza l'a capo dopo l'ultima. Non riscriverle."
        for (outcome, text) in [
            (ActionOutcome.failed("boh"), "Azione non riuscita: boh"), (.staleTarget, PlannerMessages.staleNotDone),
        ] {
            let host = FakeHost(results: [.performed(.ok), .performed(outcome)])
            let last = try await results([recipe], host)
            #expect(host.performed.count == 2)
            #expect(resultTexts(last[0]) == [text + progress + PlannerMessages.screenIsHere])
        }
    }

    @Test("empty lines count as lines, a final break is not one more")
    func emptyLines() async throws {
        let host = FakeHost(results: [.performed(.ok), .performed(.ok), .performed(.ok), .denied("no")])
        let last = try await results([ScriptedCall("t1", "type", #"{"text":"uova\n\npepe\n"}"#)], host)
        #expect(host.performed == [line("uova"), enter, enter, line("pepe")])
        #expect(resultTexts(last[0]) == [PlannerMessages.declined("no") + " Righe già scritte: 2 su 3, a capo compreso. Non riscriverle."])
    }

    @Test("one line, or a repeated key: the result is as before")
    func unchanged() async throws {
        for call in [ScriptedCall("t1", "type", #"{"text":"uova"}"#), ScriptedCall("k1", "key", #"{"text":"Down","repeat":3}"#)] {
            let last = try await results([call], FakeHost(results: [.denied("no")]))
            #expect(resultTexts(last[0]) == [PlannerMessages.declined("no")])
        }
    }

    @Test("held because the owner spoke: the rest is not written, and the result says it was done in part")
    func held() async throws {
        let host = FakeHost(results: [.performed(.ok), .performed(.ok), .ownerSpoke])
        host.onPerform = { if $0 == line("pepe") { host.say("no, scrivi la amatriciana") } }
        let last = try await results([recipe, save], host)
        #expect(host.performed == Array(wholeRecipe.prefix(3)))
        try #require(last.count == 3)
        #expect(last[0]["is_error"] as? Bool == true)
        #expect(resultTexts(last[0]) == [PlannerMessages.typingInterrupted("Righe già scritte: 1 su 3, a capo compreso. Non riscriverle.")])
        #expect(resultTexts(last[1]) == [PlannerMessages.notExecutedUserSpoke])
        #expect(last[2]["text"] as? String == PlannerPrompt.ownerUpdate(["no, scrivi la amatriciana"]))

        let atOnce = try await results([recipe], FakeHost(results: [.ownerSpoke]))
        #expect(resultTexts(atOnce[0]) == [PlannerMessages.notExecutedUserSpoke])
    }

    @Test("words that come while a line is being written stop the text there, as between two separate calls")
    func wordsBetweenLines() async throws {
        let host = FakeHost()
        host.onPerform = { if $0 == line("uova") { host.say("basta così, chiudi Note") } }
        let last = try await results([recipe, save], host)
        #expect(host.performed == [line("uova")])
        try #require(last.count == 3)
        #expect(resultTexts(last[0]) == [
            PlannerMessages.typingInterrupted("Righe già scritte: 1 su 3, senza l'a capo dopo l'ultima. Non riscriverle."),
        ])
        #expect(last[2]["text"] as? String == PlannerPrompt.ownerUpdate(["basta così, chiudi Note"]))
    }

    @Test("words during the last line: the text is all there, and its result says so")
    func wordsDuringLastLine() async throws {
        let host = FakeHost()
        host.onPerform = { if $0 == line("guanciale") { host.say("grazie") } }
        let last = try await results([recipe, save], host)
        #expect(host.performed == wholeRecipe)
        #expect(resultTexts(last[0]).first == PlannerMessages.ok)
        #expect(resultTexts(last[1]) == [PlannerMessages.notExecutedUserSpoke])
    }

    @Test("a stop, or the run cancelled, in the middle ends the run there")
    func stopped() async {
        let host = FakeHost(results: [.performed(.ok), .stopped("Limite di passi.")])
        let http = FakeHTTP([PlannerSSE.calls(recipe), PlannerSSE.done()])
        let report = await makePlanner(http).runReport(goal: "ricetta", host: host, observation: screen())
        #expect(report.outcome == .stopped("Limite di passi.") && host.performed.count == 2)

        let cancelled = FakeHost()
        cancelled.onPerform = { _ in withUnsafeCurrentTask { $0?.cancel() } }
        let ended = await makePlanner(FakeHTTP([PlannerSSE.calls(recipe)])).runReport(goal: "ricetta", host: cancelled, observation: screen())
        #expect(ended.ending == .cancelled && cancelled.performed.count == 1)
    }

    @Test("an approval covers the first line only: held later, the result does not speak of it")
    func approval() async throws {
        let confirm = ScriptedCall("y1", "request_confirmation", #"{"summary":"Sto per scrivere."}"#, toolset: nil)
        let host = FakeHost(results: [.performed(.ok), .ownerSpoke], confirmations: [.approved])
        let last = try await results([confirm, recipe], host)
        #expect(resultTexts(last[0]) == [PlannerMessages.confirmationApproved])
        #expect(resultTexts(last[1]) == [
            PlannerMessages.typingInterrupted("Righe già scritte: 1 su 3, senza l'a capo dopo l'ultima. Non riscriverle."),
        ])
    }

    @Test("guide mode never types it")
    func guide() async {
        let host = FakeHost()
        let http = FakeHTTP([PlannerSSE.calls(recipe), PlannerSSE.done()])
        _ = await makePlanner(http).runReport(goal: "ricetta", host: host, observation: screen(), mode: .guide)
        #expect(host.performed.isEmpty)
    }

    @Test("the prompt: a whole text in one type, a break is a Return, one line at a time where Return sends; ordinary choices are not asked")
    func prompt() {
        let system = PlannerPrompt.system
        for text in [
            "type takes at most \(ComputerUseMapping.maxTypeLength) characters and \(ComputerUseMapping.maxTypeLines) lines, with no tabs",
            "Write a whole text (a recipe, a list, a letter) in one type: each line break in it presses Return",
            "where Return sends (a chat, many forms), type one line at a time, with no line break",
            "were not run, or only in part when it says so",
            "When an ordinary harmless choice is open (a new note, document, tab or window; the first obvious result), take it without asking: "
                + "ask_user is for two readings that lead to different things that matter",
            "If the request is ambiguous or you need information only the user has, call ask_user with one short question",
        ] {
            #expect(system.contains(text), "\(text)")
        }
        #expect(!system.contains("with no line breaks and no tabs"))
    }
}
