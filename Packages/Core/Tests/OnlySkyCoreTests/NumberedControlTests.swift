// What may have a number on it, and what the number does there: what a click on its name would.
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyCore

@Suite("What gets a number")
struct NumberedControlTests {
    private func element(_ role: String, _ label: String = "Uno", enabled: Bool = true) -> UIElement {
        UIElement(id: 7, role: role, label: label, value: nil, frame: CGRect(x: 0, y: 0, width: 50, height: 20), enabled: enabled, focused: false, secure: false)
    }

    @Test("Controls that can be pressed or written in, as the matcher acts on them; a cell is clicked", arguments: [
        ("AXButton", Action.press(7)), ("AXLink", .press(7)), ("AXCheckBox", .press(7)), ("AXPopUpButton", .press(7)), ("AXTextField", .clickElement(7)), ("AXTextArea", .clickElement(7)),
        ("AXCell", .clickElement(7)),
    ])
    func action(_ role: String, _ action: Action) {
        #expect(NumberedControl.action(for: element(role)) == action)
        #expect(NumberedControl.action(for: element(role, "")) == action)
    }

    @Test("Nothing on what is not a control, on what a click would change by itself, nor on a disabled one")
    func none() {
        for role in ["AXStaticText", "AXGroup", "AXImage", "AXSlider", "AXIncrementor", "AXColorWell", "AXWebArea"] { #expect(NumberedControl.action(for: element(role)) == nil, "\(role)") }
        #expect(NumberedControl.kind(of: element("AXButton", enabled: false)) == nil)
    }

    @Test("Too many: the cells are left out first, then the links")
    func order() { #expect(NumberedControl.Kind.cell < .link && NumberedControl.Kind.link < .control) }
}
