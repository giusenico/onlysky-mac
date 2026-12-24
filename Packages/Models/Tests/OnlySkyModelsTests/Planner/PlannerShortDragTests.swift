// A `left_click_drag` whose ends are only a few pixels apart is a click in disguise (an ⌥-drag of 1 pt is an ⌥-click the gate never
// sees): refused at the mapping, at any scale. `request_confirmation` can name the control the next action will use (`coordinate`), so
// the host can show the real control and bind the approval to it.
import CoreGraphics
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyModels

private let goal = "elimina il file vecchio"
private let haltText = "Not executed: an earlier computer action in this turn failed."

private func confirmCall(_ input: String, id: String = "k1") -> ScriptedCall {
    ScriptedCall(id, "request_confirmation", input, toolset: nil)
}

@Suite("A drag shorter than the threshold is refused")
struct ShortDragTests {
    private func drag(_ from: (Int, Int), _ to: (Int, Int), text: String? = nil, ppp: Double = 1) throws -> ComputerUseMapping.Call {
        var fields: [String: JSONValue] = [
            "start_coordinate": .array([.integer(from.0), .integer(from.1)]),
            "coordinate": .array([.integer(to.0), .integer(to.1)]),
        ]
        if let text { fields["text"] = .string(text) }
        let geometry = ComputerUseMapping.Geometry(pixelWidth: 1280, pixelHeight: 800, pointsPerPixel: ppp)
        return try ComputerUseMapping.call(member: "left_click_drag", input: .object(fields), geometry: geometry)
    }

    @Test("ends closer than 10 screenshot pixels: refused, with or without modifiers", arguments: [
        ((10, 10), (10, 10)), ((10, 10), (11, 10)), ((10, 10), (17, 17)), ((100, 100), (100, 109)), ((50, 50), (44, 43)),
    ])
    func refused(from: (Int, Int), to: (Int, Int)) {
        #expect(throws: ComputerUseMappingError.dragTooShort(minPixels: 10)) { _ = try drag(from, to) }
        #expect(throws: ComputerUseMappingError.dragTooShort(minPixels: 10)) { _ = try drag(from, to, text: "alt") }
    }

    @Test("10 pixels or more is a drag")
    func accepted() throws {
        #expect(try drag((10, 10), (20, 10)) == .actions([.drag(fromX: 10, fromY: 10, toX: 20, toY: 10, modifiers: [])], note: nil))
        #expect(try drag((10, 10), (16, 18), text: "alt") == .actions([.drag(fromX: 10, fromY: 10, toX: 16, toY: 18, modifiers: [.alt])], note: nil))
    }

    @Test("the check is also made on the mapped screen points: at a small scale a 12-pixel drag of 6 points is refused")
    func smallScale() throws {
        #expect(throws: ComputerUseMappingError.dragTooShort(minPixels: 10)) { _ = try drag((10, 10), (22, 10), ppp: 0.5) }
        #expect(try drag((10, 10), (30, 10), ppp: 0.5) == .actions([.drag(fromX: 5, fromY: 5, toX: 15, toY: 5, modifiers: [])], note: nil))
        #expect(throws: ComputerUseMappingError.dragTooShort(minPixels: 10)) { _ = try drag((10, 10), (19, 10), ppp: 2) }
    }

    @Test("at any scale, every drag that passes is at least the gate's 8 points apart once mapped", arguments: [0.25, 0.5, 0.8, 1, 1.125, 1.5, 2, 3])
    func guarantee(ppp: Double) {
        for dx in -24...24 {
            for dy in -24...24 {
                let start = (600, 400)
                guard case .actions(let actions, _)? = try? drag(start, (start.0 + dx, start.1 + dy), ppp: ppp),
                      case .drag(let fromX, let fromY, let toX, let toY, _)? = actions.first else { continue }
                let points = hypot(Double(toX - fromX), Double(toY - fromY))
                #expect(points >= 8, "ppp \(ppp), offset \(dx),\(dy): \(points) pt")
                #expect(hypot(Double(dx), Double(dy)) >= 10, "ppp \(ppp), offset \(dx),\(dy)")
            }
        }
        #expect(ComputerUseMapping.minDragPoints >= 8)
    }

    @Test("the error says it is not a drag and to use a click; in a run nothing is performed")
    func inRun() async throws {
        let message = ComputerUseMappingError.dragTooShort(minPixels: 10).message
        #expect(message.contains("left_click"))
        #expect(message.contains("10 pixel"))
        let http = FakeHTTP([
            PlannerSSE.look(),
            PlannerSSE.calls(ScriptedCall("d1", "left_click_drag", #"{"start_coordinate":[300,200],"coordinate":[301,200],"text":"alt"}"#)),
            PlannerSSE.done(),
        ])
        let host = FakeHost()
        _ = await makePlanner(http).run(goal: goal, host: host)
        #expect(host.performed.isEmpty)
        let result = try #require(try sentRequest(http, 2).content(-1).first)
        #expect(result["is_error"] as? Bool == true)
        #expect(resultTexts(result) == [message])
    }

    @Test("the prompt states the minimum drag length")
    func prompt() {
        #expect(PlannerPrompt.system.contains("left_click_drag ends must be at least 10 pixels apart: for a shorter movement use a click or the arrow keys."))
    }
}

@Suite("request_confirmation names the control")
struct ConfirmationTargetTests {
    @Test("the tool takes an optional coordinate [x, y]; summary stays the only required field")
    func schema() throws {
        let tool = try #require(PlannerPrompt.tools.first { $0["name"]?.stringValue == "request_confirmation" })
        let coordinate = try #require(tool["input_schema"]?["properties"]?["coordinate"])
        #expect(coordinate["type"] == "array")
        #expect(coordinate["items"]?["type"] == "integer")
        #expect(coordinate["minItems"] == 2)
        #expect(coordinate["maxItems"] == 2)
        #expect(tool["input_schema"]?["required"] == ["summary"])
        #expect(tool["description"]?.stringValue?.contains("pass that control's coordinate") == true)
    }

    @Test("with a coordinate after a screenshot: the host gets the summary and the mapped screen point")
    func withTarget() async throws {
        let http = FakeHTTP([
            PlannerSSE.look(),
            PlannerSSE.calls(confirmCall(#"{"summary":"Sto per eliminare il file.","coordinate":[100,50]}"#)),
            PlannerSSE.done(),
        ])
        let host = FakeHost()
        _ = await makePlanner(http).run(goal: goal, host: host)
        #expect(host.confirmSummaries == ["Sto per eliminare il file."])
        #expect(host.confirmTargets == [CGPoint(x: 113, y: 56)])
        let result = try #require(try sentRequest(http, 2).content(-1).first)
        #expect(resultTexts(result) == [PlannerMessages.confirmationApproved])
    }

    @Test("without a coordinate (absent or null): no target, and no screenshot needed, as before", arguments: [
        #"{"summary":"Sto per premere Invio: il messaggio verrà inviato."}"#,
        #"{"summary":"Sto per premere Invio: il messaggio verrà inviato.","coordinate":null}"#,
    ])
    func withoutTarget(input: String) async {
        let http = FakeHTTP([PlannerSSE.calls(confirmCall(input)), PlannerSSE.done()])
        let host = FakeHost()
        _ = await makePlanner(http).run(goal: goal, host: host)
        #expect(host.confirmSummaries == ["Sto per premere Invio: il messaggio verrà inviato."])
        #expect(host.confirmTargets == [nil])
    }

    @Test("a coordinate outside the screenshot: an error result, nothing shown, the rest of the batch not run")
    func outOfBounds() async throws {
        let http = FakeHTTP([
            PlannerSSE.look(),
            PlannerSSE.calls(
                confirmCall(#"{"summary":"Sto per eliminare il file.","coordinate":[1280,50]}"#),
                ScriptedCall("c1", "left_click", #"{"coordinate":[100,50]}"#)
            ),
            PlannerSSE.done(),
        ])
        let host = FakeHost()
        _ = await makePlanner(http).run(goal: goal, host: host)
        #expect(host.confirmSummaries.isEmpty)
        #expect(host.performed.isEmpty)
        let results = try sentRequest(http, 2).content(-1)
        try #require(results.count == 2)
        #expect(results[0]["is_error"] as? Bool == true)
        #expect(resultTexts(results[0]) == [PlannerMessages.confirmationTargetOutOfBounds])
        #expect(resultTexts(results[1]) == [haltText])
    }

    @Test("a malformed coordinate: an error result, nothing shown", arguments: [
        #"[100]"#, #"[100,50,3]"#, #"["100",50]"#, #""100,50""#, #"{"x":100,"y":50}"#,
    ])
    func malformed(coordinate: String) async throws {
        let http = FakeHTTP([
            PlannerSSE.look(),
            PlannerSSE.calls(confirmCall(#"{"summary":"Sto per eliminare il file.","coordinate":\#(coordinate)}"#)),
            PlannerSSE.done(),
        ])
        let host = FakeHost()
        _ = await makePlanner(http).run(goal: goal, host: host)
        #expect(host.confirmSummaries.isEmpty)
        let result = try #require(try sentRequest(http, 2).content(-1).first)
        #expect(resultTexts(result) == [PlannerMessages.invalidConfirmationTarget])
    }

    @Test("a coordinate needs a screenshot already seen: none yet, or one taken in the same batch, is refused")
    func needsScreenshot() async throws {
        let input = #"{"summary":"Sto per eliminare il file.","coordinate":[100,50]}"#
        let none = FakeHTTP([PlannerSSE.calls(confirmCall(input)), PlannerSSE.done()])
        let host = FakeHost()
        _ = await makePlanner(none).run(goal: goal, host: host)
        #expect(host.confirmSummaries.isEmpty)
        #expect(resultTexts(try #require(try sentRequest(none, 1).content(-1).first)) == [PlannerMessages.confirmationTargetNeedsScreenshot])

        let sameBatch = FakeHTTP([PlannerSSE.calls(ScriptedCall("s1", "screenshot"), confirmCall(input)), PlannerSSE.done()])
        let other = FakeHost()
        _ = await makePlanner(sameBatch).run(goal: goal, host: other)
        #expect(other.confirmSummaries.isEmpty)
        let results = try sentRequest(sameBatch, 1).content(-1)
        try #require(results.count == 2)
        #expect(resultTexts(results[1]) == [PlannerMessages.confirmationTargetNeedsScreenshot])
    }

    @Test("an invalid summary is still refused first, with or without a coordinate")
    func summaryStillChecked() async throws {
        let http = FakeHTTP([PlannerSSE.look(), PlannerSSE.calls(confirmCall(#"{"summary":"","coordinate":[100,50]}"#)), PlannerSSE.done()])
        let host = FakeHost()
        _ = await makePlanner(http).run(goal: goal, host: host)
        #expect(host.confirmSummaries.isEmpty)
        #expect(resultTexts(try #require(try sentRequest(http, 2).content(-1).first)) == [PlannerMessages.invalidConfirmation])
    }

    @Test("denied with a target is handled as before: a denial result, the next action not run")
    func deniedWithTarget() async throws {
        let http = FakeHTTP([
            PlannerSSE.look(),
            PlannerSSE.calls(
                confirmCall(#"{"summary":"Sto per eliminare il file.","coordinate":[100,50]}"#),
                ScriptedCall("c1", "left_click", #"{"coordinate":[100,50]}"#)
            ),
            PlannerSSE.done(),
        ])
        let host = FakeHost(confirmations: [.denied])
        _ = await makePlanner(http).run(goal: goal, host: host)
        #expect(host.performed.isEmpty)
        #expect(host.confirmTargets == [CGPoint(x: 113, y: 56)])
        let results = try sentRequest(http, 2).content(-1)
        try #require(results.count == 2)
        #expect(resultTexts(results[0]) == [PlannerMessages.confirmationDenied])
        #expect(resultTexts(results[1]) == [haltText])
    }

    @Test("a host that implements only confirm(summary:) still gets the question (the target is dropped)")
    func legacyHost() async {
        final class LegacyHost: PlannerHost, @unchecked Sendable {
            let lock = NSLock()
            var asked: [String] = []
            func captureFrame() async throws -> CapturedFrame {
                CapturedFrame(jpeg: Data("f".utf8), pixelWidth: 1280, pixelHeight: 800, pointsPerPixel: 1, takenAt: Date())
            }
            func perform(_ action: Action) async -> PlannerActionResult { .performed(.ok) }
            func confirm(summary: String) async -> PlannerConfirmation {
                lock.withLock { asked.append(summary) }
                return .approved
            }
        }
        let host = LegacyHost()
        #expect(await host.confirm(summary: "Sto per eliminare il file.", target: CGPoint(x: 1, y: 2)) == .approved)
        let http = FakeHTTP([
            PlannerSSE.look(),
            PlannerSSE.calls(confirmCall(#"{"summary":"Sto per eliminare il file.","coordinate":[100,50]}"#)),
            PlannerSSE.done(),
        ])
        _ = await makePlanner(http).run(goal: goal, host: host)
        #expect(host.lock.withLock { host.asked } == ["Sto per eliminare il file.", "Sto per eliminare il file."])
    }

    @Test("the prompt: pass the control's coordinate for clicks and drags; the approval covers only that; for a Return that sends, nothing in between")
    func prompt() {
        let system = PlannerPrompt.system
        for line in [
            "When the action you are about to take is a click, double click or drag on a visible control, pass that control's coordinate in request_confirmation (for a drag, the drop point).",
            "The user is shown the real control's name next to your summary, and the approval covers only the next action on that same control: anything else is judged again.",
            "For the Return that sends, first write the text, then ask with no coordinate and a summary that says it is sent, to whom and with which text, then press Return at once: the approval covers it if nothing changed in between.",
            "Any other key or typing is judged by itself, and a panel may appear for it: do not try to avoid it.",
        ] {
            #expect(system.contains(line), "\(line)")
        }
    }
}
