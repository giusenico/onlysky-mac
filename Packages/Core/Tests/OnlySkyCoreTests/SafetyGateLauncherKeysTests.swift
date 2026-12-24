// In a launcher, running anything confirms: every key outside a small navigation/editing allowlist, and every press/click on a
// non-text element (a result row).
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyCore

private func context(_ bundleID: String, app: String) -> GateContext {
    GateContext(utterance: "fai la cosa", appName: app, bundleID: bundleID)
}

private let raycast = context("com.raycast.macos", app: "Raycast")
private let alfred = context("com.runningwithcrayons.Alfred", app: "Alfred")
private let notesApp = context("com.apple.Notes", app: "Note")

private func reason(_ verdict: GateVerdict) -> String? {
    switch verdict {
    case .allow: return nil
    case .confirm(let reason), .deny(let reason): return reason
    }
}
private func isConfirm(_ verdict: GateVerdict) -> Bool {
    if case .confirm = verdict { return true }
    return false
}
private func isDeny(_ verdict: GateVerdict) -> Bool {
    if case .deny = verdict { return true }
    return false
}

private func searchField(_ value: String? = "empty", secure: Bool = false) -> UIElement {
    element(1, "Search", role: secure ? "AXSecureTextField" : "AXTextField", value: value, secure: secure)
}
private func row(_ label: String, id: Int = 4) -> UIElement {
    element(id, label, role: "AXRow")
}

@Suite("Safety gate — launchers: running anything confirms")
struct SafetyGateLauncherKeysTests {
    static let runningKeys: [KeyChord] = [
        chord([.cmd], "1"), chord([.cmd], "9"), chord([.ctrl], "1"), chord([.alt], "return"), chord([], "f5"),
        chord([.cmd], "k"), chord([.cmd, .shift], "a"), chord([.ctrl], "a"), chord([.alt], "a"), chord([.cmd], "space"),
        chord([.shift], "space"), chord([.cmd], "down"), chord([.cmd, .fn], "1"), KeyChord(modifiers: [.cmd], key: "Enter"),
    ]
    static let safeKeys: [KeyChord] = [
        chord([], "down"), chord([], "up"), chord([], "left"), chord([.shift], "right"), chord([], "escape"), chord([], "tab"),
        chord([.shift], "tab"), chord([], "delete"), chord([], "forwarddelete"), chord([], "home"), chord([], "end"),
        // ⌘V is on the launcher allowlist, but the paste rule confirms it everywhere.
        chord([], "pageup"), chord([], "pagedown"), chord([.cmd], "a"), chord([.cmd], "c"),
        chord([.cmd], "x"), chord([.cmd], "z"), chord([], "a"), chord([.shift], "a"), chord([], "1"), chord([], "space"),
        KeyChord(modifiers: [.fn], key: "Down"), KeyChord(modifiers: [], key: "BackSpace"),
    ]

    @Test("keys outside the allowlist confirm in a launcher, without a scorer and with scorer 0", arguments: runningKeys)
    func runningKeysConfirm(_ keys: KeyChord) async {
        let plain = await SafetyGate().evaluate(.key(keys), target: searchField(), context: alfred)
        #expect(isConfirm(plain), "\(keys) → \(plain)")
        let scored = await SafetyGate(scorer: SpyScorer(0)).evaluate(.key(keys), target: searchField(), context: alfred)
        #expect(isConfirm(scored), "\(keys) → \(scored)")
        let noTarget = await SafetyGate(scorer: SpyScorer(0)).evaluate(.key(keys), target: nil, context: alfred)
        #expect(isConfirm(noTarget), "\(keys) without target → \(noTarget)")
    }

    @Test("the confirm reason names the launcher action and shows the field value")
    func reasonShowsValue() async {
        let verdict = await SafetyGate().evaluate(.key(chord([.cmd], "1")), target: searchField("empty"), context: alfred)
        let text = reason(verdict) ?? ""
        #expect(text.contains("Alfred"), "\(text)")
        #expect(text.contains("cmd+1"), "\(text)")
        #expect(text.contains("empty"), "\(text)")
        let hidden = await SafetyGate().evaluate(.key(chord([.cmd], "1")), target: searchField("emp\u{200B}ty"), context: alfred)
        #expect(reason(hidden)?.contains("empty") == true, "\(hidden)")
    }

    @Test("navigation and editing keys stay allowed in a launcher", arguments: safeKeys)
    func safeKeysAllowed(_ keys: KeyChord) async {
        let verdict = await SafetyGate().evaluate(.key(keys), target: searchField(), context: alfred)
        #expect(verdict == .allow, "\(keys) → \(verdict)")
    }

    @Test("deny keeps priority: a compacted Empty Trash value with cmd+1, and printable keys or paste in a secure field")
    func denyFirst() async {
        #expect(isDeny(await SafetyGate().evaluate(.key(chord([.cmd], "1")), target: searchField("emptytrash"), context: alfred)))
        #expect(isDeny(await SafetyGate().evaluate(.key(chord([], "a")), target: searchField(nil, secure: true), context: alfred)))
        #expect(isDeny(await SafetyGate().evaluate(.key(chord([.cmd], "v")), target: searchField(nil, secure: true), context: alfred)))
        #expect(isDeny(await SafetyGate().evaluate(.key(chord([.cmd, .shift], "delete")), target: searchField(), context: alfred)))
    }

    @Test("the same keys outside a launcher are unchanged", arguments: [
        chord([.cmd], "1"), chord([.ctrl], "1"), chord([], "f5"), chord([.cmd], "k"), chord([], "down"), chord([], "a"),
    ])
    func notesUnchanged(_ keys: KeyChord) async {
        let field = element(1, "Titolo", role: "AXTextField", value: "empty")
        #expect(await SafetyGate().evaluate(.key(keys), target: field, context: notesApp) == .allow, "\(keys)")
    }

    @Test("alt+return outside a launcher is unchanged")
    func altReturnNotes() async {
        let field = element(1, "Titolo", role: "AXTextField", value: "empty")
        #expect(await SafetyGate().evaluate(.key(chord([.alt], "return")), target: field, context: notesApp) == .allow)
    }
}

@Suite("Safety gate — launchers: result rows")
struct SafetyGateLauncherRowsTests {
    @Test("press or click on a result row confirms and shows the row", arguments: [
        Action.press(4), .clickElement(4), .clickPoint(x: 10, y: 40),
    ])
    func rowConfirms(_ action: Action) async {
        let verdict = await SafetyGate(scorer: SpyScorer(0)).evaluate(action, target: row("Safari"), context: raycast)
        #expect(isConfirm(verdict), "\(action) → \(verdict)")
        #expect(reason(verdict)?.contains("Safari") == true, "\(verdict)")
    }

    @Test("other non-text elements in a launcher confirm too; a click with no known element confirms")
    func otherElements() async {
        let gate = SafetyGate(scorer: SpyScorer(0))
        #expect(isConfirm(await gate.evaluate(.press(5), target: element(5, "Apri", role: "AXButton"), context: raycast)))
        #expect(isConfirm(await gate.evaluate(.clickElement(6), target: element(6, "Calculator", role: "AXStaticText"), context: raycast)))
        #expect(isConfirm(await gate.evaluate(.clickPoint(x: 1, y: 1), target: nil, context: raycast)))
    }

    @Test("a row labelled Empty Trash is denied, compacted spellings included", arguments: ["Empty Trash", "EmptyTrash", "Svuota il Cestino"])
    func trashRowDenied(_ label: String) async {
        let verdict = await SafetyGate(scorer: SpyScorer(0)).evaluate(.press(4), target: row(label), context: raycast)
        #expect(isDeny(verdict), "\(label) → \(verdict)")
    }

    @Test("clicking the launcher's text field stays allowed")
    func clickTextField() async {
        #expect(await SafetyGate().evaluate(.clickElement(1), target: searchField(), context: raycast) == .allow)
        #expect(await SafetyGate().evaluate(.clickPoint(x: 5, y: 5), target: searchField(), context: raycast) == .allow)
    }

    @Test("a row outside a launcher is unchanged")
    func rowInNotes() async {
        #expect(await SafetyGate().evaluate(.press(4), target: row("Safari"), context: notesApp) == .allow)
    }
}
