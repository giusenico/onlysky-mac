// The window in front, chosen from made-up window lists: the real one is never read here.
import CoreGraphics
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyPlatform

@Suite("Front window")
struct FrontWindowTests {
    static let code = FrontmostApp(name: "Code", bundleID: "com.microsoft.VSCode", pid: 500)
    static let main = rect(100, 50, 1200, 800)

    func window(_ frame: CGRect = main, pid: pid_t = code.pid, layer: Int = 0, alpha: Double = 1) -> ListedWindow {
        ListedWindow(ownerPID: pid, layer: layer, frame: frame, alpha: alpha)
    }

    func locate(_ windows: [ListedWindow], live: FrontmostApp? = code, workspace: FrontmostApp? = nil) async -> FrontWindow? {
        let locator: any FrontWindowLocating = SystemFrontWindow(
            frontmost: FrontmostReader(accessibility: { live }, workspace: { workspace }), windows: { windows }
        )
        return await locator.frontWindow()
    }

    @Test("the first ordinary window of the app in front, whoever else has windows above it")
    func frontmostOfTheApp() async {
        let found = await locate([
            window(rect(0, 0, 400, 300), pid: 7),              // another app's, floating over it
            window(rect(300, 200, 500, 400)),
            window(),
        ])
        #expect(found == FrontWindow(bundleID: "com.microsoft.VSCode", appName: "Code", frame: rect(300, 200, 500, 400)))
    }

    @Test("menus, palettes and the menu bar (other layers), tiny, transparent and impossible windows are passed over")
    func notOrdinary() async {
        let found = await locate([
            window(rect(0, 0, 1512, 33), layer: 24),
            window(rect(200, 200, 300, 400), layer: 101),
            window(rect(200, 200, 300, 400), layer: -1),
            window(rect(100, 830, 320, 22)),                    // a browser's status bubble
            window(rect(0, 0, 1, 1)),
            window(rect(0, 0, 1512, 982), alpha: 0),
            window(.null),
            window(CGRect(x: 0, y: 0, width: Double.infinity, height: 500)),
            window(),
        ])
        #expect(found?.frame == Self.main)
    }

    @Test("a window on another display keeps its global position")
    func otherDisplay() async {
        #expect(await locate([window(rect(-1920, -100, 1000, 700))])?.frame == rect(-1920, -100, 1000, 700))
    }

    @Test("no app in front, or none of its windows on screen: nothing, never another app's window")
    func nothing() async {
        #expect(await locate([window()], live: nil) == nil)
        #expect(await locate([window(pid: 7)]) == nil)
        #expect(await locate([]) == nil)
    }

    @Test("NSWorkspace is asked when Accessibility cannot answer, and only then")
    func workspaceFallback() async {
        let other = FrontmostApp(name: "Note", bundleID: "com.apple.Notes", pid: 7)
        let windows = [window(), window(rect(0, 0, 640, 480), pid: 7)]
        #expect(await locate(windows, live: nil, workspace: other)?.bundleID == "com.apple.Notes")
        #expect(await locate(windows, workspace: other)?.bundleID == "com.microsoft.VSCode")
    }

    @Test("Whose window is on top at a point: the first there, an ordinary one of a real app; not through a menu, the Dock's own see-through one passed over")
    func atAPoint() async {
        func at(_ point: CGPoint, _ windows: [ListedWindow]) async -> FrontWindow? {
            let screen = rect(0, 0, 1512, 982)
            return await SystemFrontWindow(
                frontmost: FrontmostReader(accessibility: { nil }, workspace: { nil }), windows: { windows },
                app: { $0 == 9 ? nil : FrontmostApp(name: "App \($0)", bundleID: "app.\($0)", pid: $0) }, displays: { [screen] }
            ).window(at: point)
        }
        let dock = window(rect(0, 0, 1512, 982), pid: 3, layer: ListedWindow.dockLayer)
        let left = window(rect(0, 40, 700, 900), pid: 7), right = window(rect(700, 40, 800, 900), pid: 8)
        #expect(await at(CGPoint(x: 900, y: 500), [dock, left, right])?.bundleID == "app.8")
        #expect(await at(CGPoint(x: 100, y: 500), [dock, left, right])?.appName == "App 7")
        #expect(await at(CGPoint(x: 900, y: 500), [window(rect(800, 400, 200, 300), pid: 7, layer: 101), right]) == nil)
        #expect(await at(CGPoint(x: 900, y: 500), [window(rect(800, 400, 200, 300), pid: 9), right]) == nil)
        #expect(await at(CGPoint(x: 900, y: 20), [left, right]) == nil)
    }

    @Test("the app's name is cleaned as in the element table")
    func cleanName() async {
        let odd = FrontmostApp(name: "Co\u{202E}de\n", bundleID: "x.y", pid: 500)
        #expect(await locate([window()], live: odd)?.appName == "Code")
    }

    /// An entry as `CGWindowListCopyWindowInfo` returns it.
    func entry(pid: Any? = 500, layer: Any? = 0, bounds: Any? = ["X": 100, "Y": 50, "Width": 1200, "Height": 800], alpha: Any? = 1.0) -> [String: Any] {
        var entry: [String: Any] = ["kCGWindowName": "Segreto.txt"]
        entry["kCGWindowOwnerPID"] = pid
        entry["kCGWindowLayer"] = layer
        entry["kCGWindowBounds"] = bounds
        entry["kCGWindowAlpha"] = alpha
        return entry
    }

    @Test("the system's list: owner, layer, bounds and opacity are read, in order")
    func parsing() {
        let parsed = ListedWindow.parse([entry(), entry(pid: 7, layer: 25, alpha: 0.5), entry(alpha: nil)])
        #expect(parsed == [window(), window(pid: 7, layer: 25, alpha: 0.5), window()])
    }

    @Test("entries that miss something needed are left out")
    func malformed() {
        #expect(ListedWindow.parse([
            entry(pid: nil), entry(layer: nil), entry(bounds: nil), entry(bounds: ["X": 1]), entry(bounds: "no"), entry(pid: "500"), [:],
        ]).isEmpty)
    }
}
