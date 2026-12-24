// The owner's choice of continuous listening across Kit and the app: the real `Session` and the app's switch (`ContinuousListeningModel`)
// joined as the app joins them, over a listener fed by hand. Each side had its own tests; what the kill switch means is said by both.
import Foundation
import OnlySkyAppCore
import OnlySkyPlatform
import OnlySkySpeech
import Testing
@testable import OnlySkyKit

/// The app's switch on a Kit session, fed with its events in order.
@MainActor
private final class JoinedListening {
    private final class Switch: ContinuousListeningDriving {
        let session: Session
        init(_ session: Session) { self.session = session }
        func setContinuousListening(_ on: Bool) async throws { try await session.setContinuousListening(on) }
    }

    private final class ModelOnDisk: ListeningModelPreparing {
        let isModelOnDisk = true
        let downloadDescription = ""
        func prepare() async throws {}
    }

    /// Nothing scheduled ever comes due.
    private final class NoTime: Scheduling {
        let now = Date(timeIntervalSince1970: 1_000_000)
        func schedule(after delay: TimeInterval, _ action: @escaping @MainActor () -> Void) -> ScheduledWork { ScheduledWork {} }
    }

    private(set) var harness: Harness
    let listener = FakeListener()
    private(set) var model: ContinuousListeningModel!
    private var current: Switch
    private var pump: Task<Void, Never>?
    /// The statuses the switch went through.
    private(set) var reported: [ContinuousListeningStatus] = []
    /// The lines of the session there now.
    private(set) var notices: [String] = []

    init(heldSleeps: HeldSleeps? = nil) throws {
        harness = Harness(collectsEvents: false, continuousListener: listener, heldSleeps: heldSleeps)
        current = Switch(harness.session)
        let store = InMemoryPreferences()
        store.set(true, forKey: PreferenceKey.continuousListeningExplainedNow)
        model = ContinuousListeningModel(
            store: store, preparer: ModelOnDisk(), scheduler: NoTime(), session: { [weak self] in self?.current }
        )
        try begin()
    }

    /// A settings change: a new session takes the place of this one, whose last events nobody reads (`SessionCoordinator`).
    func rebuild() throws {
        pump?.cancel()
        harness.session.stop()
        notices = []
        harness = Harness(collectsEvents: false, continuousListener: listener)
        current = Switch(harness.session)
        model.sessionBuilt()
        try begin()
    }

    private func begin() throws {
        let events = harness.session.events
        pump = Task { [weak self] in
            for await event in events {
                guard let self, !Task.isCancelled else { return }
                if case .continuousListening(let status) = event {
                    reported.append(status)
                    model.apply(ListeningSwitchStatus(status))
                }
                if case .voiceNotice(let text) = event { notices.append(text) }
                if case .killSwitch = event { model.killSwitch() }
                if case .voice(let voice) = event { model.voiceChanged(voice) }
            }
        }
        try harness.session.start()
    }

    func waitUntil(_ condition: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + .seconds(3)
        while ContinuousClock.now < deadline {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(2))
        }
        return condition()
    }
}

@Suite("The owner's choice of listening, in Kit and in the app")
@MainActor
struct ListeningChoiceTests {
    private func listening(heldSleeps: HeldSleeps? = nil) async throws -> JoinedListening {
        let joined = try JoinedListening(heldSleeps: heldSleeps)
        #expect(await joined.waitUntil { joined.harness.session.voiceStatus == .ready })
        joined.model.requestOn()
        #expect(await joined.waitUntil { joined.reported.last == .on && joined.model.status == .on })
        return joined
    }

    @Test("Double Esc while the microphone is coming back: off in both, and a rebuilt session does not switch it on")
    func killSwitchWhileComingBack() async throws {
        // The first try fails at once; the second wait lasts.
        let joined = try await listening(heldSleeps: HeldSleeps(atLeast: 700))
        joined.listener.startError.withLock { $0 = PlatformError.audioUnavailable("nessun microfono") }
        joined.listener.endOnItsOwn()
        #expect(await joined.waitUntil { joined.model.status == .starting })
        joined.harness.input.send(.doubleEscape)
        #expect(await joined.waitUntil { joined.reported.last == .off })
        #expect(joined.model.status == .off)
        #expect(!joined.model.isChecked)

        joined.listener.startError.withLock { $0 = nil }
        let before = joined.listener.calls.filter { $0 == .start }.count
        try joined.rebuild()
        #expect(await joined.waitUntil { joined.harness.session.voiceStatus == .ready })
        await joined.harness.session.listenerCalls.enqueue {}.value
        #expect(joined.listener.calls.filter { $0 == .start }.count == before)
        #expect(joined.model.status == .off)
        #expect(!joined.harness.session.isContinuousListening)
    }

    @Test("The settings change while the microphone is gone: the choice stays, and the new session listens once it is back")
    func rebuiltWithoutMicrophone() async throws {
        let joined = try await listening()
        joined.listener.startError.withLock { $0 = PlatformError.audioUnavailable("nessun microfono") }
        joined.listener.endOnItsOwn()
        #expect(await joined.waitUntil { joined.model.status == .starting })
        try joined.rebuild()
        #expect(await joined.waitUntil { joined.notices.last == Messages.listeningLost })
        #expect(joined.model.status == .starting && joined.model.isChecked)
        #expect(await joined.harness.waitsToTryAgain())
        joined.listener.startError.withLock { $0 = nil }
        joined.harness.advance(seconds: 30)
        #expect(await joined.waitUntil { joined.listener.isStarted })
        joined.harness.advance(seconds: 6)
        #expect(await joined.waitUntil { joined.model.status == .on })
        #expect(joined.harness.session.isContinuousListening)
    }

    @Test("Double Esc before a rebuilt session's voice is ready: listening does not come on when it is")
    func killSwitchWhileTheVoiceLoads() async throws {
        let joined = try await listening()
        // The new session is there, its voice not reported yet.
        try joined.rebuild()
        #expect(joined.model.status == .starting)
        joined.harness.input.send(.doubleEscape)
        #expect(await joined.waitUntil { joined.model.status == .off })
        #expect(await joined.waitUntil { joined.harness.session.voiceStatus == .ready })
        await joined.harness.session.listenerCalls.enqueue {}.value
        #expect(!joined.harness.session.isContinuousListening)
    }
}
