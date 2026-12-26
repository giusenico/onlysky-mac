// The gestures that last: `mouse_path` (a stroke, or press and hold), `hold_key`, and scrolling with modifiers held.
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyModels

private let goal = "disegna un cerchio"

private func path(_ id: String = "p1", _ input: String) -> ScriptedCall { ScriptedCall(id, "mouse_path", input, toolset: nil) }

@Suite("Long gestures: mapping")
struct LongGestureMappingTests {
    private let geometry = ComputerUseMapping.Geometry(pixelWidth: 1280, pixelHeight: 800, pointsPerPixel: 2)

    private func json(_ input: String) throws -> JSONValue { try JSONDecoder().decode(JSONValue.self, from: Data(input.utf8)) }
    private func map(_ member: String, _ input: String) throws -> ComputerUseMapping.Call {
        try ComputerUseMapping.call(member: member, input: try json(input), geometry: geometry)
    }
    private func stroke(_ input: String, in geometry: ComputerUseMapping.Geometry? = nil) throws -> ComputerUseMapping.Call {
        try ComputerUseMapping.path(try json(input), geometry: geometry ?? self.geometry)
    }

    @Test("a path → one stroke, every point scaled; hold, smooth and modifiers with it")
    func aStroke() throws {
        #expect(try stroke(#"{"points":[[10,20],[30,40],[50,20]]}"#) == .actions([.stroke(
            points: [StrokePoint(x: 20, y: 40), StrokePoint(x: 60, y: 80), StrokePoint(x: 100, y: 40)], holdMs: 0, smooth: false, modifiers: []
        )], note: nil))
        #expect(try stroke(#"{"points":[[10,20],[300,40]],"hold":0.5,"smooth":true,"text":"shift+alt"}"#) == .actions([.stroke(
            points: [StrokePoint(x: 20, y: 40), StrokePoint(x: 600, y: 80)], holdMs: 500, smooth: true, modifiers: [.shift, .alt]
        )], note: nil))
    }

    @Test("one point with a hold → press and hold; longer than 3 seconds it is cut, and the result says so")
    func pressAndHold() throws {
        let point = [StrokePoint(x: 20, y: 40)]
        #expect(try stroke(#"{"points":[[10,20]],"hold":1}"#) == .actions([.stroke(points: point, holdMs: 1_000, smooth: false, modifiers: [])], note: nil))
        #expect(try stroke(#"{"points":[[10,20]],"hold":60}"#)
            == .actions([.stroke(points: point, holdMs: 3_000, smooth: false, modifiers: [])], note: "Pressione limitata a 3 secondi."))
    }

    @Test("a point outside the screenshot, first, last or on the way, refuses the whole path", arguments: [
        "[[1280,10],[10,10]]", "[[10,10],[10,800]]", "[[10,10],[-1,10],[100,10]]", "[[10,10],[20,10],[5000,10],[100,10]]",
    ])
    func outside(points: String) {
        #expect(throws: ComputerUseMappingError.outOfBounds) { _ = try stroke(#"{"points":\#(points)}"#) }
    }

    @Test("a path that goes nowhere is no stroke: a click is a click", arguments: [
        #"{"points":[[10,20]]}"#, #"{"points":[[10,20]],"hold":0}"#, #"{"points":[[10,20],[10,20]],"hold":1}"#, #"{"points":[[10,20],[14,20],[10,20]]}"#,
    ])
    func tooShort(input: String) {
        #expect(throws: ComputerUseMappingError.pathTooShort(minPixels: 10)) { _ = try stroke(input) }
    }

    @Test("the length is the way made, not the distance between the ends: a closed shape is a stroke; it counts on the screen too")
    func length() throws {
        #expect(throws: Never.self) { _ = try stroke(#"{"points":[[10,20],[20,20],[10,20]]}"#) }
        let small = ComputerUseMapping.Geometry(pixelWidth: 1280, pixelHeight: 800, pointsPerPixel: 0.5)
        #expect(throws: ComputerUseMappingError.pathTooShort(minPixels: 10)) { _ = try stroke(#"{"points":[[10,20],[24,20]]}"#, in: small) }
    }

    @Test("at most 100 points")
    func tooMany() throws {
        func points(_ count: Int) -> String { "[" + (0..<count).map { "[\($0 * 2),\($0)]" }.joined(separator: ",") + "]" }
        #expect(throws: Never.self) { _ = try stroke(#"{"points":\#(points(100))}"#) }
        #expect(throws: ComputerUseMappingError.tooManyPoints(max: 100)) { _ = try stroke(#"{"points":\#(points(101))}"#) }
    }

    @Test("anything else is refused: nothing is guessed", arguments: [
        "{}", #"{"points":[]}"#, #"{"points":"10,20"}"#, #"{"points":[[10],[20,30]]}"#, #"{"points":[[10,20],"30,40"]}"#,
        #"{"points":[[10,20],[90,20]],"hold":-1}"#, #"{"points":[[10,20],[90,20]],"hold":"a bit"}"#, #"{"points":[[10,20],[90,20]],"smooth":"yes"}"#,
    ])
    func invalid(input: String) {
        #expect(throws: ComputerUseMappingError.invalidInput("mouse_path")) { _ = try stroke(input) }
    }

    @Test("a name that is no modifier is refused")
    func unknownModifier() {
        #expect(throws: ComputerUseMappingError.unknownKey("cmd+a")) { _ = try stroke(#"{"points":[[10,20],[90,20]],"text":"cmd+a"}"#) }
    }

    @Test("hold_key → the key held for that long; more than 5 seconds is cut, and the result says so")
    func holdKey() throws {
        #expect(try map("hold_key", #"{"text":"Right","duration":1.5}"#) == .actions([.holdKey(KeyChord(modifiers: [], key: "right"), ms: 1_500)], note: nil))
        #expect(try map("hold_key", #"{"text":"shift+Down","duration":1}"#) == .actions([.holdKey(KeyChord(modifiers: [.shift], key: "down"), ms: 1_000)], note: nil))
        #expect(try map("hold_key", #"{"text":"space","duration":300}"#)
            == .actions([.holdKey(KeyChord(modifiers: [], key: "space"), ms: 5_000)], note: "Tasto tenuto premuto 5 secondi, il massimo."))
    }

    @Test("hold_key needs a key and a time; a modifier alone goes with the click, the drag or the scroll it is for")
    func holdKeyInvalid() {
        for input in [#"{"text":"Right"}"#, #"{"text":"Right","duration":0}"#, #"{"text":"Right","duration":-1}"#, #"{"duration":1}"#, #"{"text":3,"duration":1}"#] {
            #expect(throws: ComputerUseMappingError.invalidInput("hold_key")) { _ = try map("hold_key", input) }
        }
        #expect(throws: ComputerUseMappingError.unknownKey("shift")) { _ = try map("hold_key", #"{"text":"shift","duration":1}"#) }
    }

    @Test("scroll with modifiers holds them for that scroll")
    func scrollModifiers() throws {
        #expect(try map("scroll", #"{"scroll_direction":"up","scroll_amount":3,"coordinate":[10,10],"text":"super"}"#)
            == .actions([.movePointer(x: 20, y: 20), .scroll(.up, amount: 3, modifiers: [.cmd])], note: nil))
        #expect(try map("scroll", #"{"scroll_direction":"down","scroll_amount":3,"text":"ctrl+alt"}"#)
            == .actions([.scroll(.down, amount: 3, modifiers: [.ctrl, .alt])], note: nil))
        #expect(throws: ComputerUseMappingError.unknownKey("a")) { _ = try map("scroll", #"{"scroll_direction":"down","scroll_amount":3,"text":"a"}"#) }
        #expect(throws: ComputerUseMappingError.invalidInput("scroll")) { _ = try map("scroll", #"{"scroll_direction":"down","scroll_amount":3,"text":1}"#) }
    }
}

@Suite("Long gestures: run, text, prompt")
struct LongGestureRunTests {
    private let circle = #"{"points":[[100,50],[150,100],[100,150],[50,100],[100,50]],"smooth":true}"#

    @Test("strokes, a press and hold and a held key go through the host in order, in one response")
    func throughHost() async throws {
        let http = FakeHTTP([
            PlannerSSE.look(),
            PlannerSSE.calls(path("p1", circle), path("p2", #"{"points":[[10,10],[60,10]]}"#), path("p3", #"{"points":[[70,80]],"hold":0.8}"#),
                             ScriptedCall("h1", "hold_key", #"{"text":"Left","duration":0.5}"#)),
            PlannerSSE.done(),
        ])
        let host = FakeHost(pointsPerPixel: 1)
        let report = await makePlanner(http).runReport(goal: goal, host: host)
        #expect(host.performed == [
            .stroke(points: [(100, 50), (150, 100), (100, 150), (50, 100), (100, 50)].map { StrokePoint(x: $0.0, y: $0.1) }, holdMs: 0, smooth: true, modifiers: []),
            .stroke(points: [StrokePoint(x: 10, y: 10), StrokePoint(x: 60, y: 10)], holdMs: 0, smooth: false, modifiers: []),
            .stroke(points: [StrokePoint(x: 70, y: 80)], holdMs: 800, smooth: false, modifiers: []),
            .holdKey(KeyChord(modifiers: [], key: "left"), ms: 500),
        ])
        #expect(report.actionsPerformed == 4)
        let results = try sentRequest(http, 2).content(-1)
        try #require(results.count == 4)
        #expect(results.allSatisfy { $0["is_error"] == nil })
        #expect(results[0]["toolset_name"] == nil)
        #expect(resultImages(results[3]) == [FakeHost.base64(2)])
    }

    @Test("before a screenshot has been seen a path is blind input, and so is a held key")
    func blind() async throws {
        for call in [path("p1", circle), ScriptedCall("h1", "hold_key", #"{"text":"Left","duration":1}"#)] {
            let http = FakeHTTP([PlannerSSE.calls(call), PlannerSSE.done()])
            let host = FakeHost()
            _ = await makePlanner(http).run(goal: goal, host: host)
            #expect(host.performed.isEmpty)
            #expect(resultTexts(try #require(try sentRequest(http, 1).content(-1).first)) == [PlannerMessages.noScreenshotYet])
        }
    }

    @Test("a path that cannot be made is an error; what comes after it is not run")
    func refused() async throws {
        let http = FakeHTTP([PlannerSSE.look(), PlannerSSE.calls(path("p1", #"{"points":[[10,10],[9000,10]]}"#), path("p2", circle)), PlannerSSE.done()])
        let host = FakeHost(pointsPerPixel: 1)
        _ = await makePlanner(http).run(goal: goal, host: host)
        #expect(host.performed.isEmpty)
        let results = try sentRequest(http, 2).content(-1)
        #expect(results.map { $0["is_error"] as? Bool } == [true, true])
        #expect(resultTexts(results[0]) == [ComputerUseMappingError.outOfBounds.message])
    }

    @Test("the host is told of a path that comes next, as of any other action")
    func upcoming() async throws {
        let host = FakeHost(pointsPerPixel: 1)
        // Whole before the first starts: over HTTP the second may still be on its way (`.unknown`).
        await runWhole([path("p1", circle), path("p2", #"{"points":[[70,80]],"hold":0.8}"#)], host)
        #expect(host.nexts.first == .action(.stroke(points: [StrokePoint(x: 70, y: 80)], holdMs: 800, smooth: false, modifiers: [])))
    }

    @Test("a `mouse_path` of the computer toolset is not this tool: nothing is decided by name")
    func notByName() async throws {
        let http = FakeHTTP([PlannerSSE.look(), PlannerSSE.calls(ScriptedCall("p1", "mouse_path", circle)), PlannerSSE.done()])
        let host = FakeHost(pointsPerPixel: 1)
        _ = await makePlanner(http).run(goal: goal, host: host)
        #expect(host.performed.isEmpty)
    }

    @Test("ActionText renders them as the action language does")
    func actionText() {
        #expect(ActionText.render(.stroke(points: [StrokePoint(x: 1, y: 2), StrokePoint(x: 30, y: 4)], holdMs: 500, smooth: true, modifiers: [.shift, .cmd]))
            == "stroke 1 2, 30 4 hold 500 smooth cmd+shift")
        #expect(ActionText.render(.stroke(points: [StrokePoint(x: 1, y: 2)], holdMs: 0, smooth: false, modifiers: [])) == "stroke 1 2")
        #expect(ActionText.render(.holdKey(KeyChord(modifiers: [.shift], key: "right"), ms: 800)) == "hold shift+right 800")
        #expect(ActionText.render(.scroll(.up, amount: 3, modifiers: [.cmd])) == "scroll up 3 cmd")
        #expect(ActionText.render(.scroll(.up, amount: 3)) == "scroll up 3")
    }

    @Test("the escalation note names them without coordinates")
    func progressNote() {
        let note = PlannerPrompt.progressNote(stepsUsed: 1, performed: [
            (.stroke(points: [StrokePoint(x: 731, y: 452), StrokePoint(x: 977, y: 452)], holdMs: 0, smooth: false, modifiers: []), .ok),
            (.stroke(points: [StrokePoint(x: 731, y: 452)], holdMs: 800, smooth: false, modifiers: []), .ok),
            (.holdKey(KeyChord(modifiers: [.shift], key: "right"), ms: 1_500), .ok),
            (.scroll(.up, amount: 3, modifiers: [.cmd]), .ok),
        ])
        for line in ["- drew a stroke on the screen", "- pressed and held on the screen", "- held shift+right for 1.5 seconds", "- scrolled up 3 notches holding cmd"] {
            #expect(note.contains(line), "\(line)")
        }
        #expect(!note.contains("731") && !note.contains("452") && !note.contains("977"))
    }

    @Test("the tool is offered where the model acts, with its limits; not where it only shows")
    func offered() throws {
        let tool = try #require(PlannerPrompt.tools.first { $0["name"] == "mouse_path" })
        #expect(tool["input_schema"]?["properties"]?["points"]?["maxItems"] == .integer(GestureLimits.maxStrokePoints))
        #expect(tool["input_schema"]?["required"] == ["points"])
        #expect(!PlannerPrompt.guideTools.contains { $0["name"] == "mouse_path" })
    }

    @Test("the messages of a refused path say what to do instead, in both languages")
    func messages() {
        #expect(ComputerUseMappingError.pathTooShort(minPixels: 10).message.contains("left_click"))
        #expect(ComputerUseMappingError.tooManyPoints(max: 100).message.contains("100"))
        #expect(ComputerUseMappingError.unsupported("left_mouse_down").message.contains("mouse_path"))
        #expect(ComputerUseMappingError.unsupported("left_mouse_down").message.contains("hold_key"))
    }
}
