import CoreGraphics
import Foundation
import IOKit.pwr_mgt
import Synchronization

/// macOS dims and turns off the display when nobody uses the mouse or the keyboard, and it does not count a voice. These say that the
/// Mac is in use. No setting is changed, and nothing here unlocks a locked Mac.
public enum DisplayPower {
    private static let activity = Mutex(IOPMAssertionID(0))

    /// As a key press would: the display comes on if it was off, and its idle time starts again.
    public static func ownerIsHere() {
        activity.withLock { id in
            _ = IOPMAssertionDeclareUserActivity("OnlySky: spoken request" as CFString, kIOPMUserActiveLocal, &id)
        }
    }

    /// The Mac is closed and its own display is the only one: nothing said there can be read. No permission is needed to know it.
    public static var lidIsClosed: Bool {
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard root != 0 else { return false }
        defer { IOObjectRelease(root) }
        let isClosed = IORegistryEntryCreateCFProperty(root, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Bool
        return isClosed == true && CGDisplayIsBuiltin(CGMainDisplayID()) != 0
    }

    /// The display does not go off for idleness until the returned closure is called (again: nothing), or OnlySky quits, or an hour has
    /// passed. One that is off stays off.
    public static func keepOn() -> @Sendable () -> Void {
        var id = IOPMAssertionID(0)
        let made = IOPMAssertionCreateWithDescription(
            kIOPMAssertPreventUserIdleDisplaySleep as CFString, "OnlySky: task" as CFString, nil, nil, nil,
            3_600, kIOPMAssertionTimeoutActionRelease as CFString, &id
        )
        guard made == kIOReturnSuccess else { return {} }
        let held = Mutex<IOPMAssertionID?>(id)
        return {
            guard let id = held.withLock({ $0.take() }) else { return }
            IOPMAssertionRelease(id)
        }
    }
}
