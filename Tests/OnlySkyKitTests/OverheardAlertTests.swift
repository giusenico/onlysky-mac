// The line of an alert may hold a name or a message: with written replies it is not read aloud when somebody else has just been heard
// (`Session.isOverheard`). It is written all the same.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import OnlySkySpeech
import Testing
@testable import OnlySkyKit

@Suite("An alert with somebody else in the room")
struct OverheardAlertTests {
    private let line = "Promemoria: rispondere a Giulia."

    /// A reminder goes off `seconds` after somebody says `said`. Was it read aloud?
    private func isRead(_ said: String, by voice: FakeVoices.Voice? = nil, seconds: Double, spokenReplies: Bool = false) async throws -> Bool {
        let rig = try await ListeningRig.make(
            [said], mode: .act, reader: FakeReader(PlannerSample.snapshot()), escalation: testEscalation(FakePlanner([]), runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            spokenReplies: spokenReplies, capturer: FakeCapturer(frame: PlannerSample.frame), voices: voice.map { FakeVoices([$0]) }, wiring: AlertDesk().wiring(), tuning: AlertDesk.quick
        )
        await rig.harness.ask("ricordami fra dieci minuti di rispondere a Giulia")
        rig.harness.advance(seconds: 600 - seconds)
        #expect(rig.session.alerts.count == 1)
        await rig.hear(0)
        rig.harness.advance(seconds: seconds + 1)
        #expect(await eventually { rig.events.told.last == line })
        let isSpeaking = rig.session.shared.withLock { $0.alerts.voices > 0 }
        return isSpeaking || rig.harness.speaker.spoken.contains(line)
    }

    @Test("Whatever it was, and whoever said it: for a while the alert is only written", arguments: ["ok", "domani"])
    func justHeard(_ said: String) async throws {
        #expect(try await !isRead(said, seconds: 10))
        #expect(try await isRead(said, seconds: 40))
    }

    @Test("The owner's own voice is no company; one that is not theirs, or cannot be told, is")
    func voices() async throws {
        #expect(try await isRead("ok", by: .owner, seconds: 10))
        #expect(try await !isRead("ok", by: .other(1), seconds: 10))
        #expect(try await !isRead("ok", by: .unsure(leansToOwner: false), seconds: 10))
        // What they ask of OnlySky is done, and they are there all the same.
        #expect(try await !isRead("che avvisi ho?", by: .other(1), seconds: 10))
    }

    @Test("Who has the replies read aloud has this one too")
    func spoken() async throws {
        #expect(try await isRead("ok", seconds: 10, spokenReplies: true))
    }
}
