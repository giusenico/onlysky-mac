import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyModels

@Suite("Computer use mapping: coordinates")
struct CoordinateMappingTests {
    /// A 2x (Retina) display of 1440x900 points (2880x1800 pixels) captured at long edge 1280.
    private let retinaDownscaled = ComputerUseMapping.Geometry(pixelWidth: 1280, pixelHeight: 800, pointsPerPixel: 1.125)

    @Test("2x display, image downscaled to 1280 px: image pixels become screen points via pointsPerPixel")
    func retinaDownscaled2x() throws {
        let point = try ComputerUseMapping.screenPoint(x: 640, y: 400, in: retinaDownscaled)
        #expect(point == .init(x: 720, y: 450))
        let corner = try ComputerUseMapping.screenPoint(x: 0, y: 0, in: retinaDownscaled)
        #expect(corner == .init(x: 0, y: 0))
        let edge = try ComputerUseMapping.screenPoint(x: 1279, y: 799, in: retinaDownscaled)
        #expect(edge == .init(x: 1439, y: 899)) // 1438.875, 898.875 rounded
    }

    @Test("2x display captured at full resolution: pointsPerPixel 0.5 halves the coordinates")
    func retinaFullResolution() throws {
        let geometry = ComputerUseMapping.Geometry(pixelWidth: 2880, pixelHeight: 1800, pointsPerPixel: 0.5)
        #expect(try ComputerUseMapping.screenPoint(x: 1000, y: 601, in: geometry) == .init(x: 500, y: 301)) // 300.5 rounds away from zero
    }

    @Test("1x display downscaled from 1920x1080 to 1280x720")
    func downscaled1x() throws {
        let geometry = ComputerUseMapping.Geometry(pixelWidth: 1280, pixelHeight: 720, pointsPerPixel: 1.5)
        #expect(try ComputerUseMapping.screenPoint(x: 640, y: 360, in: geometry) == .init(x: 960, y: 540))
        #expect(try ComputerUseMapping.screenPoint(x: 10.4, y: 20.6, in: geometry) == .init(x: 16, y: 31))
    }

    @Test("the geometry comes from the captured frame")
    func geometryFromFrame() {
        let frame = CapturedFrame(jpeg: Data(), pixelWidth: 1280, pixelHeight: 800, pointsPerPixel: 1.125, takenAt: Date())
        #expect(ComputerUseMapping.Geometry(frame: frame) == retinaDownscaled)
    }

    @Test("coordinates outside the screenshot are refused", arguments: [
        (-1.0, 10.0), (10.0, -0.5), (1280.0, 10.0), (10.0, 800.0), (5000.0, 5000.0), (Double.nan, 1.0), (Double.infinity, 1.0),
    ])
    func outOfBounds(x: Double, y: Double) {
        #expect(throws: ComputerUseMappingError.outOfBounds) {
            _ = try ComputerUseMapping.screenPoint(x: x, y: y, in: retinaDownscaled)
        }
    }

    @Test("a scale that is not a finite positive number, or a result out of range, is refused before any Int conversion", arguments: [
        Double.nan, .infinity, -.infinity, 0, -1.125, 1e300,
    ])
    func badScale(pointsPerPixel: Double) {
        let geometry = ComputerUseMapping.Geometry(pixelWidth: 1280, pixelHeight: 800, pointsPerPixel: pointsPerPixel)
        #expect(throws: ComputerUseMappingError.outOfBounds) {
            _ = try ComputerUseMapping.screenPoint(x: 640, y: 400, in: geometry)
        }
        #expect(throws: ComputerUseMappingError.outOfBounds) {
            _ = try ComputerUseMapping.call(member: "left_click", input: ["coordinate": [640, 400]], geometry: geometry)
        }
    }

    @Test("left_click maps to clickPoint in screen points")
    func leftClick() throws {
        let call = try ComputerUseMapping.call(member: "left_click", input: ["coordinate": [640, 400]], geometry: retinaDownscaled)
        #expect(call == .actions([.clickPoint(x: 720, y: 450)], note: nil))
    }

    @Test("left_click with fractional coordinates is accepted")
    func leftClickFractional() throws {
        let call = try ComputerUseMapping.call(member: "left_click", input: ["coordinate": [100.5, 10.0]], geometry: retinaDownscaled)
        #expect(call == .actions([.clickPoint(x: 113, y: 11)], note: nil)) // 113.0625, 11.25
    }

    @Test("left_click outside the screenshot → outOfBounds, no action")
    func leftClickOutOfBounds() {
        #expect(throws: ComputerUseMappingError.outOfBounds) {
            _ = try ComputerUseMapping.call(member: "left_click", input: ["coordinate": [1300, 10]], geometry: retinaDownscaled)
        }
    }
}

private let keyTable: [(String, Set<Modifier>, String)] = [
    ("Return", [], "return"),
    ("return", [], "return"),
    ("Enter", [], "return"),
    ("KP_Enter", [], "return"),
    ("Tab", [], "tab"),
    ("space", [], "space"),
    ("BackSpace", [], "delete"),
    ("Backspace", [], "delete"),
    ("Delete", [], "forwarddelete"),
    ("Escape", [], "escape"),
    ("Esc", [], "escape"),
    ("Up", [], "up"),
    ("Down", [], "down"),
    ("Left", [], "left"),
    ("Right", [], "right"),
    ("Home", [], "home"),
    ("End", [], "end"),
    ("Page_Up", [], "pageup"),
    ("Prior", [], "pageup"),
    ("Page_Down", [], "pagedown"),
    ("Next", [], "pagedown"),
    ("F1", [], "f1"),
    ("F12", [], "f12"),
    ("F20", [], "f20"),
    ("a", [], "a"),
    ("A", [], "a"),
    ("5", [], "5"),
    ("ò", [], "ò"),
    ("ctrl+s", [.ctrl], "s"),
    ("cmd+s", [.cmd], "s"),
    ("command+s", [.cmd], "s"),
    ("super+c", [.cmd], "c"),
    ("Super_L+c", [.cmd], "c"),
    ("meta+v", [.cmd], "v"),
    ("cmd+shift+t", [.cmd, .shift], "t"),
    ("alt+Tab", [.alt], "tab"),
    ("option+Left", [.alt], "left"),
    ("Control_L+a", [.ctrl], "a"),
    ("control+a", [.ctrl], "a"),
    ("fn+F1", [.fn], "f1"),
    ("Shift_L+Return", [.shift], "return"),
    ("cmd+minus", [.cmd], "-"),
    ("cmd+plus", [.cmd], "+"),
    ("cmd++", [.cmd], "+"),
    ("+", [], "+"),
    ("cmd+=", [.cmd], "="),
    ("cmd+comma", [.cmd], ","),
    ("cmd+period", [.cmd], "."),
    ("cmd+slash", [.cmd], "/"),
    ("cmd+bracketleft", [.cmd], "["),
    ("cmd+bracketright", [.cmd], "]"),
    ("cmd+grave", [.cmd], "`"),
    ("CMD+SHIFT+Z", [.cmd, .shift], "z"),
    (" cmd + s ", [.cmd], "s"),
]

@Suite("Computer use mapping: keys")
struct KeyMappingTests {
    @Test("tool key syntax → OnlySky KeyChord", arguments: keyTable)
    func chord(text: String, modifiers: Set<Modifier>, key: String) throws {
        #expect(try ComputerUseMapping.keyChord(text) == KeyChord(modifiers: modifiers, key: key))
    }

    @Test("unknown or malformed keys → unknownKey, never a guess", arguments: [
        "Hyper_L", "F21", "F0", "XF86AudioPlay", "cmd+", "", "   ", "shift", "cmd+shift", "a+b", "Return+Tab",
        "cmd+notakey", "ctrl+alt+Delete+x",
    ])
    func unknown(text: String) {
        #expect(throws: ComputerUseMappingError.self) {
            _ = try ComputerUseMapping.keyChord(text)
        }
    }

    @Test("key with repeat yields that many key actions")
    func keyRepeat() throws {
        let call = try ComputerUseMapping.call(
            member: "key", input: ["text": "Tab", "repeat": 3],
            geometry: .init(pixelWidth: 10, pixelHeight: 10, pointsPerPixel: 1)
        )
        let tab = Action.key(KeyChord(modifiers: [], key: "tab"))
        #expect(call == .actions([tab, tab, tab], note: nil))
    }

    @Test("key repeat up to 10 is accepted")
    func keyRepeatTen() throws {
        let call = try ComputerUseMapping.call(
            member: "key", input: ["text": "Tab", "repeat": 10],
            geometry: .init(pixelWidth: 10, pixelHeight: 10, pointsPerPixel: 1)
        )
        guard case .actions(let actions, _) = call else {
            Issue.record("expected actions")
            return
        }
        #expect(actions.count == 10)
    }

    @Test("key repeat above 10 → an error result that says the cap; no action", arguments: [11, 100, 1_000_000])
    func keyRepeatTooLarge(count: Int) {
        #expect(throws: ComputerUseMappingError.repeatTooLarge(max: 10)) {
            _ = try ComputerUseMapping.call(
                member: "key", input: ["text": "Tab", "repeat": .integer(count)],
                geometry: .init(pixelWidth: 10, pixelHeight: 10, pointsPerPixel: 1)
            )
        }
        #expect(ComputerUseMappingError.repeatTooLarge(max: 10).message.contains("10"))
    }

    @Test("key repeat below 1 is invalid", arguments: [0, -1])
    func keyRepeatInvalid(count: Int) {
        #expect(throws: ComputerUseMappingError.invalidInput("key")) {
            _ = try ComputerUseMapping.call(
                member: "key", input: ["text": "Tab", "repeat": .integer(count)],
                geometry: .init(pixelWidth: 10, pixelHeight: 10, pointsPerPixel: 1)
            )
        }
    }
}

@Suite("Computer use mapping: members")
struct MemberMappingTests {
    private let geometry = ComputerUseMapping.Geometry(pixelWidth: 1280, pixelHeight: 800, pointsPerPixel: 1.125)

    @Test("screenshot needs no action")
    func screenshot() throws {
        #expect(try ComputerUseMapping.call(member: "screenshot", input: [:], geometry: geometry) == .screenshot)
    }

    @Test("type → type into the focused field")
    func type() throws {
        let call = try ComputerUseMapping.call(member: "type", input: ["text": "ciao \"mondo\""], geometry: geometry)
        #expect(call == .actions([.type(element: nil, text: "ciao \"mondo\"")], note: nil))
    }

    @Test("type with empty or missing text is invalid", arguments: [JSONValue.object(["text": ""]), .object([:]), .object(["text": 3])])
    func typeInvalid(input: JSONValue) {
        #expect(throws: ComputerUseMappingError.self) {
            _ = try ComputerUseMapping.call(member: "type", input: input, geometry: geometry)
        }
    }

    @Test("type: up to 2000 characters")
    func typeLimits() throws {
        let long = String(repeating: "é", count: 2000)
        #expect(try ComputerUseMapping.call(member: "type", input: ["text": .string(long)], geometry: geometry)
            == .actions([.type(element: nil, text: long)], note: nil))
    }

    @Test("type with a tab → refused: Tab is its own key action (a tab then a space could press a focused button unseen)", arguments: [
        "nome\tcognome", "\t ", "\t",
    ])
    func typeTab(text: String) {
        #expect(throws: ComputerUseMappingError.textWithControlCharacters) {
            _ = try ComputerUseMapping.call(member: "type", input: ["text": .string(text)], geometry: geometry)
        }
        let message = ComputerUseMappingError.textWithControlCharacters.message
        #expect(message.contains("Tab"))
        #expect(message.contains("key"))
    }

    @Test("type over 2000 characters → an error result asking to split it")
    func typeTooLong() {
        #expect(throws: ComputerUseMappingError.textTooLong(max: 2000)) {
            _ = try ComputerUseMapping.call(member: "type", input: ["text": .string(String(repeating: "a", count: 2001))], geometry: geometry)
        }
        let message = ComputerUseMappingError.textTooLong(max: 2000).message
        #expect(message.contains("2000"))
        #expect(message.contains("type"))
    }

    private static let enter = Action.key(KeyChord(modifiers: [], key: "return"))
    private static func line(_ text: String) -> Action { .type(element: nil, text: text) }

    @Test("type on several lines → the line, Return, the next line: each its own action, never a line break in a text", arguments: [
        ("ciao\nmondo", [line("ciao"), enter, line("mondo")]),
        ("a\r\nb", [line("a"), enter, line("b")]),
        ("a\rb", [line("a"), enter, line("b")]),
        ("riga\u{2028}due\u{2029}tre", [line("riga"), enter, line("due"), enter, line("tre")]),
        ("x\u{0085}y\u{000B}z\u{000C}w", [line("x"), enter, line("y"), enter, line("z"), enter, line("w")]),
        ("a\n\nb", [line("a"), enter, enter, line("b")]), // an empty line is only its Return
        ("a\r\n\r\nb", [line("a"), enter, enter, line("b")]),
        ("\na", [enter, line("a")]),
        ("invia\n", [line("invia"), enter]), // a final break is a final Return
        ("\n", [enter]),
        ("  uova\n  pepe ", [line("  uova"), enter, line("  pepe ")]),
    ] as [(String, [Action])])
    func typeLines(text: String, expected: [Action]) throws {
        #expect(try ComputerUseMapping.call(member: "type", input: ["text": .string(text)], geometry: geometry) == .actions(expected, note: nil))
    }

    @Test("a line break is the very action of key with Return")
    func typeReturnIsKeyReturn() throws {
        #expect(try ComputerUseMapping.call(member: "type", input: ["text": "\n"], geometry: geometry)
            == ComputerUseMapping.call(member: "key", input: ["text": "Return"], geometry: geometry))
    }

    @Test("type: at most 30 lines, a final break not counted; over → an error result asking to split it, no action")
    func typeTooManyLines() throws {
        #expect(ComputerUseMapping.maxTypeLines == 30)
        let full = Array(repeating: "r", count: 30).joined(separator: "\n")
        for (text, count) in [(full, 59), (full + "\n", 60)] {
            guard case .actions(let actions, _) = try ComputerUseMapping.call(member: "type", input: ["text": .string(text)], geometry: geometry) else {
                Issue.record("expected actions")
                return
            }
            #expect(actions.count == count)
        }
        for text in [full + "\nr", full + "\n\n", String(repeating: "\n", count: 31)] {
            #expect(throws: ComputerUseMappingError.tooManyLines(max: 30)) {
                _ = try ComputerUseMapping.call(member: "type", input: ["text": .string(text)], geometry: geometry)
            }
        }
        let message = ComputerUseMappingError.tooManyLines(max: 30).message
        #expect(message.contains("30") && message.contains("type") && message.contains("Nessuna azione eseguita"))
    }

    @Test("type: the 2000 characters are the whole text's, not one line's")
    func typeLimitWholeText() {
        let text = String(repeating: "a", count: 1200) + "\n" + String(repeating: "b", count: 800)
        #expect(throws: ComputerUseMappingError.textTooLong(max: 2000)) {
            _ = try ComputerUseMapping.call(member: "type", input: ["text": .string(text)], geometry: geometry)
        }
    }

    @Test("a tab or a control character on any line refuses the whole text", arguments: ["uno\ndue\ttre", "uno\n\u{1B}[31m", "\u{07}\nuno"])
    func typeControlOnALine(text: String) {
        #expect(throws: ComputerUseMappingError.textWithControlCharacters) {
            _ = try ComputerUseMapping.call(member: "type", input: ["text": .string(text)], geometry: geometry)
        }
    }

    @Test("type with other control characters → refused", arguments: ["\u{07}", "a\u{1B}[31m", "\u{00}", "x\u{7F}"])
    func typeControl(text: String) {
        #expect(throws: ComputerUseMappingError.textWithControlCharacters) {
            _ = try ComputerUseMapping.call(member: "type", input: ["text": .string(text)], geometry: geometry)
        }
    }

    @Test("scroll → scroll in the direction, n notches", arguments: [
        ("up", ScrollDirection.up), ("down", .down), ("left", .left), ("right", .right),
    ])
    func scroll(direction: String, expected: ScrollDirection) throws {
        let call = try ComputerUseMapping.call(
            member: "scroll", input: ["scroll_direction": .string(direction), "scroll_amount": 3], geometry: geometry
        )
        #expect(call == .actions([.scroll(expected, amount: 3)], note: nil))
    }

    @Test("scroll with a coordinate: the pointer moves there first, then the scroll; no note")
    func scrollCoordinateApplied() throws {
        let call = try ComputerUseMapping.call(
            member: "scroll", input: ["scroll_direction": "down", "scroll_amount": 5, "coordinate": [640, 400]], geometry: geometry
        )
        let point = try ComputerUseMapping.screenPoint(x: 640, y: 400, in: geometry)
        #expect(call == .actions([.movePointer(x: point.x, y: point.y), .scroll(.down, amount: 5)], note: nil))
    }

    @Test("scroll with modifiers or a bad direction/amount is refused", arguments: [
        JSONValue.object(["scroll_direction": "down", "scroll_amount": 3, "text": "shift"]),
        .object(["scroll_direction": "sideways", "scroll_amount": 3]),
        .object(["scroll_direction": "down", "scroll_amount": 0]),
        .object(["scroll_direction": "down"]),
    ])
    func scrollInvalid(input: JSONValue) {
        #expect(throws: ComputerUseMappingError.self) {
            _ = try ComputerUseMapping.call(member: "scroll", input: input, geometry: geometry)
        }
    }

    @Test("wait → milliseconds, capped at 5 s like the platform; the result says so when clamped")
    func wait() throws {
        #expect(try ComputerUseMapping.call(member: "wait", input: ["duration": 1.5], geometry: geometry)
            == .actions([.wait(ms: 1500)], note: nil))
        #expect(try ComputerUseMapping.call(member: "wait", input: ["duration": 5], geometry: geometry)
            == .actions([.wait(ms: 5000)], note: nil))
        let long = try ComputerUseMapping.call(member: "wait", input: ["duration": 6], geometry: geometry)
        guard case .actions(let actions, let note) = long else {
            Issue.record("expected actions")
            return
        }
        #expect(actions == [.wait(ms: 5000)])
        #expect(note?.contains("5 secondi") == true)
        #expect(PlannerPrompt.system.contains("5 seconds"))
    }

    @Test("members with no contract equivalent → unsupported, no action", arguments: [
        "left_mouse_down", "left_mouse_up", "cursor_position", "hold_key", "not_a_member",
    ])
    func unsupported(member: String) {
        #expect(throws: ComputerUseMappingError.unsupported(member)) {
            _ = try ComputerUseMapping.call(
                member: member,
                input: ["coordinate": [10, 10], "start_coordinate": [1, 1], "region": [0, 0, 10, 10], "text": "a", "duration": 1],
                geometry: geometry
            )
        }
    }

    @Test("left_click without a coordinate is unsupported (holding modifiers is now a pointerClick)")
    func leftClickVariants() throws {
        #expect(throws: ComputerUseMappingError.self) {
            _ = try ComputerUseMapping.call(member: "left_click", input: [:], geometry: geometry)
        }
        let call = try ComputerUseMapping.call(member: "left_click", input: ["coordinate": [10, 10], "text": "shift"], geometry: geometry)
        guard case .actions(let actions, _) = call, case .pointerClick(_, _, .left, 1, let modifiers)? = actions.first else {
            Issue.record("expected a pointerClick")
            return
        }
        #expect(modifiers == [.shift])
    }

    @Test("every error message is Italian and says the action was not done")
    func errorMessages() {
        #expect(ComputerUseMappingError.unsupported("double_click").message.contains("azione non supportata"))
        #expect(ComputerUseMappingError.unknownKey("Hyper_L").message.contains("Hyper_L"))
        #expect(ComputerUseMappingError.outOfBounds.message.contains("fuori"))
    }

    @Test("the toolset lists exactly the 17 documented members; only those with a contract action, and the read-only zoom, are enabled")
    func memberLists() {
        #expect(ComputerUseMapping.members.count == 17)
        #expect(Set(ComputerUseMapping.members).count == 17)
        #expect(ComputerUseMapping.enabledMembers == [
            "screenshot", "zoom", "left_click", "right_click", "middle_click", "double_click", "triple_click",
            "left_click_drag", "mouse_move", "type", "key", "scroll", "wait",
        ])
        #expect(ComputerUseMapping.enabledMembers.isSubset(of: Set(ComputerUseMapping.members)))
    }
}
