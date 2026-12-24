import AppKit
import CoreGraphics
import Foundation
import OnlySkyContract

/// `FrontWindowLocating` from the window server's list: the frontmost app's frontmost ordinary window.
///
/// For apps whose elements cannot be read: it answers whose window is in front and where. It needs no
/// permission and never prompts: without Screen Recording the list lacks other apps' window titles, which are
/// not read here in any case; owner, layer, bounds and opacity are always there.
public struct SystemFrontWindow: FrontWindowLocating {
    private let frontmost: FrontmostReader
    private let windows: @Sendable () -> [ListedWindow]
    /// The app with ordinary windows behind a process; nil for a helper or an agent.
    private let app: @Sendable (pid_t) -> FrontmostApp?
    private let displays: @Sendable () -> [CGRect]

    public init() {
        self.init(frontmost: .system, windows: ListedWindow.onScreen)
    }

    /// `windows`: the windows on screen, front to back.
    init(
        frontmost: FrontmostReader, windows: @escaping @Sendable () -> [ListedWindow],
        app: @escaping @Sendable (pid_t) -> FrontmostApp? = Self.regularApp, displays: @escaping @Sendable () -> [CGRect] = ListedWindow.activeDisplays
    ) {
        self.frontmost = frontmost
        self.windows = windows
        self.app = app
        self.displays = displays
    }

    @Sendable private static func regularApp(_ pid: pid_t) -> FrontmostApp? {
        guard let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular,
              let bundleID = app.bundleIdentifier, let name = app.localizedName else { return nil }
        return FrontmostApp(name: name, bundleID: bundleID, pid: pid)
    }

    public func window(at point: CGPoint) async -> FrontWindow? {
        guard let window = ListedWindow.top(at: point, in: windows(), displays: displays()), window.layer == 0, let app = app(window.ownerPID) else { return nil }
        return FrontWindow(bundleID: app.bundleID, appName: ElementText.clip(app.name, max: ElementText.maxLabelLength), frame: window.frame)
    }

    public func frontWindow() async -> FrontWindow? {
        guard let app = frontmost.forSnapshot(), let window = ListedWindow.frontmost(of: app.pid, in: windows()) else { return nil }
        return FrontWindow(
            bundleID: app.bundleID,
            appName: ElementText.clip(app.name, max: ElementText.maxLabelLength),
            frame: window.frame
        )
    }
}

/// A window as the window server lists it.
struct ListedWindow: Equatable, Sendable {
    let ownerPID: pid_t
    /// 0 for ordinary windows; menus, palettes, the menu bar and the Dock are on others.
    let layer: Int
    /// Global points, origin at the main display's top-left corner.
    let frame: CGRect
    let alpha: Double

    /// Smaller ones are not windows one works in: status bubbles, find bars, invisible helpers.
    static let minimumSide: Double = 100

    /// The first ordinary window of `pid` (`windows`: front to back).
    static func frontmost(of pid: pid_t, in windows: [ListedWindow]) -> ListedWindow? {
        windows.first { window in
            guard window.ownerPID == pid, window.layer == 0, window.alpha > 0,
                  let frame = ElementCollector.usableFrame(window.frame) else { return false }
            return frame.width.isFinite && frame.height.isFinite && min(frame.width, frame.height) >= minimumSide
        }
    }

    /// The Dock's own: its window covers the whole screen, see-through but for the Dock.
    static let dockLayer = Int(CGWindowLevelForKey(.dockWindow))

    /// Whose window is on top at `point` (`windows`: front to back).
    static func owner(at point: CGPoint, in windows: [ListedWindow], displays: [CGRect]) -> pid_t? {
        top(at: point, in: windows, displays: displays)?.ownerPID
    }

    static func top(at point: CGPoint, in windows: [ListedWindow], displays: [CGRect]) -> ListedWindow? {
        windows.first { window in
            window.alpha > 0 && window.frame.contains(point) && !(window.layer == dockLayer && displays.contains { window.frame.contains($0) })
        }
    }

    /// The displays' bounds, in global points.
    @Sendable static func activeDisplays() -> [CGRect] {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &displays, &count) == .success else { return [] }
        return displays.prefix(Int(count)).map { CGDisplayBounds($0) }
    }

    /// The windows on screen, front to back.
    @Sendable static func onScreen() -> [ListedWindow] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
        return parse(list as? [[String: Any]] ?? [])
    }

    static func parse(_ list: [[String: Any]]) -> [ListedWindow] {
        list.compactMap { entry in
            func number(_ key: CFString) -> NSNumber? { entry[key as String] as? NSNumber }
            guard let pid = number(kCGWindowOwnerPID), let layer = number(kCGWindowLayer),
                  let bounds = entry[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary) else { return nil }
            return ListedWindow(
                ownerPID: pid.int32Value, layer: layer.intValue, frame: frame, alpha: number(kCGWindowAlpha)?.doubleValue ?? 1
            )
        }
    }
}
