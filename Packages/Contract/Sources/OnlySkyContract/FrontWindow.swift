// OnlySkyContract — whose window is in front and where, for apps whose elements cannot be read.
import CoreGraphics
import Foundation

/// The frontmost app's window as the window server lists it: no element of it is read, nothing is captured.
public struct FrontWindow: Equatable, Sendable {
    public let bundleID: String
    public let appName: String
    /// Global points, origin at the main display's top-left corner (like `UIElementInfo.frame`).
    public let frame: CGRect

    public init(bundleID: String, appName: String, frame: CGRect) {
        self.bundleID = bundleID
        self.appName = appName
        self.frame = frame
    }
}

/// Finds the frontmost app's frontmost ordinary window without Accessibility and without any permission prompt.
public protocol FrontWindowLocating: Sendable {
    /// nil when no app is in front, or it has no ordinary window on screen (still launching, all minimised).
    func frontWindow() async -> FrontWindow?
    /// The ordinary window on top at `point` (global points), whichever app's; nil when there is none, or something that is no
    /// ordinary window (a menu, the Dock) is above it.
    func window(at point: CGPoint) async -> FrontWindow?
}

extension FrontWindowLocating {
    public func window(at point: CGPoint) async -> FrontWindow? { nil }
}
