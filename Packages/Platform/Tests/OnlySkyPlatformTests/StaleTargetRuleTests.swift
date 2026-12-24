import CoreGraphics
import OnlySkyContract
import Testing
@testable import OnlySkyPlatform

@Suite("StaleTargetRule")
struct StaleTargetRuleTests {
    let expected = UIElement(
        id: 4, role: "AXButton", label: "Invia", value: nil,
        frame: rect(100, 100, 80, 30), enabled: true, focused: false, secure: false
    )

    func observed(role: String = "AXButton", label: String = "Invia", frame: CGRect = rect(100, 100, 80, 30)) -> ObservedElement {
        ObservedElement(role: role, label: label, frame: frame, secure: false)
    }

    @Test("unchanged element is not stale")
    func unchanged() {
        #expect(!StaleTargetRule.isStale(expected: expected, observed: observed()))
    }

    @Test("a vanished element is stale")
    func vanished() {
        #expect(StaleTargetRule.isStale(expected: expected, observed: nil))
    }

    @Test("a changed role is stale")
    func roleChanged() {
        #expect(StaleTargetRule.isStale(expected: expected, observed: observed(role: "AXLink")))
    }

    @Test("a changed label is stale")
    func labelChanged() {
        #expect(StaleTargetRule.isStale(expected: expected, observed: observed(label: "Elimina")))
    }

    @Test("moving up to 40 pt is tolerated", arguments: [
        rect(130, 100, 80, 30), rect(100, 140, 80, 30), rect(76, 76, 80, 30), rect(100, 100, 300, 90),
    ])
    func smallMove(frame: CGRect) {
        #expect(!StaleTargetRule.isStale(expected: expected, observed: observed(frame: frame)))
    }

    @Test("moving more than 40 pt is stale", arguments: [
        rect(141, 100, 80, 30), rect(100, 59, 80, 30), rect(130, 130, 80, 30),
    ])
    func bigMove(frame: CGRect) {
        #expect(StaleTargetRule.isStale(expected: expected, observed: observed(frame: frame)))
    }
}
