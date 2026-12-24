// OnlySkyAppCore — who may command: «Ascolta solo me», the recogniser's download, forgetting the voice.
//
// • The state is Kit's (`OwnerVoiceState`), never a second copy of it: Settings and the menu show what the session last said
//   (`SessionEvent.voiceState`, or its `voiceState` when a window or the menu opens).
// • «Ascolta solo me» is remembered between launches from that same state, and given back to every new session before it
//   listens (`sessionBuilt`). If the voice or the recogniser is gone Kit refuses, says so once, and it is remembered no more:
//   the owner is never locked out. Turning it off works in every state.
// • The recogniser (about 29 MB) is downloaded by `startDownload()` only, and only the button in Settings calls it.
// • No voice, no print of it and no spoken words pass through here: a yes or no is all that is kept.
import Combine
import Foundation
import OnlySkyKit

/// What the app needs from Kit's session about the owner's voice (`Session+Speaker`).
@MainActor
public protocol OwnerVoiceDriving: AnyObject {
    var voiceState: OwnerVoiceState { get }
    /// False when it could not be turned on (Kit says why on the bar). `restoring`: the remembered choice, given back.
    @discardableResult func setOnlyOwner(_ on: Bool, restoring: Bool) -> Bool
    func downloadVoiceModel(progress: @escaping @Sendable (Double) -> Void) async throws
    func forgetVoice() throws
    func beginVoiceEnrolment() -> AsyncStream<VoiceEnrolmentEvent>
    func endVoiceEnrolment() async
}

@MainActor
public final class OwnerVoiceModel: ObservableObject {
    public enum Download: Equatable, Sendable {
        case idle
        case running(percent: Int)
        /// One plain line: what went wrong and what to do.
        case failed(String)
    }

    @Published public private(set) var state = OwnerVoiceState()
    @Published public private(set) var download: Download = .idle
    /// Forgetting the voice failed: one plain line.
    @Published public private(set) var problem: String?
    /// Kit's description of the download: what, how big, from where.
    public var downloadDescription: String { describeDownload() }
    private let describeDownload: () -> String

    /// It can be turned on with a voice learned and its recogniser there; off, always.
    public var canSwitchOnlyOwner: Bool { state.onlyOwner || (state.isVoiceLearned && state.isModelOnDisk) }

    private let store: PreferenceStoring
    private let session: @MainActor () -> OwnerVoiceDriving?
    private var downloadToken = 0
    private var downloadTask: Task<Void, Never>?

    /// `session`: the current session (the coordinator's), if any.
    public init(
        store: PreferenceStoring, downloadDescription: @autoclosure @escaping () -> String,
        session: @escaping @MainActor () -> OwnerVoiceDriving?
    ) {
        self.store = store
        describeDownload = downloadDescription
        self.session = session
    }

    // MARK: Kit's state

    /// Kit's report (`SessionEvent.voiceState`): shown, and «Ascolta solo me» remembered.
    public func apply(_ reported: OwnerVoiceState) {
        if state != reported { state = reported }
        if remembered != reported.onlyOwner { store.set(reported.onlyOwner, forKey: PreferenceKey.onlyOwner) }
    }

    /// The files may have changed (Settings or the menu open). Only shown: what is remembered changes with Kit's own word.
    public func refresh() {
        guard let now = session()?.voiceState, now != state else { return }
        state = now
    }

    /// A new session, not listening yet: it gets the remembered choice.
    public func sessionBuilt(_ session: OwnerVoiceDriving) {
        guard remembered else {
            state = session.voiceState
            return
        }
        session.setOnlyOwner(true, restoring: true)
        apply(session.voiceState)
    }

    /// The session is about to be replaced: a choice made by voice whose event is still on its way is not lost.
    public func sessionEnding(_ session: OwnerVoiceDriving) {
        apply(session.voiceState)
    }

    private var remembered: Bool { store.object(forKey: PreferenceKey.onlyOwner) as? Bool ?? false }

    // MARK: Owner actions (each from a genuine click)

    public func setOnlyOwner(_ on: Bool) {
        guard let session = session() else {
            // Nobody to ask: on needs a voice, off is off.
            if !on {
                var next = state
                next.onlyOwner = false
                apply(next)
            }
            return
        }
        session.setOnlyOwner(on, restoring: false)
        apply(session.voiceState)
    }

    /// «Scarica il riconoscitore» / «Riprova»: the only place it is downloaded.
    public func startDownload() {
        if case .running = download { return }
        guard let session = session() else {
            download = .failed(OwnerVoiceTexts.noSession)
            return
        }
        refresh()
        guard !state.isModelOnDisk else {
            download = .idle
            return
        }
        download = .running(percent: 0)
        downloadToken += 1
        let token = downloadToken
        let previous = downloadTask
        downloadTask = Task { @MainActor [weak self] in
            // One stopped a moment ago ends first.
            await previous?.value
            guard let self, downloadToken == token else { return }
            let percent = GrowingPercent { value in
                Task { @MainActor in self.downloadReached(value, token: token) }
            }
            do {
                try await session.downloadVoiceModel { percent.report($0) }
                downloadEnded(nil, token: token)
            } catch is CancellationError {
                downloadEnded(OwnerVoiceTexts.downloadInterrupted, token: token)
            } catch {
                downloadEnded(OwnerVoiceTexts.downloadFailed(Self.message(of: error)), token: token)
            }
        }
    }

    /// «Annulla»: nothing it still says counts.
    public func cancelDownload() {
        guard case .running = download else { return }
        downloadToken += 1
        downloadTask?.cancel()
        download = .idle
    }

    /// «Dimentica la mia voce», already asked.
    public func forget() {
        guard let session = session() else {
            problem = OwnerVoiceTexts.noSession
            return
        }
        do {
            try session.forgetVoice()
            problem = nil
        } catch {
            problem = OwnerVoiceTexts.forgetFailed(Self.message(of: error))
        }
        apply(session.voiceState)
    }

    // MARK: Private

    private func downloadReached(_ percent: Int, token: Int) {
        guard token == downloadToken, case .running(let shown) = download, percent > shown else { return }
        download = .running(percent: percent)
    }

    private func downloadEnded(_ failure: String?, token: Int) {
        // The session may be another one by now; the recogniser on disk is the same.
        refresh()
        guard token == downloadToken else { return }
        download = failure.map(Download.failed) ?? .idle
    }

    private static func message(of error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? (error as NSError).localizedDescription
    }
}

/// Fractions 0…1 from any thread, passed on as whole percents and only when they grow.
private final class GrowingPercent: @unchecked Sendable {
    private let lock = NSLock()
    private var last = 0
    private let onGrowth: @Sendable (Int) -> Void

    init(_ onGrowth: @escaping @Sendable (Int) -> Void) {
        self.onGrowth = onGrowth
    }

    func report(_ fraction: Double) {
        guard fraction.isFinite else { return }
        let percent = Int(min(1, max(0, fraction)) * 100)
        let grew = lock.withLock {
            guard percent > last else { return false }
            last = percent
            return true
        }
        if grew { onGrowth(percent) }
    }
}
