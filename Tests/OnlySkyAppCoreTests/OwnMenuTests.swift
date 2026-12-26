// OnlySky's own menu in use: while it is open, and until what was written there has reached Kit.
import Foundation
import Testing
@testable import OnlySkyAppCore

@Suite("OnlySky's own menu in use")
struct OwnMenuTests {
    @Test("While it is open and for a moment after; a refused opening never counts")
    func inUse() {
        final class Clock: @unchecked Sendable { var now = 10.0 }
        let clock = Clock()
        let menu = OwnMenu(clock: { clock.now })
        menu.closed()
        #expect(!menu.isInUse)
        menu.opened()
        clock.now += 60
        #expect(menu.isInUse)
        menu.closed()
        // The typed command reaches Kit 250 ms after the menu closes.
        clock.now += 0.3
        #expect(menu.isInUse)
        clock.now += 0.5
        #expect(!menu.isInUse)
    }
    @Test("What was written there does not wait for it once Kit has it, unless it is open again")
    func handedOver() {
        let menu = OwnMenu(clock: { 10 })
        menu.opened()
        menu.closed()
        #expect(menu.isInUse)
        menu.handedOver()
        #expect(!menu.isInUse)
        menu.opened()
        menu.handedOver()
        #expect(menu.isInUse)
    }

    @Test("The panel and the field in its window, one opened over the other: in use until both are closed, and one closing too many changes nothing")
    func two() {
        final class Clock: @unchecked Sendable { var now = 10.0 }
        let clock = Clock()
        let menu = OwnMenu(clock: { clock.now })
        menu.opened()
        menu.opened()
        menu.closed()
        clock.now += 60
        #expect(menu.isInUse)
        menu.closed()
        menu.closed()
        clock.now += 60
        #expect(!menu.isInUse)
        menu.opened()
        #expect(menu.isInUse)
    }
}
