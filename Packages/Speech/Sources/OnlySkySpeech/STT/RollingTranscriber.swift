import Foundation
import OnlySkyContract
import Synchronization

/// Live partial transcripts for one utterance, by re-decoding the whole utterance buffer on a timer.
///
/// Feed microphone audio with `append(_:)` (16 kHz mono Float32). Every `intervalMs`, if new audio arrived
/// since the last decode and no decode is in flight, the whole buffer is transcribed again and the result is
/// yielded on `partials` with `isFinal == false`, unless it equals the previous partial. Decodes never
/// overlap: a tick that finds one in flight is skipped. `finish()` ends the utterance.
///
/// The buffer keeps at most the most recent 30 s. Errors from partial decodes are logged and skipped (the
/// next tick retries); an error from the final decode is thrown by `finish()`.
///
/// Thread-safe: `append` can be called from the audio thread while another task awaits `finish()`.
/// `partials` supports a single consumer. Create one instance per utterance.
public final class RollingTranscriber: Sendable {
    typealias Sleeper = @Sendable (_ milliseconds: Int) async throws -> Void

    /// 30 s at 16 kHz.
    static let maxBufferedSamples = 30 * 16_000

    private struct State {
        var buffer: [Float] = []
        var hasNewAudio = false
        var inFlight: Task<Void, Never>?
        var lastPartialText = ""
        var finished = false
        var partialErrorLogged = false
        /// The single final decode, shared by every `finish()` and `finishChecked()` call.
        var final: Task<CheckedTranscript, Error>?
    }

    private let transcriber: SpeechTranscribing
    private let state = Mutex(State())
    private let timer = Mutex<Task<Void, Never>?>(nil)
    private let stream: AsyncStream<Transcript>
    private let continuation: AsyncStream<Transcript>.Continuation

    /// - Parameters:
    ///   - transcriber: the engine, usually a prepared `ParakeetTranscriber`.
    ///   - intervalMs: how often to re-decode while audio keeps arriving.
    public convenience init(transcriber: SpeechTranscribing, intervalMs: Int = 250) {
        self.init(transcriber: transcriber, intervalMs: intervalMs) { milliseconds in
            try await Task.sleep(for: .milliseconds(milliseconds))
        }
    }

    /// `sleep == nil` disables the timer: ticks happen only through `tick()` (tests).
    init(transcriber: SpeechTranscribing, intervalMs: Int, sleep: Sleeper?) {
        self.transcriber = transcriber
        (stream, continuation) = AsyncStream.makeStream(of: Transcript.self, bufferingPolicy: .unbounded)
        guard let sleep else { return }
        let interval = max(1, intervalMs)
        let loop = Task { [weak self] in
            while !Task.isCancelled {
                do { try await sleep(interval) } catch { return }
                guard let self, !self.isFinished else { return }
                self.tick()
            }
        }
        timer.withLock { $0 = loop }
    }

    deinit {
        timer.withLock { $0?.cancel() }
        continuation.finish()
    }

    /// Partial transcripts (`isFinal == false`), finished by `finish()`.
    public var partials: AsyncStream<Transcript> { stream }

    /// Adds audio to the current utterance. Ignored after `finish()`.
    public func append(_ samples: [Float]) {
        guard !samples.isEmpty else { return }
        state.withLock { state in
            guard !state.finished else { return }
            state.buffer.append(contentsOf: samples)
            let overflow = state.buffer.count - Self.maxBufferedSamples
            if overflow > 0 { state.buffer.removeFirst(overflow) }
            state.hasNewAudio = true
        }
    }

    /// Waits for any in-flight decode, decodes the whole buffer once more and returns it with
    /// `isFinal == true`. Finishes `partials`; nothing further is yielded there. Repeated or concurrent
    /// calls share that one final decode and get its result (or its error) without decoding again.
    public func finish() async throws -> Transcript {
        try await finishChecked().transcript
    }

    /// Like `finish()`, plus the wrong-script check: when the transcriber is `ScriptCheckedTranscribing`
    /// (Parakeet), the original text and the mismatch flag; otherwise the transcript with no mismatch.
    /// Shares the same single final decode as `finish()`.
    public func finishChecked() async throws -> CheckedTranscript {
        let final = state.withLock { state -> Task<CheckedTranscript, Error> in
            if let final = state.final { return final }
            state.finished = true
            let inFlight = state.inFlight
            let samples = state.buffer
            let final = Task { [transcriber] () throws -> CheckedTranscript in
                await inFlight?.value
                guard !samples.isEmpty else {
                    return CheckedTranscript(
                        transcript: Transcript(text: "", language: nil, isFinal: true), originalText: "",
                        scriptMismatch: false)
                }
                do {
                    return try await Self.decode(samples, transcriber)
                } catch SpeechModelError.replaced where !Task.isCancelled {
                    // Cut by a restart of the recogniser: the new one reads it.
                    return try await Self.decode(samples, transcriber)
                }
            }
            state.final = final
            return final
        }
        timer.withLock { $0?.cancel() }
        continuation.finish()
        return try await final.value
    }

    private static func decode(_ samples: [Float], _ transcriber: any SpeechTranscribing) async throws -> CheckedTranscript {
        if let checking = transcriber as? ScriptCheckedTranscribing {
            let checked = try await checking.transcribeChecked(samples: samples)
            let transcript = checked.transcript
            return CheckedTranscript(
                transcript: Transcript(text: transcript.text, language: transcript.language, isFinal: true),
                originalText: checked.originalText, scriptMismatch: checked.scriptMismatch, confidence: checked.confidence)
        }
        let result = try await transcriber.transcribe(samples: samples)
        return CheckedTranscript(
            transcript: Transcript(text: result.text, language: result.language, isFinal: true),
            originalText: result.text, scriptMismatch: false)
    }

    /// Nobody waits for `finish()` any more: its decode is not started, or not a second time.
    public func giveUp() {
        state.withLock { $0.final }?.cancel()
    }

    var isFinished: Bool { state.withLock { $0.finished } }

    /// One timer step: starts a decode of the whole buffer if new audio arrived and none is in flight.
    /// Returns the started decode, or `nil` if the tick was skipped.
    @discardableResult
    func tick() -> Task<Void, Never>? {
        state.withLock { state -> Task<Void, Never>? in
            guard !state.finished, state.hasNewAudio, state.inFlight == nil else { return nil }
            state.hasNewAudio = false
            let samples = state.buffer
            // The task cannot touch `state` before this closure releases the lock, so `inFlight` is set
            // before `partialDecoded` can clear it.
            let decode = Task { [transcriber] in
                do {
                    if let yielding = transcriber as? any PartialTranscribing {
                        self.partialDecoded(try await yielding.transcribePartial(samples: samples).checked.transcript)
                    } else {
                        self.partialDecoded(try await transcriber.transcribe(samples: samples))
                    }
                } catch {
                    self.partialFailed(error)
                }
            }
            state.inFlight = decode
            return decode
        }
    }

    /// A failed partial is skipped (the next tick retries). Logged once per utterance at error level, then at
    /// debug level, so an unprepared model does not flood the log every interval.
    private func partialFailed(_ error: Error) {
        let first = state.withLock { state -> Bool in
            state.inFlight = nil
            // A final of somebody else's went before it: nothing is wrong.
            if error is CancellationError { return false }
            defer { state.partialErrorLogged = true }
            return !state.partialErrorLogged
        }
        let kind = String(reflecting: type(of: error))
        if first {
            speechLog.error(
                "Partial decode failed (\(kind, privacy: .public)): \(String(describing: error), privacy: .private)")
        } else {
            speechLog.debug("Partial decode failed again (\(kind, privacy: .public))")
        }
    }

    private func partialDecoded(_ result: Transcript) {
        state.withLock { state in
            state.inFlight = nil
            guard !state.finished else { return }
            let text = result.text
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, text != state.lastPartialText
            else { return }
            state.lastPartialText = text
            continuation.yield(Transcript(text: text, language: result.language, isFinal: false))
        }
    }
}
