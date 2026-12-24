// Control characters as keys, OnlySky excluded by default and helper-aware exclusion, activation keys with no known focused element.
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyCore

private func isConfirm(_ verdict: GateVerdict) -> Bool {
    if case .confirm = verdict { return true }
    return false
}
private func isDeny(_ verdict: GateVerdict) -> Bool {
    if case .deny = verdict { return true }
    return false
}
private func context(_ bundleID: String, app: String = "App") -> GateContext {
    GateContext(utterance: "fai la cosa", appName: app, bundleID: bundleID)
}
private let notesApp = context("com.apple.Notes", app: "Note")

@Suite("Key names")
struct KeyNameControlCharacterTests {
    @Test("a control or invisible character is not a key", arguments: [
        "key \u{0003}", "key \u{001B}", "key \u{007F}", "key \u{0085}", "key cmd+\u{0003}", "key \u{200B}", "key \u{F8FF}",
        "key shift+\u{007F}",
    ])
    func rejected(_ line: String) {
        #expect(parseError(line) != nil, "\(line.unicodeScalars.map { String($0.value, radix: 16) })")
    }

    @Test("parseChord rejects them too", arguments: ["\u{0003}", "\u{001B}", "cmd+\u{007F}", "\u{0085}"])
    func chordRejected(_ text: String) {
        #expect(throws: ActionParseError.self) { try ActionParser.parseChord(text) }
    }

    @Test("ordinary keys and chords are unchanged", arguments: [
        ("key a", KeyChord(modifiers: [], key: "a")), ("key 1", KeyChord(modifiers: [], key: "1")),
        ("key =", KeyChord(modifiers: [], key: "=")), ("key [", KeyChord(modifiers: [], key: "[")),
        ("key ò", KeyChord(modifiers: [], key: "ò")), ("key +", KeyChord(modifiers: [], key: "+")),
        ("key return", KeyChord(modifiers: [], key: "return")), ("key Enter", KeyChord(modifiers: [], key: "return")),
        ("key cmd+shift+s", KeyChord(modifiers: [.cmd, .shift], key: "s")), ("key cmd++", KeyChord(modifiers: [.cmd], key: "+")),
        ("key ⌘⇧+Z", KeyChord(modifiers: [.cmd, .shift], key: "z")), ("key f12", KeyChord(modifiers: [], key: "f12")),
    ])
    func unchanged(_ line: String, _ expected: KeyChord) throws {
        #expect(try ActionParser.parse(line) == .key(expected))
    }
}

@Suite("Excluded apps")
struct ExcludedBundleIDTests {
    @Test("OnlySky itself is excluded by default")
    func onlySkyDefault() async {
        #expect(SafetyPolicy.defaultExcludedBundleIDs.contains("local.onlysky.app"))
        #expect(SafetyPolicy.default.isExcluded(bundleID: "local.onlysky.app"))
        #expect(isDeny(await SafetyGate().evaluate(.press(1), target: element(1, "Avanti"), context: context("local.onlysky.app", app: "OnlySky"))))
    }

    @Test("matching is case-insensitive and covers helpers (dot-separated suffixes)", arguments: [
        "local.onlysky.app", "LOCAL.OnlySky.APP", "local.onlysky.app.helper", "Com.1Password.1Password",
        "com.1password.1password.browser-helper", "com.apple.Passwords.MenuBarExtra",
    ])
    func matches(_ bundleID: String) async {
        #expect(SafetyPolicy.default.isExcluded(bundleID: bundleID), "\(bundleID)")
        #expect(isDeny(await SafetyGate().evaluate(.key(chord([.cmd], "c")), target: nil, context: context(bundleID))), "\(bundleID)")
    }

    @Test("a longer name that only starts with the same letters is not excluded", arguments: [
        "local.onlysky.application", "local.onlysky", "com.1password.1password7", "xlocal.onlysky.app", "",
    ])
    func nonMatches(_ bundleID: String) async {
        #expect(!SafetyPolicy.default.isExcluded(bundleID: bundleID), "\(bundleID)")
        #expect(await SafetyGate().evaluate(.press(1), target: element(1, "Avanti"), context: context(bundleID)) == .allow, "\(bundleID)")
    }

    @Test("a custom list matches the same way")
    func customList() {
        let policy = SafetyPolicy(excludedBundleIDs: ["com.Bank.App"])
        #expect(policy.isExcluded(bundleID: "com.bank.app"))
        #expect(policy.isExcluded(bundleID: "com.bank.app.LoginHelper"))
        #expect(!policy.isExcluded(bundleID: "com.bank.apple"))
        #expect(!policy.isExcluded(bundleID: "local.onlysky.app"))
    }
}

@Suite("Activation keys with no focused element")
struct ActivationWithoutFocusTests {
    @Test("return, enter and space with a nil target → confirm, without a scorer and with scorer 0", arguments: [
        chord([], "return"), KeyChord(modifiers: [], key: "Enter"), chord([.cmd], "return"), chord([.shift], "return"),
        chord([.alt], "return"), chord([], "space"), chord([.shift], "space"), KeyChord(modifiers: [.fn], key: "enter"),
    ])
    func confirms(_ keys: KeyChord) async {
        let plain = await SafetyGate().evaluate(.key(keys), target: nil, context: notesApp)
        #expect(isConfirm(plain), "\(keys) → \(plain)")
        let scored = await SafetyGate(scorer: SpyScorer(0)).evaluate(.key(keys), target: nil, context: notesApp)
        #expect(isConfirm(scored), "\(keys) → \(scored)")
    }

    @Test("non-activation keys with a nil target are unchanged", arguments: [
        chord([.cmd], "c"), chord([], "down"), chord([], "tab"), chord([.cmd], "space"), chord([], "a"),
    ])
    func otherKeys(_ keys: KeyChord) async {
        #expect(await SafetyGate().evaluate(.key(keys), target: nil, context: notesApp) == .allow, "\(keys)")
    }

    @Test("a known focused field keeps the existing verdicts")
    func knownFocus() async {
        let search = element(2, "Cerca", role: "AXTextField")
        #expect(await SafetyGate(scorer: SpyScorer(0.1)).evaluate(.key(chord([], "return")), target: search, context: notesApp) == .allow)
        #expect(await SafetyGate().evaluate(.key(chord([], "return")), target: search, context: notesApp) == .allow)
        #expect(await SafetyGate().evaluate(.key(chord([], "space")), target: search, context: notesApp) == .allow)
        #expect(await SafetyGate().evaluate(.key(chord([], "space")), target: element(3, "Avanti"), context: notesApp) == .allow)
    }

    @Test("deny keeps priority: an excluded app still denies")
    func denyFirst() async {
        #expect(isDeny(await SafetyGate().evaluate(.key(chord([], "return")), target: nil, context: context("com.1password.1password"))))
    }
}
