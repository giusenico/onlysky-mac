// A dictation takes away only what it wrote, writes only where it began, and says why it ends (`Session+DictationMode`).
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

@Suite("Dictation — it takes away only what it wrote")
struct DictationDeletionTests {
    private let lastSentence = "Cancella l'ultima frase."

    @Test("Words the app put right its own way: the sentence goes, and nothing of what was there before")
    func corrected() async throws {
        let dictation = try await DictationRig.make(
            ["Inizia a dettare.", "buon giorno a tutti.", lastSentence], in: DictationWriter.Screen(text: "Totale 1500", corrects: ["buon giorno": "buongiorno"])
        )
        await dictation.begin()
        await dictation.hear(1)
        #expect(dictation.writer.text == "Totale 1500 buongiorno a tutti.")
        await dictation.hear(2)
        #expect(dictation.writer.text == "Totale 1500")
    }

    @Test("«Cancella l'ultima parola» and «annulla» after such a correction")
    func correctedWord() async throws {
        let dictation = try await DictationRig.make(
            ["Inizia a dettare.", "Ciao.", "non so perche", "Cancella l'ultima parola.", "Annulla.", "Annulla."], in: DictationWriter.Screen(corrects: ["perche": "perché"])
        )
        await dictation.begin()
        await dictation.hear(1, 2, 3)
        #expect(dictation.writer.text == "Ciao. Non so")
        await dictation.hear(4)
        #expect(dictation.writer.text == "Ciao. Non so perché")
        await dictation.hear(5)
        #expect(dictation.writer.text == "Ciao.")
    }

    @Test("What stands there is something else: nothing is taken away, and it is said", arguments: ["Cancella l'ultima frase.", "Cancella l'ultima parola.", "Annulla."])
    func somethingElse(_ order: String) async throws {
        let dictation = try await DictationRig.make(
            ["Inizia a dettare.", "Ciao Marco.", order], in: DictationWriter.Screen(text: "Totale 1500", corrects: ["ciao Marco.": "vedi l'allegato di ieri"])
        )
        await dictation.begin()
        await dictation.hear(1, 2)
        #expect(dictation.writer.text == "Totale 1500 vedi l'allegato di ieri")
        #expect(await eventually { dictation.rig.events.voiceNotices == [Messages.dictationNotRemoved] })
        #expect(dictation.isOn)
    }

    @Test("A request in the dictation moved the cursor: what stands there now is not the dictation's", arguments: ["Cancella l'ultima frase.", "Cancella l'ultima parola.", "Annulla."])
    func movedByARequest(_ order: String) async throws {
        let owners = "Cara Anna, ti aspetto domani alle otto."
        let dictation = try await DictationRig.make(["Inizia a dettare.", "Ciao Marco.", "OnlySky, premi su tre volte", order], in: DictationWriter.Screen(above: owners))
        await dictation.begin()
        await dictation.hear(1)
        #expect(await dictation.rig.hearTurn(2))
        await dictation.hear(3)
        #expect(dictation.writer.text == owners)
        #expect(await eventually { dictation.rig.events.voiceNotices.contains(Messages.dictationNotRemoved) })
    }

    @Test("The app tells nothing of its text: only what was typed last goes, once, and not after anything else was done")
    func untold() async throws {
        let dictation = try await DictationRig.make(
            ["Inizia a dettare.", "Ciao.", "Come stai?", lastSentence, lastSentence, "Bene.", lastSentence], in: DictationWriter.Screen(tellsCursor: false, showsValue: false)
        )
        await dictation.begin()
        await dictation.hear(1, 2, 3)
        #expect(dictation.writer.text == "Ciao.")
        await dictation.hear(4)
        #expect(dictation.writer.text == "Ciao.")
        #expect(await eventually { dictation.rig.events.voiceNotices == [Messages.dictationNotRemoved] })
        await dictation.hear(5)
        let written = dictation.writer.text
        dictation.session.receive(.userActivity)
        await dictation.hear(6)
        #expect(dictation.writer.text == written)
    }

    @Test("The field shows a text without what is to go: it stays")
    func shownOtherwise() async throws {
        let dictation = try await DictationRig.make(
            ["Inizia a dettare.", "buon giorno.", lastSentence], in: DictationWriter.Screen(text: "1500", tellsCursor: false, corrects: ["uon giorno": "uongiorno"])
        )
        await dictation.begin()
        await dictation.hear(1)
        let written = dictation.writer.text
        await dictation.hear(2)
        #expect(dictation.writer.text == written)
    }
}

@Suite("Dictation — a line break never sends")
struct DictationNoLineBreakTests {
    @Test("Where Return may send and ⇧Return may run, no key: it is said, and the words are written")
    func untold() async throws {
        let dictation = try await DictationRig.make(
            ["Inizia a dettare.", "Ciao Marco, a capo, come stai?"], in: DictationWriter.Screen(app: "Cursor", bundleID: "com.todesktop.230313mzl4w4u92", label: "")
        )
        await dictation.begin()
        await dictation.hear(1)
        #expect(dictation.writer.keys.isEmpty && dictation.writer.text == "Ciao Marco, come stai?")
        #expect(await eventually { dictation.rig.events.voiceNotices == [Messages.dictationNoLineBreak] })
        #expect(dictation.isOn)
    }
}

@Suite("Dictation — it stays in the document it began in")
struct DictationDocumentTests {
    private func page(_ title: String, _ identity: Int) -> DictationWriter.Screen {
        DictationWriter.Screen(app: "Safari", bundleID: "com.apple.Safari", host: "docs.google.com", title: title, identity: identity)
    }

    @Test("Another document in the same place of the same browser: it ends, and nothing is written there")
    func anotherDocument() async throws {
        let dictation = try await DictationRig.make(["Inizia a dettare.", "Ciao Marco.", "Questo non va nel contratto."], in: page("Appunti", 1))
        await dictation.begin()
        await dictation.hear(1)
        dictation.writer.screen.withLock { ($0.title, $0.identity, $0.text) = ("Contratto", 2, "Articolo 1.") }
        dictation.session.receive(.userActivity)
        await dictation.rig.hear(2)
        #expect(await dictation.isOver(.anotherField))
        #expect(dictation.writer.text == "Articolo 1.")
    }

    @Test("The page drew its field again, or its title only says that it was changed or that something is unread: the same", arguments: [
        "Appunti", "• Appunti", "(2) Appunti", "Appunti — Modificato", "Appunti — Edited", "Appunti *",
    ])
    func sameDocument(_ title: String) async throws {
        let dictation = try await DictationRig.make(["Inizia a dettare.", "Ciao Marco.", "Come stai?"], in: page("Appunti", 1))
        await dictation.begin()
        await dictation.hear(1)
        dictation.writer.screen.withLock { ($0.title, $0.identity) = (title, 2) }
        await dictation.hear(2)
        #expect(dictation.isOn && dictation.writer.text == "Ciao Marco. Come stai?")
    }

    @Test("A read of the screen that fails is tried again, and the sentence is not lost")
    func oneFailedRead() async throws {
        let dictation = try await DictationRig.make(["Inizia a dettare.", "Ciao Marco."])
        await dictation.begin()
        dictation.writer.screen.withLock { $0.failures = 1 }
        await dictation.hear(1)
        #expect(dictation.isOn && dictation.writer.text == "Ciao Marco.")
    }

    @Test("It goes on failing: it ends, for that reason")
    func noReadAtAll() async throws {
        let dictation = try await DictationRig.make(["Inizia a dettare.", "Ciao Marco."])
        await dictation.begin()
        dictation.writer.screen.withLock { $0.failures = 1_000 }
        await dictation.rig.hear(1)
        #expect(await dictation.isOver(.unreadable))
        #expect(dictation.writer.text.isEmpty)
    }
}

@Suite("Dictation — a settings change")
struct DictationSettingsTests {
    /// Changes the settings as the app does it; the new session hears `texts`.
    private func change(_ old: DictationRig, to mode: ExecutionMode = .act, hearing texts: [String], switchOn: Bool = false, excluding excluded: Set<String> = []) async throws -> DictationRig {
        let new = try await DictationRig.make(texts, mode: mode, switchOn: false, writer: old.writer, excluding: excluded)
        let work = old.session.handOver(to: mode)
        old.session.stopForSettingsChange()
        new.session.keep(work)
        if switchOn { try await new.session.setContinuousListening(true) }
        return new
    }

    @Test("It goes on, with what it wrote still its own, and nothing is said")
    func goesOn() async throws {
        let old = try await DictationRig.make(["Inizia a dettare.", "Ciao Marco."])
        await old.begin()
        await old.hear(1)
        let new = try await change(old, hearing: ["Come stai?", "Cancella l'ultima frase.", "Fine dettatura."], switchOn: true)
        #expect(new.isOn && !old.isOn && old.rig.events.voiceNotices.isEmpty)
        await new.hear(0)
        #expect(new.writer.text == "Ciao Marco. Come stai?")
        await new.hear(1)
        #expect(new.writer.text == "Ciao Marco.")
        await new.rig.hear(2)
        #expect(await new.isOver(.said))
        #expect(new.session.isContinuousListening)
    }

    @Test("What was dictated before it is still in no picture that an alert takes")
    func stillKnown() async throws {
        let old = try await DictationRig.make(["Inizia a dettare.", "Ciao Marco."])
        await old.begin()
        await old.hear(1)
        let new = try await change(old, hearing: [])
        #expect(await new.session.mayShowDictated())
    }

    @Test("It had opened the microphone itself: it opens it again, and gives it back")
    func ownMicrophone() async throws {
        let old = try await DictationRig.make(["Inizia a dettare."], switchOn: false)
        await old.session.handle(utterance: "inizia a dettare")
        #expect(await eventually { old.isOn })
        let new = try await change(old, hearing: ["Ciao.", "Fine dettatura."])
        #expect(await eventually { new.session.isContinuousListening })
        await new.hear(0)
        #expect(new.writer.text == "Ciao.")
        await new.rig.hear(1)
        #expect(await new.isOver(.said))
        #expect(await eventually { new.session.continuousListeningStatus == .off })
    }

    @Test("Into «Guida» it ends with its own line, and what is said next without the name is no order")
    func endsInGuide() async throws {
        let old = try await DictationRig.make(["Inizia a dettare."])
        await old.begin()
        let new = try await change(old, to: .dryRun, hearing: ["Apri Safari.", "Apri Safari."], switchOn: true)
        #expect(await old.isOver(.settings) && !new.isOn)
        await new.rig.hear(0)
        #expect(await eventually { new.rig.events.ignoredSpeech == [Messages.ignoredSpeech("Apri Safari.", Messages.ignoredAfterDictation)] })
        new.rig.harness.advance(seconds: 11)
        #expect(await new.rig.hearTurn(1))
    }

    @Test("The new settings exclude the app: it ends for that reason, and nothing more is written there")
    func excluded() async throws {
        let old = try await DictationRig.make(["Inizia a dettare."])
        await old.begin()
        let new = try await change(old, hearing: ["Ciao."], excluding: ["com.apple.TextEdit"])
        #expect(await new.isOver(.refused(.excludedApp, app: "TextEdit")))
        #expect(new.writer.text.isEmpty)
    }

    @Test("With no session to go on in, it says that it is over")
    func noNextSession() async throws {
        let dictation = try await DictationRig.make(["Inizia a dettare.", "Ciao Marco."])
        await dictation.begin()
        await dictation.hear(1)
        dictation.session.stopForSettingsChange()
        #expect(await dictation.isOver(.settings))
    }
}

@Suite("Dictation — the microphone it opened")
struct DictationMicrophoneTests {
    @Test("Switched off by the owner while it goes on: both end, and it is said")
    func switchedOff() async throws {
        let dictation = try await DictationRig.make(["Inizia a dettare."], switchOn: false)
        await dictation.session.handle(utterance: "inizia a dettare")
        #expect(await eventually { dictation.isOn && dictation.session.isContinuousListening })
        try await dictation.session.setContinuousListening(false)
        #expect(await dictation.isOver(.said))
        #expect(dictation.session.continuousListeningStatus == .off)
    }
}
