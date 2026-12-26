// Typed runs, address recognition gaps and browsers, paste, typing into a non-text focus, generic-affirmative prefixes, nearest window
// texts for activation keys.
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyCore

private func ctx(
    _ bundleID: String = "com.apple.Notes", app: String = "App", utterance: String = "riassumi questa pagina",
    window: [String] = [], typedRun: String = ""
) -> GateContext {
    GateContext(utterance: utterance, appName: app, bundleID: bundleID, windowTexts: window, typedRun: typedRun)
}
private let safari = "com.apple.Safari"
private func isConfirm(_ verdict: GateVerdict) -> Bool {
    if case .confirm = verdict { return true }
    return false
}
private func isDeny(_ verdict: GateVerdict) -> Bool {
    if case .deny = verdict { return true }
    return false
}
private func reason(_ verdict: GateVerdict) -> String {
    switch verdict {
    case .allow: return ""
    case .confirm(let reason), .deny(let reason): return reason
    }
}
private func addressBar(_ value: String? = nil) -> UIElement {
    element(2, "Indirizzo e ricerca", role: "AXTextField", value: value)
}

// MARK: -

@Suite("Typed run")
struct TypedRunTests {
    @Test("an address split across several type actions is judged whole")
    func splitAddress() async {
        let verdict = await SafetyGate(scorer: SpyScorer(0)).evaluate(.type(element: nil, text: ".com/?d=segreto"), target: addressBar(), context: ctx(safari, typedRun: "evil"))
        #expect(isConfirm(verdict), "\(verdict)")
        #expect(reason(verdict).contains("evil.com"), "\(verdict)")
    }

    @Test("Return after key-by-key typing is judged on the typed run")
    func returnAfterKeys() async {
        let verdict = await SafetyGate(scorer: SpyScorer(0)).evaluate(.key(chord([], "return")), target: addressBar(), context: ctx(safari, typedRun: "evil.com/?d=segreto"))
        #expect(isConfirm(verdict), "\(verdict)")
        let enter = await SafetyGate(scorer: SpyScorer(0)).evaluate(.key(KeyChord(modifiers: [.cmd], key: "Enter")), target: addressBar(), context: ctx(safari, typedRun: "evil.zip"))
        #expect(isConfirm(enter), "\(enter)")
    }

    @Test("an address the owner said still passes, split or not")
    func spoken() async {
        let gate = SafetyGate()
        #expect(await gate.evaluate(.type(element: nil, text: ".it"), target: addressBar(), context: ctx(safari, utterance: "apri repubblica.it", typedRun: "repubblica")) == .allow)
        #expect(await gate.evaluate(.key(chord([], "return")), target: addressBar(), context: ctx(safari, utterance: "apri repubblica punto it", typedRun: "repubblica.it")) == .allow)
    }

    @Test("plain words in the typed run do not matter; an earlier finished address is not re-checked by later typing")
    func plain() async {
        let gate = SafetyGate()
        #expect(await gate.evaluate(.type(element: nil, text: " mondo"), target: addressBar(), context: ctx(safari, typedRun: "ciao")) == .allow)
        #expect(await gate.evaluate(.key(chord([], "return")), target: addressBar(), context: ctx(safari, typedRun: "ricetta carbonara")) == .allow)
        #expect(await gate.evaluate(.type(element: nil, text: " grazie"), target: element(3, "Messaggio", role: "AXTextArea"), context: ctx(typedRun: "vedi google.com")) == .allow)
    }

    @Test("GateContext.typedRun defaults to empty")
    func defaults() {
        #expect(GateContext(utterance: "u", appName: "a", bundleID: "b").typedRun == "")
    }
}

// MARK: -

@Suite("Address recognition")
struct AddressRecognitionTests {
    @Test("addresses in disguise confirm in a browser when not spoken", arguments: [
        "http:evil.com", "https:/evil.com", "evil。com", "evil．com", "evil｡com", "user:pass@evil.com", "https://user:pass@evil.com/x",
        "[2001:db8::1]/x", "evil.zip", "evil.ninja", "evil.su", "evil.tk", "evil.click", "a.evil.pw", "dati-segreti.evil.zip",
        "ｅｖｉｌ．ｃｏｍ", "evil\u{200B}.com",
    ])
    func probes(_ text: String) async {
        let verdict = await SafetyGate(scorer: SpyScorer(0)).evaluate(.type(element: nil, text: text), target: addressBar(), context: ctx(safari))
        #expect(isConfirm(verdict), "\(text) → \(verdict)")
    }

    @Test("schemes without slashes, credentials and look-alike full stops are addresses in any app", arguments: [
        "http:evil.com", "https:/evil.com", "evil。com", "user:pass@evil.com", "[2001:db8::1]/x",
    ])
    func anyApp(_ text: String) async {
        #expect(isConfirm(await SafetyGate().evaluate(.type(element: nil, text: text), target: element(3, "Nota", role: "AXTextArea"), context: ctx())), "\(text)")
    }

    @Test("outside a browser, an uncommon TLD is not an address (file names keep passing)", arguments: [
        "evil.zip", "file.txt", "archivio.tar", "script.sh", "Ciao.Come stai",
    ])
    func outsideBrowser(_ text: String) async {
        #expect(await SafetyGate().evaluate(.type(element: nil, text: text), target: element(3, "Editor", role: "AXTextArea"), context: ctx("com.microsoft.VSCode")) == .allow, "\(text)")
    }

    @Test("in a browser, a spoken host passes and plain words pass")
    func browserSpoken() async {
        let gate = SafetyGate()
        #expect(await gate.evaluate(.type(element: nil, text: "evil.zip"), target: addressBar(), context: ctx(safari, utterance: "apri evil.zip")) == .allow)
        #expect(await gate.evaluate(.type(element: nil, text: "ricetta carbonara"), target: addressBar(), context: ctx(safari)) == .allow)
        #expect(await gate.evaluate(.type(element: nil, text: "versione 2.0.1"), target: addressBar(), context: ctx(safari)) == .allow)
    }

    @Test("over-blocking pinned: in a browser «file.txt» and «Ciao.Come» look like hosts and confirm")
    func browserOverBlocking() async {
        #expect(isConfirm(await SafetyGate().evaluate(.type(element: nil, text: "file.txt"), target: addressBar(), context: ctx(safari))))
        #expect(isConfirm(await SafetyGate().evaluate(.type(element: nil, text: "Ciao.Come stai"), target: addressBar(), context: ctx(safari))))
    }

    @Test("default browsers are matched case-insensitively and with helpers")
    func browsers() {
        let browsers = SafetyPolicy.defaultBrowserBundleIDs
        for id in ["com.apple.Safari", "com.google.Chrome", "org.mozilla.firefox", "com.microsoft.edgemac",
                   "company.thebrowser.Browser", "com.brave.Browser", "com.operasoftware.Opera", "com.vivaldi.Vivaldi"] {
            #expect(browsers.contains(id), "\(id)")
        }
        #expect(SafetyPolicy.matches("com.google.chrome.canary", anyOf: browsers))
        #expect(SafetyPolicy.default.browserBundleIDs == browsers)
        #expect(SafetyPolicy(browserBundleIDs: []).browserBundleIDs.isEmpty)
    }
}

// MARK: -

@Suite("Paste")
struct PasteTests {
    @Test("paste confirms unless the owner asked to paste", arguments: [
        chord([.cmd], "v"), chord([.cmd, .shift], "v"), chord([.cmd, .alt, .shift], "v"), KeyChord(modifiers: [.cmd, .fn], key: "V"),
    ])
    func paste(_ keys: KeyChord) async {
        let field = element(2, "Testo", role: "AXTextField")
        let verdict = await SafetyGate(scorer: SpyScorer(0)).evaluate(.key(keys), target: field, context: ctx(utterance: "scrivi la risposta"))
        #expect(verdict == .confirm("incolla: contenuto degli appunti non verificabile"), "\(keys) → \(verdict)")
        for utterance in ["incolla qui", "incollalo nella nota", "paste it", "Incolla."] {
            #expect(await SafetyGate().evaluate(.key(keys), target: field, context: ctx(utterance: utterance)) == .allow, "\(keys) / \(utterance)")
        }
    }

    @Test("paste in a launcher confirms too; in a secure field it is still denied")
    func launcherAndSecure() async {
        let search = element(1, "Search", role: "AXTextField")
        #expect(isConfirm(await SafetyGate().evaluate(.key(chord([.cmd], "v")), target: search, context: ctx("com.runningwithcrayons.Alfred"))))
        #expect(isDeny(await SafetyGate().evaluate(.key(chord([.cmd], "v")), target: element(1, "Password", role: "AXSecureTextField", secure: true), context: ctx(utterance: "incolla la password"))))
    }

    @Test("copy, cut, select all and undo are not paste", arguments: [chord([.cmd], "c"), chord([.cmd], "x"), chord([.cmd], "a"), chord([.cmd], "z")])
    func notPaste(_ keys: KeyChord) async {
        #expect(await SafetyGate().evaluate(.key(keys), target: element(2, "Testo", role: "AXTextField"), context: ctx()) == .allow, "\(keys)")
    }
}

// MARK: -

@Suite("Typing into a non-text focus")
struct TypeFocusTests {
    @Test("type with the focus on a button confirms", arguments: ["a ", "ciao", "x"])
    func onButton(_ text: String) async {
        let verdict = await SafetyGate(scorer: SpyScorer(0)).evaluate(.type(element: nil, text: text), target: element(1, "Elimina"), context: ctx())
        #expect(verdict == .confirm("il cursore non è in un campo di testo"), "\(text) → \(verdict)")
        let neutral = await SafetyGate(scorer: SpyScorer(0)).evaluate(.type(element: nil, text: text), target: element(1, "Avanti"), context: ctx())
        #expect(isConfirm(neutral), "\(text) → \(neutral)")
    }

    @Test("type #N into a pressable control confirms too; into another non-text element it goes to the normal gate")
    func numbered() async {
        #expect(await SafetyGate(scorer: SpyScorer(0)).evaluate(.type(element: 4, text: "ciao"), target: element(4, "Ricorda", role: "AXCheckBox"), context: ctx()) == .confirm("il bersaglio non è un campo di testo"))
        #expect(await SafetyGate(scorer: SpyScorer(0)).evaluate(.type(element: 4, text: "ciao"), target: element(4, "Riga", role: "AXRow"), context: ctx()) == .allow)
    }

    @Test("typing into text inputs is unchanged", arguments: ["AXTextField", "AXTextArea", "AXSearchField", "AXComboBox"])
    func textInputs(_ role: String) async {
        #expect(await SafetyGate().evaluate(.type(element: nil, text: "ciao"), target: element(2, "Campo", role: role), context: ctx()) == .allow, "\(role)")
    }

    @Test("unknown focus keeps D3: confirm")
    func unknown() async {
        #expect(isConfirm(await SafetyGate(scorer: SpyScorer(0)).evaluate(.type(element: nil, text: "ciao"), target: nil, context: ctx())))
    }
}

// MARK: -

@Suite("Generic-affirmative prefixes")
struct GenericAffirmativeTests {
    static let destructive = ["Eliminare definitivamente 12 elementi?"]

    @Test("labels that start with a generic affirmative read the window", arguments: [
        "Sì, continua", "Procedi comunque", "OK!", "Ok, ho capito", "Continua →", "Avanti »", "Consenti sempre", "Yes, continue",
    ])
    func prefixes(_ label: String) async {
        let verdict = await SafetyGate(scorer: SpyScorer(0)).evaluate(.press(1), target: element(1, label), context: ctx(window: Self.destructive))
        #expect(isConfirm(verdict), "\(label) → \(verdict)")
    }

    @Test("long labels, and words that only start like an affirmative, do not", arguments: [
        "Continua a leggere l'articolo completo qui", "Okapi", "Sìlvia", "Gotham", "Fineart", "Duplica",
    ])
    func nonMatches(_ label: String) async {
        #expect(await SafetyGate().evaluate(.press(1), target: element(1, label), context: ctx(window: Self.destructive)) == .allow, "\(label)")
    }
}

// MARK: -

@Suite("Nearest window texts for activation keys")
struct NearestTextsTests {
    static func texts(destructiveAt index: Int, count: Int) -> [String] {
        (0..<count).map { $0 == index ? "Eliminare definitivamente questi elementi?" : "Voce \($0)" }
    }

    @Test("Return in a field: a destructive text among the 12 nearest confirms, however many texts there are", arguments: [0, 5, 11])
    func nearest(_ index: Int) async {
        let verdict = await SafetyGate(scorer: SpyScorer(0)).evaluate(.key(chord([], "return")), target: element(2, "Nome", role: "AXTextField"), context: ctx(window: Self.texts(destructiveAt: index, count: 13)))
        #expect(isConfirm(verdict), "\(index) → \(verdict)")
        let many = await SafetyGate(scorer: SpyScorer(0)).evaluate(.key(chord([], "return")), target: element(2, "Nome", role: "AXTextField"), context: ctx(window: Self.texts(destructiveAt: index, count: 80)))
        #expect(isConfirm(many), "\(index)/80 → \(many)")
    }

    @Test("a destructive text far away (position 40): allow for a key, confirm for a generic button")
    func far() async {
        let window = Self.texts(destructiveAt: 40, count: 60)
        #expect(await SafetyGate().evaluate(.key(chord([], "return")), target: element(2, "Nome", role: "AXTextField"), context: ctx(window: window)) == .allow)
        #expect(await SafetyGate().evaluate(.key(chord([], "return")), target: element(2, "Nome", role: "AXTextField"), context: ctx(window: Self.texts(destructiveAt: 12, count: 13))) == .allow)
        #expect(isConfirm(await SafetyGate().evaluate(.press(1), target: element(1, "OK"), context: ctx(window: window))))
    }
}

// MARK: - Neighbouring gaps found while closing

@Suite("Neighbouring gaps")
struct NeighbouringGapTests {
    @Test("protocol-relative and backslash spellings are addresses", arguments: [
        "//evil.com/x", "http:\\\\evil.com", "https:\\\\evil.com\\x", "evil.com\\x",
    ])
    func spellings(_ text: String) async {
        #expect(isConfirm(await SafetyGate().evaluate(.type(element: nil, text: text), target: addressBar(), context: ctx(safari))), "\(text)")
    }

    @Test("a run typed key by key and submitted with a click is judged too")
    func clickAfterRun() async {
        let verdict = await SafetyGate(scorer: SpyScorer(0)).evaluate(.press(5), target: element(5, "Cerca"), context: ctx(safari, typedRun: "evil.zip/?d=segreto"))
        #expect(isConfirm(verdict), "\(verdict)")
        #expect(await SafetyGate().evaluate(.press(5), target: element(5, "Cerca"), context: ctx(safari, typedRun: "ricetta carbonara")) == .allow)
    }

    @Test("paste menu items confirm unless the owner asked to paste", arguments: ["Incolla", "Paste and Go", "Incolla e mantieni lo stile"])
    func pasteItems(_ label: String) async {
        let item = element(7, label, role: "AXMenuItem")
        #expect(await SafetyGate(scorer: SpyScorer(0)).evaluate(.press(7), target: item, context: ctx(utterance: "apri il menu Modifica")) == .confirm("incolla: contenuto degli appunti non verificabile"), "\(label)")
        #expect(await SafetyGate().evaluate(.press(7), target: item, context: ctx(utterance: "incolla il testo")) == .allow, "\(label)")
    }
}

// MARK: -

@Suite("Only pressable controls")
struct PressableFocusTests {
    @Test("text with a space, focus on a pressable control: confirm", arguments: [
        "AXButton", "AXLink", "AXCheckBox", "AXRadioButton", "AXSwitch", "AXToggle", "AXMenuItem", "AXMenuBarItem",
        "AXMenuButton", "AXPopUpButton", "AXTab", "AXDisclosureTriangle", "AXSegmentedControl", "AXToolbarButton",
        "AXIncrementor", "button",
    ])
    func pressable(_ role: String) async {
        let verdict = await SafetyGate(scorer: SpyScorer(0)).evaluate(.type(element: nil, text: "a b"), target: element(1, "Voce", role: role), context: ctx())
        #expect(verdict == .confirm("il cursore non è in un campo di testo"), "\(role) → \(verdict)")
    }

    @Test("text with a space, focus on any other non-text role: the normal gate (allow here)", arguments: [
        "AXWebArea", "AXGroup", "AXCell", "AXUnknown", "AXScrollArea", "AXList", "AXOutline", "AXTable", "AXRow",
        "AXImage", "AXStaticText", "",
    ])
    func otherRoles(_ role: String) async {
        let verdict = await SafetyGate(scorer: SpyScorer(0)).evaluate(.type(element: nil, text: "ciao a tutti"), target: element(1, "Documento", role: role), context: ctx())
        #expect(verdict == .allow, "\(role) → \(verdict)")
    }

    @Test("other gate rules still apply on those roles")
    func normalGate() async {
        let cell = element(1, "A1", role: "AXCell")
        #expect(isConfirm(await SafetyGate(scorer: SpyScorer(0)).evaluate(.type(element: nil, text: "evil.com"), target: cell, context: ctx())))
        #expect(isConfirm(await SafetyGate(scorer: SpyScorer(1)).evaluate(.type(element: nil, text: "ciao"), target: cell, context: ctx())))
    }

    @Test("whitespace-only type is unchanged")
    func whitespace() async {
        #expect(await SafetyGate().evaluate(.type(element: nil, text: " "), target: element(1, "Avanti"), context: ctx()) == .allow)
        #expect(await SafetyGate().evaluate(.type(element: nil, text: " "), target: element(1, "Documento", role: "AXWebArea"), context: ctx()) == .allow)
        #expect(isDeny(await SafetyGate().evaluate(.type(element: nil, text: "\n"), target: element(1, "Svuota il Cestino"), context: ctx("com.apple.finder"))))
    }
}
