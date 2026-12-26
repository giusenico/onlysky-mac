// OnlySkyKit — one push-to-talk utterance: microphone → rolling transcriber, plus a read-ahead snapshot
// (read-only work while the user speaks). Nothing acts before `finish()`.
import Foundation
import OnlySkyContract
import OnlySkySpeech

final class VoiceCapture: @unchecked Sendable {
    /// How long `finish()` waits for the last microphone chunks after `stopRecording()`.
    static let drainTimeoutMs = 500

    /// A turn was running (or an utterance pending) when the talk key went down.
    let startedWhileRunning: Bool
    private let audio: any AudioCapturing
    private let rolling: RollingTranscriber
    private let pump: Task<Void, Never>
    private let partials: Task<Void, Never>
    private let prefetch: Task<Result<UISnapshot, Error>, Never>
    private let recording = LockedState(true)
    private let samplesTaken = LockedState(0)

    /// How long the audio taken so far lasts.
    var seconds: TimeInterval { Double(samplesTaken.withLock { $0 }) / 16_000 }

    /// Starts the microphone (throws if it cannot), the rolling transcription and the snapshot read-ahead.
    init(
        audio: any AudioCapturing,
        transcriber: any SpeechTranscribing,
        reader: any UIReading,
        maxElements: Int,
        startedWhileRunning: Bool,
        onPartial: @escaping @Sendable (String) -> Void
    ) throws {
        let samples = try audio.start()
        let rolling = RollingTranscriber(transcriber: transcriber)
        self.startedWhileRunning = startedWhileRunning
        self.audio = audio
        self.rolling = rolling
        pump = Task { [samplesTaken] in
            for await chunk in samples {
                rolling.append(chunk)
                samplesTaken.withLock { $0 += chunk.count }
            }
        }
        partials = Task {
            for await transcript in rolling.partials {
                onPartial(transcript.text)
            }
        }
        prefetch = Task {
            do {
                return .success(try await reader.snapshot(maxElements: maxElements))
            } catch {
                return .failure(error)
            }
        }
    }

    /// Stops this capture's microphone, once. Called synchronously on talk-up, so a capture started right
    /// after can never be stopped by this one.
    func stopRecording() {
        let wasRecording = recording.withLock { recording -> Bool in
            defer { recording = false }
            return recording
        }
        if wasRecording { audio.stop() }
    }

    /// Waits briefly for the last microphone chunks and returns the final transcript.
    func finish() async throws -> Transcript {
        stopRecording()
        let pump = self.pump
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await pump.value }
            group.addTask { try? await Task.sleep(for: .milliseconds(Self.drainTimeoutMs)) }
            await group.next()
            // A source that never finishes its stream: stop reading it so the group can end.
            pump.cancel()
            group.cancelAll()
        }
        return try await rolling.finish()
    }

    /// Nobody waits for its words any more: the recogniser never answered.
    func giveUp() {
        prefetch.cancel()
        rolling.giveUp()
    }

    /// The snapshot read while the user was speaking.
    func prefetchedSnapshot() async -> Result<UISnapshot, Error> {
        await prefetch.value
    }

    /// Drops the utterance undecoded (the hold was typing, not talking): like `abort()` but without the
    /// transcriber's final decode. The rolling transcriber's timer ends when it is released; a partial
    /// decode already in flight may still finish, unobserved.
    func discard() {
        stopRecording()
        pump.cancel()
        partials.cancel()
        prefetch.cancel()
    }

    /// Drops the utterance: microphone off, nothing transcribed or handled (the transcriber is finished,
    /// its result unused).
    func abort() {
        stopRecording()
        pump.cancel()
        partials.cancel()
        prefetch.cancel()
        let rolling = self.rolling
        Task { _ = try? await rolling.finish() }
    }
}
