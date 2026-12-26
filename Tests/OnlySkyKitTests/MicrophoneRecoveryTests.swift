// The owner's wish to be heard outlives the microphone: after the quick tries the session keeps trying, quietly, about
// every 30 s and at once when the Mac wakes, is unlocked or changes input device. One line when the microphone is lost, one when it is
// back. Nothing tries after a switch-off, the kill switch or a missing permission.
import Foundation
import OnlySkyContract
import OnlySkyPlatform
import OnlySkySpeech
import Testing
@testable import OnlySkyKit

@Suite("The microphone is lost and comes back")
struct MicrophoneRecoveryTests {
    static let gone = PlatformError.audioUnavailable("nessun dispositivo di ingresso")
    static let quickTries = SessionTiming.live.listeningRetryMs.count

    /// Listening, then the microphone goes and none of the quick tries takes it back.
    private func lost(_ texts: [String] = [], hints: MicrophoneHints = MicrophoneHints()) async throws -> ListeningRig {
        let rig = try await ListeningRig.make(texts, mode: .act, hints: hints)
        rig.listener.startError.withLock { $0 = Self.gone }
        rig.listener.endOnItsOwn()
        #expect(await rig.events.waitUntil { _ in rig.events.voiceNotices == [Messages.listeningLost] })
        #expect(rig.starts == 1 + Self.quickTries)
        return rig
    }

    @Test("After the quick tries: one line, still on its way, one try every 30 s; back: one line, and on")
    func keepsTrying() async throws {
        let rig = try await lost(["apri Safari"])
        #expect(rig.events.listeningStatuses == [.starting, .on, .starting])
        for more in 1...3 {
            #expect(await rig.waitsToTryAgain())
            rig.harness.advance(seconds: 30)
            #expect(await eventually { rig.starts == 1 + Self.quickTries + more })
        }
        rig.listener.startError.withLock { $0 = nil }
        #expect(await rig.waitsToTryAgain())
        rig.harness.advance(seconds: 30)
        #expect(await eventually { rig.listener.isStarted })
        // Not said before it has lasted a moment.
        #expect(rig.events.voiceNotices == [Messages.listeningLost])
        rig.harness.advance(seconds: 6)
        #expect(await rig.events.waitUntil { _ in rig.events.voiceNotices == [Messages.listeningLost, Messages.listeningBack] })
        #expect(rig.events.listeningStatuses == [.starting, .on, .starting, .on])
        #expect(rig.session.isContinuousListening)
        #expect(await rig.hearTurn(0))
    }

    @Test("Wake, unlock or another input device: tried at once; a sentence heard is proof enough")
    func atOnceOnAHint() async throws {
        let hints = MicrophoneHints()
        let rig = try await lost(["apri Safari"], hints: hints)
        // A word that changes nothing: the quick tries again, and no second line.
        hints.send()
        #expect(await eventually { rig.starts == 1 + 2 * Self.quickTries + 1 })
        rig.listener.startError.withLock { $0 = nil }
        hints.send()
        #expect(await eventually { rig.listener.isStarted })
        #expect(await rig.hearTurn(0))
        #expect(rig.events.voiceNotices == [Messages.listeningLost, Messages.listeningBack])
        #expect(rig.events.listeningStatuses.last == .on)
        #expect(hints.readerCount == 0)
    }

    @Test("A capture that keeps ending at once: one line, not one for each try")
    func flappingIsQuiet() async throws {
        let hints = MicrophoneHints()
        let rig = try await lost(hints: hints)
        rig.listener.startError.withLock { $0 = nil }
        hints.send()
        for _ in 0..<(2 * Self.quickTries) {
            #expect(await eventually { rig.listener.isStarted })
            // The wait that has just ended may still read the hints: only the next one counts.
            rig.session.shared.withLock { $0.openMic.triesAgainSince = nil }
            rig.listener.endOnItsOwn()
            if rig.session.shared.withLock({ $0.openMic.retries }) == Self.quickTries {
                #expect(await rig.waitsToTryAgain())
                hints.send()
            }
        }
        #expect(await eventually { rig.listener.isStarted })
        #expect(rig.events.voiceNotices == [Messages.listeningLost])
        #expect(rig.events.listeningStatuses == [.starting, .on, .starting])
    }

    enum Off: CaseIterable { case owner, killSwitch, stop }

    @Test("Switched off, the kill switch or the session stopped while it is lost: nobody tries any more", arguments: Off.allCases)
    func offWhileLost(how: Off) async throws {
        let hints = MicrophoneHints()
        let rig = try await lost(hints: hints)
        rig.listener.startError.withLock { $0 = nil }
        switch how {
        case .owner: try await rig.session.setContinuousListening(false)
        case .killSwitch: rig.harness.input.send(.doubleEscape)
        case .stop: rig.session.stop()
        }
        #expect(await rig.events.waitUntil { _ in rig.events.listeningStatuses.last == .off })
        #expect(await eventually { hints.readerCount == 0 })
        rig.harness.advance(seconds: 60)
        await rig.session.listenerCalls.enqueue {}.value
        #expect(rig.starts == 1 + Self.quickTries)
        #expect(!rig.listener.isStarted)
    }

    @Test("The permission is gone: no more tries, and the reason is said")
    func permission() async throws {
        let hints = MicrophoneHints()
        let rig = try await ListeningRig.make([], hints: hints)
        let missing = PlatformError.permissionMissing(.microphone)
        rig.listener.startError.withLock { $0 = missing }
        rig.listener.endOnItsOwn()
        #expect(await rig.events.waitUntil { _ in rig.events.listeningStatuses.last == .failed(Messages.listeningEnded(missing)) })
        #expect(rig.starts == 2)
        #expect(rig.events.voiceNotices.isEmpty)
        #expect(await eventually { hints.readerCount == 0 })
    }

    @Test("A microphone that gives no sound at all: said once, nothing restarted, and listening goes on")
    func silent() async throws {
        let rig = try await ListeningRig.make(["apri Safari"], mode: .act)
        for _ in 0..<3 { rig.listener.isSilent() }
        #expect(await rig.events.waitUntil { _ in !rig.events.voiceNotices.isEmpty })
        #expect(rig.starts == 1 && rig.session.isContinuousListening)
        #expect(await rig.hearTurn(0))
        #expect(rig.events.voiceNotices == [Messages.microphoneSilent])
        // Switched off: what comes late says nothing.
        try await rig.session.setContinuousListening(false)
        rig.listener.isSilent()
        #expect(rig.events.voiceNotices.count == 1)
    }

    @Test("Switched on with no microphone there: said once, still wanted, and on as soon as there is one")
    func switchedOnWithout() async throws {
        let hints = MicrophoneHints()
        let rig = try await ListeningRig.make(["apri Safari"], mode: .act, switchOn: false, hints: hints)
        rig.listener.startError.withLock { $0 = Self.gone }
        await #expect(throws: ContinuousListeningWaiting.self) { try await rig.session.setContinuousListening(true) }
        #expect(await rig.events.waitUntil { _ in rig.events.voiceNotices == [Messages.listeningLost] })
        #expect(rig.events.listeningStatuses == [.starting])
        #expect(!rig.session.isContinuousListening)
        rig.listener.startError.withLock { $0 = nil }
        hints.send()
        #expect(await eventually { rig.listener.isStarted })
        #expect(await rig.hearTurn(0))
        #expect(rig.events.voiceNotices == [Messages.listeningLost, Messages.listeningBack])
    }

    @Test("Ended for good, or not started, while OnlySky speaks: the microphone is not left muted for the next time", arguments: [true, false])
    func mutedMeanwhile(wasOn: Bool) async throws {
        let speech = Latch()
        defer { speech.signal() }
        let rig = try await ListeningRig.make(["apri Safari"], mode: .act, switchOn: wasOn, onSleep: { if $0 == 333 { await speech.wait() } }, tuning: { $0.listeningUnmuteDelayMs = 333 })
        let missing = PlatformError.permissionMissing(.microphone)
        rig.listener.startError.withLock { $0 = missing }
        if wasOn {
            rig.session.say("Ho finito.")
            #expect(await eventually { rig.listener.calls.contains(.mute(true)) })
            rig.listener.endOnItsOwn()
        } else {
            rig.listener.onCall.withLock { $0 = { [session = rig.session] call in if call == .start { session.say("Ho finito.") } } }
            await #expect(throws: missing) { try await rig.session.setContinuousListening(true) }
            rig.listener.onCall.withLock { $0 = nil }
        }
        #expect(await rig.events.waitUntil { _ in if case .failed? = rig.events.listeningStatuses.last { true } else { false } })
        rig.listener.startError.withLock { $0 = nil }
        try await rig.session.setContinuousListening(true)
        await rig.session.listenerCalls.enqueue {}.value
        #expect(rig.listener.calls.last { if case .mute = $0 { true } else { false } } == .mute(false))
        #expect(await rig.hearTurn(0))
    }

    @Test("A session let go while it tries is not kept alive by that")
    func letGo() async throws {
        let hints = MicrophoneHints()
        weak var session: Session?
        do {
            let rig = try await lost(hints: hints)
            session = rig.session
            #expect(await eventually { hints.readerCount == 1 })
        }
        #expect(await eventually { session == nil })
    }
}

private extension ListeningRig {
    /// How many times the microphone was asked for.
    var starts: Int { listener.calls.filter { $0 == .start }.count }
}
