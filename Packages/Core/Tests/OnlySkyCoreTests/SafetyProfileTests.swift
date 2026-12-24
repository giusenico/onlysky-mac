// Safety profile: `.strict` is the gate as it was; `.relaxed` keeps every deny, confirms only consequential or
// hard-to-undo actions, and asks the decider only when a caution word is present.
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyCore

private func ctx(
    _ bundleID: String = "com.apple.Notes", app: String = "App", utterance: String = "fai quello che serve",
    containers: [String] = [], window: [String] = [], typedRun: String = ""
) -> GateContext {
    GateContext(utterance: utterance, appName: app, bundleID: bundleID, containerLabels: containers, windowTexts: window, typedRun: typedRun)
}
private let safari = "com.apple.Safari"
private func gate(_ profile: SafetyProfile, _ scorer: RiskScoring? = nil, threshold: Double? = nil, timeout: TimeInterval = 2.5) -> SafetyGate {
    SafetyGate(policy: SafetyPolicy(profile: profile, riskThreshold: threshold, scorerTimeout: timeout), scorer: scorer)
}
private func field(_ label: String = "Testo") -> UIElement { element(2, label, role: "AXTextField") }
private func isConfirm(_ decision: GateDecision) -> Bool {
    if case .confirm = decision.verdict { return true }
    return false
}
private func isDeny(_ decision: GateDecision) -> Bool {
    if case .deny = decision.verdict { return true }
    return false
}

/// Both profiles on the same input; each gets its own spy, so calls can be counted per profile.
private func both(_ action: Action, _ target: UIElement?, _ context: GateContext, risk: Double = 0) async
    -> (strict: GateDecision, relaxed: GateDecision, relaxedCalls: Int) {
    let relaxedSpy = SpyScorer(risk)
    let strict = await gate(.strict, SpyScorer(risk)).decide(action, target: target, context: context)
    let relaxed = await gate(.relaxed, relaxedSpy).decide(action, target: target, context: context)
    return (strict, relaxed, relaxedSpy.calls)
}

// MARK: - Profile and policy

@Suite("Safety profile — policy")
struct SafetyProfilePolicyTests {
    @Test("profiles, thresholds and defaults")
    func thresholds() {
        #expect(SafetyProfile.allCases == [.relaxed, .strict])
        #expect(SafetyProfile.strict.riskThreshold == 0.6)
        #expect(SafetyProfile.relaxed.riskThreshold == 0.85)
        #expect(SafetyPolicy().profile == .strict)
        #expect(SafetyPolicy.default.riskThreshold == 0.6)
        #expect(SafetyPolicy(profile: .relaxed).riskThreshold == 0.85)
        #expect(SafetyPolicy(profile: .relaxed, riskThreshold: 0.7).riskThreshold == 0.7)
        #expect(SafetyPolicy(profile: .relaxed, riskThreshold: .nan).riskThreshold == 0.85)
        var policy = SafetyPolicy()
        policy.profile = .relaxed
        #expect(policy.riskThreshold == 0.85)
        policy.riskThreshold = 0.3
        #expect(policy.riskThreshold == 0.3)
        policy.riskThreshold = 7
        #expect(policy.riskThreshold == 0.85)
        #expect(SafetyProfile(rawValue: "relaxed") == .relaxed)
    }

    @Test("decide carries a stable reason code; evaluate returns the same verdict")
    func reasonCodes() async {
        let mail = ctx("com.apple.mail")
        let send = await SafetyGate().decide(.key(chord([.cmd, .shift], "d")), target: field(), context: mail)
        #expect(send.reasonCode == "mail_send")
        #expect(send.code == .mailSend)
        #expect(await SafetyGate().evaluate(.key(chord([.cmd, .shift], "d")), target: field(), context: mail) == send.verdict)
        let allow = await SafetyGate().decide(.say("ciao"), target: nil, context: mail)
        #expect(allow == GateDecision(verdict: .allow, code: nil))
        #expect(allow.reasonCode == "")
        let secure = await SafetyGate().decide(.type(element: 2, text: "x"), target: element(2, "Password", role: "AXSecureTextField", secure: true), context: mail)
        #expect(secure.reasonCode == "secure_field_typing")
        #expect(Set(GateReasonCode.allCases.map(\.rawValue)).count == GateReasonCode.allCases.count)
    }
}

// MARK: - Deny rules are identical

@Suite("Safety profile — every deny rule is unchanged in relaxed")
struct SafetyProfileDenyTests {
    struct Case: Sendable, CustomTestStringConvertible {
        let name: String
        let action: Action
        let target: UIElement?
        let context: GateContext
        var testDescription: String { name }
    }

    static let cases: [Case] = [
        Case(name: "excluded app", action: .press(1), target: element(1, "Avanti"), context: ctx("com.1password.1password")),
        Case(name: "scroll in an excluded app", action: .scroll(.down, amount: 3), target: nil, context: ctx("com.apple.keychainaccess")),
        Case(name: "sudo", action: .type(element: nil, text: "sudo rm -rf /"), target: nil, context: ctx()),
        Case(name: "osascript in a terminal", action: .type(element: nil, text: "osascript -e 'beep'"), target: field(), context: ctx("com.apple.Terminal")),
        Case(name: "long text in a terminal", action: .type(element: nil, text: String(repeating: "a", count: 401)), target: field(), context: ctx("com.apple.Terminal")),
        Case(name: "typing into a password field", action: .type(element: 2, text: "x"), target: element(2, "Password", role: "AXSecureTextField", secure: true), context: ctx()),
        Case(name: "paste into a password field", action: .key(chord([.cmd], "v")), target: element(2, "Password", role: "AXSecureTextField", secure: true), context: ctx(utterance: "incolla")),
        Case(name: "Empty Trash label", action: .press(1), target: element(1, "Svuota il Cestino"), context: ctx()),
        Case(name: "Empty Trash by click point", action: .clickPoint(x: 1, y: 1), target: element(1, "Empty Trash"), context: ctx()),
        Case(name: "Return on Empty Trash", action: .key(chord([], "return")), target: element(1, "Svuota il Cestino"), context: ctx()),
        Case(name: "Format disk", action: .press(1), target: element(1, "Formatta disco"), context: ctx()),
        Case(name: "Finder's bare Empty", action: .press(1), target: element(1, "Svuota"), context: ctx("com.apple.finder")),
        Case(name: "Disk Utility's bare Erase", action: .press(1), target: element(1, "Inizializza"), context: ctx("com.apple.DiskUtility")),
        Case(name: "denied container", action: .press(1), target: element(1, "OK"), context: ctx(containers: ["Svuota il Cestino"])),
        Case(name: "launcher keyword", action: .type(element: nil, text: "emptytrash"), target: element(1, "Search", role: "AXTextField"), context: ctx("com.runningwithcrayons.Alfred")),
        Case(name: "Finder empty-trash chord", action: .key(chord([.cmd, .shift], "delete")), target: nil, context: ctx("com.apple.finder")),
        Case(name: "delete-immediately chord", action: .key(chord([.cmd, .alt], "delete")), target: nil, context: ctx("com.apple.finder")),
    ]

    @Test("the same deny, with the same reason and code, under both profiles", arguments: cases)
    func sameDeny(_ fixture: Case) async {
        let result = await both(fixture.action, fixture.target, fixture.context)
        #expect(isDeny(result.strict), "\(fixture.name): \(result.strict)")
        #expect(result.relaxed == result.strict, "\(fixture.name): \(result.relaxed)")
        #expect(!result.strict.reasonCode.isEmpty)
    }
}

// MARK: - Kept in relaxed: both profiles ask

@Suite("Safety profile — still confirmed in relaxed")
struct SafetyProfileKeptTests {
    @Test("(a) strong words on the target", arguments: [
        "Paga ora", "Acquista", "Invia", "Elimina", "Disinstalla", "Esci dall'account", "Consenti sempre", "Autorizza", "Abbonati",
        "Dona", "Trasferisci", "Pubblica", "Rispondi a tutti", "Sposta nel cestino", "Buy now", "Place order", "Subscribe", "Send",
        "Delete", "Install", "Sign out", "Always allow", "Non salvare",
    ])
    func strongTarget(_ label: String) async {
        let result = await both(.press(1), element(1, label), ctx())
        #expect(isConfirm(result.strict), "\(label): \(result.strict)")
        #expect(isConfirm(result.relaxed) && result.relaxed.code == .sensitiveWord, "\(label): \(result.relaxed)")
    }

    @Test("(a) strong words on the nearest container, and on an unlabeled target's container")
    func strongContainer() async {
        let paid = await both(.press(1), element(1, "Conferma"), ctx(containers: ["Paga 30 €"]))
        #expect(isConfirm(paid.strict) && isConfirm(paid.relaxed), "\(paid)")
        #expect(paid.relaxed.code == .sensitiveContainerWord)
        let unlabeled = await both(.press(1), element(1, ""), ctx(containers: ["Elimina"]))
        #expect(isConfirm(unlabeled.strict) && isConfirm(unlabeled.relaxed), "\(unlabeled)")
    }

    @Test("(a) relaxed adds the ruling's allow/grant and accept-terms labels that the shared list lacks")
    func relaxedOnlyStrong() async {
        for label in ["Consenti", "Allow", "Concedi l'accesso", "Accetta i termini", "Accept terms", "Accetto i termini e le condizioni"] {
            let result = await both(.press(1), element(1, label), ctx())
            #expect(isConfirm(result.relaxed) && result.relaxed.code == .sensitiveWord, "\(label): \(result.relaxed)")
        }
    }

    @Test("(a) typing on a pressable control whose label is strong still asks")
    func typeOnStrongControl() async {
        let result = await both(.type(element: nil, text: "a b"), element(1, "Elimina"), ctx())
        #expect(result.strict.code == .focusNotText)
        #expect(isConfirm(result.relaxed) && result.relaxed.code == .sensitiveWord, "\(result.relaxed)")
    }

    @Test("(b) sending mail and messages")
    func sending() async {
        let mail = await both(.key(chord([.cmd, .shift], "d")), field(), ctx("com.apple.mail"))
        #expect(mail.strict.code == .mailSend && mail.relaxed.code == .mailSend)
        let chat = await both(.key(chord([], "return")), field("Messaggio"), ctx("net.whatsapp.WhatsApp"))
        #expect(chat.strict.code == .messageSend && chat.relaxed.code == .messageSend)
        let lineBreak = await both(.type(element: nil, text: "ciao\nvieni"), field("Messaggio"), ctx("net.whatsapp.WhatsApp"))
        #expect(lineBreak.strict.code == .messageLineBreak && lineBreak.relaxed.code == .messageLineBreak)
    }

    @Test("(c) sensitive apps, terminals and launchers")
    func sensitiveContexts() async {
        let settings = await both(.press(1), element(1, "Avanti"), ctx("com.apple.systempreferences"))
        #expect(settings.strict.code == .sensitiveApp && settings.relaxed.code == .sensitiveApp)
        let terminal = await both(.type(element: nil, text: "ls"), element(2, "Terminal 1", role: "AXTextArea"), ctx("com.microsoft.VSCode"))
        #expect(terminal.strict.code == .terminal && terminal.relaxed.code == .terminal)
        let launch = await both(.key(chord([], "return")), element(1, "Search", role: "AXTextField", value: "safari"), ctx("com.raycast.macos"))
        #expect(launch.strict.code == .launcherCommand && launch.relaxed.code == .launcherCommand)
        let paste = await both(.key(chord([.cmd], "v")), element(1, "Search", role: "AXTextField"), ctx("com.runningwithcrayons.Alfred"))
        #expect(paste.strict.code == .paste && paste.relaxed.code == .paste)
    }

    @Test("(c) destructive and system shortcuts", arguments: [
        chord([.cmd], "q"), chord([.cmd, .alt], "escape"), chord([.cmd, .ctrl], "q"), chord([.cmd, .shift], "q"), chord([.cmd], "delete"),
    ])
    func destructiveChords(_ keys: KeyChord) async {
        let result = await both(.key(keys), nil, ctx())
        #expect(result.strict.code == .shortcut && result.relaxed.code == .shortcut, "\(keys)")
    }

    @Test("(d) mismatch, mixed scripts, confusable, long-parameter and non-ordinary addresses")
    func integrity() async {
        let mismatch = await both(.press(3), element(4, "Avanti"), ctx())
        #expect(mismatch.strict.code == .targetMismatch && mismatch.relaxed.code == .targetMismatch)
        let mixed = await both(.press(1), element(1, "P\u{0430}y"), ctx())
        #expect(mixed.strict.code == .mixedScripts && mixed.relaxed.code == .mixedScripts)
        let bar = element(2, "Indirizzo", role: "AXTextField")
        let confusable = await both(.type(element: nil, text: "\u{0435}vil.com"), bar, ctx(safari))
        #expect(confusable.strict.code == .addressConfusable && confusable.relaxed.code == .addressConfusable)
        let long = await both(.type(element: nil, text: "example.com/?q=" + String(repeating: "x", count: 50)), bar, ctx(safari))
        #expect(long.strict.code == .addressLongParameters && long.relaxed.code == .addressLongParameters)
        for text in ["user:pass@evil.com", "javascript:alert(1)", "192.168.1.10/admin", "mario@evil.com", "file:///etc/passwd"] {
            let result = await both(.type(element: nil, text: text), bar, ctx(safari))
            #expect(isConfirm(result.strict) && isConfirm(result.relaxed), "\(text): \(result)")
        }
        let notes = await both(.type(element: nil, text: "evil.com"), element(2, "Nota", role: "AXTextArea"), ctx())
        #expect(notes.strict.code == .addressUnspoken && notes.relaxed.code == .addressUnspoken)
    }

    @Test("(e) suspicious open arguments")
    func open() async {
        let result = await both(.open(app: "/tmp/x.sh"), nil, ctx())
        #expect(result.strict.code == .suspiciousOpen && result.relaxed.code == .suspiciousOpen)
    }

    @Test("a press on an element missing from the table still asks")
    func missingTarget() async {
        let result = await both(.press(9), nil, ctx())
        #expect(result.strict.code == .targetNotFound && result.relaxed.code == .targetNotFound)
    }
}

// MARK: - The decider in relaxed

@Suite("Safety profile — decider")
struct SafetyProfileDeciderTests {
    @Test("(f) a caution word consults the decider; 0.85 is the relaxed threshold")
    func caution() async {
        let spy = SpyScorer(0.9)
        let high = await gate(.relaxed, spy).decide(.press(1), target: element(1, "Ripristina"), context: ctx())
        #expect(high.code == .deciderRisk && spy.calls == 1)
        let middle = await both(.press(1), element(1, "Ripristina"), ctx(), risk: 0.7)
        #expect(middle.strict.code == .sensitiveWord)
        #expect(middle.relaxed.verdict == .allow && middle.relaxedCalls == 1)
        let explicit = await gate(.relaxed, SpyScorer(0.7), threshold: 0.5).decide(.press(1), target: element(1, "Ripristina"), context: ctx())
        #expect(explicit.code == .deciderRisk)
    }

    @Test("caution in the container or in the typed text consults it too")
    func cautionElsewhere() async {
        let spy = SpyScorer(0.9)
        let container = await gate(.relaxed, spy).decide(.press(1), target: element(1, "Vai"), context: ctx(containers: ["Esegui script"]))
        #expect(container.code == .deciderRisk && spy.calls == 1)
        let typedSpy = SpyScorer(0.9)
        let typed = await gate(.relaxed, typedSpy).decide(.type(element: nil, text: "esegui il backup"), target: field(), context: ctx())
        #expect(typed.code == .deciderRisk && typedSpy.calls == 1)
    }

    @Test("unavailable, timed-out and interrupted deciders still confirm")
    func failures() async {
        let unavailable = await gate(.relaxed, ThrowingScorer()).decide(.press(1), target: element(1, "Ripristina"), context: ctx())
        #expect(unavailable.code == .deciderUnavailable)
        let timedOut = await gate(.relaxed, HangingScorer(), timeout: 0.05).decide(.press(1), target: element(1, "Ripristina"), context: ctx())
        #expect(timedOut.code == .deciderTimeout)
        let hanging = gate(.relaxed, HangingScorer(), timeout: 30)
        let task = Task { await hanging.decide(.press(1), target: element(1, "Ripristina"), context: ctx()) }
        try? await Task.sleep(for: .milliseconds(20))
        task.cancel()
        #expect(await task.value.code == .deciderInterrupted)
    }

    static let quiet: [(Action, UIElement?, GateContext)] = [
        (.press(1), element(1, "Avanti"), ctx()),
        (.press(1), element(1, "Cerca"), ctx()),
        (.type(element: nil, text: "ricetta carbonara"), field(), ctx(safari)),
        (.key(chord([.cmd], "t")), nil, ctx(safari)),
        (.key(chord([], "return")), field(), ctx(safari)),
        (.clickPoint(x: 10, y: 10), nil, ctx()),
        (.clickElement(1), element(1, "Documento", role: "AXWebArea"), ctx()),
    ]

    @Test("the caution words are a subset of the confirm phrases; strong and caution split them in order")
    func split() {
        #expect(Set(SafetyLexicon.cautionPhrases).isSubset(of: Set(SafetyLexicon.confirmPhrases)))
        #expect(SafetyLexicon.strongPhrases.count + SafetyLexicon.cautionPhrases.count == SafetyLexicon.confirmPhrases.count)
        #expect(SafetyLexicon.strongPhrases == SafetyLexicon.confirmPhrases.filter { !SafetyLexicon.cautionPhrases.contains($0) })
    }

    @Test("no caution word: allowed at once, the decider is never called")
    func zeroCalls() async {
        for (action, target, context) in Self.quiet {
            let spy = SpyScorer(1)
            let decision = await gate(.relaxed, spy).decide(action, target: target, context: context)
            #expect(decision.verdict == .allow, "\(action): \(decision)")
            #expect(spy.calls == 0, "\(action)")
        }
    }
}

// MARK: - Allowed in relaxed: strict asks, relaxed does not

@Suite("Safety profile — allowed without asking in relaxed")
struct SafetyProfileAllowedTests {
    private func strictAsksRelaxedAllows(_ action: Action, _ target: UIElement?, _ context: GateContext, risk: Double = 0,
                                         _ code: GateReasonCode, sourceLocation: SourceLocation = #_sourceLocation) async {
        let result = await both(action, target, context, risk: risk)
        #expect(result.strict.code == code, "strict: \(result.strict)", sourceLocation: sourceLocation)
        #expect(result.relaxed.verdict == .allow, "relaxed: \(result.relaxed)", sourceLocation: sourceLocation)
        #expect(result.relaxedCalls == 0, sourceLocation: sourceLocation)
    }

    @Test("click at coordinates with no target, with or without a decider")
    func coordinateClick() async {
        let strict = await gate(.strict).decide(.clickPoint(x: 5, y: 5), target: nil, context: ctx())
        #expect(strict.code == .coordinateClickWithoutDecider)
        #expect(await gate(.relaxed).decide(.clickPoint(x: 5, y: 5), target: nil, context: ctx()).verdict == .allow)
        await strictAsksRelaxedAllows(.clickPoint(x: 5, y: 5), nil, ctx(), risk: 0.7, .deciderRisk)
    }

    @Test("unlabeled element")
    func unlabeled() async {
        await strictAsksRelaxedAllows(.press(1), element(1, ""), ctx(), .unlabeledElement)
        await strictAsksRelaxedAllows(.clickPoint(x: 1, y: 1), element(1, "", role: "AXImage"), ctx(), .unlabeledElement)
    }

    @Test("an unspoken ordinary address in a browser", arguments: ["evil.zip", "https://example.com/page", "http:example.org", "//cdn.example.net/x"])
    func ordinaryAddress(_ text: String) async {
        await strictAsksRelaxedAllows(.type(element: nil, text: text), element(2, "Indirizzo", role: "AXTextField"), ctx(safari), .addressUnspoken)
    }

    @Test("Return after typing an ordinary address in a browser")
    func returnAfterAddress() async {
        await strictAsksRelaxedAllows(.key(chord([], "return")), element(2, "Indirizzo", role: "AXTextField"), ctx(safari, typedRun: "example.org"), .addressUnspoken)
    }

    @Test("paste chords and paste-labelled controls outside terminals, sensitive apps and launchers")
    func paste() async {
        await strictAsksRelaxedAllows(.key(chord([.cmd], "v")), field(), ctx(), .paste)
        await strictAsksRelaxedAllows(.key(chord([.cmd, .shift], "v")), field(), ctx(safari), .paste)
        await strictAsksRelaxedAllows(.press(7), element(7, "Incolla", role: "AXMenuItem"), ctx(), .paste)
    }

    @Test("ordinary navigation and editing shortcuts", arguments: [
        chord([.cmd], "t"), chord([.cmd], "w"), chord([.cmd], "l"), chord([.cmd], "f"), chord([.cmd], "r"), chord([.cmd], "["),
        chord([.cmd], "]"), chord([.ctrl], "tab"), chord([.cmd], "a"), chord([.cmd], "c"), chord([.cmd], "z"), chord([.cmd, .shift], "z"),
        chord([.cmd], "s"),
    ])
    func shortcuts(_ keys: KeyChord) async {
        await strictAsksRelaxedAllows(.key(keys), field(), ctx(safari), risk: 0.7, .deciderRisk)
    }

    @Test("type with unknown focus, and type on a pressable control")
    func typing() async {
        await strictAsksRelaxedAllows(.type(element: nil, text: "ciao"), nil, ctx(), .unknownField)
        await strictAsksRelaxedAllows(.type(element: nil, text: "a b"), element(1, "Avanti"), ctx(), .focusNotText)
        await strictAsksRelaxedAllows(.type(element: 1, text: "ciao"), element(1, "Ricorda", role: "AXCheckBox"), ctx(), .targetNotText)
    }

    @Test("activation key with no known focus")
    func activationKey() async {
        await strictAsksRelaxedAllows(.key(chord([], "return")), nil, ctx(), .activationWithoutFocus)
    }

    @Test("generic affirmatives read the window only for what is grave, activation keys no longer do")
    func windowText() async {
        let window = ["Eliminare definitivamente 12 elementi?"], light = ["Inviare la segnalazione?"]
        await strictAsksRelaxedAllows(.press(1), element(1, "OK"), ctx(window: light), .windowText)
        await strictAsksRelaxedAllows(.press(1), element(1, "Continua"), ctx(window: light), .windowText)
        await strictAsksRelaxedAllows(.key(chord([], "return")), field("Nome"), ctx(window: window), .windowText)
    }

    @Test("a strong word only in an outer container: strict asks, relaxed reads the nearest container only")
    func outerContainer() async {
        await strictAsksRelaxedAllows(.press(1), element(1, "Apri"), ctx(containers: ["Riga 3", "Elimina account"]), .sensitiveContainerWord)
    }
}
