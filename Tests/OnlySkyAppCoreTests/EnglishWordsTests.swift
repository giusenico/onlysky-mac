// The English of what OnlySky does, asks and counts: written as it is spoken, and as safe as the Italian (a text from the screen can
// close no quote, an approval says the same thing and its button the same word).
import Foundation
import OnlySkyContract
import OnlySkyCore
import Testing
@testable import OnlySkyAppCore

private func inEnglish<T>(_ body: () throws -> T) rethrows -> T { try AppLanguage.$forced.withValue(.english, operation: body) }

@Suite("English: what OnlySky does")
struct EnglishActionTests {
    private static let label = ActionTarget(label: "Bluetooth", role: "AXCheckBox")
    private static let role = ActionTarget(label: nil, role: "AXButton")
    private static let none = ActionTarget.unknown

    private func line(_ action: Action, _ target: ActionTarget, drop: ActionTarget? = nil) -> String? {
        inEnglish { ActionLine.text(for: action, target: target, drop: drop) }
    }

    private func phrase(_ action: Action, _ target: ActionTarget, drop: ActionTarget? = nil) -> String {
        inEnglish { ActionLine.phrase(for: action, target: target, drop: drop) }
    }

    private func click(_ button: MouseButton, _ count: Int, _ modifiers: Set<Modifier> = []) -> Action {
        .pointerClick(x: 1, y: 2, button: button, count: count, modifiers: modifiers)
    }

    @Test("Clicks, of every kind")
    func clicks() {
        #expect(line(.clickElement(1), Self.label) == "Clicking “Bluetooth”")
        #expect(line(.press(1), Self.role) == "Clicking a button")
        #expect(line(.clickPoint(x: 1, y: 2), Self.none) == "Clicking")
        #expect(line(click(.left, 2), Self.label) == "Double-clicking “Bluetooth”")
        #expect(line(click(.right, 1), Self.none) == "Right-clicking")
        #expect(line(click(.left, 1, [.cmd]), Self.label) == "⌘-clicking “Bluetooth”")
        #expect(phrase(.clickElement(1), Self.label) == "click “Bluetooth”")
        #expect(phrase(click(.left, 2), Self.role) == "double-click a button")
        #expect(phrase(click(.right, 2), Self.none) == "double right-click")
        #expect(phrase(click(.left, 3, [.cmd, .shift]), Self.none) == "⇧⌘-triple-click")
    }

    @Test("Everything else")
    func others() {
        let field = ActionTarget(label: "Search", role: nil)
        #expect(line(.open(app: "Safari"), Self.none) == "Opening Safari")
        #expect(line(.type(element: 2, text: "hello"), field) == "Typing 5 characters in “Search”")
        #expect(line(.type(element: 2, text: "x"), Self.none) == "Typing 1 character")
        #expect(line(.key(KeyChord(modifiers: [.cmd], key: "return")), Self.none) == "Pressing ⌘Return")
        #expect(line(.scroll(.down, amount: 3), Self.none) == "Scrolling down")
        #expect(line(.wait(ms: 500), Self.none) == "Waiting")
        #expect(line(.movePointer(x: 1, y: 2), Self.label) == "Moving the pointer to “Bluetooth”")
        let drag = Action.drag(fromX: 1, fromY: 2, toX: 3, toY: 4, modifiers: [.alt])
        #expect(line(drag, field, drop: Self.label) == "Dragging “Search” to “Bluetooth” while holding ⌥")
        #expect(phrase(.drag(fromX: 1, fromY: 2, toX: 3, toY: 4, modifiers: []), Self.none) == "drag with the pointer")
        #expect(phrase(.type(element: 2, text: "hello"), field) == "type “hello” in “Search”")
        #expect(phrase(.scroll(.left, amount: 2), Self.none) == "scroll left by 2")
        let press = Action.stroke(points: [StrokePoint(x: 1, y: 2)], holdMs: 900, smooth: false, modifiers: [])
        let stroke = Action.stroke(points: [StrokePoint(x: 1, y: 2), StrokePoint(x: 30, y: 2)], holdMs: 0, smooth: false, modifiers: [])
        #expect([line(press, Self.none), phrase(press, Self.none)] == ["Pressing and holding", "press and hold"])
        #expect([line(stroke, Self.none), phrase(stroke, Self.none)] == ["Drawing a stroke", "draw a stroke"])
        let hold = Action.holdKey(KeyChord(modifiers: [], key: "right"), ms: 900)
        #expect([line(hold, Self.none), phrase(hold, Self.none)] == ["Holding down →", "hold down →"])
        #expect(line(.scroll(.up, amount: 2, modifiers: [.cmd]), Self.none) == "Scrolling up while holding ⌘")
        let would = inEnglish { BarReducer.dryRunPrefix }
        #expect(would + phrase(.clickElement(1), Self.label) == "I would click “Bluetooth”")
    }

    @Test("A text from the screen cannot close its quotation marks", arguments: ["OK” now “Send", "OK\" now \"Send", "OK„ now ‟Send", "OK＂ now 〞Send"])
    func quotes(label: String) {
        let shown = inEnglish { DisplayText.quoted(label, maxLength: 60) }
        #expect(shown.first == "“" && shown.last == "”")
        #expect(!shown.dropFirst().dropLast().contains { "“”„‟\"＂〞".contains($0) }, "\(shown)")
    }

    @Test("Numbers and money as English writes them")
    func numbers() {
        inEnglish {
            #expect(DisplayText.grouped(1_234_567) == "1,234,567")
            #expect(SpendPresentation.dollars(1234.5) == "$1,234.50")
            #expect(SpendPresentation.capText(12.5) == "$12.50")
            #expect(MonthlyCapField.format.format(1000.5) == "1,000.5")
            #expect(DisplayText.typedForApproval(String(repeating: "a", count: 2005), cap: 5).hasSuffix("… (2,000 more characters not shown)"))
        }
    }
}

@Suite("English: the approval")
struct EnglishApprovalTests {
    private func prompt(_ action: Action = .press(4), label: String?, reason: String) -> ApprovalPrompt {
        ApprovalPrompt(
            id: 1, request: ConfirmationRequest(action: action, targetLabel: label, appName: "Mail", reason: reason),
            deadline: Date(timeIntervalSinceReferenceDate: 0)
        )
    }

    @Test("«Send» when what is approved sends, whichever language the reason or the button is in", arguments: AppLanguage.allCases)
    func sends(interface: AppLanguage) {
        let send = interface == .italian ? "Invia" : "Send"
        let confirm = interface == .italian ? "Conferma" : "Approve"
        AppLanguage.$forced.withValue(interface) {
            #expect(prompt(label: "Send", reason: "the label says “send”").approveTitle == send)
            #expect(prompt(label: "Invia", reason: "l'etichetta contiene «invia»").approveTitle == send)
            #expect(prompt(label: nil, reason: "sending a message").approveTitle == send)
            #expect(prompt(label: nil, reason: "invio di un messaggio").approveTitle == send)
            #expect(prompt(label: "Forward", reason: "risky button").approveTitle == send)
            #expect(prompt(label: "Delete", reason: "the label says “delete”").approveTitle == confirm)
            #expect(prompt(label: "Elimina", reason: "l'etichetta contiene «elimina»").approveTitle == confirm)
            // The word that made it ask is not «send», even if the button's name has it further on.
            #expect(prompt(label: "Don't send", reason: "unknown button").approveTitle == confirm)
        }
    }

    @Test("What it says of the action")
    func words() {
        inEnglish {
            let typed = prompt(.type(element: 2, text: "Hello"), label: "Message", reason: "pasted text")
            #expect(typed.actionText == "Type the text below in “Message”")
            #expect(typed.typedCountText == "5 characters")
            #expect(typed.reasonText == "Reason: pasted text")
            let press = prompt(label: "Send", reason: "x")
            #expect(press.actionText == "Press “Send”")
            #expect(press.targetText == nil)
            #expect(prompt(.key(KeyChord(modifiers: [], key: "return")), label: "Message", reason: "x").targetText == "Item: “Message”")
            #expect(prompt(label: nil, reason: "x").actionText == "Press this item")
        }
    }
}
