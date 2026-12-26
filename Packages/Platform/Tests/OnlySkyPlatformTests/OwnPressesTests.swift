import CoreGraphics
import Testing
@testable import OnlySkyPlatform

/// Events are made here and never posted.
@Suite("OnlySky's own presses are remembered")
struct OwnPressesTests {
    private func event(_ type: CGEventType, _ button: CGMouseButton = .left, at point: CGPoint) throws -> CGEvent {
        try #require(CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: button))
    }

    @Test("The last button that went down, whichever, and where; moves, releases and keys are none")
    func last() throws {
        let presses = OwnPresses()
        presses.note(try event(.mouseMoved, at: CGPoint(x: 1, y: 1)), at: 1)
        #expect(presses.last == nil)
        presses.note(try event(.leftMouseDown, at: CGPoint(x: 30, y: 40)), at: 2)
        #expect(presses.last == OwnPress(point: CGPoint(x: 30, y: 40), at: 2))
        presses.note(try event(.leftMouseUp, at: CGPoint(x: 31, y: 41)), at: 3)
        presses.note(try #require(CGEvent(keyboardEventSource: nil, virtualKey: 36, keyDown: true)), at: 4)
        #expect(presses.last?.at == 2)
        presses.note(try event(.rightMouseDown, .right, at: CGPoint(x: 5, y: 6)), at: 5)
        #expect(presses.last == OwnPress(point: CGPoint(x: 5, y: 6), at: 5))
        presses.note(try event(.otherMouseDown, .center, at: CGPoint(x: 7, y: 8)), at: 6)
        #expect(presses.last?.at == 6)
    }
}
