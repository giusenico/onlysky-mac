// Launchers run what the field matches, so running anything there confirms, and compacted Empty Trash spellings are denied.
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyCore

private func context(_ bundleID: String, app: String) -> GateContext {
    GateContext(utterance: "fai la cosa", appName: app, bundleID: bundleID)
}

private let raycast = context("com.raycast.macos", app: "Raycast")
private let alfred = context("com.runningwithcrayons.Alfred", app: "Alfred")
private let spotlight = context("com.apple.Spotlight", app: "Spotlight")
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

private func searchField(_ value: String? = nil) -> UIElement {
    element(1, "Search", role: "AXTextField", value: value)
}

@Suite("Safety gate — launchers are structural")
struct SafetyGateLauncherStructuralTests {
    @Test("typing a compacted Empty Trash keyword in a launcher is denied, with or without return", arguments: [
        "emptytrash", "emptytrash\n", "EmptyTrash", "empty-trash", "emptythetrash", "svuotacestino", "svuota-il-cestino\r",
        "svuotailcestino",
    ])
    func typeCompacted(_ text: String) async {
        let verdict = await SafetyGate(scorer: SpyScorer(0)).evaluate(.type(element: nil, text: text), target: searchField(), context: alfred)
        #expect(isDeny(verdict), "\(text.debugDescription) → \(verdict)")
    }

    @Test("return on a launcher field holding a compacted Empty Trash keyword is denied", arguments: [
        "emptytrash", "empty-trash", "Empty_Trash", "EMPTY TRASH", "svuotacestino", "svuota-il-cestino", "empty\u{200B}trash",
    ])
    func returnCompacted(_ value: String) async {
        let verdict = await SafetyGate(scorer: SpyScorer(0)).evaluate(.key(chord([], "return")), target: searchField(value), context: alfred)
        #expect(isDeny(verdict), "\(value) → \(verdict)")
    }

    @Test("return in a launcher always confirms and shows what will run", arguments: [
        "trash", "safari", "forcequit", "quitall", "calc 2+2",
    ])
    func returnConfirms(_ value: String) async {
        let verdict = await SafetyGate(scorer: SpyScorer(0)).evaluate(.key(chord([], "return")), target: searchField(value), context: raycast)
        #expect(isConfirm(verdict), "\(value) → \(verdict)")
        #expect(reason(verdict)?.contains(value) == true, "\(verdict)")
    }

    @Test("return with any modifiers in a launcher confirms", arguments: [
        chord([.cmd], "return"), chord([.alt], "return"), chord([.ctrl, .shift], "return"), KeyChord(modifiers: [.fn], key: "Enter"),
    ])
    func returnWithModifiers(_ keys: KeyChord) async {
        #expect(isConfirm(await SafetyGate(scorer: SpyScorer(0)).evaluate(.key(keys), target: searchField("safari"), context: raycast)), "\(keys)")
    }

    @Test("return in Spotlight with no known focused element confirms, even with a scorer returning 0")
    func returnWithoutTarget() async {
        #expect(isConfirm(await SafetyGate().evaluate(.key(chord([], "return")), target: nil, context: spotlight)))
        let scored = await SafetyGate(scorer: SpyScorer(0)).evaluate(.key(chord([], "return")), target: nil, context: spotlight)
        #expect(isConfirm(scored), "\(scored)")
        #expect(reason(scored)?.isEmpty == false)
    }

    @Test("a typed line break in a launcher confirms and shows the typed text")
    func typedLineBreak() async {
        let verdict = await SafetyGate(scorer: SpyScorer(0)).evaluate(.type(element: nil, text: "trash\n"), target: searchField(), context: raycast)
        #expect(isConfirm(verdict), "\(verdict)")
        #expect(reason(verdict)?.contains("trash") == true, "\(verdict)")
    }

    @Test("nothing runs until return: plain typing and navigation keys stay allowed")
    func plainTyping() async {
        #expect(await SafetyGate().evaluate(.type(element: nil, text: "safari"), target: searchField(), context: raycast) == .allow)
        #expect(await SafetyGate().evaluate(.type(element: nil, text: "trash"), target: searchField(), context: raycast) == .allow)
        #expect(await SafetyGate().evaluate(.key(chord([], "down")), target: searchField("trash"), context: raycast) == .allow)
        #expect(await SafetyGate().evaluate(.key(chord([], "escape")), target: searchField("trash"), context: raycast) == .allow)
    }

    @Test("outside a launcher return on a text field is unchanged")
    func notesUnchanged() async {
        #expect(await SafetyGate().evaluate(.key(chord([], "return")), target: searchField("safari"), context: notesApp) == .allow)
        #expect(await SafetyGate().evaluate(.key(chord([], "return")), target: searchField("emptytrash"), context: notesApp) == .allow)
        #expect(await SafetyGate().evaluate(.type(element: nil, text: "emptytrash"), target: searchField(), context: notesApp) == .allow)
    }
}
