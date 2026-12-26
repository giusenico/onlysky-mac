// Adapter-side conversions that need no permission. CGEvents here are only constructed, never posted.
import ApplicationServices
import CoreGraphics
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyPlatform

@Suite("Event tap conversion")
struct EventTapConversionTests {
    @Test("keyboard events keep key code, auto-repeat and the OnlySky marker")
    func keyboard() throws {
        let event = try #require(CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: true))
        event.setIntegerValueField(.keyboardEventAutorepeat, value: 1)
        event.setIntegerValueField(.eventSourceUserData, value: SyntheticEventMarker.userData)
        let raw = try #require(RawInputEvent(type: .keyDown, event: event))
        #expect(raw.kind == .keyDown)
        #expect(raw.keyCode == 53)
        #expect(raw.isAutorepeat)
        #expect(SyntheticEventFilter.isSynthetic(userData: raw.userData))
    }

    @Test("a right Option flagsChanged event becomes talkDown in the interpreter")
    func flagsChanged() throws {
        let event = try #require(CGEvent(source: nil))
        event.type = .flagsChanged
        event.setIntegerValueField(.keyboardEventKeycode, value: 61)
        event.flags = CGEventFlags(rawValue: CGEventFlags.maskAlternate.rawValue | 0x40)
        let raw = try #require(RawInputEvent(type: .flagsChanged, event: event))
        var interpreter = InputInterpreter(clock: { 0 })
        #expect(interpreter.interpret(raw) == [.talkDown])
    }

    @Test("mouse events map to their kind, with no key code")
    func mouse() throws {
        let event = try #require(CGEvent(mouseEventSource: nil, mouseType: .rightMouseDown, mouseCursorPosition: .zero, mouseButton: .right))
        let raw = try #require(RawInputEvent(type: .rightMouseDown, event: event))
        #expect(raw.kind == .mouseDown)
        #expect(raw.keyCode == 0)
        #expect(!SyntheticEventFilter.isSynthetic(userData: raw.userData))
    }

    @Test("other event types are ignored")
    func ignored() throws {
        let event = try #require(CGEvent(source: nil))
        #expect(RawInputEvent(type: .tabletPointer, event: event) == nil)
        #expect(RawInputEvent(type: .tapDisabledByTimeout, event: event) == nil)
    }

    @Test("the tap listens to keyboard, mouse and wheel events; a pointer that only moves never wakes it")
    func mask() {
        func isHeard(_ type: CGEventType) -> Bool { EventTapMonitor.eventMask & (CGEventMask(1) << CGEventMask(type.rawValue)) != 0 }
        for type in [CGEventType.keyDown, .keyUp, .flagsChanged, .leftMouseDown, .scrollWheel, .otherMouseDragged] { #expect(isHeard(type)) }
        #expect(!isHeard(.mouseMoved))
    }

    @Test("the tap is only created when a check-only call says it is allowed, so no prompt can appear")
    func tapPermission() {
        #expect(EventTapMonitor.permitsTap(accessibilityTrusted: true, listenEventGranted: false))
        #expect(EventTapMonitor.permitsTap(accessibilityTrusted: false, listenEventGranted: true))
        #expect(!EventTapMonitor.permitsTap(accessibilityTrusted: false, listenEventGranted: false))
    }

    @Test("modifiers map to CGEvent flags")
    func modifierFlags() {
        #expect(EventPoster.flags(for: [.cmd, .shift]) == [.maskCommand, .maskShift])
        #expect(EventPoster.flags(for: [.alt, .ctrl, .fn]) == [.maskAlternate, .maskControl, .maskSecondaryFn])
        #expect(EventPoster.flags(for: []) == [])
    }
}

@Suite("Accessibility value parsing")
struct AXValueParsingTests {
    @Test("points and sizes are unwrapped from AXValue")
    func geometry() throws {
        var point = CGPoint(x: -1440, y: 25)
        var size = CGSize(width: 80, height: 30)
        let pointValue = try #require(AXValueCreate(.cgPoint, &point))
        let sizeValue = try #require(AXValueCreate(.cgSize, &size))
        #expect(SystemAXNode.point(pointValue) == CGPoint(x: -1440, y: 25))
        #expect(SystemAXNode.size(sizeValue) == CGSize(width: 80, height: 30))
        #expect(SystemAXNode.point(sizeValue) == nil)
        #expect(SystemAXNode.point("text" as CFString) == nil)
    }

    @Test("AXError placeholders from batched reads count as missing")
    func errors() throws {
        var error = AXError.noValue
        let errorValue = try #require(AXValueCreate(.axError, &error))
        #expect(SystemAXNode.isAXError(errorValue))
        #expect(SystemAXNode.string(errorValue) == nil)
        #expect(SystemAXNode.bool(errorValue) == nil)
        #expect(SystemAXNode.elements(errorValue).isEmpty)
    }

    @Test("strings, booleans and arrays")
    func scalars() {
        #expect(SystemAXNode.string("Invia" as CFString) == "Invia")
        #expect(SystemAXNode.bool(kCFBooleanTrue) == true)
        #expect(SystemAXNode.bool(kCFBooleanFalse) == false)
        #expect(SystemAXNode.bool(NSNumber(value: 3)) == nil)
        #expect(SystemAXNode.elements(["a", "b"] as CFArray).isEmpty)
    }
}

@Suite("Keyboard layout and app catalog (read-only)")
struct ReadOnlySystemTests {
    @Test("the layout lookup answers with main-block key codes and at most shift/option")
    @MainActor
    func layout() {
        for character in ["a", "1", "-", "+", "[", "]", "=", "@"].compactMap(\.first) {
            if let key = KeyboardLayout.key(for: character) {
                #expect((0...0x32).contains(Int(key.code)), "unexpected key code \(key.code) for \(character)")
                #expect(key.modifiers.isSubset(of: [.shift, .alt]))
            }
        }
        // On Latin layouts "a" needs no modifier (non-Latin layouts may not have it at all).
        if let a = KeyboardLayout.key(for: "a") { #expect(a.modifiers.isEmpty) }
        _ = KeyboardLayout.key(for: "€") // must not crash on characters the layout may lack
        // The Command layer: same constraints, and cmd itself is never reported as needed.
        for character in ["a", "s", "[", "="].compactMap(\.first) {
            if let key = KeyboardLayout.key(for: character, holding: [.cmd]) {
                #expect((0...0x32).contains(Int(key.code)))
                #expect(key.modifiers.isSubset(of: [.shift, .alt]))
            }
        }
    }

    @Test("the app catalog lists installed apps, Finder included")
    func catalog() {
        let apps = ApplicationCatalog().candidates()
        #expect(apps.contains { $0.url?.lastPathComponent == "Finder.app" })
        #expect(AppResolver.resolve("Finder", among: apps) != nil)
    }
}
