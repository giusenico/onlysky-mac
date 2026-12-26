// The owner's text rewritten more than once, with line ends of other systems, with numbers written in groups, on pages nobody listed.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

/// One answer after the other.
private struct AnswersInTurn: TextEditing {
    let answers: Locked<[String]>

    func edit(_ text: String, _ task: TextTask) -> AsyncThrowingStream<String, Error> {
        let answer = answers.withLock { $0.count > 1 ? $0.removeFirst() : $0[0] }
        return AsyncThrowingStream { continuation in
            continuation.yield(answer)
            continuation.finish()
        }
    }
}

func rewriting(_ page: any UIReading, _ actor: FakeActor, _ answers: [String]) -> Harness {
    Harness(mode: .act, actor: actor, escalation: FakeEscalation(performing: []), spokenReplies: false, wiring: {
        $0.ui = page
        $0.textEditor = AnswersInTurn(answers: Locked(answers))
    })
}

private func desk(_ answers: [String] = [""], _ change: (inout TextPage.Screen) -> Void) -> (page: TextPage, harness: Harness) {
    var screen = TextPage.Screen()
    change(&screen)
    let page = TextPage(screen)
    return (page, rewriting(page, page.actor, answers))
}

@Suite("The owner's text is kept — line ends of other systems")
struct OwnTextLineEndTests {
    @Test("In a chat no list has, no line break is typed, whichever it is", arguments: [
        ("ChatGPT", "com.openai.chat", "ciao anna\r\n"), ("Viber", "com.viber.osx", "ciao anna\r"), ("Viber", "com.viber.osx", "ciao anna\r\na domani\r\n"), ("Viber", "com.viber.osx", "ciao anna\n"),
    ])
    func windows(app: String, bundleID: String, text: String) async {
        let (page, harness) = desk { ($0.app, $0.bundleID, $0.label, $0.selected) = (app, bundleID, "", text) }
        await harness.run("tutto maiuscolo")
        // `EventPoster.type` makes a Return of each of these.
        #expect(!page.typed.contains { $0.contains(where: \.isNewline) } && !page.actor.performed.contains(.key(KeyChord(modifiers: [], key: "return"))))
    }
}

@Suite("The owner's text is kept — numbers in groups")
struct OwnTextNumberTests {
    @Test("A telephone or an account that the new text has otherwise, or not at all: shown, not typed", arguments: [
        ("Ciao Marco, per la casa chiama il 333 123 4567 domani.", "Marco, per la casa chiama il 333 123 4576."),
        ("Bonifico a IT60 X054 2811 1010 0000 0123 456 entro venerdì, grazie.", "Bonifico a IT60 X054 2811 1010 0000 0132 456 entro venerdì."),
        ("Ciao Marco, per la casa chiama il 333 123 4567 domani.", "Marco, chiama domani per la casa."),
        ("Il sort code è 12-34-56, scrivimi quando hai fatto il bonifico.", "Sort code 12-34-65, scrivimi dopo il bonifico."), ("Il codice è 48213, usalo subito per favore.", "Usa subito il codice 48231."),
        ("La mia targa è AB123CD, colore blu, grazie.", "Targa AB132CD, blu."), ("Vedi example.com/listino per i prezzi, ciao.", "Vedi il sito per i prezzi."),
    ])
    func groups(text: String, answer: String) async {
        let (page, harness) = desk([answer]) { $0.head = text }
        await harness.run("accorcialo")
        #expect(page.text == text && harness.events.voiceNotices == [Messages.newTextLosesSome])
    }
}

@Suite("The owner's text is kept — one rewrite after another")
struct OwnTextTwiceTests {
    private static let text = "ciao marco come stai, ti scrivo per la casa"
    private static let answers = ["Ciao Marco, come stai? Ti scrivo per la casa.", "Ciao Marco, ti scrivo per la casa.", "Marco, è per la casa."]

    @Test("As many «annulla» as rewrites, in an app that takes back a few letters at a time too", arguments: [0, 3], [2, 3])
    func twice(undoLength: Int, times: Int) async {
        let (page, harness) = desk(Self.answers) { ($0.head, $0.undoLength) = (Self.text, undoLength) }
        for time in 0..<times {
            await harness.run(time == 0 ? "correggi gli errori" : "accorcialo")
            #expect(page.text == Self.answers[time])
        }
        for time in (0..<times).reversed() {
            await harness.run("annulla")
            #expect(page.text == (time == 0 ? Self.text : Self.answers[time - 1]))
        }
        #expect(harness.events.voiceNotices.isEmpty)
    }

    @Test("What the owner wrote between two rewrites is not undone with the first")
    func writtenBetween() async {
        let (page, harness) = desk(Self.answers) { ($0.head, $0.undoLength) = (Self.text, 3) }
        await harness.run("correggi gli errori")
        page.screen.withLock { $0.put(" ok") }
        harness.session.receive(.userActivity)
        let written = page.text
        await harness.run("accorcialo")
        await harness.run("annulla")
        #expect(page.text == written)
        let undos = page.undos
        await harness.run("annulla")
        #expect(page.undos == undos + 1 && page.text == Self.answers[0])
    }

    @Test("Sent since, and a new message begun with the same word: one Undo, like any other")
    func sentAndBegun() async {
        let (page, harness) = desk(["Ciao Marco, come stai?"]) { $0.head = "ciao marco come stai" }
        await harness.run("correggi gli errori")
        page.screen.withLock { ($0.head, $0.past) = ("Ciao", [("", "", ""), ("C", "", ""), ("Ci", "", ""), ("Cia", "", "")]) }
        harness.session.receive(.userActivity)
        await harness.run("annulla")
        #expect(page.undos == 1 && harness.events.voiceNotices.isEmpty)
    }

    @Test("The focus goes to another field just before ⌘A: nothing is selected there", arguments: ["tutto maiuscolo questo messaggio", "correggi gli errori"])
    func otherField(sentence: String) async {
        let (page, harness) = desk(["Ciao, Anna."]) { $0.head = "ciao anna" }
        page.onRead.withLock { hook in
            hook = { [screen = page.screen] count in if count == 1 { screen.withLock { ($0.identity, $0.head) = (7, "un altro testo mio") } } }
        }
        await harness.run(sentence)
        #expect(page.actor.performed.isEmpty && harness.events.voiceNotices == [Messages.selectionChanged])
    }
}

@Suite("The owner's text is kept — a page nobody listed")
struct OwnTextPageTests {
    private static let lines = "Ciao Marco,\nti scrivo per la casa."

    @Test("Several lines may be formatted: shown, and typed only over what the owner selects", arguments: [false, true])
    func lines(isSelected: Bool) async {
        let (page, harness) = desk(["Marco,\nè per la casa."]) {
            ($0.app, $0.bundleID, $0.host, $0.label) = ("Safari", "com.apple.Safari", "wiki.azienda.example", "")
            if isSelected { $0.selected = Self.lines } else { $0.head = Self.lines }
        }
        await harness.run("accorcialo")
        #expect(page.actor.performed.isEmpty != isSelected)
        if !isSelected { #expect(harness.events.voiceNotices == [Messages.selectToWrite] && harness.events.spoken == ["Marco,\nè per la casa."]) }
    }

    @Test("In a chat on the web they are typed as before")
    func chat() async {
        let (page, harness) = desk(["Marco,\nè per la casa."]) { ($0.app, $0.bundleID, $0.host, $0.head) = ("Safari", "com.apple.Safari", "web.whatsapp.com", Self.lines) }
        await harness.run("accorcialo")
        #expect(page.typed == ["Marco,", "è per la casa."] && harness.events.voiceNotices.isEmpty)
    }

    @Test("In a chat a link or a list would be gone: shown, and not a key is pressed", arguments: [
        ("Slack", "com.tinyspeck.slackmacgap", nil), ("Messaggi", "com.apple.MobileSMS", nil), ("Safari", "com.apple.Safari", "web.whatsapp.com"), ("Safari", "com.apple.Safari", "app.slack.com"), ("Safari", "com.apple.Safari", "teams.microsoft.com"),
    ] as [(String, String, String?)], ["AXTextArea", "AXTextField"])
    func linkInAChat(_ place: (app: String, bundleID: String, host: String?), role: String) async {
        let (page, harness) = desk(["Ciao Anna, i prezzi nuovi sono qui: ti tornano?"]) {
            ($0.app, $0.bundleID, $0.host, $0.role, $0.holdsElements) = (place.app, place.bundleID, place.host, role, true)
            $0.head = "Ciao Anna, i prezzi nuovi li trovi qui, dimmi se ti tornano per favore"
        }
        await harness.run("accorcialo")
        #expect(page.actor.performed.isEmpty && harness.events.voiceNotices == [Messages.selectToWrite])
    }
}
