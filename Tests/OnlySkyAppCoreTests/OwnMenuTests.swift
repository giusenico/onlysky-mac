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
}
