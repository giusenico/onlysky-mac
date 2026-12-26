// Whoever dictates may not be looking: a dictation that is over by itself is said aloud too, when replies are, and nothing of that moment is typed.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyPlatform
import OnlySkySpeech
import Testing
@testable import OnlySkyKit

@Suite("Dictation — its end is heard")
struct DictationSpokenTests {
    enum Cause: CaseIterable { case silence, anotherApp, anotherField, locked, unreadable, microphoneLost, notAllowed }

    /// It begins, and is over for `why`. What is on the bar then.
    private func ends(_ why: Cause, speaks: Bool) async throws -> (DictationRig, line: String?) {
        let isLocked = Locked(false)
        let dictation = try await DictationRig.make(["Inizia a dettare", "Ciao."], isLocked: { isLocked.current }, speaks: speaks)
        await dictation.begin()
        #expect(await dictation.written())
        let screen = dictation.writer.screen, listener = dictation.rig.listener
        switch why {
        case .silence: dictation.rig.harness.advance(seconds: 121)
        case .anotherApp: screen.withLock { ($0.app, $0.bundleID) = ("Note", "com.apple.Notes") }
        case .anotherField: screen.withLock { $0.x = 500 }
        case .locked: isLocked.withLock { $0 = true }
        case .unreadable: screen.withLock { $0.failures = 1_000 }
        case .microphoneLost: listener.startError.withLock { $0 = MicrophoneRecoveryTests.gone }
        case .notAllowed: listener.startError.withLock { $0 = PlatformError.permissionMissing(.microphone) }
        }
        switch why {
        case .anotherApp, .anotherField, .unreadable: dictation.session.receive(.userActivity)
        case .microphoneLost, .notAllowed: listener.endOnItsOwn()
        case .silence, .locked: break
        }
        #expect(await eventually { !dictation.isOn && !dictation.rig.events.voiceNotices.isEmpty })
        return (dictation, dictation.rig.events.voiceNotices.last)
    }

    @Test("Over by itself, or on an error: once, in the words on the bar", arguments: Cause.allCases)
    func byItself(_ why: Cause) async throws {
        let (dictation, line) = try await ends(why, speaks: true)
        let said = try #require(line)
        #expect(said.hasPrefix("Dettatura finita: "))
        if [.microphoneLost, .notAllowed].contains(why) { #expect(said == "Dettatura finita: il microfono non è disponibile.") }
        #expect(await eventually { dictation.rig.harness.speaker.spoken == [said] && dictation.session.shared.withLock { $0.alerts.voices == 0 } })
        #expect(dictation.rig.events.voiceNotices == [said])
    }

    @Test("Nor is it silent when it does not begin: a terminal, no field, «Guida»", arguments: ["terminal", "field", "guide"])
    func doesNotBegin(_ why: String) async throws {
        var screen = DictationWriter.Screen()
        if why == "terminal" { (screen.app, screen.bundleID) = ("Terminale", "com.apple.Terminal") }
        if why == "field" { screen.hasField = false }
        let dictation = try await DictationRig.make(["Inizia a dettare"], in: screen, mode: why == "guide" ? .dryRun : .act, speaks: true)
        #expect(await dictation.rig.hearTurn(0))
        let line = try #require(dictation.rig.events.failures.last)
        #expect(await eventually { dictation.rig.harness.speaker.spoken == [line] })
    }

    @Test("Nor when a task has to end first")
    func later() async throws {
        let (started, release) = (Latch(), Latch())
        let planner = ScriptedEscalation { _ in
            started.signal()
            await release.wait()
        }
        let dictation = try await DictationRig.make(["OnlySky, compila il modulo con i miei dati", "Inizia a dettare: caro Marco"], escalation: planner, speaks: true)
        dictation.rig.listener.hear(0)
        await started.wait()
        await dictation.rig.hear(1)
        #expect(await eventually { dictation.rig.harness.speaker.spoken.last == Messages.dictationLater })
        release.signal()
    }

    @Test("Only written when replies are only written")
    func written() async throws {
        let (dictation, line) = try await ends(.anotherField, speaks: false)
        #expect(line == Messages.dictationEnded(.anotherField))
        #expect(dictation.session.shared.withLock { $0.alerts.voices == 0 } && dictation.rig.harness.speaker.spoken.isEmpty)
    }

    @Test("Not when the owner ended it", arguments: ["fine dettatura", "stop", "esc", "off", "impostazioni"])
    func byTheOwner(_ how: String) async throws {
        let dictation = try await DictationRig.make(["Inizia a dettare", how], speaks: true)
        await dictation.begin()
        switch how {
        case "esc": dictation.session.receive(.doubleEscape)
        case "off": try await dictation.session.setContinuousListening(false)
        case "impostazioni": dictation.session.stopForSettingsChange()
        default: await dictation.rig.hear(1)
        }
        #expect(await eventually { !dictation.isOn })
        #expect(dictation.session.shared.withLock { $0.alerts.voices == 0 } && dictation.rig.harness.speaker.spoken.isEmpty)
    }

    @Test("The microphone hears nothing meanwhile: neither what is said nor whoever is speaking on is typed, or taken for a request")
    func room() async throws {
        let dictation = try await DictationRig.make(["Inizia a dettare", "Ciao."], speaks: true)
        await dictation.begin()
        await dictation.hear(1)
        let listener = dictation.rig.listener, atSpeech = Locked<FakeListener.Call?>(nil)
        dictation.rig.harness.speaker.onSpeak.withLock { $0 = { _ in atSpeech.withLock { $0 = listener.calls.last } } }
        #expect(await dictation.rig.sayPartial("e poi chiama Anna", segment: 7))
        dictation.writer.screen.withLock { $0.x = 500 }
        dictation.session.receive(.userActivity)
        #expect(await dictation.isOver(.anotherField))
        #expect(await eventually { listener.calls.last == .mute(false) })
        #expect(atSpeech.current == .mute(true))
        #expect(dictation.writer.text == "Ciao." && dictation.rig.events.records.count == 1 && dictation.session.shared.withLock { $0.openMic.partial == nil })
    }
}
