/// A speech component backed by on-device models.
///
/// `prepare()` is the only place model weights are downloaded (first run only, hundreds of MB from
/// Hugging Face via FluidAudio) and loaded into Core ML. It is idempotent and safe to call concurrently;
/// call it once at launch, off the critical path. A failed `prepare()` can be retried.
///
/// No other call ever downloads or loads a model. Until `prepare()` has succeeded, `ParakeetTranscriber`,
/// `AppleTranscriber` (which never downloads, not even in `prepare()`) and `SileroVAD` throw
/// `SpeechModelError.notPrepared`, and `KokoroSpeaker` speaks with the system voice. The one exception is
/// `SpeakerRecognizer`: its `prepare()` never downloads, only its `downloadModel(progress:)` does.
public protocol SpeechPreparing: Sendable {
    func prepare() async throws
    /// `true` once `prepare()` has completed successfully.
    var isPrepared: Bool { get }
}

/// A recogniser that can be replaced while the app runs, for one that hangs or keeps failing.
public protocol SpeechRestarting: Sendable {
    /// Puts a freshly loaded recogniser in the place of the one in use: the decodes in that one, running or waiting, end with
    /// `SpeechModelError.replaced`, the next ones go to the new one. Never downloads. If it throws, the one in use stays. Concurrent calls
    /// share one restart.
    func restart() async throws
}

public enum SpeechModelError: Error, Equatable {
    /// The component's models are not loaded: call (and await) `prepare()` first.
    case notPrepared
    /// The recogniser was replaced (`SpeechRestarting`) before this decode ended.
    case replaced
}
