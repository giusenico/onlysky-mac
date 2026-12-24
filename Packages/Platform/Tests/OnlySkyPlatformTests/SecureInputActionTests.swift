// Secure keyboard input stops every input action, the claude binary lookup trusts only safe files, labels and values carry no control
// or format characters.
import CoreGraphics
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyPlatform

// MARK: - Secure keyboard input

@Suite("ActionPerformer under secure keyboard input")
struct SecureInputActionTests {
    let env: FakeActorEnvironment
    let performer: ActionPerformer

    init() {
        let env = FakeActorEnvironment()
        for element in ActionPerformerTests.snapshot.elements {
            env.targets[element.id] = FakeTarget(from: element)
        }
        self.env = env
        self.performer = ActionPerformer(environment: env)
    }

    func perform(_ action: Action, snapshot: UISnapshot? = ActionPerformerTests.snapshot) async -> ActionOutcome {
        await performer.perform(action, snapshot: snapshot)
    }

    static let inputActions: [Action] = [
        .press(1), .clickElement(1), .clickPoint(x: 140, y: 115), .clickPoint(x: 10, y: 10),
        .type(element: 2, text: "ciao"), .type(element: 4, text: "x"), .type(element: nil, text: "x"),
        .key(KeyChord(modifiers: [.cmd], key: "s")), .key(KeyChord(modifiers: [], key: "escape")), .scroll(.down, amount: 3),
    ]

    @Test("every input action is refused before anything is posted or any AX action runs", arguments: inputActions)
    func refused(action: Action) async {
        env.secureProbe = { true }
        let outcome = await perform(action)
        #expect(outcome == ActionPerformer.secureEventInputRefusal)
        #expect(SecureInputProbe.isRefusal(outcome))
        #expect(env.sideEffectCount == 0)
        #expect(env.hitTests.isEmpty && env.pointChecks.isEmpty && env.focusChecks == 0)
    }

    @Test("also without a snapshot", arguments: [
        Action.clickPoint(x: 10, y: 10), .type(element: nil, text: "x"), .key(KeyChord(modifiers: [.cmd], key: "s")), .scroll(.up, amount: 1),
    ])
    func refusedWithoutSnapshot(action: Action) async {
        env.secureProbe = { true }
        #expect(await perform(action, snapshot: nil) == ActionPerformer.secureEventInputRefusal)
        #expect(env.sideEffectCount == 0)
    }

    @Test("the refusal says why, readably")
    func message() {
        #expect(ActionPerformer.secureEventInputRefusal == .failed("inserimento sicuro attivo: il tasto Esc non mi raggiungerebbe, quindi non agisco"))
        #expect(SecureInputProbe.refusalMessage == "inserimento sicuro attivo: il tasto Esc non mi raggiungerebbe, quindi non agisco")
        #expect(!SecureInputProbe.isRefusal(.ok))
        #expect(!SecureInputProbe.isRefusal(.staleTarget))
        #expect(!SecureInputProbe.isRefusal(.failed("campo sicuro: digitazione rifiutata")))
    }

    @Test("open, wait and the turn-level verbs are not affected")
    func notInput() async {
        env.secureProbe = { true }
        env.apps = [AppCandidate(names: ["Note"], url: URL(fileURLWithPath: "/System/Applications/Notes.app"), bundleID: "com.apple.Notes", isRunning: false)]
        #expect(await perform(.open(app: "Note")) == .ok)
        #expect(env.activated.count == 1)
        #expect(await perform(.wait(ms: 200)) == .ok)
        #expect(env.sleeps == [200])
        #expect(await perform(.say("ciao")) == .ok)
        #expect(await perform(.done) == .ok)
    }

    @Test("secure input turning on while typing stops the typing and reports how many characters went out")
    func stopsMidText() async {
        let env = self.env
        env.secureProbe = { env.typed.count >= 3 }
        let outcome = await perform(.type(element: nil, text: "ciao mondo"))
        #expect(env.typedText == "cia")
        #expect(SecureInputProbe.isRefusal(outcome))
        #expect(outcome == .failed("inserimento sicuro attivo: il tasto Esc non mi raggiungerebbe, quindi non agisco (digitazione interrotta dopo 3 di 10 caratteri)"))
    }

    @Test("the same for type #N with keystrokes")
    func stopsMidTextElement() async {
        let env = self.env
        env.secureProbe = { env.typed.count >= 2 }
        let outcome = await perform(.type(element: 4, text: "àè😀z"))
        #expect(env.typedText == "àè")
        #expect(outcome == .failed("\(SecureInputProbe.refusalMessage) (digitazione interrotta dopo 2 di 4 caratteri)"))
    }

    @Test("secure input turning on during the hover pause: the cursor moved, nothing is clicked", arguments: [
        Action.clickElement(1), .clickPoint(x: 140, y: 115), .clickPoint(x: 10, y: 10),
    ])
    func hoverPause(action: Action) async {
        let env = self.env
        env.onMove = { env.secureProbe = { true } }
        #expect(await perform(action) == ActionPerformer.secureEventInputRefusal)
        #expect(env.moves.count == 1)
        #expect(env.clicks.isEmpty)
    }

    @Test("press re-checks right before AXPress")
    func pressRecheck() async {
        let env = self.env
        env.hitRelation = { _ in env.secureProbe = { true }; return .target }
        #expect(await perform(.press(1)) == ActionPerformer.secureEventInputRefusal)
        #expect(env.targets[1]!.pressCount == 0)
    }

    @Test("key re-checks right before posting")
    func keyRecheck() async {
        let env = self.env
        env.layout = ["s": LayoutKey(code: 1, modifiers: [])]
        env.commandLayout = ["s": LayoutKey(code: 1, modifiers: [])]
        env.onLayoutLookup = { env.secureProbe = { true } }
        #expect(await perform(.key(KeyChord(modifiers: [.cmd], key: "s"))) == ActionPerformer.secureEventInputRefusal)
        #expect(env.keys.isEmpty)
    }

    @Test("scroll re-checks before every notch")
    func scrollRecheck() async {
        let env = self.env
        env.onScroll = { env.secureProbe = { true } }
        #expect(await perform(.scroll(.down, amount: 5)) == ActionPerformer.secureEventInputRefusal)
        #expect(env.scrolls.count == 1)
    }

    @Test("secure input off: behaviour unchanged", arguments: inputActions)
    func off(action: Action) async {
        env.secureProbe = { false }
        env.layout = ["s": LayoutKey(code: 1, modifiers: [])]
        env.commandLayout = ["s": LayoutKey(code: 1, modifiers: [])]
        #expect(await perform(action) == .ok)
    }
}

@Suite("SecureInputProbe")
struct SecureInputProbeTests {
    @Test("reads through the injected function every time")
    func injected() {
        let state = Locked(false)
        let probe = SecureInputProbe { state.value }
        #expect(!probe.isEnabled)
        state.value = true
        #expect(probe.isEnabled)
    }

    @Test("the system probe and the actor's read-only property do not crash (check-only)")
    func system() {
        _ = SecureInputProbe.system.isEnabled
        _ = SystemActor().isSecureInputActive
    }
}

final class Locked<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Value
    init(_ value: Value) { stored = value }
    var value: Value {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}

// MARK: - Control and format characters

@Suite("ElementText cleaning")
struct ElementTextCleaningTests {
    func clean(_ text: String, max: Int = ElementText.maxLabelLength) -> String {
        ElementText.clip(text, max: max)
    }

    @Test("ANSI escape sequences are removed whole (CSI, OSC, two-byte, 8-bit CSI)")
    func ansi() {
        #expect(clean("\u{1B}[31mRosso\u{1B}[0m") == "Rosso")
        #expect(clean("\u{1B}[1;32;40mVerde") == "Verde")
        #expect(clean("\u{1B}]0;titolo falso\u{07}Ciao") == "Ciao")
        #expect(clean("\u{1B}]8;;https://x.example\u{1B}\\link\u{1B}]8;;\u{1B}\\") == "link")
        #expect(clean("a\u{1B}cb\u{1B}(Bc") == "abc")
        #expect(clean("\u{9B}31mX") == "X")
        #expect(clean("fine\u{1B}") == "fine")
    }

    @Test("bidi overrides, isolates and marks are removed")
    func bidi() {
        #expect(clean("fattura\u{202E}fdp.exe") == "fatturafdp.exe")
        #expect(clean("\u{2066}a\u{2069}\u{2067}b\u{2069}\u{2068}c\u{2069}") == "abc")
        #expect(clean("\u{200E}x\u{200F}y\u{202A}z\u{202C}") == "xyz")
    }

    @Test("zero-width and other format characters are removed")
    func zeroWidth() {
        #expect(clean("pay\u{200D}pal") == "paypal")
        #expect(clean("a\u{200C}b\u{200B}c\u{FEFF}d\u{00AD}e") == "abcde")
        #expect(clean("👨\u{200D}👩\u{200D}👧") == "👨👩👧")
    }

    @Test("other control characters are removed; whitespace still collapses to single ordinary spaces")
    func controls() {
        #expect(clean("  Invia \n bozza\t\r ") == "Invia bozza")
        #expect(clean("a\u{07}b\u{08}c\u{7F}d\u{85}e") == "abcd e")
        #expect(clean("x\u{00A0}y\u{2028}z") == "x y z")
        #expect(clean("a \u{200B} b") == "a b")
        #expect(clean("\u{1B}[0m\u{200D}\u{202E}") == "")
    }

    @Test("the length limit counts the cleaned text")
    func clipAfterCleaning() {
        let text = String(repeating: "a\u{200B}", count: 100)
        #expect(clean(text, max: 120) == String(repeating: "a", count: 100))
        #expect(clean(String(repeating: "b", count: 130), max: 120).count == 120)
    }

    @Test("the table gets clean labels, values, window title and app name")
    func collected() {
        let field = FakeAXNode("AXTextField", title: "Nome\u{202E}", value: "\u{1B}[31mvalore\u{1B}[0m", frame: rect(10, 10, 100, 20))
        let button = FakeAXNode("AXButton", desc: "In\u{200D}via\u{07}", frame: rect(10, 40, 100, 20))
        let window = FakeAXNode("AXWindow", title: "\u{1B}]0;x\u{07}Posta", frame: rect(0, 0, 400, 300), children: [field, button])
        let result = ElementCollector().collect(root: window, maxElements: 10, deadline: nil, clock: { 0 })
        #expect(result.rootTitle == "Posta")
        #expect(result.elements.map(\.element.label) == ["Nome", "Invia"])
        #expect(result.elements.first?.element.value == "valore")
    }

    @Test("the snapshot's app name is cleaned too")
    func appName() throws {
        let env = FakeSnapshotEnvironment()
        env.app = FrontmostApp(name: "Posta\u{202E}txt.exe\u{1B}[0m", bundleID: "com.example.app", pid: 42)
        #expect(try SnapshotBuilder(environment: env).snapshot(maxElements: 10).appName == "Postatxt.exe")
    }

    @Test("re-reading an element gives the same cleaned label, so revalidation and the hit-test compare like with like")
    func describeMatches() {
        let button = FakeAXNode("AXButton", title: "\u{2066}Elimina\u{2069} bozza\u{1B}[0m", frame: rect(10, 40, 100, 20))
        let window = FakeAXNode("AXWindow", frame: rect(0, 0, 400, 300), children: [button])
        let row = ElementCollector().collect(root: window, maxElements: 10, deadline: nil, clock: { 0 }).elements[0].element
        let observed = ElementDescriber.describe(button)
        #expect(observed?.label == "Elimina bozza")
        #expect(!StaleTargetRule.isStale(expected: row, observed: observed))
        #expect(ElementDescriber.label(button.readInfo()!, of: button) == row.label)
    }
}

// MARK: - Claude binary lookup

@Suite("ClaudeBinaryLocator trust")
struct ClaudeBinaryTrustTests {
    /// A throwaway directory tree under the temporary directory; removed by `cleanUp()`.
    final class Tree {
        let root: URL
        init() throws {
            root = FileManager.default.temporaryDirectory.appendingPathComponent("onlysky-locator-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o755])
        }
        func dir(_ name: String, mode: Int = 0o755) throws -> URL {
            let url = root.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o755])
            try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: url.path)
            return url
        }
        @discardableResult
        func file(_ dir: URL, _ name: String = "claude", mode: Int = 0o755) throws -> URL {
            let url = dir.appendingPathComponent(name)
            // Never executed: the content is not a valid program.
            try Data("not a program\n".utf8).write(to: url)
            try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: url.path)
            return url
        }
        func cleanUp() {
            // Make every directory writable again so removal cannot fail on permissions.
            if let paths = FileManager.default.enumerator(atPath: root.path) {
                for case let path as String in paths {
                    try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: root.appendingPathComponent(path).path)
                }
            }
            try? FileManager.default.removeItem(at: root)
        }
    }

    func trusted(_ url: URL) -> String? {
        ClaudeBinaryLocator.trustedExecutable(atPath: url.path)
    }

    /// `realpath(3)`: Foundation's `resolvingSymlinksInPath` drops a leading /private.
    func resolved(_ url: URL) -> String {
        guard let pointer = realpath(url.path, nil) else { return url.path }
        defer { free(pointer) }
        return String(cString: pointer)
    }

    @Test("a regular executable, not group/other writable, in a safe directory is accepted (resolved path)")
    func accepted() throws {
        let tree = try Tree()
        defer { tree.cleanUp() }
        let bin = try tree.dir("bin")
        let claude = try tree.file(bin)
        #expect(trusted(claude) == resolved(claude))
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: claude.path)
        #expect(trusted(claude) == resolved(claude))
    }

    @Test("group- or world-writable files, non-executable files and directories are skipped")
    func badFiles() throws {
        let tree = try Tree()
        defer { tree.cleanUp() }
        #expect(trusted(try tree.file(try tree.dir("group"), mode: 0o775)) == nil)
        #expect(trusted(try tree.file(try tree.dir("world"), mode: 0o757)) == nil)
        #expect(trusted(try tree.file(try tree.dir("plain"), mode: 0o644)) == nil)
        let holder = try tree.dir("holder")
        _ = try tree.dir("holder/claude")
        #expect(trusted(holder.appendingPathComponent("claude")) == nil)
        #expect(trusted(tree.root.appendingPathComponent("missing/claude")) == nil)
    }

    @Test("a file in a world-writable directory is skipped")
    func worldWritableDirectory() throws {
        let tree = try Tree()
        defer { tree.cleanUp() }
        let shared = try tree.dir("shared", mode: 0o777)
        #expect(trusted(try tree.file(shared)) == nil)
        let sticky = try tree.dir("sticky", mode: 0o1777)
        #expect(trusted(try tree.file(sticky)) == nil)
    }

    @Test("symlinks are resolved: the target must pass, and neither the link's nor the target's directory may be world-writable")
    func symlinks() throws {
        let tree = try Tree()
        defer { tree.cleanUp() }
        let real = try tree.file(try tree.dir("versions"), "2.0.0")
        let links = try tree.dir("links")
        let good = links.appendingPathComponent("claude")
        try FileManager.default.createSymbolicLink(at: good, withDestinationURL: real)
        #expect(trusted(good) == resolved(real))

        let badTarget = try tree.file(try tree.dir("bad"), "claude", mode: 0o777)
        let toBad = try tree.dir("links2").appendingPathComponent("claude")
        try FileManager.default.createSymbolicLink(at: toBad, withDestinationURL: badTarget)
        #expect(trusted(toBad) == nil)

        let dangling = try tree.dir("links3").appendingPathComponent("claude")
        try FileManager.default.createSymbolicLink(at: dangling, withDestinationURL: tree.root.appendingPathComponent("nowhere"))
        #expect(trusted(dangling) == nil)

        let openDir = try tree.dir("open", mode: 0o777)
        let fromOpen = openDir.appendingPathComponent("claude")
        try FileManager.default.createSymbolicLink(at: fromOpen, withDestinationURL: real)
        #expect(trusted(fromOpen) == nil)
    }

    @Test("a relative path is never trusted")
    func relative() {
        #expect(ClaudeBinaryLocator.trustedExecutable(atPath: "claude") == nil)
        #expect(ClaudeBinaryLocator.trustedExecutable(atPath: "./claude") == nil)
    }

    @Test("end to end on the tree: PATH order, unsafe candidates skipped, the resolved path returned")
    func locateOnTree() throws {
        let tree = try Tree()
        defer { tree.cleanUp() }
        let unsafe = try tree.dir("unsafe")
        try tree.file(unsafe, mode: 0o777)
        let safe = try tree.dir("safe")
        let claude = try tree.file(safe)
        let found = ClaudeBinaryLocator.locate(
            path: ".::relative/bin:\(unsafe.path):\(safe.path)",
            home: tree.root.path,
            trustedExecutable: ClaudeBinaryLocator.trustedExecutable(atPath:)
        )
        #expect(found?.path == resolved(claude))
    }
}
