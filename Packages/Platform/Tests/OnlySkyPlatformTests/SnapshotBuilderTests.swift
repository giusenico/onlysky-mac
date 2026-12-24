import CoreGraphics
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyPlatform

final class FakeSnapshotEnvironment: SnapshotEnvironment, @unchecked Sendable {
    var trusted = true
    var app: FrontmostApp? = FrontmostApp(name: "Esempio", bundleID: "com.example.app", pid: 42)
    var window: FakeAXNode?
    var date = Date(timeIntervalSince1970: 2000)
    let clock = FakeClock(100)
    var onFrontmostRead: (() -> Void)?

    private(set) var windowDeadlines: [TimeInterval] = []
    private(set) var registered: [(SnapshotKey, SnapshotRecord<FakeAXNode>)] = []
    /// The apps asked for their element tree, in order.
    private(set) var treeRequests: [FrontmostApp] = []

    func isTrusted() -> Bool { trusted }
    func frontmostApp() -> FrontmostApp? { onFrontmostRead?(); return app }
    func focusedWindow(of app: FrontmostApp, deadline: TimeInterval) -> FakeAXNode? {
        windowDeadlines.append(deadline)
        return window
    }
    func now() -> Date { date }
    func uptime() -> TimeInterval { clock.now }
    func register(_ record: SnapshotRecord<FakeAXNode>, for key: SnapshotKey) { registered.append((key, record)) }
    func requestElementTree(of app: FrontmostApp) { treeRequests.append(app) }
}

@Suite("SnapshotBuilder")
struct SnapshotBuilderTests {
    @Test("without Accessibility permission it throws instead of returning an empty table")
    func untrusted() async {
        let env = FakeSnapshotEnvironment()
        env.trusted = false
        let builder = SnapshotBuilder(environment: env)
        #expect(throws: PlatformError.permissionMissing(.accessibility)) {
            try builder.snapshot(maxElements: 150)
        }
    }

    @Test("without a frontmost application it throws")
    func noApp() {
        let env = FakeSnapshotEnvironment()
        env.app = nil
        #expect(throws: PlatformError.noFrontmostApplication) {
            try SnapshotBuilder(environment: env).snapshot(maxElements: 150)
        }
    }

    @Test("an app with no AX window gives an empty table, not an error")
    func noWindow() throws {
        let env = FakeSnapshotEnvironment()
        let snapshot = try SnapshotBuilder(environment: env).snapshot(maxElements: 150)
        #expect(snapshot.appName == "Esempio")
        #expect(snapshot.bundleID == "com.example.app")
        #expect(snapshot.windowTitle == nil)
        #expect(snapshot.elements.isEmpty)
        #expect(snapshot.takenAt == env.date)
        // Registered anyway: the actor needs the pid to check that this app is still in front.
        try #require(env.registered.count == 1)
        #expect(env.registered[0].1.pid == 42)
        #expect(env.registered[0].1.elements.isEmpty)
    }

    @Test("reads the focused window within a 150 ms budget and registers the nodes for the actor")
    func withWindow() throws {
        let env = FakeSnapshotEnvironment()
        let send = FakeAXNode("AXButton", title: "Invia", frame: rect(10, 10, 80, 30))
        env.window = FakeAXNode("AXWindow", title: "Posta", frame: rect(0, 0, 800, 600), children: [send])
        let snapshot = try SnapshotBuilder(environment: env).snapshot(maxElements: 150)

        #expect(snapshot.windowTitle == "Posta")
        #expect(snapshot.elements.map(\.label) == ["Invia"])
        #expect(env.windowDeadlines == [100.15])
        try #require(env.registered.count == 1)
        #expect(env.registered[0].0 == SnapshotKey(snapshot))
        #expect(env.registered[0].1.pid == 42)
        #expect(env.registered[0].1.elements[1]?.node === send)
        #expect(env.registered[0].1.elements[1]?.clip == rect(0, 0, 800, 600))
    }

    @Test("the 150 ms budget starts before the frontmost-app read")
    func deadlineIncludesFrontmostRead() throws {
        let env = FakeSnapshotEnvironment()
        env.window = FakeAXNode("AXWindow", frame: rect(0, 0, 800, 600))
        env.onFrontmostRead = { env.clock.advance(0.05) }
        _ = try SnapshotBuilder(environment: env).snapshot(maxElements: 150)
        #expect(env.windowDeadlines == [100.15])
    }

    @Test("maxElements ≤ 0 gives an empty table")
    func zeroMax() throws {
        let env = FakeSnapshotEnvironment()
        env.window = FakeAXNode("AXWindow", frame: rect(0, 0, 800, 600), children: [
            FakeAXNode("AXButton", title: "Invia", frame: rect(10, 10, 80, 30)),
        ])
        #expect(try SnapshotBuilder(environment: env).snapshot(maxElements: 0).elements.isEmpty)
    }
}

@Suite("Asking an app for its element tree")
struct ElementTreeRequestTests {
    static let code = FrontmostApp(name: "Code", bundleID: "com.microsoft.VSCode", pid: 500)

    /// What an Electron app shows until it is asked: the window with its buttons, its title, an empty container.
    static func bareWindow(title: String? = "Benvenuto") -> FakeAXNode {
        FakeAXNode("AXWindow", title: title, frame: rect(0, 0, 1200, 800), children: [
            FakeAXNode("AXButton", subrole: "AXCloseButton", desc: "chiudi", frame: rect(8, 8, 14, 14)),
            FakeAXNode("AXButton", subrole: "AXMinimizeButton", desc: "riduci", frame: rect(28, 8, 14, 14)),
            FakeAXNode("AXButton", subrole: "AXFullScreenButton", desc: "a tutto schermo", frame: rect(48, 8, 14, 14)),
            FakeAXNode("AXStaticText", value: title, frame: rect(500, 8, 200, 16)),
            FakeAXNode("AXGroup", frame: rect(0, 28, 1200, 772)),
        ])
    }

    func environment(_ app: FrontmostApp = code, window: FakeAXNode? = bareWindow()) -> FakeSnapshotEnvironment {
        let env = FakeSnapshotEnvironment()
        env.app = app
        env.window = window
        return env
    }

    @Test("a window with nothing but its own buttons and title: the app is asked, and what there is comes back")
    func bare() throws {
        let env = environment()
        let snapshot = try SnapshotBuilder(environment: env).snapshot(maxElements: 150)
        #expect(env.treeRequests == [Self.code])
        #expect(snapshot.elements.map(\.label) == ["chiudi", "riduci", "a tutto schermo", "Benvenuto"])
        #expect(env.registered.count == 1)
    }

    @Test("a window with no rows at all: the app is asked")
    func noRows() throws {
        let env = environment(window: FakeAXNode("AXWindow", frame: rect(0, 0, 1200, 800), children: [FakeAXNode("AXGroup", frame: rect(0, 0, 1200, 800))]))
        #expect(try SnapshotBuilder(environment: env).snapshot(maxElements: 150).elements.isEmpty)
        #expect(env.treeRequests == [Self.code])
    }

    @Test("asked once per process: not again while its tree is still missing, but again after it was relaunched")
    func oncePerProcess() throws {
        let env = environment()
        let builder = SnapshotBuilder(environment: env)
        for _ in 0..<3 { _ = try builder.snapshot(maxElements: 150) }
        #expect(env.treeRequests == [Self.code])

        let relaunched = FrontmostApp(name: "Code", bundleID: Self.code.bundleID, pid: 501)
        let slack = FrontmostApp(name: "Slack", bundleID: "com.tinyspeck.slackmacgap", pid: 502)
        for app in [relaunched, slack, Self.code, relaunched] {
            env.app = app
            _ = try builder.snapshot(maxElements: 150)
        }
        #expect(env.treeRequests == [Self.code, relaunched, slack])
    }

    @Test("one thing of the app's own in the table, even a lone text, and it is not asked")
    func withContent() throws {
        for own in [
            FakeAXNode("AXButton", title: "Apri cartella…", frame: rect(100, 100, 120, 30)),
            FakeAXNode("AXStaticText", value: "Nessun file aperto", frame: rect(100, 100, 120, 30)),
        ] {
            let window = Self.bareWindow()
            window.children.append(own)
            let env = environment(window: window)
            _ = try SnapshotBuilder(environment: env).snapshot(maxElements: 150)
            #expect(env.treeRequests.isEmpty)
        }
    }

    @Test("no window yet (still launching): asked when there is one to read, so that the one request is not lost")
    func noWindowYet() throws {
        let env = environment(window: nil)
        let builder = SnapshotBuilder(environment: env)
        _ = try builder.snapshot(maxElements: 150)
        #expect(env.treeRequests.isEmpty)
        env.window = Self.bareWindow()
        _ = try builder.snapshot(maxElements: 150)
        #expect(env.treeRequests == [Self.code])
    }

    @Test("never an excluded app, its helpers, an app without a bundle ID, or OnlySky itself")
    func excluded() throws {
        let own = ProcessInfo.processInfo.processIdentifier
        for app in [
            FrontmostApp(name: "Bitwarden", bundleID: "com.Bitwarden.desktop", pid: 600),
            FrontmostApp(name: "Bitwarden Helper", bundleID: "com.bitwarden.desktop.helper", pid: 601),
            FrontmostApp(name: "Sconosciuta", bundleID: "", pid: 602),
            FrontmostApp(name: "OnlySky", bundleID: "local.onlysky.app", pid: own),
        ] {
            let env = environment(app)
            let requests = ElementTreeRequests(excludedBundleIDs: [" com.bitwarden.DESKTOP "])
            _ = try SnapshotBuilder(environment: env, treeRequests: requests).snapshot(maxElements: 150)
            #expect(env.treeRequests.isEmpty, "\(app.name)")
        }
    }

    @Test("a table limited to no rows says nothing about the app: not asked")
    func zeroMax() throws {
        let env = environment()
        _ = try SnapshotBuilder(environment: env).snapshot(maxElements: 0)
        #expect(env.treeRequests.isEmpty)
    }

    @Test("two tables read at the same time ask once")
    func concurrent() async {
        let requests = ElementTreeRequests()
        let claims = await withTaskGroup(of: Bool.self) { group in
            for _ in 0..<50 { group.addTask { requests.claim(Self.code) } }
            return await group.reduce(into: 0) { $0 += $1 ? 1 : 0 }
        }
        #expect(claims == 1)
    }

    @Test("the attribute is Electron's own switch, never the one that also moves windows; briefly waited for")
    func attribute() {
        #expect(SystemAccessibility.elementTreeAttribute == "AXManualAccessibility")
        #expect(SystemAccessibility.elementTreeTimeout > 0) // 0 would mean the global timeout
        #expect(SystemAccessibility.elementTreeTimeout <= 0.1)
    }
}

@Suite("AXElementRegistry")
struct AXElementRegistryTests {
    @Test("keeps the most recent snapshots only")
    func eviction() {
        let registry = ElementRegistry<FakeAXNode>(capacity: 2)
        let keys = (0..<3).map { SnapshotKey(takenAt: Date(timeIntervalSince1970: Double($0)), bundleID: "b") }
        let nodes = keys.map { _ in FakeAXNode("AXButton") }
        for (index, (key, node)) in zip(keys, nodes).enumerated() {
            registry.store(SnapshotRecord(pid: pid_t(index), elements: [1: RegisteredElement(node: node, clip: nil)]), for: key)
        }
        #expect(registry.record(for: keys[0]) == nil)
        #expect(registry.record(for: keys[1])?.elements[1]?.node === nodes[1])
        #expect(registry.record(for: keys[2])?.elements[1]?.node === nodes[2])
        #expect(registry.record(for: keys[2])?.pid == 2)
        #expect(registry.record(for: keys[2])?.elements[2] == nil)
    }
}
