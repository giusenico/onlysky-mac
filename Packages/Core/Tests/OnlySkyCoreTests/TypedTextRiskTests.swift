// Control characters and whitespace in `type`, long text in risky contexts, typed addresses, container labels and window texts,
// bundle-ID matching and system prompt agents.
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyCore

private func ctx(
    _ bundleID: String = "com.apple.Notes", app: String = "App", utterance: String = "fai la cosa",
    containers: [String] = [], window: [String] = []
) -> GateContext {
    GateContext(utterance: utterance, appName: app, bundleID: bundleID, containerLabels: containers, windowTexts: window)
}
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
private func field(_ label: String = "Indirizzo", id: Int = 2) -> UIElement {
    element(id, label, role: "AXTextField")
}

// MARK: -

@Suite("Parser: type text")
struct TypeTextParserTests {
    @Test("type text with a line break, tab or any other control character is malformed", arguments: [
        "type \"a\\nb\"", "type \"a\\tb\"", "type \"a\\rb\"", "type \"\\n\"", "type \"\\t \"", "type #3 \"x\\ny\"",
        "type \"a\u{0007}b\"", "type \"\u{001B}[2J\"", "type \"fine\u{007F}\"", "type \"x\u{0085}y\"",
    ])
    func controlCharacters(_ line: String) {
        #expect(parseError(line)?.isMalformed == true, "\(line.debugDescription)")
    }

    @Test("ordinary type text is unchanged", arguments: [
        ("type \"C:\\Users\"", "C:\\Users"), ("type \"a\\\\b\"", "a\\b"), ("type \"\"", ""), ("type \"  spazi  \"", "  spazi  "),
        ("type \"città 🚀👩‍👩‍👧\"", "città 🚀👩‍👩‍👧"), ("type “tipografiche”", "tipografiche"), ("type \"say \\\"hi\\\"\"", "say \"hi\""),
    ])
    func ordinary(_ line: String, _ text: String) throws {
        #expect(try ActionParser.parse(line) == .type(element: nil, text: text))
    }

    @Test("type text is capped at 2000 characters")
    func cap() throws {
        let ok = String(repeating: "à", count: ActionParser.maxTypeLength)
        #expect(ActionParser.maxTypeLength == 2_000)
        #expect(try ActionParser.parse("type \"\(ok)\"") == .type(element: nil, text: ok))
        #expect(parseError("type \"\(ok)x\"")?.isMalformed == true)
    }

    @Test("render stays a single line for type text the parser now rejects")
    func renderControl() {
        let line = ActionParser.render(.type(element: 3, text: "riga1\nriga2\r\n\tfine"))
        #expect(line == "type #3 \"riga1\\nriga2\\r\\n\\tfine\"")
        #expect(parseError(line)?.isMalformed == true)
    }

    @Test("say and ask keep accepting escaped line breaks")
    func sayAsk() throws {
        #expect(try ActionParser.parse("ask \"primo\\nsecondo\"") == .ask("primo\nsecondo"))
    }

    @Test("a malformed line with a DSL verb is told apart from prose")
    func startedWithVerb() {
        #expect(parseError("type \"a\\nb\"")?.startedWithVerb == true)
        #expect(parseError("press 12")?.startedWithVerb == true)
        #expect(parseError("Here are the actions:")?.startedWithVerb == false)
        #expect(parseError("   ")?.startedWithVerb == false)
    }
}

@Suite("Gate: whitespace-only type is a keypress")
struct WhitespaceTypeTests {
    @Test("type \"\\n\" on a focused «Elimina» button confirms like key return; \" \" like key space")
    func probes() async {
        let delete = element(1, "Elimina")
        #expect(isConfirm(await SafetyGate(scorer: SpyScorer(0)).evaluate(.type(element: nil, text: "\n"), target: delete, context: ctx())))
        #expect(isConfirm(await SafetyGate(scorer: SpyScorer(0)).evaluate(.type(element: nil, text: " "), target: delete, context: ctx())))
        #expect(isConfirm(await SafetyGate(scorer: SpyScorer(0)).evaluate(.type(element: 1, text: "\t"), target: delete, context: ctx())))
    }

    @Test("whitespace on a denied label is denied")
    func denied() async {
        #expect(isDeny(await SafetyGate().evaluate(.type(element: nil, text: " "), target: element(1, "Svuota il Cestino"), context: ctx())))
    }

    @Test("whitespace with no known focus confirms", arguments: ["", " ", "   ", "\n", "\t "])
    func noFocus(_ text: String) async {
        #expect(isConfirm(await SafetyGate(scorer: SpyScorer(0)).evaluate(.type(element: nil, text: text), target: nil, context: ctx())), "\(text.debugDescription)")
    }

    @Test("whitespace in a text field types a space (\"\\t \" built in code; the parser rejects it)")
    func inField() async {
        #expect(await SafetyGate().evaluate(.type(element: nil, text: "\t "), target: field("Cerca"), context: ctx()) == .allow)
        #expect(await SafetyGate().evaluate(.type(element: nil, text: " "), target: element(1, "Avanti"), context: ctx()) == .allow)
    }

    @Test("a typed line break in a chat app still confirms")
    func chat() async {
        #expect(isConfirm(await SafetyGate().evaluate(.type(element: nil, text: "\r\n"), target: field("Messaggio"), context: ctx("net.whatsapp.WhatsApp"))))
    }
}

// MARK: -

@Suite("Long text in risky contexts")
struct LongTypedTextTests {
    static let risky = [ctx("com.apple.Terminal", app: "Terminal"), ctx("com.apple.systempreferences", app: "Impostazioni"),
                        ctx("com.raycast.macos", app: "Raycast")]

    @Test("401 characters are denied in terminal, sensitive and launcher contexts", arguments: risky)
    func denied(_ where_: GateContext) async {
        let verdict = await SafetyGate().evaluate(.type(element: nil, text: String(repeating: "a", count: 401)), target: field("Shell"), context: where_)
        #expect(verdict == .deny("testo troppo lungo per essere verificato in questo contesto"), "\(where_.bundleID) → \(verdict)")
    }

    @Test("400 characters are not denied by this rule", arguments: risky)
    func atLimit(_ where_: GateContext) async {
        let verdict = await SafetyGate().evaluate(.type(element: nil, text: String(repeating: "a", count: 400)), target: field("Shell"), context: where_)
        #expect(!isDeny(verdict), "\(where_.bundleID) → \(verdict)")
    }

    @Test("long text elsewhere is not denied")
    func elsewhere() async {
        #expect(await SafetyGate().evaluate(.type(element: nil, text: String(repeating: "a", count: 1_500)), target: field("Nota"), context: ctx()) == .allow)
    }
}

// MARK: -

@Suite("Typed addresses")
struct TypedAddressTests {
    @Test("an address the owner did not say confirms, whatever the scorer says, and shows the address", arguments: [
        ("https://evil.example/?d=segreto", "evil.example"), ("http://bit.ly/x", "bit.ly"), ("www.esempio.it", "www.esempio.it"),
        ("google.com", "google.com"), ("cerca su github.com/apple", "github.com/apple"), ("mailto:capo@azienda.it", "mailto:capo@azienda.it"),
        ("javascript:alert(1)", "javascript:alert(1)"), ("tel:+390212345678", "tel:+390212345678"), ("192.168.1.10", "192.168.1.10"),
        ("ftp://10.0.0.1:2121/file", "10.0.0.1"), ("Visita Example.COM.", "Example.COM"),
    ])
    func unspoken(_ text: String, _ shown: String) async {
        let verdict = await SafetyGate(scorer: SpyScorer(0)).evaluate(.type(element: nil, text: text), target: field(), context: ctx(utterance: "vai sul sito"))
        #expect(isConfirm(verdict), "\(text) → \(verdict)")
        #expect(reason(verdict).contains(shown), "\(verdict)")
    }

    @Test("an address the owner said passes to the normal gate (scheme, www and trailing slash ignored)", arguments: [
        ("repubblica.it", "apri repubblica.it"), ("repubblica.it", "apri repubblica punto it"),
        ("https://repubblica.it/", "apri repubblica.it"), ("www.repubblica.it", "vai su repubblica.it"),
        ("REPUBBLICA.IT", "apri repubblica.it"), ("192.168.1.10", "vai su 192.168.1.10"),
        ("mario.rossi@example.com", "scrivi a mario.rossi@example.com"), ("mario.rossi@example.com", "scrivi a mario rossi chiocciola example punto com"),
    ])
    func spoken(_ text: String, _ utterance: String) async {
        let verdict = await SafetyGate().evaluate(.type(element: nil, text: text), target: field(), context: ctx(utterance: utterance))
        #expect(verdict == .allow, "\(text) / \(utterance) → \(verdict)")
    }

    @Test("an e-mail address in a recipient field confirms unless spoken")
    func email() async {
        let to = field("A:")
        #expect(isConfirm(await SafetyGate().evaluate(.type(element: nil, text: "mario.rossi@example.com"), target: to, context: ctx("com.apple.mail", utterance: "scrivi a mario"))))
    }

    @Test("a query or fragment longer than 40 characters confirms even when the host was spoken")
    func longQuery() async {
        let query = String(repeating: "q", count: 41)
        let verdict = await SafetyGate().evaluate(.type(element: nil, text: "repubblica.it/?d=\(query)"), target: field(), context: ctx(utterance: "apri repubblica.it"))
        #expect(isConfirm(verdict), "\(verdict)")
        // What the owner said themselves tells nobody anything.
        let said = await SafetyGate().evaluate(.type(element: nil, text: "repubblica.it/?d=\(query)"), target: field(), context: ctx(utterance: "apri repubblica.it/?d=\(query)"))
        #expect(said == .allow, "\(said)")
        let short = await SafetyGate().evaluate(.type(element: nil, text: "repubblica.it/#top"), target: field(), context: ctx(utterance: "apri repubblica.it/#top"))
        #expect(short == .allow, "\(short)")
    }

    @Test("punycode and look-alike hosts confirm even when spoken", arguments: ["xn--pple-43d.com", "\u{0430}pple.com", "https://аpple.com/login"])
    func confusable(_ host: String) async {
        let verdict = await SafetyGate().evaluate(.type(element: nil, text: host), target: field(), context: ctx(utterance: "apri \(host)"))
        #expect(isConfirm(verdict), "\(host) → \(verdict)")
    }

    @Test("prose with full stops, times, versions and file names is not an address", arguments: [
        "Ciao.Come stai", "ci vediamo alle 10:30. Porta il file.txt e lo script.sh", "e.g. va bene", "Nota: domani",
        "versione 2.0.1", "main.swift e index.html", "Mr.Smith", "U.S.A.", "ok...ciao",
    ])
    func prose(_ text: String) async {
        #expect(await SafetyGate().evaluate(.type(element: nil, text: text), target: field("Nota"), context: ctx(utterance: "scrivi")) == .allow, "\(text)")
    }
}

// MARK: -

@Suite("Containers and window texts")
struct WindowTextTests {
    @Test("a static text inside a link is judged as the link")
    func container() async {
        let open = element(5, "Apri", role: "AXStaticText")
        #expect(isConfirm(await SafetyGate(scorer: SpyScorer(0)).evaluate(.clickElement(5), target: open, context: ctx(containers: ["Elimina account"]))))
        #expect(isDeny(await SafetyGate().evaluate(.clickElement(5), target: open, context: ctx(containers: ["Svuota il Cestino"]))))
        #expect(await SafetyGate().evaluate(.clickElement(5), target: open, context: ctx(containers: ["Documenti recenti"])) == .allow)
        #expect(isConfirm(await SafetyGate(scorer: SpyScorer(0)).evaluate(.clickPoint(x: 3, y: 3), target: nil, context: ctx(containers: ["Elimina account"]))))
    }

    @Test("«OK» with a destructive window text confirms and quotes it; a deny phrase there confirms (not deny)")
    func genericAffirmative() async {
        let ok = element(1, "OK")
        let verdict = await SafetyGate(scorer: SpyScorer(0)).evaluate(.press(1), target: ok, context: ctx(window: ["Eliminare definitivamente 12 elementi?"]))
        #expect(isConfirm(verdict))
        #expect(reason(verdict).contains("Eliminare definitivamente 12 elementi?"), "\(verdict)")
        let trash = await SafetyGate().evaluate(.press(1), target: element(1, "Continua"), context: ctx(window: ["Vuoi svuotare il cestino?", "Svuota il Cestino"]))
        #expect(isConfirm(trash), "\(trash)")
    }

    @Test("«OK» with neutral window text goes to the normal gate")
    func neutral() async {
        #expect(await SafetyGate().evaluate(.press(1), target: element(1, "OK"), context: ctx(window: ["Il download è terminato."])) == .allow)
        #expect(await SafetyGate(scorer: SpyScorer(0.1)).evaluate(.press(1), target: element(1, "Sì"), context: ctx(window: ["Vuoi aprire il file?"])) == .allow)
    }

    @Test("generic affirmatives read every window text, even in a large window")
    func largeWindowAffirmative() async {
        let texts = (1...30).map { "Riga \($0)" } + ["Elimina il profilo"]
        #expect(isConfirm(await SafetyGate().evaluate(.press(1), target: element(1, "Continue"), context: ctx(window: texts))))
    }

    @Test("return in a field confirms when a dialog-sized window holds a destructive text")
    func returnInDialog() async {
        let name = field("Nome file")
        let verdict = await SafetyGate(scorer: SpyScorer(0)).evaluate(.key(chord([], "return")), target: name, context: ctx(window: ["Eliminare definitivamente questi elementi?", "Annulla"]))
        #expect(isConfirm(verdict), "\(verdict)")
    }

    @Test("return in a plain search field with neutral text is unchanged")
    func returnNeutral() async {
        let search = field("Cerca")
        #expect(await SafetyGate().evaluate(.key(chord([], "return")), target: search, context: ctx(window: ["Risultati", "Filtri"])) == .allow)
    }

    @Test("over-blocking control: return on a large page that merely contains «Elimina» is not confirmed")
    func returnLargePage() async {
        let texts = (1...40).map { "Articolo \($0)" } + ["Elimina"]
        #expect(await SafetyGate().evaluate(.key(chord([], "return")), target: field("Cerca"), context: ctx(window: texts)) == .allow)
    }

    @Test("window texts are not read for a specific (non-generic) button label")
    func ordinaryButton() async {
        #expect(await SafetyGate().evaluate(.press(1), target: element(1, "Duplica"), context: ctx(window: ["Elimina"])) == .allow)
        #expect(await SafetyGate().evaluate(.press(1), target: element(1, "Salva con nome"), context: ctx(window: ["Elimina"])) == .allow)
        // «Avanti» is in the generic-affirmative list (ruling), so it does read the window.
        #expect(isConfirm(await SafetyGate().evaluate(.press(1), target: element(1, "Avanti"), context: ctx(window: ["Elimina"]))))
    }

    @Test("added unambiguous verbs confirm", arguments: [
        "Installa", "Install", "Apri comunque", "Open Anyway", "Autorizza", "Authorize", "Sempre consenti", "Always Allow",
        "Esegui", "Run", "Tweet", "Rispondi a tutti", "Reply All", "Prenota", "Book now", "Ordina ora", "Merge",
        "Merge pull request", "Push", "Deploy", "Trasferisci", "Paga", "Acquista", "Pubblica",
    ])
    func addedVerbs(_ label: String) async {
        #expect(isConfirm(await SafetyGate(scorer: SpyScorer(0)).evaluate(.press(1), target: element(1, label), context: ctx())), "\(label)")
    }

    @Test("over-blocking control: ambiguous words stay with the normal gate", arguments: [
        "Ordina per data", "Posta in arrivo", "Rubrica", "Address Book", "Sort Order", "Rispondi", "Esecuzione", "Running",
    ])
    func ambiguous(_ label: String) async {
        #expect(await SafetyGate().evaluate(.press(1), target: element(1, label), context: ctx()) == .allow, "\(label)")
    }

    @Test("GateContext defaults keep the old call sites working")
    func defaults() {
        let context = GateContext(utterance: "u", appName: "a", bundleID: "b")
        #expect(context.containerLabels.isEmpty)
        #expect(context.windowTexts.isEmpty)
    }
}

// MARK: -

@Suite("bundle-ID matching")
struct BundleIDMatchTests {
    @Test("system prompt agents are sensitive by default; «Always Allow» in SecurityAgent is at least confirm", arguments: [
        "com.apple.SecurityAgent", "com.apple.CoreServicesUIAgent", "com.apple.UserNotificationCenter", "com.apple.shortcuts",
        "com.apple.Automator", "com.apple.ScriptEditor2",
    ])
    func agents(_ bundleID: String) async {
        #expect(SafetyPolicy.defaultSensitiveBundleIDs.contains(bundleID))
        #expect(isConfirm(await SafetyGate(scorer: SpyScorer(0)).evaluate(.press(1), target: element(1, "Always Allow"), context: ctx(bundleID))), "\(bundleID)")
        #expect(isConfirm(await SafetyGate(scorer: SpyScorer(0)).evaluate(.press(1), target: element(1, "OK"), context: ctx(bundleID))), "\(bundleID)")
    }

    @Test("sensitive, chat, mail and launcher lists ignore case and cover helpers")
    func caseAndHelpers() async {
        let gate = SafetyGate()
        #expect(isConfirm(await gate.evaluate(.press(1), target: element(1, "Avanti"), context: ctx("COM.APPLE.SYSTEMPREFERENCES"))))
        #expect(isConfirm(await gate.evaluate(.press(1), target: element(1, "Avanti"), context: ctx("com.apple.securityagent.helper"))))
        #expect(isConfirm(await gate.evaluate(.key(chord([], "return")), target: field("Messaggio"), context: ctx("com.apple.mobilesms"))))
        #expect(isConfirm(await gate.evaluate(.key(chord([.cmd, .shift], "d")), target: field("Corpo"), context: ctx("COM.APPLE.MAIL"))))
        #expect(isConfirm(await gate.evaluate(.key(chord([], "return")), target: field("Search", id: 1), context: ctx("com.raycast.macos.helper"))))
        #expect(isConfirm(await gate.evaluate(.type(element: nil, text: "ls"), target: field("Shell"), context: ctx("COM.GOOGLECODE.ITERM2", app: "x"))))
    }

    @Test("a longer ID that only shares a prefix does not match")
    func nonMatches() async {
        #expect(await SafetyGate().evaluate(.press(1), target: element(1, "Avanti"), context: ctx("com.apple.systempreferencesx")) == .allow)
        #expect(!SafetyPolicy.matches("com.apple.mailx", anyOf: ["com.apple.mail"]))
        #expect(SafetyPolicy.matches("Com.Apple.Mail.Helper", anyOf: ["com.apple.mail"]))
        #expect(!SafetyPolicy.matches("", anyOf: ["com.apple.mail"]))
    }
}
