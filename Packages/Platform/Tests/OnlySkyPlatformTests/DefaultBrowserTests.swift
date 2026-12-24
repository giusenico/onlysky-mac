// The default browser's name, from made-up answers of the system: NSWorkspace is never asked here.
import Foundation
import Testing
@testable import OnlySkyPlatform

@Suite("DefaultBrowser")
struct DefaultBrowserTests {
    static func app(_ names: String..., path: String, bundle: String?) -> AppCandidate {
        AppCandidate(names: names, url: URL(fileURLWithPath: path), bundleID: bundle, isRunning: false)
    }

    static let firefox = app("Firefox", path: "/Applications/Firefox.app", bundle: "org.mozilla.firefox")
    static let safari = app("Safari", path: "/Applications/Safari.app", bundle: "com.apple.Safari")
    static let chrome = app("Google Chrome", "Chrome", path: "/Applications/Google Chrome.app", bundle: "com.google.Chrome")

    func name(_ path: String?, bundle: String?, among apps: [AppCandidate] = [firefox, safari, chrome]) -> String? {
        DefaultBrowser.appName(handler: { path.map { .init(url: URL(fileURLWithPath: $0), bundleID: bundle) } }, candidates: { apps })
    }

    @Test("the app that opens web addresses, by the name `open` finds it with")
    func ordinary() {
        #expect(name("/Applications/Firefox.app", bundle: "org.mozilla.firefox") == "Firefox")
        #expect(name("/Applications/Google Chrome.app", bundle: "com.google.Chrome") == "Google Chrome")
    }

    @Test("Safari at its real place in the system, not at the link in /Applications")
    func elsewhere() {
        #expect(name("/System/Cryptexes/App/System/Applications/Safari.app", bundle: "com.apple.safari") == "Safari")
    }

    @Test("an app without a bundle ID is recognised by its place")
    func byPlace() {
        let odd = Self.app("Navigatore", path: "/Applications/Navigatore.app", bundle: nil)
        #expect(name("/Applications/Navigatore.app", bundle: nil, among: [Self.safari, odd]) == "Navigatore")
    }

    @Test("a name that `open` would take for another app is passed over for one that it would not")
    func ambiguousName() {
        let one = Self.app("Browser", path: "/Applications/A/Browser.app", bundle: "com.example.one")
        let two = Self.app("Browser", "Navigatore Due", path: "/Applications/B/Browser.app", bundle: "com.example.two")
        #expect(name("/Applications/B/Browser.app", bundle: "com.example.two", among: [one, two]) == "Navigatore Due")
    }

    @Test("no default browser, or one that `open` cannot find: nil, and the caller chooses")
    func none() {
        #expect(name(nil, bundle: nil) == nil)
        #expect(name("/Users/test/Downloads/Arc.app", bundle: "company.thebrowser.Browser") == nil)
        #expect(name("/Applications/Firefox.app", bundle: "org.mozilla.firefox", among: []) == nil)
    }
}
