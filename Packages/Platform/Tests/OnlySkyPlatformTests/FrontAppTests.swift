// The window in front closed by its own button, and the app that was in front before.
import AppKit
import OnlySkyContract
import Testing
@testable import OnlySkyPlatform

@Suite("The front window's close button")
struct CloseWindowTests {
    private func close(_ environment: FakeActorEnvironment) async -> ActionOutcome {
        let snapshot = UISnapshot(appName: "Esempio", bundleID: "com.example.app", windowTitle: nil, elements: [], takenAt: Date())
        return await ActionPerformer(environment: environment).perform(WindowButton.close.action, snapshot: snapshot)
    }

    @Test("It is pressed, and no key is sent; an app that asks whether to save answers late")
    func pressed() async {
        for answer in [PressResult.ok, .uncertain] {
            let environment = FakeActorEnvironment()
            environment.closeButton = answer
            #expect(await close(environment) == .ok)
            #expect(environment.closed == 1 && environment.keys.isEmpty)
        }
    }

    @Test("A window without one, or that refuses, says so")
    func none() async {
        for answer in [nil, PressResult.unsupported, .failed("no")] {
            let environment = FakeActorEnvironment()
            environment.closeButton = answer
            guard case .failed = await close(environment) else { Issue.record("not failed"); continue }
        }
    }

    @Test("Nothing is closed once another app is in front, nor while a password is being typed")
    func otherApp() async {
        let environment = FakeActorEnvironment()
        environment.frontmost = FrontmostApp(name: "Altra", bundleID: "com.example.other", pid: 200)
        #expect(await close(environment) == .staleTarget && environment.closed == 0)
        let secure = FakeActorEnvironment()
        secure.secureInput = .secureEventInput
        #expect(await close(secure) != .ok && secure.closed == 0)
    }
}

@Suite("The app that was in front before")
struct FrontAppHistoryTests {
    private static let (safari, notes, mail) = (
        FrontAppHistory.App(name: "Safari", bundleID: "com.apple.Safari"), FrontAppHistory.App(name: "Note", bundleID: "com.apple.Notes"), FrontAppHistory.App(name: "Mail", bundleID: "com.apple.mail")
    )

    @Test("The latest other one that is still open")
    func previous() {
        let center = NotificationCenter()
        let history = FrontAppHistory(center: center, inFront: Self.safari, isRunning: { $0 != Self.mail.bundleID }) { $0.object as? FrontAppHistory.App }
        func activate(_ app: FrontAppHistory.App?) { center.post(name: NSWorkspace.didActivateApplicationNotification, object: app) }
        #expect(history.previous(to: Self.safari.bundleID) == nil)
        activate(Self.notes)
        #expect(history.previous(to: Self.notes.bundleID) == Self.safari)
        // And back, as with ⌘Tab.
        activate(Self.safari)
        #expect(history.previous(to: Self.safari.bundleID) == Self.notes)
        // One that has quit meanwhile, and what is no app of windows.
        activate(Self.mail)
        activate(Self.safari)
        activate(nil)
        #expect(history.previous(to: Self.safari.bundleID) == Self.notes)
        // The one in front may be one that is not kept.
        #expect(history.previous(to: "com.example.other") == Self.safari)
    }
}
