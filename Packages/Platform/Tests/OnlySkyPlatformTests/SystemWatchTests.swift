// The locked screen, a keyboard tap that died, chat apps no list knows.
import Foundation
import Testing
@testable import OnlySkyPlatform

@Suite("The system's own word")
struct SystemWatchTests {
    @Test("Locked, or another user in front; a session that says neither is open")
    func lock() {
        #expect(ScreenLock.isLocked(["CGSSessionScreenIsLocked": true, "kCGSSessionOnConsoleKey": true]))
        #expect(ScreenLock.isLocked(["kCGSSessionOnConsoleKey": false]))
        #expect(!ScreenLock.isLocked(["kCGSSessionOnConsoleKey": true]))
        #expect(!ScreenLock.isLocked([:]))
    }

    @Test("A tap that went off is switched on again, and made anew when that did not hold or its port is gone; never without the permission")
    func tap() {
        func cure(valid: Bool = true, enabled: Bool = false, permitted: Bool = true, again: Bool = false) -> EventTapMonitor.Cure {
            EventTapMonitor.cure(isValid: valid, isEnabled: enabled, isPermitted: permitted, wasEnabledAgain: again)
        }
        #expect(cure(enabled: true) == .none && cure(enabled: true, again: true) == .none)
        #expect(cure() == .enable && cure(again: true) == .rebuild)
        #expect(cure(valid: false) == .rebuild)
        #expect(cure(permitted: false) == .none && cure(valid: false, permitted: false) == .none)
    }

    @Test("Social networking, as the app declares it")
    func category() {
        #expect(AppCategory.isSocial(["LSApplicationCategoryType": "public.app-category.social-networking"]))
        #expect(!AppCategory.isSocial(["LSApplicationCategoryType": "public.app-category.business"]))
        #expect(!AppCategory.isSocial(nil) && !AppCategory.isSocial("no.such.app.at.all"))
    }
}
