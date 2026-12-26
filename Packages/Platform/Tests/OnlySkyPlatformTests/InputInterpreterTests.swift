import OnlySkyContract
import Testing
@testable import OnlySkyPlatform

@Suite("DoubleEscapeDetector")
struct DoubleEscapeDetectorTests {
    @Test("two presses within 400 ms fire once")
    func withinWindow() {
        let clock = FakeClock()
        var detector = DoubleEscapeDetector(clock: { clock.now })
        #expect(detector.escapePressed() == false)
        clock.advance(0.3)
        #expect(detector.escapePressed() == true)
    }

    @Test("exactly 400 ms still counts")
    func boundary() {
        let clock = FakeClock()
        var detector = DoubleEscapeDetector(clock: { clock.now })
        _ = detector.escapePressed()
        clock.advance(0.4)
        #expect(detector.escapePressed() == true)
    }

    @Test("presses further apart do not fire, but the late one starts a new pair")
    func outsideWindow() {
        let clock = FakeClock()
        var detector = DoubleEscapeDetector(clock: { clock.now })
        #expect(detector.escapePressed() == false)
        clock.advance(0.5)
        #expect(detector.escapePressed() == false)
        clock.advance(0.2)
        #expect(detector.escapePressed() == true)
    }

    @Test("a third quick press starts a new pair instead of firing again")
    func resetsAfterFiring() {
        let clock = FakeClock()
        var detector = DoubleEscapeDetector(clock: { clock.now })
        #expect(detector.escapePressed() == false)
        clock.advance(0.1)
        #expect(detector.escapePressed() == true)
        clock.advance(0.1)
        #expect(detector.escapePressed() == false)
        clock.advance(0.1)
        #expect(detector.escapePressed() == true)
    }
}

@Suite("SyntheticEventFilter")
struct SyntheticEventFilterTests {
    @Test("events carrying the OnlySky marker are synthetic, all others are not")
    func marker() {
        #expect(SyntheticEventFilter.isSynthetic(userData: SyntheticEventMarker.userData))
        #expect(!SyntheticEventFilter.isSynthetic(userData: 0))
        #expect(!SyntheticEventFilter.isSynthetic(userData: 42))
        #expect(SyntheticEventMarker.userData != 0)
    }
}

@Suite("InputInterpreter")
struct InputInterpreterTests {
    // Device-independent alternate mask plus NX_DEVICERALTKEYMASK / NX_DEVICELALTKEYMASK.
    static let alternate: UInt64 = 0x0008_0000
    static let rightAltDown = RawInputEvent(kind: .flagsChanged, keyCode: 61, flags: alternate | 0x40)
    static let rightAltUp = RawInputEvent(kind: .flagsChanged, keyCode: 61, flags: 0x100)
    static let escape = RawInputEvent(kind: .keyDown, keyCode: 53)

    func interpreter(_ clock: FakeClock) -> InputInterpreter {
        InputInterpreter(clock: { clock.now })
    }

    @Test("right Option down and up map to talkDown and talkUp, without activity")
    func talkKey() {
        let clock = FakeClock()
        var sut = interpreter(clock)
        #expect(sut.interpret(Self.rightAltDown) == [.talkDown])
        clock.advance(1)
        #expect(sut.interpret(Self.rightAltUp) == [.talkUp])
    }

    @Test("a repeated down report does not emit a second talkDown")
    func talkKeyIdempotent() {
        let clock = FakeClock()
        var sut = interpreter(clock)
        #expect(sut.interpret(Self.rightAltDown) == [.talkDown])
        #expect(sut.interpret(Self.rightAltDown) == [])
        #expect(sut.interpret(Self.rightAltUp) == [.talkUp])
        #expect(sut.interpret(Self.rightAltUp) == [])
    }

    @Test("right Option released while left Option stays held still ends the talk")
    func talkKeyWithLeftOptionHeld() {
        let clock = FakeClock()
        var sut = interpreter(clock)
        #expect(sut.interpret(RawInputEvent(kind: .flagsChanged, keyCode: 61, flags: Self.alternate | 0x40 | 0x20)) == [.talkDown])
        #expect(sut.interpret(RawInputEvent(kind: .flagsChanged, keyCode: 61, flags: Self.alternate | 0x20)) == [.talkUp])
    }

    @Test("left Option is not the talk key (and a modifier alone is not activity)")
    func leftOption() {
        let clock = FakeClock()
        var sut = interpreter(clock)
        #expect(sut.interpret(RawInputEvent(kind: .flagsChanged, keyCode: 58, flags: Self.alternate | 0x20)) == [])
        #expect(sut.interpret(RawInputEvent(kind: .flagsChanged, keyCode: 58, flags: 0x100)) == [])
    }

    @Test("a non-modifier talk key uses keyDown/keyUp and ignores auto-repeat")
    func plainTalkKey() {
        let clock = FakeClock()
        var sut = InputInterpreter(talkKey: TalkKey(keyCode: 105), clock: { clock.now }) // F13
        #expect(TalkKey(keyCode: 105).deviceFlagMask == nil)
        #expect(sut.interpret(RawInputEvent(kind: .keyDown, keyCode: 105)) == [.talkDown])
        #expect(sut.interpret(RawInputEvent(kind: .keyDown, keyCode: 105, isAutorepeat: true)) == [])
        #expect(sut.interpret(RawInputEvent(kind: .keyUp, keyCode: 105)) == [.talkUp])
    }

    @Test("two Escapes within 400 ms emit doubleEscape")
    func doubleEscape() {
        let clock = FakeClock()
        var sut = interpreter(clock)
        #expect(sut.interpret(Self.escape) == [.userActivity, .escapePressed])
        clock.advance(0.3)
        let second = sut.interpret(Self.escape)
        #expect(second.contains(.doubleEscape))
        #expect(second == [.userActivity, .escapePressed, .doubleEscape])
    }

    @Test("Escapes 500 ms apart do not emit doubleEscape")
    func slowEscapes() {
        let clock = FakeClock()
        var sut = interpreter(clock)
        _ = sut.interpret(Self.escape)
        clock.advance(0.5)
        #expect(!sut.interpret(Self.escape).contains(.doubleEscape))
    }

    @Test("auto-repeated Escape does not count towards a double Escape")
    func autorepeatEscape() {
        let clock = FakeClock()
        var sut = interpreter(clock)
        _ = sut.interpret(Self.escape)
        clock.advance(0.1)
        let repeatEvent = RawInputEvent(kind: .keyDown, keyCode: 53, isAutorepeat: true)
        #expect(!sut.interpret(repeatEvent).contains(.doubleEscape))
    }

    @Test("synthetic events are ignored completely")
    func syntheticIgnored() {
        let clock = FakeClock()
        var sut = interpreter(clock)
        let marker = SyntheticEventMarker.userData
        #expect(sut.interpret(RawInputEvent(kind: .keyDown, keyCode: 53, userData: marker)) == [])
        clock.advance(0.1)
        #expect(sut.interpret(RawInputEvent(kind: .keyDown, keyCode: 53, userData: marker)) == [])
        #expect(sut.interpret(RawInputEvent(kind: .mouseDown, userData: marker)) == [])
        #expect(sut.interpret(RawInputEvent(kind: .flagsChanged, keyCode: 61, flags: Self.alternate | 0x40, userData: marker)) == [])
        #expect(sut.interpret(RawInputEvent(kind: .scrollWheel, userData: marker)) == [])
    }

    @Test("real clicks, scrolls and key downs are activity, throttled to one per 250 ms")
    func activityThrottle() {
        let clock = FakeClock()
        var sut = interpreter(clock)
        #expect(sut.interpret(RawInputEvent(kind: .mouseDown)) == [.userActivity])
        clock.advance(0.1)
        #expect(sut.interpret(RawInputEvent(kind: .mouseUp)) == [])
        clock.advance(0.1)
        #expect(sut.interpret(RawInputEvent(kind: .keyDown, keyCode: 0)) == [])
        clock.advance(0.1)
        #expect(sut.interpret(RawInputEvent(kind: .scrollWheel)) == [.userActivity])
        clock.advance(0.3)
        #expect(sut.interpret(RawInputEvent(kind: .mouseDown)) == [.userActivity])
    }

    @Test("the second key in a row that writes, and each later one, is typing; one key, a shortcut, an arrow or Escape is not")
    func typing() {
        let clock = FakeClock()
        var sut = interpreter(clock)
        func key(_ code: Int, flags: UInt64 = 0, after seconds: Double = 0.1, isAutorepeat: Bool = false) -> [InputEvent] {
            clock.advance(seconds)
            return sut.interpret(RawInputEvent(kind: .keyDown, keyCode: code, flags: flags, isAutorepeat: isAutorepeat)).filter { $0 == .typing }
        }
        #expect(key(0) == [] && key(1) == [.typing] && key(49) == [.typing])
        #expect(key(0, after: 3) == [] && key(0, isAutorepeat: true) == [.typing])
        // ⌘C, ⌃A, arrows, F5 and Escape write nothing, and do not count.
        #expect(key(8, flags: 0x10_0000, after: 3) == [] && key(8, flags: 0x4_0000) == [])
        #expect(key(123) == [] && key(126) == [] && key(96) == [] && key(53) == [])
        #expect(key(2) == [] && key(2) == [.typing])
    }

    @Test("the second Escape still fires doubleEscape even when activity is throttled")
    func doubleEscapeNotThrottled() {
        let clock = FakeClock()
        var sut = interpreter(clock)
        _ = sut.interpret(Self.escape)
        clock.advance(0.05)
        #expect(sut.interpret(Self.escape) == [.escapePressed, .doubleEscape])
    }
}

/// Every physical Escape press is reported on its own (`escapePressed`), so the app can react to one Esc
/// without a monitor of its own; the double Escape and the activity rules are unchanged.
@Suite("InputInterpreter — single Escape")
struct SingleEscapeTests {
    static let escape = RawInputEvent(kind: .keyDown, keyCode: 53)

    @Test("Each physical Escape key-down → escapePressed once; slow presses each report it, without doubleEscape")
    func everyPress() {
        let clock = FakeClock()
        var sut = InputInterpreter(clock: { clock.now })
        #expect(sut.interpret(Self.escape) == [.userActivity, .escapePressed])
        clock.advance(0.5)
        #expect(sut.interpret(Self.escape) == [.userActivity, .escapePressed])
        clock.advance(0.5)
        #expect(sut.interpret(Self.escape) == [.userActivity, .escapePressed])
    }

    @Test("A pair: both presses report escapePressed, the second before doubleEscape; a third starts over")
    func pair() {
        let clock = FakeClock()
        var sut = InputInterpreter(clock: { clock.now })
        _ = sut.interpret(Self.escape)
        clock.advance(0.1)
        #expect(sut.interpret(Self.escape) == [.escapePressed, .doubleEscape])
        clock.advance(0.1)
        #expect(sut.interpret(Self.escape) == [.escapePressed])
    }

    @Test("Not for auto-repeat, the key's release, other keys, or OnlySky's own events")
    func notReported() {
        let clock = FakeClock()
        var sut = InputInterpreter(clock: { clock.now })
        #expect(sut.interpret(RawInputEvent(kind: .keyDown, keyCode: 53, isAutorepeat: true)) == [.userActivity])
        clock.advance(0.3)
        #expect(sut.interpret(RawInputEvent(kind: .keyUp, keyCode: 53)) == [])
        #expect(sut.interpret(RawInputEvent(kind: .keyDown, keyCode: 0)) == [.userActivity])
        clock.advance(0.3)
        #expect(sut.interpret(RawInputEvent(kind: .keyDown, keyCode: 53, userData: SyntheticEventMarker.userData)) == [])
        // The auto-repeat did not count as a first press either.
        #expect(sut.interpret(Self.escape) == [.userActivity, .escapePressed])
    }

    @Test("While activity is throttled it is still reported; during a talk-key hold too, without cancelling it")
    func throttledAndDuringHold() {
        let clock = FakeClock()
        var sut = InputInterpreter(clock: { clock.now })
        #expect(sut.interpret(RawInputEvent(kind: .mouseDown)) == [.userActivity])
        clock.advance(0.05)
        #expect(sut.interpret(Self.escape) == [.escapePressed])
        clock.advance(1)
        #expect(sut.interpret(RawInputEvent(kind: .flagsChanged, keyCode: 61, flags: 0x8_0040)) == [.talkDown])
        #expect(sut.interpret(Self.escape) == [.userActivity, .escapePressed])
        #expect(sut.interpret(RawInputEvent(kind: .flagsChanged, keyCode: 61, flags: 0x100)) == [.talkUp])
    }
}


@Suite("InputInterpreter after a tap re-enable")
struct InputInterpreterReenableTests {
    func flags(down: Bool) -> RawInputEvent {
        RawInputEvent(kind: .flagsChanged, keyCode: 61, flags: down ? 0x80040 : 0x100)
    }

    @Test("a talk key held while the tap was disabled is released, so the next press works")
    func lostRelease() {
        var interpreter = InputInterpreter(clock: { 0 })
        #expect(interpreter.interpret(flags(down: true)) == [.talkDown])
        // The release happened while the tap was disabled and was never seen.
        #expect(interpreter.tapReenabled() == [.talkUp])
        #expect(interpreter.interpret(flags(down: true)) == [.talkDown])
    }

    @Test("nothing is emitted when the talk key was not held")
    func notHeld() {
        var interpreter = InputInterpreter(clock: { 0 })
        #expect(interpreter.tapReenabled() == [])
    }

    @Test("a talk key still physically down after the re-enable keeps the turn going")
    func stillHeld() {
        var flags: UInt64 = 0x80040 // right Option device bit set
        var interpreter = InputInterpreter(clock: { 0 }, currentFlags: { flags })
        #expect(interpreter.interpret(self.flags(down: true)) == [.talkDown])
        #expect(interpreter.tapReenabled() == [])
        flags = 0x100
        #expect(interpreter.interpret(self.flags(down: false)) == [.talkUp])
    }

    @Test("only the right Option device bit counts: left Option down is not the talk key")
    func leftOptionIsNotTalkKey() {
        var interpreter = InputInterpreter(clock: { 0 }, currentFlags: { 0x80020 })
        _ = interpreter.interpret(flags(down: true))
        #expect(interpreter.tapReenabled() == [.talkUp])
    }

    @Test("a press lost while the tap was disabled is picked up on re-enable")
    func lostPress() {
        var interpreter = InputInterpreter(clock: { 0 }, currentFlags: { 0x80040 })
        #expect(interpreter.tapReenabled() == [.talkDown])
        #expect(interpreter.interpret(flags(down: false)) == [.talkUp])
    }

    @Test("a look with the tap working: a hold whose release was swallowed ends, a real one goes on, and no press is made up")
    func swallowedRelease() {
        var flags: UInt64 = 0x80040
        var interpreter = InputInterpreter(clock: { 0 }, currentFlags: { flags })
        #expect(interpreter.releaseIfUp() == [])
        #expect(interpreter.interpret(self.flags(down: true)) == [.talkDown])
        #expect(interpreter.releaseIfUp() == [])
        flags = 0x100
        #expect(interpreter.releaseIfUp() == [.talkUp])
        #expect(interpreter.releaseIfUp() == [])
        // The release that was only late says nothing more.
        #expect(interpreter.interpret(self.flags(down: false)) == [])
        #expect(interpreter.interpret(self.flags(down: true)) == [.talkDown])
    }

    @Test("a hold that was typing still ends in silence, and of a talk key that is no modifier nothing is known")
    func swallowedReleaseOfTyping() {
        var typing = InputInterpreter(clock: { 0 }, currentFlags: { 0 })
        _ = typing.interpret(flags(down: true))
        #expect(typing.interpret(RawInputEvent(kind: .keyDown, keyCode: 41)).contains(.talkCancelled))
        #expect(typing.releaseIfUp() == [])
        #expect(typing.interpret(flags(down: true)) == [.talkDown])

        var functionKey = InputInterpreter(talkKey: TalkKey(keyCode: 105), clock: { 0 }, currentFlags: { 0 })
        #expect(functionKey.interpret(RawInputEvent(kind: .keyDown, keyCode: 105)) == [.talkDown])
        #expect(functionKey.releaseIfUp() == [])
    }

    @Test("a pending Escape does not pair with one after the re-enable")
    func escapeReset() {
        var now: Double = 0
        var interpreter = InputInterpreter(activityInterval: 0, clock: { now })
        let escape = RawInputEvent(kind: .keyDown, keyCode: 53)
        _ = interpreter.interpret(escape)
        _ = interpreter.tapReenabled()
        now = 0.1
        #expect(!interpreter.interpret(escape).contains(.doubleEscape))
    }
}
