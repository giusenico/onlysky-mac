// An alert on a sound that cannot be kept: near a locked Mac nothing is done, and the owner reads so once they are back; with listening off nothing is heard,
// and each alert says so once.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import OnlySkySpeech
import Testing
@testable import OnlySkyKit

@Suite("Alerts on a sound: what is not done, and what is not heard")
struct SoundAlertsTests {
    private static let onClap = "quando batto le mani apri Safari", onWhistle = "quando fischio apri Mail"
    private static let unheard = "Con l'ascolto spento non sento il suono che aspetti: riaccendilo quando vuoi."
    private let desk = AlertDesk()

    private func listen(_ texts: [String]) async throws -> ListeningRig {
        let rig = try await ListeningRig.make(
            texts, judge: FakeJudge([.forAssistant]), mode: .act, reader: FakeReader(PlannerSample.snapshot()), spokenReplies: false, wiring: desk.wiring(), tuning: AlertDesk.quick
        )
        await rig.hear(0)
        #expect(await eventually { rig.session.alerts.count == 1 && rig.listener.soundsAskedFor == ["clap"] })
        return rig
    }

    @Test("Heard near a locked Mac: not done, then nor late; said once they are back, and the next one is done")
    func locked() async throws {
        let rig = try await listen([Self.onClap]), before = rig.events.told
        desk.isLocked.withLock { $0 = true }
        for _ in 0...2 { rig.listener.sound("clap") }
        #expect(await desk.looksAgain(\.lockLooks))
        #expect(rig.events.told == before && rig.session.alerts.count == 1)
        desk.isLocked.withLock { $0 = false }
        let line = "Ho sentito battere le mani con il Mac bloccato, e non ho fatto quello che mi avevi chiesto: «\(Self.onClap)». Lo faccio la prossima volta."
        #expect(await eventually { rig.events.told.count > before.count })
        #expect(await desk.looksAgain(\.lockLooks))
        #expect(rig.events.told == before + [line] && rig.harness.actor.performed.isEmpty)
        rig.listener.sound("clap")
        #expect(await rig.events.waitForTurns(1))
        #expect(rig.harness.actor.performed == [.open(app: "Safari")])
    }

    @Test("Another sound near a locked Mac, or one that is only to be told: as ever")
    func others() async throws {
        let rig = try await listen(["avvisami quando batto le mani"]), before = rig.events.told
        desk.isLocked.withLock { $0 = true }
        rig.listener.sound("whistle")
        #expect(rig.session.alerts.count == 1)
        rig.listener.sound("clap")
        #expect(await eventually { rig.session.alerts.isEmpty })
        desk.isLocked.withLock { $0 = false }
        #expect(await eventually { rig.events.told == before + ["Ho sentito battere le mani."] })
    }

    @Test("With listening off: once for each alert, however often it goes off")
    func once() async throws {
        let rig = try await listen([Self.onClap, Self.onWhistle])
        func count() -> Int { rig.events.told.count { $0 == Self.unheard } }
        for _ in 0...1 {
            try await rig.session.setContinuousListening(false)
            #expect(count() == 1)
            try await rig.session.setContinuousListening(true)
        }
        await rig.hear(1)
        #expect(await eventually { rig.session.alerts.count == 2 })
        try await rig.session.setContinuousListening(false)
        #expect(count() == 2)
    }

    @Test("Never after a microphone that OnlySky had opened by itself; asked for meanwhile, it answers at once that it needs the owner's own")
    func ownMicrophone() async throws {
        let dictation = try await DictationRig.make(["OnlySky, \(Self.onClap)", "Fine dettatura."], switchOn: false, keepsAlerts: true)
        await dictation.rig.harness.run("inizia a dettare")
        #expect(dictation.isOn && dictation.session.isContinuousListening)
        await dictation.rig.hear(0)
        #expect(await eventually { dictation.rig.events.told.last == Messages.soundAlertNeedsListening })
        #expect(dictation.session.alerts.isEmpty)
        await dictation.rig.hear(1)
        #expect(await eventually { dictation.session.continuousListeningStatus == .off })
        #expect(!dictation.rig.events.told.contains(Self.unheard))
    }
}
