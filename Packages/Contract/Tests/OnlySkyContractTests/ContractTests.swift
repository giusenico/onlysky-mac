import Foundation
import Testing
@testable import OnlySkyContract

// Foundation-only spelling, as a Foundation-only module (Core) has to write it.
func rect(_ x: Double, _ y: Double, _ width: Double, _ height: Double) -> CGRect {
    CGRect(origin: CGPoint(x: x, y: y), size: CGSize(width: width, height: height))
}

private func makeElement(_ id: Int, label: String = "Send") -> UIElement {
    UIElement(
        id: id,
        role: "AXButton",
        label: label,
        value: nil,
        frame: rect(10, 20, 80, 24),
        enabled: true,
        focused: false,
        secure: false
    )
}

private func makeSnapshot(_ elements: [UIElement]) -> UISnapshot {
    UISnapshot(
        appName: "Mail",
        bundleID: "com.apple.mail",
        windowTitle: "Inbox",
        elements: elements,
        takenAt: Date(timeIntervalSince1970: 0)
    )
}

@Suite("UISnapshot")
struct UISnapshotTests {
    @Test("element(_:) returns the element whose id matches")
    func elementByID() {
        let snapshot = makeSnapshot([makeElement(1, label: "Cancel"), makeElement(3, label: "Send"), makeElement(7)])
        let found = snapshot.element(3)
        #expect(found?.id == 3)
        #expect(found?.label == "Send")
    }

    @Test("element(_:) returns nil when the id is absent")
    func elementMissing() {
        let snapshot = makeSnapshot([makeElement(1), makeElement(2)])
        #expect(snapshot.element(3) == nil)
        #expect(makeSnapshot([]).element(3) == nil)
    }

    @Test("element(_:) does not use the id as an array index")
    func elementNotIndexed() {
        let snapshot = makeSnapshot([makeElement(10), makeElement(3), makeElement(0)])
        #expect(snapshot.element(3)?.id == 3)
        #expect(snapshot.element(0)?.id == 0)
        #expect(snapshot.element(1) == nil)
    }
}

@Suite("ActionDSL")
struct ActionDSLTests {
    static let verbs = ["press", "click", "type", "key", "scroll", "open", "wait", "say", "ask", "escalate", "done", "drag", "move"]

    @Test("reference mentions every verb of the action language", arguments: verbs)
    func containsVerb(_ verb: String) {
        let lines = ActionDSL.reference.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        #expect(lines.contains { $0 == verb || $0.hasPrefix(verb + " ") }, "no line starts with '\(verb)'")
    }

    @Test("reference states the one-action-per-line rule")
    func onePerLine() {
        #expect(ActionDSL.reference.lowercased().contains("one action per line"))
    }

    @Test("reference shows every documented form")
    func forms() {
        let reference = ActionDSL.reference
        for form in ["press #", "click #", "click 640 360", "click 640 360 right", "drag 10 20 to 300 40", "move 640 360",
                     "type #", "type \"", "key cmd+s", "scroll down 3", "open \"", "wait 300", "say \"", "ask \""] {
            #expect(reference.contains(form), "missing form '\(form)'")
        }
    }
}

@Suite("Contract value types")
struct ContractValueTests {
    @Test("UIElement round-trips through Codable")
    func elementCodable() throws {
        let element = UIElement(
            id: 12, role: "AXTextField", label: "To", value: "a@b.c",
            frame: rect(1.5, 2, 300, 22),
            enabled: true, focused: true, secure: false
        )
        let data = try JSONEncoder().encode(element)
        let decoded = try JSONDecoder().decode(UIElement.self, from: data)
        #expect(decoded == element)
    }

    @Test("UIElement equality compares every field, frame included")
    func elementEquality() {
        let base = UIElement(id: 1, role: "AXButton", label: "Send", value: nil, frame: rect(0, 0, 10, 10), enabled: true, focused: false, secure: false)
        #expect(base == UIElement(id: 1, role: "AXButton", label: "Send", value: nil, frame: rect(0, 0, 10, 10), enabled: true, focused: false, secure: false))
        let variants = [
            UIElement(id: 2, role: "AXButton", label: "Send", value: nil, frame: rect(0, 0, 10, 10), enabled: true, focused: false, secure: false),
            UIElement(id: 1, role: "AXLink", label: "Send", value: nil, frame: rect(0, 0, 10, 10), enabled: true, focused: false, secure: false),
            UIElement(id: 1, role: "AXButton", label: "Invia", value: nil, frame: rect(0, 0, 10, 10), enabled: true, focused: false, secure: false),
            UIElement(id: 1, role: "AXButton", label: "Send", value: "", frame: rect(0, 0, 10, 10), enabled: true, focused: false, secure: false),
            UIElement(id: 1, role: "AXButton", label: "Send", value: nil, frame: rect(1, 0, 10, 10), enabled: true, focused: false, secure: false),
            UIElement(id: 1, role: "AXButton", label: "Send", value: nil, frame: rect(0, 1, 10, 10), enabled: true, focused: false, secure: false),
            UIElement(id: 1, role: "AXButton", label: "Send", value: nil, frame: rect(0, 0, 11, 10), enabled: true, focused: false, secure: false),
            UIElement(id: 1, role: "AXButton", label: "Send", value: nil, frame: rect(0, 0, 10, 11), enabled: true, focused: false, secure: false),
            UIElement(id: 1, role: "AXButton", label: "Send", value: nil, frame: rect(0, 0, 10, 10), enabled: false, focused: false, secure: false),
            UIElement(id: 1, role: "AXButton", label: "Send", value: nil, frame: rect(0, 0, 10, 10), enabled: true, focused: true, secure: false),
            UIElement(id: 1, role: "AXButton", label: "Send", value: nil, frame: rect(0, 0, 10, 10), enabled: true, focused: false, secure: true),
        ]
        for variant in variants {
            #expect(base != variant)
        }
    }

    @Test("UIElement decodes JSON without a value key")
    func elementDecodesMissingValue() throws {
        let json = #"{"id":4,"role":"AXButton","label":"OK","frame":[[1,2],[3,4]],"enabled":true,"focused":false,"secure":false}"#
        let element = try JSONDecoder().decode(UIElement.self, from: Data(json.utf8))
        #expect(element == UIElement(id: 4, role: "AXButton", label: "OK", value: nil, frame: rect(1, 2, 3, 4), enabled: true, focused: false, secure: false))
    }

    @Test("KeyChord equality ignores modifier order")
    func keyChordSet() {
        let a = KeyChord(modifiers: [.cmd, .shift], key: "s")
        let b = KeyChord(modifiers: [.shift, .cmd], key: "s")
        #expect(a == b)
        #expect(Action.key(a) == Action.key(b))
        #expect(Action.key(a) != Action.key(KeyChord(modifiers: [.cmd], key: "s")))
    }

    @Test("Modifier lists every case with stable raw values")
    func modifiers() {
        #expect(Modifier.allCases.map(\.rawValue) == ["cmd", "shift", "alt", "ctrl", "fn"])
    }

    @Test("Action cases carry their associated values")
    func actions() {
        let all: [Action] = [
            .press(1), .clickElement(2), .clickPoint(x: 640, y: 360),
            .type(element: 7, text: "hi"), .type(element: nil, text: "hi"),
            .key(KeyChord(modifiers: [.cmd], key: "s")),
            .scroll(.down, amount: 3), .open(app: "Safari"), .wait(ms: 300),
            .say("done"), .ask("which file?"), .escalate, .done,
            .pointerClick(x: 640, y: 360, button: .right, count: 1, modifiers: []),
            .drag(fromX: 10, fromY: 20, toX: 300, toY: 40, modifiers: [.alt]),
            .movePointer(x: 640, y: 360),
        ]
        #expect(Set(all.map { "\($0)" }).count == all.count)
        #expect(Action.type(element: 7, text: "hi") != Action.type(element: nil, text: "hi"))
    }

    @Test("MouseButton: stable raw values, Codable as its raw value")
    func mouseButton() throws {
        let buttons: [MouseButton] = [.left, .right, .middle]
        #expect(buttons.map(\.rawValue) == ["left", "right", "middle"])
        let encoded = try JSONEncoder().encode(buttons)
        #expect(String(decoding: encoded, as: UTF8.self) == #"["left","right","middle"]"#)
        #expect(try JSONDecoder().decode([MouseButton].self, from: encoded) == buttons)
        #expect(MouseButton(rawValue: "center") == nil)
    }

    @Test("pointer gestures: equality compares every value, modifiers as a set; clickPoint stays its own case")
    func pointerGestures() {
        let click = Action.pointerClick(x: 1, y: 2, button: .left, count: 2, modifiers: [.cmd, .shift])
        #expect(click == .pointerClick(x: 1, y: 2, button: .left, count: 2, modifiers: [.shift, .cmd]))
        for variant: Action in [
            .pointerClick(x: 9, y: 2, button: .left, count: 2, modifiers: [.cmd, .shift]),
            .pointerClick(x: 1, y: 9, button: .left, count: 2, modifiers: [.cmd, .shift]),
            .pointerClick(x: 1, y: 2, button: .middle, count: 2, modifiers: [.cmd, .shift]),
            .pointerClick(x: 1, y: 2, button: .left, count: 3, modifiers: [.cmd, .shift]),
            .pointerClick(x: 1, y: 2, button: .left, count: 2, modifiers: [.cmd]),
        ] {
            #expect(click != variant)
        }
        #expect(Action.pointerClick(x: 1, y: 2, button: .left, count: 1, modifiers: []) != .clickPoint(x: 1, y: 2))

        let drag = Action.drag(fromX: 1, fromY: 2, toX: 3, toY: 4, modifiers: [.alt])
        #expect(drag == .drag(fromX: 1, fromY: 2, toX: 3, toY: 4, modifiers: [.alt]))
        for variant: Action in [
            .drag(fromX: 0, fromY: 2, toX: 3, toY: 4, modifiers: [.alt]),
            .drag(fromX: 1, fromY: 0, toX: 3, toY: 4, modifiers: [.alt]),
            .drag(fromX: 1, fromY: 2, toX: 0, toY: 4, modifiers: [.alt]),
            .drag(fromX: 1, fromY: 2, toX: 3, toY: 0, modifiers: [.alt]),
            .drag(fromX: 1, fromY: 2, toX: 3, toY: 4, modifiers: []),
        ] {
            #expect(drag != variant)
        }
        #expect(Action.movePointer(x: 5, y: 6) == .movePointer(x: 5, y: 6))
        #expect(Action.movePointer(x: 5, y: 6) != .movePointer(x: 6, y: 5))
        #expect(Action.movePointer(x: 5, y: 6) != .clickPoint(x: 5, y: 6))
    }

    @Test("ExecutionMode and ActionOutcome")
    func modesAndOutcomes() throws {
        #expect(ExecutionMode.dryRun.rawValue == "dryRun")
        #expect(ExecutionMode(rawValue: "act") == .act)
        let encoded = try JSONEncoder().encode([ExecutionMode.dryRun])
        #expect(String(decoding: encoded, as: UTF8.self) == "[\"dryRun\"]")
        #expect(ActionOutcome.failed("x") == .failed("x"))
        #expect(ActionOutcome.failed("x") != .staleTarget)
        #expect(ScrollDirection(rawValue: "left") == .left)
    }

    @Test("Every struct has a public memberwise init")
    func memberwiseInits() {
        let element = makeElement(3)
        let snapshot = makeSnapshot([element])
        let frame = CapturedFrame(jpeg: Data([0xFF, 0xD8]), pixelWidth: 1280, pixelHeight: 720, pointsPerPixel: 1.5, takenAt: Date(timeIntervalSince1970: 0))
        let transcript = Transcript(text: "scorri giù", language: "it", isFinal: true)
        let context = GateContext(utterance: "invia la mail", appName: "Mail", bundleID: "com.apple.mail")
        let request = ConfirmationRequest(action: .press(3), targetLabel: "Send", appName: "Mail", reason: "send")
        let turn = ExecutorTurn(utterance: "invia", snapshot: snapshot, recentActions: ["press #3"])
        let usage = Usage(model: "claude-haiku-5-5", inputTokens: 10, cacheReadTokens: 2000, cacheWriteTokens: 0, outputTokens: 5)

        #expect(frame.pixelWidth == 1280 && frame.pixelHeight == 720 && frame.jpeg.count == 2)
        #expect(transcript.isFinal && transcript.language == "it")
        #expect(context.bundleID == "com.apple.mail")
        #expect(request.targetLabel == "Send" && request.action == .press(3))
        #expect(request.targetFrame == nil)
        let framed = ConfirmationRequest(action: .press(3), targetLabel: "Send", appName: "Mail", reason: "send", targetFrame: rect(10, 20, 80, 24))
        #expect(framed.targetFrame == rect(10, 20, 80, 24))
        #expect(framed != request)
        #expect(turn.snapshot == snapshot && turn.recentActions == ["press #3"])
        #expect(usage.cacheReadTokens == 2000)
        #expect(InputEvent.talkDown != InputEvent.talkUp)
        #expect(InputEvent.talkCancelled != InputEvent.talkUp && InputEvent.talkCancelled != InputEvent.userActivity)
        #expect(InputEvent.escapePressed != InputEvent.doubleEscape && InputEvent.escapePressed != InputEvent.userActivity)
    }
}
