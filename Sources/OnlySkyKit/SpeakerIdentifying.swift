// OnlySkyKit — who is speaking: what a session needs from the voice recogniser, and the live one.
//
// `SpeakerIdentifying` is the seam: the session asks it whose voice a finished sentence is, and lets it learn, keep and
// forget the owner's voice. `VoiceIdentifier` is the real one, on Speech's `SpeakerRecognizer` and `VoiceprintStore`.
// Building it reads and loads nothing: the voice's file is read when the session first asks, the model is loaded by
// `prepare()` and downloaded by `downloadModel(progress:)` alone, on the owner's click.
//
// Privacy: audio and prints go through memory only; the owner's print is written in the one file of the store. Nothing here
// logs, and no error says anything about a voice. How like the owner's a sentence is, and its seconds of speech, are two numbers
// that may be journaled (`JournalDetails.speakerScore`): no voice can be made again from them.
import Foundation
import OnlySkyContract
import OnlySkySpeech

/// Whose voice one sentence is, with its print for comparing it to the other voices of the last minute (in memory only).
public struct HeardVoice: Sendable {
    /// Against the voice learned.
    public let verdict: SpeakerVerdict
    public let print: Voiceprint
    /// The speech in the sentence, pauses left out (`SpokenAudio.seconds`).
    public let speechSeconds: Double
    /// How like the voice learned it is, from -1 to 1 (`OwnerVoice.similarity(of:)`), for the journal; nil when not known.
    public let similarity: Float?

    public init(verdict: SpeakerVerdict, print: Voiceprint, speechSeconds: Double, similarity: Float? = nil) {
        self.verdict = verdict
        self.print = print
        self.speechSeconds = speechSeconds
        self.similarity = similarity
    }
}

/// Tells the owner's voice from the others (`SessionDependencies.speakerIdentifier`).
public protocol SpeakerIdentifying: Sendable {
    /// The model is on disk. Checks files only.
    var isModelOnDisk: Bool { get }
    /// The model is loaded: `identify` and `enrolmentSentence` answer.
    var isReady: Bool { get }
    /// A voice was learned, and its file is still there.
    var isVoiceLearned: Bool { get }
    /// Loads the model from disk. Never downloads.
    func prepare() async throws
    /// The only download, on the owner's explicit click; loads the model too. `progress`: 0 to 1, from any thread. Cancelling
    /// the caller stops it.
    func downloadModel(progress: @escaping @Sendable (Double) -> Void) async throws
    /// Whose voice said `segment`. Throws `SpeakerRecognizerError.tooLittleSpeech` or `.noVoiceFound` when it cannot be told.
    func identify(_ segment: SpeechSegment) async throws -> HeardVoice
    /// `segment` as a sentence to learn the owner's voice from.
    func enrolmentSentence(of segment: SpeechSegment) async throws -> EnrolmentSentence
    /// Keeps `voice` as the owner's, in place of the one learned before.
    func saveVoice(_ voice: OwnerVoice) throws
    /// Deletes the voice learned. Fine when there is none.
    func forgetVoice() throws
}

/// The live `SpeakerIdentifying`. One for the whole process (`LiveComposition.speakerIdentifier`): the model is loaded once,
/// whatever becomes of the session.
public final class VoiceIdentifier: SpeakerIdentifying {
    private let recognizer: SpeakerRecognizer
    private let store: VoiceprintStore
    private let modelOnDisk: @Sendable () -> Bool
    /// What the file held when it was last read; nil: not read yet, or gone since.
    private let read = LockedState<OwnerVoice??>(nil)

    public convenience init(store: VoiceprintStore) {
        self.init(store: store, recognizer: SpeakerRecognizer(), modelOnDisk: { SpeakerRecognizer.isModelCached })
    }

    init(store: VoiceprintStore, recognizer: SpeakerRecognizer, modelOnDisk: @escaping @Sendable () -> Bool) {
        self.store = store
        self.recognizer = recognizer
        self.modelOnDisk = modelOnDisk
    }

    public var isModelOnDisk: Bool { modelOnDisk() }
    public var isReady: Bool { recognizer.isPrepared }
    public var isVoiceLearned: Bool { ownerVoice != nil }

    public func prepare() async throws {
        try await recognizer.prepare()
    }

    public func downloadModel(progress: @escaping @Sendable (Double) -> Void) async throws {
        try await recognizer.downloadModel(progress: progress)
    }

    public func identify(_ segment: SpeechSegment) async throws -> HeardVoice {
        // Forgotten a moment ago: nobody can be told.
        guard let owner = ownerVoice else { throw SpeakerRecognizerError.noVoiceFound }
        let speech = SpokenAudio(segment)
        let print = try await recognizer.voiceprint(of: speech.samples)
        return HeardVoice(
            verdict: owner.classify(print, speechSeconds: speech.seconds), print: print, speechSeconds: speech.seconds,
            similarity: owner.similarity(of: print)
        )
    }

    public func enrolmentSentence(of segment: SpeechSegment) async throws -> EnrolmentSentence {
        try await recognizer.enrolmentSentence(of: SpokenAudio(segment))
    }

    public func saveVoice(_ voice: OwnerVoice) throws {
        try store.save(voice)
        read.withLock { $0 = .some(voice) }
    }

    public func forgetVoice() throws {
        try store.delete()
        read.withLock { $0 = nil }
    }

    /// Read once, and again when the file comes back after it was gone.
    private var ownerVoice: OwnerVoice? {
        let isThere = FileManager.default.fileExists(atPath: store.url.path)
        return read.withLock { known in
            guard isThere else {
                known = nil
                return nil
            }
            if let known { return known }
            let voice = store.load()
            known = .some(voice)
            return voice
        }
    }
}
