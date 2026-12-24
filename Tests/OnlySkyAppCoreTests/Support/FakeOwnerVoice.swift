// Kit's side of «who is speaking», for the app's tests: no model, no microphone, no network, no voice.
import Foundation
import OnlySkyKit
@testable import OnlySkyAppCore

struct FakeDownloadError: Error, LocalizedError {
    var errorDescription: String? { "La connessione a Internet è assente." }
}

@MainActor
final class FakeOwnerVoice: OwnerVoiceDriving {
    var voiceState = OwnerVoiceState()
    /// Every call, in order: «restore», «on», «off», «download», «forget», «begin», «end».
    var log: [String] = []
    /// The voice file or the model is gone: «Ascolta solo me» cannot be turned on.
    var refusesOnlyOwner = false
    /// Where Kit's events go.
    var emit: (SessionEvent) -> Void = { _ in }

    init(_ state: OwnerVoiceState = OwnerVoiceState()) {
        voiceState = state
    }

    func count(_ call: String) -> Int { log.filter { $0 == call }.count }

    func setOnlyOwner(_ on: Bool, restoring: Bool) -> Bool {
        log.append(on ? (restoring ? "restore" : "on") : "off")
        // Put back at launch it is on whatever is missing.
        voiceState.onlyOwner = on && (restoring || !refusesOnlyOwner)
        emit(.voiceState(voiceState))
        return !on || restoring || !refusesOnlyOwner
    }

    // MARK: The download

    private(set) var progress: (@Sendable (Double) -> Void)?
    private var downloads: [CheckedContinuation<Void, Error>] = []

    func downloadVoiceModel(progress: @escaping @Sendable (Double) -> Void) async throws {
        log.append("download")
        self.progress = progress
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { downloads.append($0) }
        } onCancel: {
            Task { @MainActor in self.finishDownload(CancellationError()) }
        }
    }

    func finishDownload(_ error: Error? = nil) {
        guard !downloads.isEmpty else { return }
        let download = downloads.removeFirst()
        if let error {
            download.resume(throwing: error)
        } else {
            voiceState.isModelOnDisk = true
            download.resume()
        }
    }

    // MARK: Forgetting

    var forgetError: Error?

    func forgetVoice() throws {
        log.append("forget")
        if let forgetError { throw forgetError }
        voiceState.isVoiceLearned = false
        voiceState.onlyOwner = false
    }

    // MARK: Learning

    private(set) var enrolment: AsyncStream<VoiceEnrolmentEvent>.Continuation?
    /// `endVoiceEnrolment` takes its time until `releaseEnd()`.
    var holdsEnd = false
    private var heldEnds: [CheckedContinuation<Void, Never>] = []

    func beginVoiceEnrolment() -> AsyncStream<VoiceEnrolmentEvent> {
        log.append("begin")
        let (stream, continuation) = AsyncStream.makeStream(of: VoiceEnrolmentEvent.self)
        enrolment = continuation
        return stream
    }

    func endVoiceEnrolment() async {
        if holdsEnd { await withCheckedContinuation { heldEnds.append($0) } }
        log.append("end")
        enrolment?.finish()
    }

    func releaseEnd() {
        holdsEnd = false
        heldEnds.forEach { $0.resume() }
        heldEnds = []
    }
}
