// Shared helpers for the OnlySkyCore tests.
import Foundation
import OnlySkyContract
@testable import OnlySkyCore

func rect(_ x: Double, _ y: Double, _ width: Double, _ height: Double) -> CGRect {
    CGRect(origin: CGPoint(x: x, y: y), size: CGSize(width: width, height: height))
}

func chord(_ modifiers: Set<Modifier>, _ key: String) -> KeyChord {
    KeyChord(modifiers: modifiers, key: key)
}

func element(
    _ id: Int,
    _ label: String,
    role: String = "AXButton",
    value: String? = nil,
    enabled: Bool = true,
    focused: Bool = false,
    secure: Bool = false
) -> UIElement {
    UIElement(
        id: id,
        role: role,
        label: label,
        value: value,
        frame: rect(Double(id) * 10, 20, 80, 24),
        enabled: enabled,
        focused: focused,
        secure: secure
    )
}

func snapshot(
    _ elements: [UIElement],
    appName: String = "Mail",
    bundleID: String = "com.apple.mail"
) -> UISnapshot {
    UISnapshot(
        appName: appName,
        bundleID: bundleID,
        windowTitle: "Inbox",
        elements: elements,
        takenAt: Date(timeIntervalSince1970: 0)
    )
}

/// `count` enabled buttons with distinct, neutral labels, ids starting at `startID`.
func fillerButtons(_ count: Int, startID: Int = 100) -> [UIElement] {
    (0..<count).map { element(startID + $0, "Voce \($0)") }
}

/// The error `ActionParser.parse` throws for `line`, or nil if it parses.
func parseError(_ line: String) -> ActionParseError? {
    do {
        _ = try ActionParser.parse(line)
        return nil
    } catch let error as ActionParseError {
        return error
    } catch {
        return nil
    }
}

extension ActionParseError {
    var isMalformed: Bool {
        if case .malformed = self { return true }
        return false
    }
}
