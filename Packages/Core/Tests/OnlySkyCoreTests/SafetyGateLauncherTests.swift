// Command launchers run what is typed in their search field on return.
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyCore

private func context(_ bundleID: String, app: String) -> GateContext {
    GateContext(utterance: "fai la cosa", appName: app, bundleID: bundleID)
}

private let raycast = context("com.raycast.macos", app: "Raycast")
private let alfred = context("com.runningwithcrayons.Alfred", app: "Alfred")
private let launchBar = context("at.obdev.LaunchBar", app: "LaunchBar")
private let spotlight = context("com.apple.Spotlight", app: "Spotlight")
private let notesApp = context("com.apple.Notes", app: "Note")

private func isConfirm(_ verdict: GateVerdict) -> Bool {
    if case .confirm = verdict { return true }
    return false
}
private func isDeny(_ verdict: GateVerdict) -> Bool {
    if case .deny = verdict { return true }
    return false
}

private func searchField(_ value: String? = nil) -> UIElement {
    element(1, "Search for apps and commands", role: "AXTextField", value: value)
}

@Suite("Safety gate — command launchers")
struct SafetyGateLauncherTests {
    @Test("typing 'empty trash' in a launcher is denied", arguments: [raycast, alfred, launchBar, spotlight])
    func typeEmptyTrash(_ where_: GateContext) async {
        let verdict = await SafetyGate().evaluate(.type(element: nil, text: "empty trash"), target: searchField(), context: where_)
        #expect(isDeny(verdict), "\(where_.appName) → \(verdict)")
        let italian = await SafetyGate().evaluate(.type(element: nil, text: "svuota il cestino"), target: searchField(), context: where_)
        #expect(isDeny(italian), "\(where_.appName) → \(italian)")
    }

    @Test("return on a launcher field reads its value: 'empty trash' is denied", arguments: [
        chord([], "return"), chord([.cmd], "return"), chord([.alt, .shift], "return"), KeyChord(modifiers: [], key: "Enter"),
    ])
    func returnEmptyTrash(_ keys: KeyChord) async {
        let verdict = await SafetyGate(scorer: SpyScorer(0)).evaluate(.key(keys), target: searchField("empty trash"), context: raycast)
        #expect(isDeny(verdict), "\(keys) → \(verdict)")
    }

    @Test("return on a launcher field with a system command confirms", arguments: [
        "restart", "Restart", "shut down", "shutdown", "spegni", "riavvia", "log out", "Riavvia il Mac", "reboot",
    ])
    func returnSystemCommand(_ value: String) async {
        let verdict = await SafetyGate(scorer: SpyScorer(0)).evaluate(.key(chord([], "return")), target: searchField(value), context: alfred)
        #expect(isConfirm(verdict), "\(value) → \(verdict)")
    }

    // Return and typed line breaks in a launcher always confirm; plain typing stays allowed.
    @Test("launcher: typing is allowed, running it (return, or a typed line break) confirms")
    func ordinaryUse() async {
        #expect(isConfirm(await SafetyGate().evaluate(.key(chord([], "return")), target: searchField("safari"), context: raycast)))
        #expect(await SafetyGate().evaluate(.type(element: nil, text: "safari"), target: searchField(), context: raycast) == .allow)
        #expect(isConfirm(await SafetyGate().evaluate(.type(element: nil, text: "safari\n"), target: searchField(), context: raycast)))
    }

    @Test("type with a line break in a launcher is type + return: the typed text is checked", arguments: [
        ("empty trash\n", true), ("restart\r", false), ("spegni\n", false), ("log out\n", false),
    ])
    func typeWithReturn(_ text: String, _ denied: Bool) async {
        let verdict = await SafetyGate(scorer: SpyScorer(0)).evaluate(.type(element: nil, text: text), target: searchField(), context: raycast)
        if denied {
            #expect(isDeny(verdict), "\(text) → \(verdict)")
        } else {
            #expect(isConfirm(verdict), "\(text) → \(verdict)")
        }
    }

    @Test("without a line break the typed text is not a command yet")
    func typeWithoutReturn() async {
        #expect(await SafetyGate().evaluate(.type(element: nil, text: "restart"), target: searchField(), context: raycast) == .allow)
    }

    @Test("the launcher list has the expected defaults and is configurable")
    func defaults() async {
        #expect(SafetyPolicy.default.launcherBundleIDs ==
            ["com.raycast.macos", "com.runningwithcrayons.Alfred", "at.obdev.LaunchBar", "com.apple.Spotlight"])
        let none = SafetyGate(policy: SafetyPolicy(launcherBundleIDs: []))
        #expect(await none.evaluate(.key(chord([], "return")), target: searchField("restart"), context: alfred) == .allow)
    }

    @Test("outside a launcher a text field's value is still ignored ")
    func notesUnchanged() async {
        let body = element(7, "Nota", role: "AXTextArea", value: "svuota il cestino, restart, spegni")
        #expect(await SafetyGate(scorer: SpyScorer(0.1)).evaluate(.key(chord([], "return")), target: body, context: notesApp) == .allow)
        #expect(await SafetyGate().evaluate(.type(element: nil, text: "svuota il cestino\n"), target: body, context: notesApp) == .allow)
    }
}
