// Talk-key chords: on the Italian layout right ⌥ types @ # [ … — such a hold is typing, not talking.
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyPlatform

@Suite("InputInterpreter talk-key chords")
struct TalkChordTests {
    static let alternate: UInt64 = 0x0008_0000
    static let rightAltDown = RawInputEvent(kind: .flagsChanged, keyCode: 61, flags: alternate | 0x40)
    static let rightAltUp = RawInputEvent(kind: .flagsChanged, keyCode: 61, flags: 0x100)
    /// The "ò" key (kVK_ANSI_Semicolon position): with right ⌥ on the Italian layout it types "@".
    static let oDown = RawInputEvent(kind: .keyDown, keyCode: 41, flags: alternate | 0x40)
    static let oUp = RawInputEvent(kind: .keyUp, keyCode: 41, flags: alternate | 0x40)
    static let escape = RawInputEvent(kind: .keyDown, keyCode: 53, flags: alternate | 0x40)

    let clock = FakeClock()

    func interpreter(currentFlags: @escaping () -> UInt64 = { 0 }) -> InputInterpreter {
        InputInterpreter(clock: { [clock] in clock.now }, currentFlags: currentFlags)
    }

    @Test("right ⌥ + ò (types @): talkDown at once, one talkCancelled, no talkUp on release")
    func typingAt() {
        var sut = interpreter()
        // Emitted on the key-down itself: nothing waits for a possible chord.
        #expect(sut.interpret(Self.rightAltDown) == [.talkDown])
        clock.advance(0.3)
        #expect(sut.interpret(Self.oDown) == [.talkCancelled, .userActivity])
        #expect(sut.interpret(Self.oUp) == [])
        clock.advance(0.3)
        #expect(sut.interpret(Self.rightAltUp) == [])
    }

    @Test("the cancel is not throttled with userActivity")
    func cancelUnthrottled() {
        var sut = interpreter()
        #expect(sut.interpret(RawInputEvent(kind: .mouseDown)) == [.userActivity])
        #expect(sut.interpret(Self.rightAltDown) == [.talkDown])
        #expect(sut.interpret(Self.oDown) == [.talkCancelled]) // activity throttled, the cancel is not
    }

    @Test("modifier-only changes during the hold do not cancel", arguments: [
        56, 60, // shift
        58, // left option
        55, 54, // command
        59, 62, // control
        63, // fn
        57, // caps lock
    ])
    func modifiersDoNotCancel(keyCode: Int) {
        var sut = interpreter()
        #expect(sut.interpret(Self.rightAltDown) == [.talkDown])
        #expect(!sut.interpret(RawInputEvent(kind: .flagsChanged, keyCode: keyCode, flags: Self.alternate | 0x40 | 0x2_0000)).contains(.talkCancelled))
        #expect(!sut.interpret(RawInputEvent(kind: .flagsChanged, keyCode: keyCode, flags: Self.alternate | 0x40)).contains(.talkCancelled))
        #expect(sut.interpret(Self.rightAltUp) == [.talkUp])
    }

    @Test("right ⌥ down, shift down/up, right ⌥ up: a normal talkDown/talkUp pair")
    func shiftDuringHold() {
        var sut = interpreter()
        let shiftDown = RawInputEvent(kind: .flagsChanged, keyCode: 56, flags: Self.alternate | 0x40 | 0x2_0002)
        let shiftUp = RawInputEvent(kind: .flagsChanged, keyCode: 56, flags: Self.alternate | 0x40)
        var events: [InputEvent] = []
        for event in [Self.rightAltDown, shiftDown, shiftUp, Self.rightAltUp] {
            events += sut.interpret(event)
            clock.advance(0.3)
        }
        #expect(events.filter { $0 != .userActivity } == [.talkDown, .talkUp])
    }

    @Test("mouse movement, clicks, drags and scrolls during the hold do not cancel")
    func mouseDoesNotCancel() {
        var sut = interpreter()
        #expect(sut.interpret(Self.rightAltDown) == [.talkDown])
        for kind: RawInputEvent.Kind in [.mouseMoved, .mouseDown, .mouseUp, .mouseDragged, .scrollWheel] {
            clock.advance(0.3)
            // No cancel; a pointer move is not activity either.
            #expect(sut.interpret(RawInputEvent(kind: kind, flags: Self.alternate | 0x40)) == (kind == .mouseMoved ? [] : [.userActivity]))
        }
        #expect(sut.interpret(Self.rightAltUp) == [.talkUp])
    }

    @Test("auto-repeat and further keys emit no second cancel")
    func oneCancelPerHold() {
        var sut = interpreter()
        _ = sut.interpret(Self.rightAltDown)
        #expect(sut.interpret(Self.oDown).filter { $0 == .talkCancelled }.count == 1)
        for _ in 0..<5 {
            clock.advance(0.3)
            #expect(!sut.interpret(RawInputEvent(kind: .keyDown, keyCode: 41, flags: Self.alternate | 0x40, isAutorepeat: true)).contains(.talkCancelled))
        }
        _ = sut.interpret(Self.oUp)
        #expect(!sut.interpret(RawInputEvent(kind: .keyDown, keyCode: 39, flags: Self.alternate | 0x40)).contains(.talkCancelled)) // à → #
        #expect(sut.interpret(Self.rightAltUp) == [])
    }

    @Test("an auto-repeating key pressed before the hold does not cancel it")
    func autorepeatFromBefore() {
        var sut = interpreter()
        _ = sut.interpret(RawInputEvent(kind: .keyDown, keyCode: 0))
        #expect(sut.interpret(Self.rightAltDown) == [.talkDown])
        #expect(!sut.interpret(RawInputEvent(kind: .keyDown, keyCode: 0, flags: Self.alternate | 0x40, isAutorepeat: true)).contains(.talkCancelled))
        #expect(sut.interpret(Self.rightAltUp) == [.talkUp])
    }

    @Test("after a cancelled hold, a clean hold gives a normal pair")
    func cleanHoldAfterCancel() {
        var sut = interpreter()
        _ = sut.interpret(Self.rightAltDown)
        _ = sut.interpret(Self.oDown)
        _ = sut.interpret(Self.oUp)
        #expect(sut.interpret(Self.rightAltUp) == [])
        #expect(sut.interpret(Self.rightAltDown) == [.talkDown])
        #expect(sut.interpret(Self.rightAltUp) == [.talkUp])
        // And a second chord after that is cancelled again.
        #expect(sut.interpret(Self.rightAltDown) == [.talkDown])
        #expect(sut.interpret(Self.oDown).contains(.talkCancelled))
    }

    @Test("Escape during a hold keeps its meaning: no cancel, double Escape still fires, the hold still ends with talkUp")
    func escapeDuringHold() {
        var sut = interpreter()
        #expect(sut.interpret(Self.rightAltDown) == [.talkDown])
        #expect(sut.interpret(Self.escape) == [.userActivity, .escapePressed])
        clock.advance(0.1)
        #expect(sut.interpret(Self.escape) == [.escapePressed, .doubleEscape])
        #expect(sut.interpret(Self.rightAltUp) == [.talkUp])
    }

    @Test("double Escape also works during a hold that was already cancelled")
    func escapeAfterCancel() {
        var sut = interpreter()
        _ = sut.interpret(Self.rightAltDown)
        _ = sut.interpret(Self.oDown)
        _ = sut.interpret(Self.escape)
        clock.advance(0.1)
        #expect(sut.interpret(Self.escape).contains(.doubleEscape))
        #expect(sut.interpret(Self.rightAltUp) == [])
    }

    @Test("OnlySky's own synthetic key-downs during the hold do not cancel it")
    func syntheticDoesNotCancel() {
        var sut = interpreter()
        _ = sut.interpret(Self.rightAltDown)
        let synthetic = RawInputEvent(kind: .keyDown, keyCode: 41, flags: Self.alternate | 0x40, userData: SyntheticEventMarker.userData)
        #expect(sut.interpret(synthetic) == [])
        #expect(sut.interpret(Self.rightAltUp) == [.talkUp])
    }

    @Test("a key-down without the talk key held is plain activity")
    func noHold() {
        var sut = interpreter()
        #expect(sut.interpret(Self.oDown) == [.userActivity])
    }

    @Test("every talk key works the same: F13, right ⌘, fn", arguments: [
        (TalkKey(keyCode: 105), RawInputEvent(kind: .keyDown, keyCode: 105), RawInputEvent(kind: .keyUp, keyCode: 105)),
        (TalkKey(keyCode: 54), RawInputEvent(kind: .flagsChanged, keyCode: 54, flags: 0x10_0010), RawInputEvent(kind: .flagsChanged, keyCode: 54, flags: 0x100)),
        (TalkKey(keyCode: 63), RawInputEvent(kind: .flagsChanged, keyCode: 63, flags: 0x80_0000), RawInputEvent(kind: .flagsChanged, keyCode: 63, flags: 0x100)),
    ])
    func otherTalkKeys(key: TalkKey, down: RawInputEvent, up: RawInputEvent) {
        var sut = InputInterpreter(talkKey: key, clock: { [clock] in clock.now })
        #expect(sut.interpret(down) == [.talkDown])
        #expect(sut.interpret(RawInputEvent(kind: .keyDown, keyCode: 8)).contains(.talkCancelled)) // c
        #expect(sut.interpret(up) == [])
        #expect(sut.interpret(down) == [.talkDown])
        #expect(sut.interpret(up) == [.talkUp])
    }

    // MARK: Tap disabled and re-enabled mid-hold

    @Test("cancelled hold released while the tap was disabled: no talkUp, and the next press is a normal talkDown")
    func reenableAfterCancelReleased() {
        var flags: UInt64 = Self.alternate | 0x40
        var sut = interpreter(currentFlags: { flags })
        _ = sut.interpret(Self.rightAltDown)
        _ = sut.interpret(Self.oDown)
        flags = 0x100
        #expect(sut.tapReenabled() == [])
        #expect(sut.interpret(Self.rightAltDown) == [.talkDown])
        #expect(sut.interpret(Self.rightAltUp) == [.talkUp])
    }

    @Test("cancelled hold still held after the re-enable: stays cancelled until released, then clears")
    func reenableAfterCancelStillHeld() {
        var flags: UInt64 = Self.alternate | 0x40
        var sut = interpreter(currentFlags: { flags })
        _ = sut.interpret(Self.rightAltDown)
        _ = sut.interpret(Self.oDown)
        #expect(sut.tapReenabled() == [])
        flags = 0x100
        #expect(sut.interpret(Self.rightAltUp) == [])
        flags = Self.alternate | 0x40
        #expect(sut.interpret(Self.rightAltDown) == [.talkDown])
        #expect(sut.interpret(Self.rightAltUp) == [.talkUp])
    }

    @Test("a hold resynced by the re-enable can still be cancelled by typing")
    func reenableThenType() {
        var sut = interpreter(currentFlags: { Self.alternate | 0x40 })
        #expect(sut.tapReenabled() == [.talkDown]) // press lost while disabled
        #expect(sut.interpret(Self.oDown).contains(.talkCancelled))
        #expect(sut.interpret(Self.rightAltUp) == [])
    }

    @Test("a hold not cancelled keeps going through a re-enable, and typing afterwards cancels it")
    func reenableMidHold() {
        var sut = interpreter(currentFlags: { Self.alternate | 0x40 })
        #expect(sut.interpret(Self.rightAltDown) == [.talkDown])
        #expect(sut.tapReenabled() == [])
        #expect(sut.interpret(Self.oDown).contains(.talkCancelled))
        #expect(sut.interpret(Self.rightAltUp) == [])
    }
}
