// User activity (it suspends a running turn) is a deliberate action only: a button, a drag, a scroll or a
// key press. Moving the pointer, releasing a key or touching a modifier alone is not, and never uses up
// the 250 ms throttle slot.
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyPlatform

@Suite("InputInterpreter user activity filter")
struct UserActivityFilterTests {
    static let shiftDown = RawInputEvent(kind: .flagsChanged, keyCode: 56, flags: 0x2_0002)
    static let shiftUp = RawInputEvent(kind: .flagsChanged, keyCode: 56, flags: 0x100)
    static let commandDown = RawInputEvent(kind: .flagsChanged, keyCode: 55, flags: 0x10_0008)
    static let aDown = RawInputEvent(kind: .keyDown, keyCode: 0)
    static let aUp = RawInputEvent(kind: .keyUp, keyCode: 0)
    static let click = RawInputEvent(kind: .mouseDown)
    static let move = RawInputEvent(kind: .mouseMoved)

    let clock = FakeClock()

    func interpreter() -> InputInterpreter {
        InputInterpreter(clock: { [clock] in clock.now })
    }

    static let reported: [RawInputEvent] = [
        RawInputEvent(kind: .mouseDown), RawInputEvent(kind: .mouseUp), RawInputEvent(kind: .mouseDragged),
        RawInputEvent(kind: .scrollWheel), aDown, RawInputEvent(kind: .keyDown, keyCode: 36), // return
    ]

    static let ignored: [RawInputEvent] = [
        move, aUp, shiftDown, shiftUp, commandDown,
        RawInputEvent(kind: .flagsChanged, keyCode: 58, flags: 0x8_0020), // left option
        RawInputEvent(kind: .flagsChanged, keyCode: 57, flags: 0x1_0000), // caps lock
    ]

    @Test("buttons (down and up), drags, scrolls and key downs are user activity", arguments: reported)
    func reportedKinds(event: RawInputEvent) {
        var sut = interpreter()
        #expect(sut.interpret(event) == [.userActivity])
    }

    @Test("pointer moves, key ups and modifier-only changes are not", arguments: ignored)
    func ignoredKinds(event: RawInputEvent) {
        var sut = interpreter()
        #expect(sut.interpret(event) == [])
        clock.advance(1)
        #expect(sut.interpret(event) == [])
    }

    @Test("a move never uses up the throttle slot: move then click within 250 ms → the click is reported")
    func moveThenClick() {
        var sut = interpreter()
        #expect(sut.interpret(Self.move) == [])
        clock.advance(0.05)
        #expect(sut.interpret(Self.move) == [])
        clock.advance(0.05)
        #expect(sut.interpret(Self.click) == [.userActivity])
    }

    @Test("ignored kinds in a stream of moves, modifiers and key ups leave the slot free for the key down")
    func ignoredThenKeyDown() {
        var sut = interpreter()
        for event in [Self.commandDown, Self.move, Self.aUp, Self.shiftUp] {
            #expect(sut.interpret(event) == [])
            clock.advance(0.02)
        }
        #expect(sut.interpret(Self.aDown) == [.userActivity])
    }

    @Test("two clicks within 250 ms → one report; the throttle is kept")
    func twoClicks() {
        var sut = interpreter()
        #expect(sut.interpret(Self.click) == [.userActivity])
        clock.advance(0.1)
        #expect(sut.interpret(RawInputEvent(kind: .mouseUp)) == [])
        clock.advance(0.1)
        #expect(sut.interpret(Self.click) == [])
        clock.advance(0.1)
        #expect(sut.interpret(Self.click) == [.userActivity])
    }

    @Test("key down then key up → one report, even when the key up comes after the 250 ms")
    func keyDownThenUp() {
        var sut = interpreter()
        #expect(sut.interpret(Self.aDown) == [.userActivity])
        clock.advance(0.1)
        #expect(sut.interpret(Self.aUp) == [])
        clock.advance(0.5)
        #expect(sut.interpret(Self.aUp) == [])
    }

    @Test("⌘ then C: the modifier is not reported, the key down is")
    func modifierThenKey() {
        var sut = interpreter()
        #expect(sut.interpret(Self.commandDown) == [])
        clock.advance(0.01)
        #expect(sut.interpret(RawInputEvent(kind: .keyDown, keyCode: 8, flags: 0x10_0008)) == [.userActivity])
    }

    @Test("synthetic events stay excluded and do not use up the slot either")
    func syntheticExcluded() {
        var sut = interpreter()
        let marker = SyntheticEventMarker.userData
        for kind: RawInputEvent.Kind in [.mouseDown, .mouseUp, .mouseDragged, .scrollWheel, .keyDown, .mouseMoved] {
            #expect(sut.interpret(RawInputEvent(kind: kind, userData: marker)) == [])
        }
        #expect(sut.interpret(Self.click) == [.userActivity])
    }

    @Test("talk key and Escape unchanged: talkDown/talkUp without activity, Esc is activity, double Esc fires")
    func talkAndEscapeUnchanged() {
        var sut = interpreter()
        #expect(sut.interpret(RawInputEvent(kind: .flagsChanged, keyCode: 61, flags: 0x8_0040)) == [.talkDown])
        #expect(sut.interpret(Self.move) == [])
        #expect(sut.interpret(RawInputEvent(kind: .flagsChanged, keyCode: 61, flags: 0x100)) == [.talkUp])
        let escape = RawInputEvent(kind: .keyDown, keyCode: 53)
        #expect(sut.interpret(escape) == [.userActivity, .escapePressed])
        clock.advance(0.1)
        #expect(sut.interpret(escape) == [.escapePressed, .doubleEscape])
    }
}
