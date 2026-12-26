// OnlySkyKit — the words of a sentence, when the recogniser may fail or never answer.
//
// Sentences are read one at a time, so one that never came back would hold every sentence after it, «fermati» among them. Each is
// waited for as long as its audio lasts plus `recognitionSlackMs`; then it is given up and the recogniser restarted
// (`SpeechRestarting`), and the next sentence is read by the new one. It is restarted too when `unreadLimit` sentences in a row had no
// answer. The owner is told once, until it has worked again. A cancelled decode is not a failure; one cut by a restart is read again, once.
// What was said with the talk key has the same limit (`endListening`).
// Only counts and error types are logged, never what was said.
import Foundation
import OnlySkyContract
import OnlySkySpeech
import os

extension Session {
    static let unreadLimit = 2
    private static let recogniserLog = Logger(subsystem: "OnlySky", category: "Recogniser")

    enum Reading<Words: Sendable>: Sendable {
        case words(Words)
        case failed(any Error)
        /// The recogniser never answered: it needs a restart.
        case tooLong
    }

    /// What `recognise` makes of `seconds` of audio, waited for that long plus `recognitionSlackMs`, after a restart still going on.
    func reading<Words>(of seconds: TimeInterval, _ recognise: @escaping @Sendable () async throws -> Words) async -> Reading<Words> {
        await recogniserRestart.current?.wait()
        let limit = seconds + Double(timing.recognitionSlackMs) / 1_000
        let clock = SessionWait(timing: timing)
        let reading = await awaitUnlessCancelled(fallback: Reading<Words>.failed(CancellationError()), racing: {
            await clock.passed(limit) ? .tooLong : nil
        }) {
            do { return .words(try await recognise()) } catch { return .failed(error) }
        }
        if case .tooLong = reading {
            Self.recogniserLog.error("The recogniser never answered: given up after \(limit, format: .fixed(precision: 1), privacy: .public) s")
        }
        return reading
    }

    /// What `segment` says, trimmed; nil when it could not be read.
    func read(_ segment: SpeechSegment, generation: Int, isSecondTime: Bool = false) async -> String? {
        switch await reading(of: segment.duration, { [transcriber = deps.transcriber] in try await transcriber.transcribe(samples: segment.samples).text }) {
        case .words(let text):
            recogniserWorks(generation: generation)
            return text.trimmingCharacters(in: .whitespacesAndNewlines)
        case .failed(let error) where error as? SpeechModelError == .replaced:
            return isSecondTime ? nil : await read(segment, generation: generation, isSecondTime: true)
        case .failed(let error) where error is CancellationError:
            return nil
        case .failed(let error):
            Self.recogniserLog.error("A sentence could not be read (\(String(reflecting: type(of: error)), privacy: .public))")
            recogniserFailed(isStuck: false, generation: generation)
            return nil
        case .tooLong:
            recogniserFailed(isStuck: true, generation: generation)
            return nil
        }
    }

    /// It read a sentence.
    func recogniserWorks(generation: Int) {
        shared.withLock { state in
            guard state.openMic.generation == generation else { return }
            state.openMic.unreadSentences = 0
            state.openMic.saidItCannotRead = false
        }
    }

    private func recogniserFailed(isStuck: Bool, generation: Int) {
        let restarts = shared.withLock { state -> Bool in
            // Listening went off meanwhile: a stuck one is restarted all the same, or it would hold what is said next.
            guard state.openMic.generation == generation, state.openMic.status == .on else { return isStuck }
            state.openMic.unreadSentences += 1
            let isFailing = state.openMic.unreadSentences.isMultiple(of: Self.unreadLimit)
            if isFailing, !state.openMic.saidItCannotRead {
                state.openMic.saidItCannotRead = true
                emit(.voiceNotice(Messages.recogniserFailing))
            }
            return isStuck || isFailing
        }
        if restarts { restartRecogniser() }
    }

    func restartRecogniser() {
        guard let transcriber = deps.transcriber as? any SpeechRestarting else { return }
        recogniserRestart.begin(limit: Double(timing.recogniserRestartMs) / 1_000, clock: SessionWait(timing: timing)) {
            do { try await transcriber.restart() } catch {
                Self.recogniserLog.error("The recogniser could not be restarted (\(String(reflecting: type(of: error)), privacy: .public))")
            }
        }
    }
}

/// Time by the session clock since this was made, looked at in real time like the watchdog's: a test decides by moving the clock.
struct SessionWait: Sendable {
    private let timing: SessionTiming
    private let pollMs: Int
    let began: Date

    /// `polls`: looks at the clock every so many of the watchdog's.
    init(timing: SessionTiming, polls: Int = 1) {
        self.timing = timing
        pollMs = timing.watchdogPollMs * polls
        began = timing.now()
    }

    /// True after `seconds`; false when cancelled before.
    func passed(_ seconds: TimeInterval) async -> Bool {
        while !Task.isCancelled {
            if abs(timing.now().timeIntervalSince(began)) >= seconds { return true }
            try? await Task.sleep(for: .milliseconds(pollMs))
        }
        return false
    }
}

/// The latest restart of the recogniser: the sentences after it wait for it, all together no longer than its limit.
final class RecogniserRestart: Sendable {
    private let latest = LockedState<Task<Void, Never>?>(nil)

    var current: Wait? { latest.withLock { $0.map(Wait.init) } }

    struct Wait {
        fileprivate let task: Task<Void, Never>
        func wait() async { await task.value }
    }

    func begin(limit: TimeInterval, clock: SessionWait, _ restart: @escaping @Sendable () async -> Void) {
        latest.withLock {
            $0 = Task { await awaitUnlessCancelled(fallback: (), racing: { await clock.passed(limit) ? () : nil }, restart) }
        }
    }
}
