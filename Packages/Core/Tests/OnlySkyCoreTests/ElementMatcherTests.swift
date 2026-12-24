import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyCore

private let matcher = ElementMatcher()

@Suite("ElementMatcher — mandatory table")
struct ElementMatcherTableTests {
    @Test("one 'Invia' button → press it")
    func uniqueButton() {
        let invia = element(3, "Invia")
        let screen = snapshot([element(1, "Annulla"), element(2, "A", role: "AXTextField"), invia])
        let match = matcher.match("clicca Invia", in: screen)
        #expect(match == ElementMatch(element: invia, score: 1.0, action: .press(3)))
    }

    @Test("two 'Invia' buttons → no local match")
    func duplicateButtons() {
        let screen = snapshot([element(1, "Invia"), element(2, "Invia"), element(3, "Annulla")])
        #expect(matcher.match("clicca Invia", in: screen) == nil)
    }

    @Test("disabled 'Invia' button → no match")
    func disabledButton() {
        let screen = snapshot([element(1, "Invia", enabled: false), element(2, "Annulla")])
        #expect(matcher.match("clicca Invia", in: screen) == nil)
    }

    @Test("exact match beats prefix: 'premi salva' picks 'Salva', not 'Salva con nome…'")
    func exactBeatsPrefix() {
        let salva = element(5, "Salva")
        let screen = snapshot([element(4, "Salva con nome…"), salva])
        let match = matcher.match("premi salva", in: screen)
        #expect(match?.element == salva)
        #expect(match?.action == .press(5))
        #expect(match?.score == 1.0)
    }
}

@Suite("ElementMatcher — behaviour")
struct ElementMatcherTests {
    @Test("every click verb in Italian and English", arguments: [
        "clicca Invia", "premi Invia", "tocca Invia", "seleziona Invia",
        "click Invia", "press Invia", "tap Invia", "select Invia",
    ])
    func verbs(_ utterance: String) {
        let screen = snapshot([element(1, "Invia"), element(2, "Annulla")])
        #expect(matcher.match(utterance, in: screen)?.action == .press(1), "\(utterance)")
    }

    @Test("articles, prepositions and role nouns around the label are ignored", arguments: [
        "clicca su Invia", "clicca sul pulsante Invia", "premi il tasto invia", "clicca sul bottone «Invia».",
        "click on Invia", "click the Invia button", "tap the Invia link", "Clicca Invia per favore",
    ])
    func decorations(_ utterance: String) {
        let screen = snapshot([element(1, "Invia"), element(2, "Annulla")])
        #expect(matcher.match(utterance, in: screen)?.action == .press(1), "\(utterance)")
    }

    @Test("without a click verb there is no match", arguments: ["Invia", "manda la mail", "invia", "apri Invia", ""])
    func noVerb(_ utterance: String) {
        let screen = snapshot([element(1, "Invia")])
        #expect(matcher.match(utterance, in: screen) == nil, "\(utterance)")
    }

    @Test("a verb with no label does not match", arguments: ["clicca", "premi", "click on the", "tocca il pulsante"])
    func verbOnly(_ utterance: String) {
        let screen = snapshot([element(1, "Invia"), element(2, "Pulsante")])
        #expect(matcher.match(utterance, in: screen) == nil, "\(utterance)")
    }

    @Test("text fields are clicked, buttons, links and menu items are pressed")
    func actionsByRole() {
        let screen = snapshot([
            element(1, "Oggetto", role: "AXTextField"),
            element(2, "Corpo", role: "AXTextArea"),
            element(3, "Cerca", role: "AXSearchField"),
            element(4, "Documentazione", role: "AXLink"),
            element(5, "Esporta", role: "AXMenuItem"),
            element(6, "Grassetto", role: "AXCheckBox"),
        ])
        #expect(matcher.match("clicca oggetto", in: screen)?.action == .clickElement(1))
        #expect(matcher.match("clicca corpo", in: screen)?.action == .clickElement(2))
        #expect(matcher.match("clicca cerca", in: screen)?.action == .clickElement(3))
        #expect(matcher.match("clicca documentazione", in: screen)?.action == .press(4))
        #expect(matcher.match("seleziona esporta", in: screen)?.action == .press(5))
        #expect(matcher.match("premi grassetto", in: screen)?.action == .press(6))
    }

    @Test("roles are recognised with or without the AX prefix, in any case")
    func roleSpelling() {
        let screen = snapshot([element(1, "Invia", role: "button"), element(2, "Nome", role: "textfield")])
        #expect(matcher.match("clicca invia", in: screen)?.action == .press(1))
        #expect(matcher.match("clicca nome", in: screen)?.action == .clickElement(2))
    }

    @Test("non-interactive roles are never matched")
    func staticTextIgnored() {
        let screen = snapshot([element(1, "Invia", role: "AXStaticText"), element(2, "Invia", role: "AXImage")])
        #expect(matcher.match("clicca invia", in: screen) == nil)
        let withButton = snapshot([element(1, "Invia", role: "AXStaticText"), element(3, "Invia")])
        #expect(matcher.match("clicca invia", in: withButton)?.action == .press(3))
    }

    @Test("a disabled duplicate does not make the enabled one ambiguous")
    func disabledDuplicate() {
        let screen = snapshot([element(1, "Invia", enabled: false), element(2, "Invia")])
        #expect(matcher.match("clicca invia", in: screen)?.action == .press(2))
    }

    @Test("'Inviati' (a mailbox) is not 'Invia': no partial-word matches")
    func noPartialWord() {
        #expect(matcher.match("clicca invia", in: snapshot([element(1, "Inviati")])) == nil)
        let both = snapshot([element(1, "Inviati"), element(2, "Invia")])
        #expect(matcher.match("clicca invia", in: both)?.action == .press(2))
    }

    @Test("a prefix alone stays below the default threshold")
    func prefixBelowThreshold() {
        let screen = snapshot([element(1, "Salva con nome…")])
        #expect(matcher.match("premi salva", in: screen) == nil)
    }

    @Test("scores: exact > whole-word prefix > containment, all in 0...1")
    func scoreOrder() {
        let exact = ElementMatcher.score(query: "salva", label: "salva")
        let prefix = ElementMatcher.score(query: "salva", label: "salva con nome")
        let contained = ElementMatcher.score(query: "salva", label: "non salva mai")
        let partial = ElementMatcher.score(query: "invia", label: "inviati")
        #expect(exact == 1.0)
        #expect(prefix < exact && prefix > contained && contained > partial)
        #expect(partial == 0)
        #expect(prefix > 0 && prefix < 0.85)
    }

    @Test("custom thresholds let a clear prefix through")
    func customThresholds() {
        let lenient = ElementMatcher(minScore: 0.5, minMargin: 0.1)
        let screen = snapshot([element(1, "Salva con nome…"), element(2, "Annulla")])
        #expect(lenient.match("premi salva", in: screen)?.action == .press(1))
    }

    @Test("the margin rule rejects two close candidates")
    func marginRule() {
        let lenient = ElementMatcher(minScore: 0.5, minMargin: 0.15)
        // Two prefixes of nearly the same length score almost the same.
        let screen = snapshot([element(1, "Rispondi a"), element(2, "Rispondi a tutti")])
        #expect(lenient.match("clicca rispondi", in: screen) == nil)
    }

    @Test("case and accents do not matter")
    func caseAndAccents() {
        let screen = snapshot([element(1, "Più opzioni"), element(2, "Chiudi")])
        #expect(matcher.match("CLICCA PIU OPZIONI", in: screen)?.action == .press(1))
    }

    @Test("a secure field can be clicked to focus it (typing is the gate's business)")
    func secureField() {
        let screen = snapshot([element(1, "Password", role: "AXSecureTextField", secure: true), element(2, "Accedi")])
        #expect(matcher.match("clicca password", in: screen)?.action == .clickElement(1))
    }

    @Test("empty labels and empty snapshots never match")
    func empties() {
        #expect(matcher.match("clicca invia", in: snapshot([])) == nil)
        #expect(matcher.match("clicca invia", in: snapshot([element(1, ""), element(2, "…")])) == nil)
    }

    @Test("a very long utterance does not crash and does not match")
    func longUtterance() {
        let screen = snapshot([element(1, "Invia")])
        #expect(matcher.match("clicca " + String(repeating: "invia ", count: 5_000), in: screen) == nil)
    }
}
