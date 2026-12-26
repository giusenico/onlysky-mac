// The windows of an app that need not be in front, read without touching it (`AppWindowsReader`), and the Downloads folder without asking for it.
import CoreGraphics
import Foundation
import Testing
@testable import OnlySkyPlatform

private final class FakeApps: AppWindowsEnvironment, @unchecked Sendable {
    let clock = FakeClock(0)
    var pids: [String: pid_t] = ["com.example.build": 7]
    /// Nil: the app does not answer.
    var shown: [FakeAXNode]? = []
    var gone: Set<ObjectIdentifier> = []
    var silent: Set<ObjectIdentifier> = []
    private(set) var asked: [pid_t] = []

    func pid(of bundleID: String) -> pid_t? { pids[bundleID] }
    func windows(of pid: pid_t, deadline: TimeInterval) -> [FakeAXNode]? { shown }
    func isSame(_ a: FakeAXNode, _ b: FakeAXNode) -> Bool { a === b }
    func state(of window: FakeAXNode, deadline: TimeInterval) -> WindowState {
        gone.contains(ObjectIdentifier(window)) ? .gone : silent.contains(ObjectIdentifier(window)) ? .silent : .there
    }
    func renewed(_ window: FakeAXNode, deadline: TimeInterval) -> FakeAXNode { window }
    func uptime() -> TimeInterval { clock.now }
    func requestElementTree(of app: FrontmostApp) { asked.append(app.pid) }
}

@Suite("The windows of an app, in front or not")
struct AppWindowsTests {
    private let apps = FakeApps()
    private var app: String { "com.example.build" }

    private func window(_ title: String, _ lines: String...) -> FakeAXNode {
        FakeAXNode("AXWindow", title: title, frame: rect(0, 0, 800, 600), children: lines.map { FakeAXNode("AXStaticText", value: $0) })
    }

    private func reader(excluded: Set<String> = []) -> AppWindowsReader<FakeApps> {
        AppWindowsReader(environment: apps, treeRequests: ElementTreeRequests(excludedBundleIDs: excluded))
    }

    @Test("every window with its title and its text, each by the same number at every look")
    func windows() async {
        let one = window("Progetto", "Compilo"), two = window("Registro", "riga 1", "riga 2")
        apps.shown = [one, two]
        let reader = reader()
        #expect(await reader.read(app) == [.init(window: 1, page: nil, text: "Progetto\nCompilo", isComplete: true), .init(window: 2, page: nil, text: "Registro\nriga 1\nriga 2", isComplete: true)])
        apps.shown = [two, one]
        #expect(await reader.read(app)?.map(\.window).sorted() == [1, 2])
    }

    @Test("a window on another desktop is no longer listed, and is still read; a closed one is not")
    func otherDesktop() async {
        let one = window("Progetto", "Compilo"), two = window("Registro", "riga 1")
        apps.shown = [one, two]
        let reader = reader()
        _ = await reader.read(app)
        apps.shown = [two]
        #expect(await reader.read(app)?.map(\.window) == [1, 2])
        apps.gone = [ObjectIdentifier(one)]
        #expect(await reader.read(app)?.map(\.window) == [2])
        apps.shown = []
        apps.gone = [ObjectIdentifier(one), ObjectIdentifier(two)]
        #expect(await reader.read(app) == [])
    }

    @Test("nothing can be said of an app that does not run, does not answer, or has a window that does not")
    func silent() async {
        let one = window("Progetto", "Compilo")
        apps.shown = [one]
        let reader = reader()
        #expect(await reader.read("com.example.other") == nil)
        _ = await reader.read(app)
        apps.shown = nil
        #expect(await reader.read(app) == nil)
        apps.shown = []
        apps.silent = [ObjectIdentifier(one)]
        #expect(await reader.read(app) == nil)
    }

    @Test("the app started again: its windows are other ones")
    func restarted() async {
        apps.shown = [window("Progetto", "Compilo")]
        let reader = reader()
        #expect(await reader.read(app)?.map(\.window) == [1])
        apps.pids[app] = 8
        apps.shown = [window("Progetto", "Fatto")]
        #expect(await reader.read(app)?.map(\.window) == [2])
    }

    @Test("a browser's window says which site it shows")
    func page() async {
        let web = FakeAXNode("AXWebArea", value: nil).with(.url, "https://ci.example.com/run/4")
        web.whole = "Build\nIn corso"
        apps.shown = [FakeAXNode("AXWindow", title: "Build", frame: rect(0, 0, 800, 600), children: [web])]
        #expect(await reader().read(app) == [.init(window: 1, page: "ci.example.com", text: "Build\nBuild\nIn corso", isComplete: true)])
    }

    @Test("an app that keeps its elements to itself is asked for them once; an excluded one never")
    func asksOnce() async {
        apps.shown = [FakeAXNode("AXWindow", title: "Chat", frame: rect(0, 0, 800, 600))]
        let reader = reader()
        #expect(await reader.read(app) == nil)
        #expect(apps.asked == [7])
        #expect(await reader.read(app)?.map(\.text) == ["Chat"])
        #expect(apps.asked == [7])
        let other = self.reader(excluded: ["com.example.build"])
        #expect(await other.read(app)?.map(\.text) == ["Chat"])
        #expect(apps.asked == [7])
    }

    @Test("out of time: what was read counts, and says it is not all")
    func outOfTime() async {
        let slow = window("Progetto", "Compilo"), late = window("Registro", "riga 1")
        slow.children[0].onRead = { [clock = apps.clock] in clock.advance(5) }
        apps.shown = [slow, late]
        let read = await reader().read(app)
        #expect(read?.map(\.isComplete) == [true, false])
    }

    @Test("the Downloads folder is listed only when macOS already lets OnlySky in")
    func downloads() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data().write(to: folder.appendingPathComponent("film.mp4.download"))
        #expect(DownloadsFolder.names(in: folder, isAllowed: { true }) == ["film.mp4.download"])
        #expect(DownloadsFolder.names(in: folder, isAllowed: { false }) == nil)
        #expect(DownloadsFolder.isAllowed(preflight: { $0.hasSuffix("AllFiles") ? 0 : 1 }))
        #expect(DownloadsFolder.isAllowed(preflight: { $0.hasSuffix("DownloadsFolder") ? 0 : 2 }))
        #expect(!DownloadsFolder.isAllowed(preflight: { _ in 2 }))
        #expect(!DownloadsFolder.isAllowed(preflight: nil))
        // An output that cannot say is taken to be on.
        #expect(SoundOutput.isSilent(mute: 1, volume: 0.5) && SoundOutput.isSilent(mute: nil, volume: 0) && SoundOutput.isSilent(mute: 0, volume: 0))
        #expect(!SoundOutput.isSilent(mute: 0, volume: 0.5) && !SoundOutput.isSilent(mute: nil, volume: nil))
        // macOS asks only who has never answered.
        #expect(DownloadsFolder.isUndecided(preflight: { _ in 2 }))
        #expect(!DownloadsFolder.isUndecided(preflight: { $0.hasSuffix("AllFiles") ? 0 : 2 }))
        #expect(!DownloadsFolder.isUndecided(preflight: { _ in 1 }) && !DownloadsFolder.isUndecided(preflight: nil))
    }
}
