import Foundation
import IOKit.pwr_mgt
import Testing
@testable import OnlySkyPlatform

@Suite("The display kept on", .serialized)
struct DisplayPowerTests {
    /// How many of this process's holds macOS has now.
    private var holds: Int {
        var all: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&all) == kIOReturnSuccess, let all = all?.takeRetainedValue() as? [NSNumber: [[String: Any]]] else { return 0 }
        return (all[NSNumber(value: getpid())] ?? []).count { $0[kIOPMAssertionTypeKey] as? String == kIOPMAssertPreventUserIdleDisplaySleep }
    }

    @Test("Each hold ends on its own, once")
    func holdsEnd() {
        let before = holds
        let (first, second) = (DisplayPower.keepOn(), DisplayPower.keepOn())
        #expect(holds == before + 2)
        first()
        first()
        #expect(holds == before + 1)
        second()
        #expect(holds == before)
    }
}
