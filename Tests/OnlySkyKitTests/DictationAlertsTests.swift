// What a dictation does not let in: an alert that would act in its field, a voice over the words being said.
import Foundation
import OnlySkyContract
import OnlySkyCore
import Testing
@testable import OnlySkyKit

@Suite("Dictation — alerts and background tasks meanwhile")
struct DictationAlertsTests {
    private func begun(
        _ texts: [String], at index: Int, writer: DictationWriter, listener: FakeListener = FakeListener(), spokenReplies: Bool = false,
        wiring: @escaping @Sendable (inout SessionDependencies) -> Void = { _ in }, tuning: @escaping @Sendable (inout SessionTiming) -> Void = AlertDesk.quick,
        before: (ListeningRig) async throws -> Void = { _ in }
    ) async throws -> ListeningRig {
        let rig = try await ListeningRig.make(
            texts, judge: FakeJudge([.forAssistant]), mode: .act, actor: writer.actor,
            escalation: testEscalation(FakePlanner([]), runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())), listener: listener, spokenReplies: spokenReplies,
            wiring: {
                wiring(&$0)
                $0.ui = writer
            }, tuning: tuning
        )
        try await before(rig)
        #expect(await rig.hearTurn(index))
        #expect(await eventually { rig.session.isDictating })
        return rig
    }

    @Test("An alert that acts waits for the end of the dictation")
    func dueMeanwhile() async throws {
        let desk = AlertDesk(), writer = DictationWriter(.init())
        let rig = try await begun(["quando si chiude mail apri Safari", "Inizia a dettare", "Ciao Marco.", "Fine dettatura."], at: 1, writer: writer, wiring: desk.wiring(), before: { rig in
            await rig.hear(0)
            #expect(await eventually { rig.session.alerts.count == 1 })
        })
        await rig.hear(2)
        #expect(await eventually { writer.text == "Ciao Marco." })
        desk.quit(AlertDesk.mail)
        #expect(await eventually { rig.session.shared.withLock { $0.alerts.due.count == 1 } })
        // Whole rounds go by.
        #expect(await desk.looksAgain(\.lockLooks))
        #expect(!writer.actor.performed.contains(.open(app: "Safari")) && rig.session.isDictating)
        await rig.hear(3)
        #expect(await eventually { writer.actor.performed.contains(.open(app: "Safari")) })
    }

    @Test("A task that ends is written, not said over the words being dictated")
    func taskEnds() async throws {
        let rig = try await begun(["Inizia a dettare", "Ciao Marco."], at: 0, writer: DictationWriter(.init()), spokenReplies: true)
        #expect(await rig.sayPartial("e poi ti volevo dire", segment: 1))
        let (calls, spoken) = (rig.listener.calls.count, rig.harness.speaker.spoken)
        rig.session.announceBackground("Ho finito il riassunto.")
        #expect(await eventually { rig.events.spoken.contains("Ho finito il riassunto.") })
        #expect(rig.listener.calls.count == calls && rig.harness.speaker.spoken == spoken && rig.session.shared.withLock { $0.alerts.voices == 0 })
    }

    @Test("Nor over an open sentence that is nobody's dictation")
    func openSentence() async throws {
        let rig = try await ListeningRig.make(["Ciao."], judge: FakeJudge([.notForAssistant]), mode: .act, spokenReplies: true)
        #expect(await rig.sayPartial("e poi le ho detto", segment: 0))
        let calls = rig.listener.calls.count
        rig.session.announceBackground("Ho finito il riassunto.")
        #expect(rig.listener.calls.count == calls && rig.session.shared.withLock { $0.alerts.voices == 0 })
    }

    @Test("A timer between two dictated sentences is written, not said")
    func timer() async throws {
        let ring = RingDesk(), writer = DictationWriter(.init()), listener = FakeListener()
        let rig = try await begun(
            ["timer di dieci minuti", "Inizia a dettare", "Ciao Marco."], at: 1, writer: writer, listener: listener, wiring: ring.wiring(listener, speaks: true), tuning: RingDesk.quick,
            before: { rig in
                await rig.hear(0)
                #expect(await eventually { rig.session.alerts.count == 1 })
                rig.harness.advance(seconds: 590)
            }
        )
        await rig.hear(2)
        #expect(await eventually { writer.text == "Ciao Marco." })
        // Long after the last sentence, for a dictation.
        rig.harness.advance(seconds: 11)
        #expect(await eventually { rig.events.told.contains("Timer di 10 minuti finito.") })
        #expect(rig.session.shared.withLock { $0.alerts.voices == 0 } && rig.harness.speaker.spoken.isEmpty && rig.session.isDictating)
    }
}
