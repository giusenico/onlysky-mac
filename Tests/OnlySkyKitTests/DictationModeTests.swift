// A dictation that goes on: what is heard is typed as it is until told to stop, what stays an order, what ends it, where it is refused; and that
// nothing dictated leaves the Mac or is kept.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import OnlySkySpeech
import Testing
@testable import OnlySkyKit

@Suite("Dictation — what is heard is typed")
struct DictationWritingTests {
    @Test("Sentence after sentence, spaced and with its capitals, until «fine dettatura»")
    func goesOn() async throws {
        let dictation = try await DictationRig.make(["Inizia a dettare.", "Ciao Marco,", "Come stai?", "ci vediamo domani.", "Fine dettatura."])
        await dictation.begin()
        #expect(dictation.rig.events.spoken == [Messages.dictationBegun])
        await dictation.hear(1, 2, 3)
        #expect(dictation.writer.text == "Ciao Marco, come stai? Ci vediamo domani.")
        await dictation.rig.hear(4)
        #expect(await dictation.isOver(.said))
        #expect(dictation.shown.last == .some(nil) && dictation.session.isContinuousListening)
    }

    @Test("In English")
    func english() async throws {
        let dictation = try await DictationRig.make(["Start dictating.", "Hi Tom,", "I'm late.", "New line.", "see you soon.", "Stop dictating."])
        await dictation.begin()
        await dictation.hear(1, 2, 3, 4)
        #expect(dictation.writer.text == "Hi Tom, I'm late.\nSee you soon.")
        await dictation.rig.hear(5)
        #expect(await dictation.isOver(.said))
    }

    @Test("After what the field holds already; the first words may come with the order")
    func afterText() async throws {
        var screen = DictationWriter.Screen()
        screen.text = "Ciao Marco,"
        let dictation = try await DictationRig.make(["Inizia a dettare: ti scrivo per la riunione."], in: screen)
        await dictation.begin()
        #expect(await eventually { dictation.writer.text == "Ciao Marco, ti scrivo per la riunione." })
    }

    @Test("Nothing dictated is journaled, remembered, judged or sent to the planner; of the opening only the order is kept")
    func isPrivate() async throws {
        let planner = FakeEscalation(performing: [])
        let dictation = try await DictationRig.make(["Inizia a dettare: caro Marco.", "Che ore sono a casa tua?", "Apri la porta quando arrivi."], escalation: planner)
        await dictation.begin()
        await dictation.hear(1, 2)
        #expect(await eventually { dictation.writer.text == "caro Marco. Che ore sono a casa tua? Apri la porta quando arrivi." })
        let records = dictation.rig.harness.journal.records
        #expect(records.map(\.utterance) == ["Inizia a dettare"] && records.map(\.route) == [Session.dictationRouteName])
        #expect(planner.received.isEmpty)
        #expect(dictation.session.shared.withLock { $0.memory.notes.isEmpty })
        #expect(dictation.rig.events.ignoredSpeech.isEmpty && dictation.judge.calls.isEmpty)
    }

    @Test("The orders in it: the last word, the last sentence, «annulla»")
    func orders() async throws {
        let dictation = try await DictationRig.make(["Inizia a dettare", "Ciao Marco.", "Come stai oggi?", "Cancella l'ultima parola.", "Annulla.", "Cancella l'ultima frase.", "Annulla", "Annulla", "Annulla"])
        await dictation.begin()
        await dictation.hear(1, 2, 3)
        #expect(dictation.writer.text == "Ciao Marco. Come stai")
        await dictation.hear(4)
        #expect(dictation.writer.text == "Ciao Marco. Come stai oggi?")
        await dictation.hear(5)
        #expect(dictation.writer.text == "Ciao Marco.")
        await dictation.hear(6)
        #expect(dictation.writer.text == "Ciao Marco. Come stai oggi?")
        await dictation.hear(7, 8)
        #expect(dictation.writer.text == "" && dictation.isOn)
    }

    @Test("In a chat «a capo» is the key that does not send, and nothing presses Return")
    func chat() async throws {
        var screen = DictationWriter.Screen()
        (screen.app, screen.bundleID, screen.role) = ("Messaggi", "com.apple.MobileSMS", "AXTextField")
        let dictation = try await DictationRig.make(["Inizia a dettare", "Ciao.", "A capo.", "Come stai?"], in: screen)
        await dictation.begin()
        await dictation.hear(1, 2, 3)
        #expect(dictation.writer.text == "Ciao.\nCome stai?" && dictation.writer.keys == ["alt+return"])
        #expect(dictation.rig.harness.confirmer.asked.isEmpty)
    }

    @Test("In a field of one line there is no line to break, and it is said")
    func oneLine() async throws {
        var screen = DictationWriter.Screen()
        (screen.role, screen.label) = ("AXTextField", "Oggetto")
        let dictation = try await DictationRig.make(["Inizia a dettare", "Riunione, a capo, domani"], in: screen)
        await dictation.begin()
        await dictation.hear(1)
        #expect(dictation.writer.text == "Riunione, domani")
        #expect(await eventually { dictation.rig.events.voiceNotices == [Messages.dictationOneLine] })
    }

    @Test("A sentence that calls OnlySky is a request; what is said meanwhile is written after it")
    func request() async throws {
        let dictation = try await DictationRig.make(["Inizia a dettare", "Ciao.", "OnlySky, scorri giù", "come stai?"])
        await dictation.begin()
        await dictation.hear(1)
        #expect(await dictation.rig.hearTurn(2))
        await dictation.hear(3)
        #expect(await eventually { dictation.writer.text == "Ciao. Come stai?" })
        #expect(dictation.isOn && dictation.rig.events.records.last?.route == "instant")
    }

    @Test("The owner moved the cursor: what was written before is no longer the dictation's to delete")
    func movedCursor() async throws {
        let dictation = try await DictationRig.make(["Inizia a dettare", "Ciao.", "Cancella l'ultima frase", "Bene."])
        await dictation.begin()
        await dictation.hear(1)
        dictation.writer.screen.withLock { $0.text = "Altro testo," }
        dictation.session.receive(.userActivity)
        await dictation.hear(2)
        #expect(dictation.writer.text == "Altro testo,")
        #expect(await eventually { dictation.rig.events.voiceNotices == [Messages.dictationNotRemoved] })
        await dictation.hear(3)
        #expect(dictation.writer.text == "Altro testo, bene.")
    }

    @Test("A click that leaves the cursor there changes nothing")
    func sameCursor() async throws {
        let dictation = try await DictationRig.make(["Inizia a dettare", "Ciao.", "Come stai?", "Cancella l'ultima frase"])
        await dictation.begin()
        await dictation.hear(1, 2)
        dictation.session.receive(.userActivity)
        await dictation.hear(3)
        #expect(dictation.writer.text == "Ciao.")
    }

    @Test("The words being said are on the bar; only an order closes its sentence early, and the order to begin asks no model ahead")
    func partials() async throws {
        let planner = FakeEscalation(performing: [])
        let dictation = try await DictationRig.make(["Inizia a dettare: caro Marco.", "Ciao Marco come stai?"], escalation: planner)
        dictation.rig.listener.sayPartial("Inizia a dettare: caro Marco.", segment: 1, stable: true, covers: true)
        #expect(await dictation.rig.events.waitUntil { $0.contains(.partial("Inizia a dettare: caro Marco.")) })
        await dictation.begin()
        #expect(await dictation.written())
        dictation.rig.listener.sayPartial("Ciao Marco come stai?", segment: 2, stable: true, covers: true)
        #expect(await eventually { dictation.shown.contains("Ciao Marco come stai?") })
        dictation.rig.listener.sayPartial("A capo.", segment: 3, stable: true, covers: true)
        #expect(await eventually { dictation.rig.listener.partialCalls.contains(.closeEarly(3)) })
        #expect(!dictation.rig.listener.partialCalls.contains(.closeEarly(2)) && !dictation.rig.listener.partialCalls.contains(.closeLikely(2)))
        #expect(planner.received.isEmpty)
    }
}

@Suite("Dictation — what ends it, and where it does not begin")
struct DictationEndTests {
    @Test("A stop word, once what was said before it is written")
    func stopWord() async throws {
        let dictation = try await DictationRig.make(["Inizia a dettare", "Ciao.", "Stop."])
        await dictation.begin()
        await dictation.rig.hear(1)
        await dictation.rig.hear(2)
        #expect(await dictation.isOver(.said))
        #expect(dictation.writer.text == "Ciao.")
    }

    @Test("Double Esc, at once")
    func doubleEscape() async throws {
        let dictation = try await DictationRig.make(["Inizia a dettare"])
        await dictation.begin()
        dictation.session.receive(.doubleEscape)
        #expect(!dictation.isOn && !dictation.session.isContinuousListening)
    }

    @Test("Two minutes of silence")
    func silence() async throws {
        let dictation = try await DictationRig.make(["Inizia a dettare", "Ciao."])
        await dictation.begin()
        dictation.rig.harness.advance(seconds: 100)
        await dictation.hear(1)
        dictation.rig.harness.advance(seconds: 100)
        #expect(dictation.isOn)
        dictation.rig.harness.advance(seconds: 21)
        #expect(await dictation.isOver(.silence))
    }

    @Test("Another app in front, before a word is written there")
    func anotherApp() async throws {
        let dictation = try await DictationRig.make(["Inizia a dettare", "Ciao."])
        await dictation.begin()
        dictation.writer.screen.withLock { ($0.app, $0.bundleID) = ("Note", "com.apple.Notes") }
        await dictation.rig.hear(1)
        #expect(await dictation.isOver(.anotherApp("Note")))
        #expect(dictation.writer.text == "")
    }

    @Test("Another app in front, with nobody speaking")
    func anotherAppInSilence() async throws {
        let front = FakeFrontWindow(FrontWindow(bundleID: "com.apple.Notes", appName: "Note", frame: .zero))
        let dictation = try await DictationRig.make(["Inizia a dettare"], front: front)
        #expect(await dictation.rig.hearTurn(0))
        dictation.writer.screen.withLock { ($0.app, $0.bundleID) = ("Note", "com.apple.Notes") }
        #expect(await dictation.isOver(.anotherApp("Note")))
    }

    @Test("The owner's click in another field, and a password field")
    func anotherField() async throws {
        let dictation = try await DictationRig.make(["Inizia a dettare", "Ciao."])
        await dictation.begin()
        dictation.writer.screen.withLock { $0.x = 500 }
        dictation.session.receive(.userActivity)
        #expect(await dictation.isOver(.anotherField))
        let other = try await DictationRig.make(["Inizia a dettare", "Ciao."])
        await other.begin()
        other.writer.screen.withLock { ($0.role, $0.secure) = ("AXSecureTextField", true) }
        await other.rig.hear(1)
        #expect(await other.isOver(.password))
        #expect(other.writer.actor.performed.isEmpty)
    }

    @Test("Secure keyboard input, and a locked Mac")
    func secureAndLocked() async throws {
        let (secure, locked) = (Locked(false), Locked(false))
        let dictation = try await DictationRig.make(["Inizia a dettare"], secureInput: SecureInputProbe { secure.current })
        await dictation.begin()
        secure.withLock { $0 = true }
        #expect(await dictation.isOver(.password))
        let other = try await DictationRig.make(["Inizia a dettare"], isLocked: { locked.current })
        await other.begin()
        locked.withLock { $0 = true }
        #expect(await other.isOver(.locked))
    }

    @Test("It gives the microphone back when it had switched it on")
    func microphone() async throws {
        let dictation = try await DictationRig.make(["Ciao.", "Fine dettatura"], switchOn: false)
        await dictation.rig.harness.run("inizia a dettare")
        #expect(dictation.isOn && dictation.session.isContinuousListening)
        await dictation.hear(0)
        #expect(dictation.writer.text == "Ciao.")
        await dictation.rig.hear(1)
        #expect(await dictation.isOver(.said))
        #expect(await eventually { !dictation.session.isContinuousListening })
    }

    @Test("Typed or said with the talk key, «fine dettatura» ends it too")
    func typedEnd() async throws {
        let dictation = try await DictationRig.make(["Inizia a dettare"])
        await dictation.begin()
        await dictation.rig.harness.run("fine dettatura")
        #expect(await dictation.isOver(.said))
        await dictation.rig.harness.run("fine dettatura")
        #expect(dictation.rig.events.spoken.last == Messages.dictationNotOn)
    }

    @Test("It does not begin in a terminal, a password, a launcher, with no field, nor in Guide")
    func refused() async throws {
        func refusal(mode: ExecutionMode = .act, _ change: (inout DictationWriter.Screen) -> Void) async throws -> [String] {
            var screen = DictationWriter.Screen()
            change(&screen)
            let dictation = try await DictationRig.make(["Inizia a dettare", "ls"], in: screen, mode: mode)
            #expect(await dictation.rig.hearTurn(0))
            #expect(!dictation.isOn && dictation.shown.isEmpty)
            return dictation.rig.events.failures
        }
        #expect(try await refusal { ($0.app, $0.bundleID) = ("Terminale", "com.apple.Terminal") } == [Messages.dictationRefused(.terminal, app: "Terminale")])
        #expect(try await refusal { ($0.role, $0.secure) = ("AXSecureTextField", true) } == [Messages.dictationRefused(.password, app: "TextEdit")])
        #expect(try await refusal { ($0.app, $0.bundleID, $0.role) = ("Spotlight", "com.apple.Spotlight", "AXTextField") } == [Messages.dictationRefused(.launcher, app: "Spotlight")])
        #expect(try await refusal { $0.hasField = false } == [Messages.dictationRefused(.noField, app: "TextEdit")])
        #expect(try await refusal(mode: .dryRun) { _ in } == [Messages.dictationOnlyActs])
    }

    @Test("While a task runs it is said that it comes later, and its words are no instruction for the task")
    func later() async throws {
        let (started, release) = (Latch(), Latch())
        let planner = ScriptedEscalation { _ in
            started.signal()
            await release.wait()
        }
        let dictation = try await DictationRig.make(["OnlySky, compila il modulo con i miei dati", "Inizia a dettare: caro Marco"], escalation: planner)
        dictation.rig.listener.hear(0)
        await started.wait()
        await dictation.rig.hear(1)
        #expect(await eventually { dictation.rig.events.asides.map(\.text) == [Messages.dictationLater] })
        #expect(!dictation.isOn && dictation.session.shared.withLock { $0.instructions.items.isEmpty })
        release.signal()
    }
}

@Suite("Dictation — with the numbers over the controls")
struct DictationNumbersTests {
    private func begun(_ texts: String...) async throws -> DictationRig {
        var screen = DictationWriter.Screen()
        screen.button = "Grassetto"
        return try await DictationRig.make(texts, in: screen)
    }

    @Test("Up when it begins: they go, and a number is text; so is «mostra i numeri»")
    func dictationWins() async throws {
        let dictation = try await begun("Mostra i numeri", "Inizia a dettare", "Due.", "Mostra i numeri")
        await dictation.rig.hear(0)
        #expect(await eventually { dictation.rig.events.numbersUp == [2] })
        await dictation.begin(1)
        #expect(await eventually { dictation.rig.events.numbersUp == [2, 0] })
        await dictation.hear(2, 3)
        #expect(dictation.writer.text == "Due. Mostra i numeri")
        #expect(dictation.rig.events.numbersUp == [2, 0])
    }

    @Test("Kept ones do not come back in it")
    func kept() async throws {
        let dictation = try await begun("Tieni i numeri", "Inizia a dettare", "Uno.")
        await dictation.rig.hear(0)
        #expect(await eventually { dictation.rig.events.numbersUp == [2] })
        await dictation.begin(1)
        await dictation.hear(2)
        #expect(dictation.writer.text == "Uno." && dictation.rig.events.numbersUp == [2, 0])
    }

    @Test("Asked for in it by name: the number is pressed, and the dictation goes on")
    func askedFor() async throws {
        let dictation = try await begun("Inizia a dettare", "Ciao.", "OnlySky, mostra i numeri", "Uno.", "come stai?")
        await dictation.begin()
        await dictation.hear(1)
        await dictation.rig.hear(2)
        #expect(await eventually { dictation.rig.events.numbersUp == [2] })
        #expect(await dictation.rig.hearTurn(3))
        #expect(dictation.writer.actor.performed.contains(.press(1)))
        await dictation.hear(4)
        #expect(await eventually { dictation.writer.text == "Ciao. Come stai?" })
        #expect(dictation.isOn && dictation.judge.calls.isEmpty)
    }

    @Test("«Nascondi i numeri» takes them away and is not written; a sentence that is written takes them away too", arguments: ["Nascondi i numeri", "Ciao."])
    func away(_ said: String) async throws {
        let dictation = try await begun("Inizia a dettare", "OnlySky, mostra i numeri", said, "Due.")
        await dictation.begin()
        await dictation.rig.hear(1)
        #expect(await eventually { dictation.rig.events.numbersUp == [2] })
        await dictation.hear(2)
        #expect(await eventually { dictation.rig.events.numbersUp == [2, 0] })
        await dictation.hear(3)
        #expect(dictation.writer.text == (said == "Ciao." ? "Ciao. Due." : "Due."))
    }
}

@Suite("Dictation — what a later send sends")
struct DictatedDraftTests {
    private func chat() -> DictationWriter.Screen {
        var screen = DictationWriter.Screen()
        (screen.app, screen.bundleID, screen.host) = ("Chrome", "com.google.Chrome", "web.whatsapp.com")
        // The page does not show what is in its field: only what was dictated says that there is something to send.
        screen.showsValue = false
        return screen
    }

    @Test("«Premi invio» asks after a dictation, and no more once it was approved")
    func asks() async throws {
        let dictation = try await DictationRig.make(["Inizia a dettare", "Ciao Marco.", "Fine dettatura"], in: chat(), confirm: true)
        await dictation.begin()
        await dictation.hear(1)
        await dictation.rig.hear(2)
        #expect(await dictation.isOver(.said))
        await dictation.rig.harness.run("premi invio")
        #expect(dictation.rig.harness.confirmer.asked.count == 1)
        #expect(dictation.session.shared.withLock { $0.dictated.isEmpty })
        await dictation.rig.harness.run("premi invio")
        #expect(dictation.rig.harness.confirmer.asked.count == 1)
    }

    @Test("Nor once the field shows itself empty")
    func emptied() async throws {
        let dictation = try await DictationRig.make(["Inizia a dettare", "Ciao Marco.", "Fine dettatura"], in: chat())
        await dictation.begin()
        await dictation.hear(1)
        await dictation.rig.hear(2)
        #expect(await dictation.isOver(.said))
        dictation.writer.screen.withLock { ($0.text, $0.showsValue) = ("", true) }
        await dictation.rig.harness.run("premi invio")
        #expect(dictation.rig.harness.confirmer.asked.isEmpty)
    }

    @Test("Its end gives the cause, a few words or a sentence, with one full stop")
    func endings() {
        #expect(Messages.dictationEnded(.failed("il testo non è arrivato")) == "Dettatura finita: il testo non è arrivato.")
        #expect(Messages.dictationEnded(.failed(Messages.listeningLost)) == "Dettatura finita. \(Messages.listeningLost)")
    }

    @Test("«Scrivi …» after it goes on with one space")
    func spaceAfter() async throws {
        let dictation = try await DictationRig.make(["Inizia a dettare", "Ciao Marco.", "Fine dettatura"])
        await dictation.begin()
        await dictation.hear(1)
        await dictation.rig.hear(2)
        #expect(await dictation.isOver(.said))
        await dictation.rig.harness.run("scrivi ci vediamo domani")
        #expect(dictation.writer.text == "Ciao Marco. ci vediamo domani")
    }
}
