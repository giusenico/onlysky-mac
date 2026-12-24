// Pointer gestures: right, middle, double and triple clicks, clicks holding modifiers, drags, hover and
// scroll at a point, mapped to the contract's `pointerClick`, `drag` and `movePointer`. Raw button
// down/up, held keys and the cursor position stay withheld; a click never happens without a coordinate.
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyModels

private let goal = "apri il menu contestuale del file"
private let withheld: Set<String> = ["left_mouse_down", "left_mouse_up", "cursor_position", "hold_key"]

@Suite("Computer use: pointer gestures (mapping)")
struct PointerGestureMappingTests {
    private let geometry = ComputerUseMapping.Geometry(pixelWidth: 1280, pixelHeight: 800, pointsPerPixel: 2)

    private func map(_ member: String, _ input: String) throws -> ComputerUseMapping.Call {
        try ComputerUseMapping.call(member: member, input: try JSONDecoder().decode(JSONValue.self, from: Data(input.utf8)), geometry: geometry)
    }

    @Test("right, middle, double and triple clicks → pointerClick with that button and count, coordinates scaled", arguments: [
        ("right_click", MouseButton.right, 1), ("middle_click", .middle, 1), ("double_click", .left, 2), ("triple_click", .left, 3),
    ])
    func clicks(member: String, button: MouseButton, count: Int) throws {
        #expect(try map(member, #"{"coordinate":[100,200]}"#)
            == .actions([.pointerClick(x: 200, y: 400, button: button, count: count, modifiers: [])], note: nil))
    }

    @Test("a plain left click stays clickPoint, also with blank or null modifier text", arguments: [
        #"{"coordinate":[100,200]}"#, #"{"coordinate":[100,200],"text":""}"#, #"{"coordinate":[100,200],"text":"  "}"#,
        #"{"coordinate":[100,200],"text":null}"#,
    ])
    func plainLeftClick(input: String) throws {
        #expect(try map("left_click", input) == .actions([.clickPoint(x: 200, y: 400)], note: nil))
    }

    static let modifierCases: [(String, Set<Modifier>)] = [
        ("shift", [.shift]), ("ctrl+shift", [.ctrl, .shift]), ("super", [.cmd]), ("cmd+alt", [.cmd, .alt]),
        (" Option + Command ", [.alt, .cmd]), ("control+fn", [.ctrl, .fn]),
    ]

    @Test("modifier text on a click → pointerClick holding those modifiers (super is cmd, option is alt)", arguments: modifierCases)
    func modifiers(text: String, expected: Set<Modifier>) throws {
        let input = #"{"coordinate":[10,20],"text":"\#(text)"}"#
        #expect(try map("left_click", input) == .actions([.pointerClick(x: 20, y: 40, button: .left, count: 1, modifiers: expected)], note: nil))
        #expect(try map("right_click", input) == .actions([.pointerClick(x: 20, y: 40, button: .right, count: 1, modifiers: expected)], note: nil))
        #expect(try map("double_click", input) == .actions([.pointerClick(x: 20, y: 40, button: .left, count: 2, modifiers: expected)], note: nil))
    }

    @Test("unknown modifier text is refused as an unknown key; never guessed", arguments: ["hyper", "shift+", "ctrl++shift", "a", "cmd+s"])
    func unknownModifiers(text: String) {
        #expect(throws: ComputerUseMappingError.unknownKey(text)) {
            _ = try map("left_click", #"{"coordinate":[10,20],"text":"\#(text)"}"#)
        }
    }

    @Test("modifier text that is not a string is invalid input")
    func modifierNotString() {
        #expect(throws: ComputerUseMappingError.invalidInput("right_click")) {
            _ = try map("right_click", #"{"coordinate":[10,20],"text":3}"#)
        }
    }

    @Test("a click without a coordinate stays refused (no click at the cursor)", arguments: [
        "left_click", "right_click", "middle_click", "double_click", "triple_click",
    ])
    func noCoordinate(member: String) {
        #expect(throws: ComputerUseMappingError.unsupported("\(member) senza coordinate")) { _ = try map(member, "{}") }
        #expect(throws: ComputerUseMappingError.unsupported("\(member) senza coordinate")) { _ = try map(member, #"{"text":"shift"}"#) }
    }

    @Test("left_click_drag → drag from start_coordinate to coordinate, scaled, with its modifiers")
    func drag() throws {
        #expect(try map("left_click_drag", #"{"start_coordinate":[10,20],"coordinate":[300,40]}"#)
            == .actions([.drag(fromX: 20, fromY: 40, toX: 600, toY: 80, modifiers: [])], note: nil))
        #expect(try map("left_click_drag", #"{"start_coordinate":[10,20],"coordinate":[300,40],"text":"alt"}"#)
            == .actions([.drag(fromX: 20, fromY: 40, toX: 600, toY: 80, modifiers: [.alt])], note: nil))
    }

    @Test("a drag needs both points", arguments: [
        #"{"coordinate":[300,40]}"#, #"{"start_coordinate":[10,20]}"#, #"{"start_coordinate":[10],"coordinate":[300,40]}"#, "{}",
    ])
    func dragMissingPoint(input: String) {
        #expect(throws: ComputerUseMappingError.invalidInput("left_click_drag")) { _ = try map("left_click_drag", input) }
    }

    @Test("mouse_move → movePointer, scaled; it needs a coordinate")
    func move() throws {
        #expect(try map("mouse_move", #"{"coordinate":[640,399]}"#) == .actions([.movePointer(x: 1280, y: 798)], note: nil))
        #expect(throws: ComputerUseMappingError.invalidInput("mouse_move")) { _ = try map("mouse_move", "{}") }
    }

    @Test("every point outside the screenshot is refused", arguments: [
        ("right_click", #"{"coordinate":[1280,10]}"#), ("double_click", #"{"coordinate":[10,800]}"#),
        ("left_click", #"{"coordinate":[-1,10],"text":"cmd"}"#), ("mouse_move", #"{"coordinate":[2000,10]}"#),
        ("left_click_drag", #"{"start_coordinate":[1300,10],"coordinate":[10,10]}"#),
        ("left_click_drag", #"{"start_coordinate":[10,10],"coordinate":[10,900]}"#),
        ("scroll", #"{"scroll_direction":"down","scroll_amount":3,"coordinate":[10,801]}"#),
    ])
    func outOfBounds(member: String, input: String) {
        #expect(throws: ComputerUseMappingError.outOfBounds) { _ = try map(member, input) }
    }

    @Test("scroll with a coordinate → move the pointer there, then scroll; no note any more")
    func scrollAt() throws {
        #expect(try map("scroll", #"{"scroll_direction":"down","scroll_amount":5,"coordinate":[640,400]}"#)
            == .actions([.movePointer(x: 1280, y: 800), .scroll(.down, amount: 5)], note: nil))
        #expect(try map("scroll", #"{"scroll_direction":"up","scroll_amount":3,"coordinate":null}"#)
            == .actions([.scroll(.up, amount: 3)], note: nil))
        guard case .actions(let actions, let note) = try map("scroll", #"{"scroll_direction":"left","scroll_amount":99,"coordinate":[1,1]}"#) else {
            Issue.record("expected actions")
            return
        }
        #expect(actions == [.movePointer(x: 2, y: 2), .scroll(.left, amount: 30)])
        #expect(note == "Scorrimento limitato a 30 scatti.")
    }

    @Test("scroll holding modifiers stays refused")
    func scrollModifiers() {
        #expect(throws: ComputerUseMappingError.unsupported("scroll con tasti modificatori")) {
            _ = try map("scroll", #"{"scroll_direction":"down","scroll_amount":3,"coordinate":[10,10],"text":"shift"}"#)
        }
    }

    @Test("raw button down/up, held keys and the cursor position stay withheld", arguments: Array(withheld))
    func stillWithheld(member: String) {
        #expect(throws: ComputerUseMappingError.unsupported(member)) {
            _ = try map(member, #"{"coordinate":[10,10],"text":"shift","duration":1}"#)
        }
    }

    @Test("enabled members: every member but the four withheld; the toolset withholds exactly those")
    func members() async throws {
        #expect(ComputerUseMapping.enabledMembers == Set(ComputerUseMapping.members).subtracting(withheld))
        #expect(ComputerUseMapping.enabledMembers.count == 13)
        let http = FakeHTTP(PlannerSSE.done())
        _ = await makePlanner(http).run(goal: goal, host: FakeHost())
        let configs = try #require(try sentRequest(http, 0).tools.first?["configs"] as? [String: Any])
        #expect(Set(configs.keys) == withheld)
    }

    @Test("the unsupported message lists what is available")
    func unsupportedMessage() {
        let message = ComputerUseMappingError.unsupported("hold_key").message
        for name in ["azione non supportata", "right_click", "double_click", "left_click_drag", "mouse_move", "zoom"] {
            #expect(message.contains(name), "\(name)")
        }
    }
}

@Suite("Computer use: pointer gestures (run, text, prompt)")
struct PointerGestureRunTests {
    @Test("after a screenshot, gestures go through host.perform in order; a screenshot follows on the last result")
    func throughHost() async throws {
        let http = FakeHTTP([
            PlannerSSE.look(),
            PlannerSSE.calls(
                ScriptedCall("r1", "right_click", #"{"coordinate":[100,100]}"#),
                ScriptedCall("d1", "left_click_drag", #"{"start_coordinate":[10,10],"coordinate":[200,10]}"#),
                ScriptedCall("m1", "mouse_move", #"{"coordinate":[50,60]}"#)
            ),
            PlannerSSE.done(),
        ])
        let host = FakeHost(pointsPerPixel: 1)
        let report = await makePlanner(http).runReport(goal: goal, host: host)
        #expect(host.performed == [
            .pointerClick(x: 100, y: 100, button: .right, count: 1, modifiers: []),
            .drag(fromX: 10, fromY: 10, toX: 200, toY: 10, modifiers: []),
            .movePointer(x: 50, y: 60),
        ])
        #expect(report.actionsPerformed == 3)
        let results = try sentRequest(http, 2).content(-1)
        try #require(results.count == 3)
        #expect(results.allSatisfy { $0["is_error"] == nil })
        #expect(resultImages(results[2]) == [FakeHost.base64(2)])
    }

    @Test("gestures before a screenshot are refused like other input; nothing is performed", arguments: [
        ("right_click", #"{"coordinate":[10,10]}"#), ("double_click", #"{"coordinate":[10,10]}"#),
        ("left_click_drag", #"{"start_coordinate":[1,1],"coordinate":[10,10]}"#), ("mouse_move", #"{"coordinate":[10,10]}"#),
        ("left_click", #"{"coordinate":[10,10],"text":"cmd"}"#),
    ])
    func blind(member: String, input: String) async throws {
        let http = FakeHTTP([PlannerSSE.calls(ScriptedCall("g1", member, input)), PlannerSSE.done()])
        let host = FakeHost()
        _ = await makePlanner(http).run(goal: goal, host: host)
        #expect(host.performed.isEmpty)
        let result = try #require(try sentRequest(http, 1).content(-1).first)
        #expect(resultTexts(result) == [PlannerMessages.noScreenshotYet])
    }

    @Test("ActionText renders the new forms as in the contract's DSL")
    func actionText() {
        #expect(ActionText.render(.pointerClick(x: 1, y: 2, button: .right, count: 1, modifiers: [])) == "click 1 2 right")
        #expect(ActionText.render(.pointerClick(x: 1, y: 2, button: .left, count: 2, modifiers: [.shift, .cmd])) == "click 1 2 double cmd+shift")
        #expect(ActionText.render(.pointerClick(x: 1, y: 2, button: .middle, count: 3, modifiers: [])) == "click 1 2 middle triple")
        #expect(ActionText.render(.pointerClick(x: 1, y: 2, button: .left, count: 1, modifiers: [.alt])) == "click 1 2 alt")
        #expect(ActionText.render(.pointerClick(x: 1, y: 2, button: .left, count: 1, modifiers: [])) == "click 1 2")
        #expect(ActionText.render(.pointerClick(x: 1, y: 2, button: .left, count: 5, modifiers: [])) == "click 1 2 count 5")
        #expect(ActionText.render(.drag(fromX: 10, fromY: 20, toX: 300, toY: 40, modifiers: [])) == "drag 10 20 to 300 40")
        #expect(ActionText.render(.drag(fromX: 10, fromY: 20, toX: 300, toY: 40, modifiers: [.alt, .cmd])) == "drag 10 20 to 300 40 cmd+alt")
        #expect(ActionText.render(.movePointer(x: 640, y: 360)) == "move 640 360")
        #expect(ActionText.renderForReview(.drag(fromX: 1, fromY: 2, toX: 3, toY: 4, modifiers: [])) == "drag 1 2 to 3 4")
    }

    @Test("the escalation progress note names the gestures without coordinates")
    func progressNote() {
        let note = PlannerPrompt.progressNote(stepsUsed: 3, performed: [
            (.pointerClick(x: 731, y: 452, button: .right, count: 1, modifiers: []), .ok),
            (.pointerClick(x: 731, y: 452, button: .left, count: 2, modifiers: []), .ok),
            (.pointerClick(x: 731, y: 452, button: .left, count: 3, modifiers: []), .ok),
            (.pointerClick(x: 731, y: 452, button: .middle, count: 1, modifiers: []), .ok),
            (.pointerClick(x: 731, y: 452, button: .left, count: 1, modifiers: [.cmd]), .ok),
            (.drag(fromX: 731, fromY: 452, toX: 977, toY: 452, modifiers: []), .ok),
            (.movePointer(x: 731, y: 452), .ok),
        ])
        for line in [
            "- right-clicked on the screen", "- double-clicked on the screen", "- triple-clicked on the screen",
            "- middle-clicked on the screen", "- clicked on the screen holding cmd", "- dragged on the screen", "- moved the pointer",
        ] {
            #expect(note.contains(line), "\(line)")
        }
        #expect(!note.contains("731") && !note.contains("452") && !note.contains("977"))
    }

    @Test("the prompt: what is available, when to use it, no drag across apps, and what is really unavailable")
    func promptGestures() {
        let system = PlannerPrompt.system
        for line in [
            "left_click, right_click, middle_click, double_click and triple_click at a coordinate, optionally holding modifiers given in text (for example cmd or shift+cmd)",
            "left_click_drag from start_coordinate to coordinate",
            "mouse_move (hover)",
            "Every click needs a coordinate.",
            "Use right_click for a context menu, double_click to open an item or select a word, triple_click to select a line or paragraph, left_click_drag to move a slider, select text or move an item within one window, and mouse_move to reveal a menu or tooltip.",
            "Dragging between two different apps is not possible yet: use copy and paste or the app's menus instead.",
            "Pressing or releasing the mouse button alone, holding a key down and reading the cursor position are not available here and return \"azione non supportata\".",
            "scroll with a coordinate scrolls at that point (the pointer moves there first); without one it scrolls under the pointer.",
        ] {
            #expect(system.contains(line), "\(line)")
        }
        #expect(!system.contains("Double click, right click, drag, mouse moves"))
        #expect(!system.contains("Scrolling happens under the pointer; click inside an area first"))
    }

    @Test("what cannot be got back, and the owner's files leaving the Mac, must be confirmed")
    func confirmDrags() async throws {
        let system = PlannerPrompt.system
        #expect(system.contains("deletes or overwrites what could not be got back, empties the Trash or uninstalls an app; drags or uploads the user's files to an app, a message, another person or an online or shared folder;"))
        let http = FakeHTTP(PlannerSSE.done())
        _ = await makePlanner(http).run(goal: goal, host: FakeHost())
        let tools = try sentRequest(http, 0).tools
        let confirm = try #require(tools.first { $0["name"] as? String == "request_confirmation" })
        let description = try #require(confirm["description"] as? String)
        #expect(description.contains("deletes for good"))
        #expect(description.contains("takes the user's files to an app, a message or an online folder"))
    }
}
