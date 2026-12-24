import AVFoundation
import Foundation
import OnlySkyContract
import Synchronization

/// A speaker whose start is synchronous, so a caller can check "was I stopped?" and start speaking
/// atomically. Faked in tests.
protocol InterruptibleSpeaker: Sendable {
    /// Starts speaking `text` at once, interrupting anything in progress. The returned signal fires when
    /// this utterance has been spoken or was interrupted.
    func start(_ text: String) -> OneShotSignal
    func stop()
}

/// The macOS system voice (`AVSpeechSynthesizer`): the fallback voice, and the Italian voice of
/// `KokoroSpeaker`.
///
/// The language is detected per utterance with `SpeechLanguage.detect` (or fixed with `language:`) and
/// mapped to an `it-IT` / `en-US` voice, preferring an enhanced or premium voice if the user installed one. On a Mac
/// without a voice for that locale, one of the same language from elsewhere; without any, the system's own choice reads it.
/// No model download. `speak` returns when the utterance has been spoken or `stop()` was called; a newer
/// `speak` interrupts the one in progress.
public final class SystemSpeaker: SpeechSynthesizing, InterruptibleSpeaker {
    /// Also serializes `start` and `stop`.
    private let synthesizer: Mutex<AVSpeechSynthesizer>
    /// The synthesizer's delegate (held strongly here: `delegate` is weak).
    private let tracker: UtteranceTracker
    private let language: SpeechLanguage?

    /// - Parameter language: speak every utterance in this language; `nil` detects it per utterance.
    public init(language: SpeechLanguage? = nil) {
        let tracker = UtteranceTracker()
        let synthesizer = AVSpeechSynthesizer()
        synthesizer.delegate = tracker
        self.synthesizer = Mutex(synthesizer)
        self.tracker = tracker
        self.language = language
    }

    public func speak(_ text: String) async {
        await start(text).wait()
    }

    public func stop() {
        synthesizer.withLock { synthesizer in
            tracker.interruptAll()
            synthesizer.stopSpeaking(at: .immediate)
        }
    }

    func start(_ text: String) -> OneShotSignal {
        let signal = OneShotSignal()
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            signal.fire()
            return signal
        }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = Self.voice(for: language ?? SpeechLanguage.detect(text))
        synthesizer.withLock { synthesizer in
            tracker.interruptAll()
            synthesizer.stopSpeaking(at: .immediate)
            let timeout = Self.watchdogSeconds(for: text)
            tracker.track(utterance, signal: signal, timeoutSeconds: timeout) { [weak self] id, token in
                self?.expire(id, token: token, timeoutSeconds: timeout)
            }
            synthesizer.speak(utterance)
        }
        return signal
    }

    /// Upper bound on one utterance, in case the synthesizer never reports its end (no output device,
    /// daemon crash): `speak` must not hang a turn forever.
    static func watchdogSeconds(for text: String) -> Double {
        max(10, Double(text.count) * 0.15)
    }

    /// The watchdog fired: if that utterance is still pending, silence the synthesizer before releasing its
    /// `speak`, so the voice cannot keep talking over whatever comes next. Under the synthesizer lock, so a
    /// newer `start` cannot slip in between the check and the stop.
    private func expire(_ id: ObjectIdentifier, token: UUID, timeoutSeconds: Double) {
        synthesizer.withLock { synthesizer in
            guard let signal = tracker.expire(id, token: token) else { return }
            speechLog.error(
                "System voice reported no end of utterance within \(Int(timeoutSeconds), privacy: .public) s; stopping it")
            synthesizer.stopSpeaking(at: .immediate)
            signal.fire()
        }
    }

    // MARK: - Voices

    private static let voiceIdentifiers = Mutex<[SpeechLanguage: String]>([:])

    /// What choosing among the installed voices needs to know of one.
    struct InstalledVoice {
        let identifier: String
        /// BCP 47, as in "it-IT".
        let language: String
        /// `AVSpeechSynthesisVoiceQuality`: 1 is the plain one every Mac has.
        let quality: Int
        /// Neither a novelty voice nor somebody's Personal Voice: those are never chosen.
        let isOrdinary: Bool
    }

    /// Best installed voice for `language`: enhanced or premium if present, otherwise `usual`, the system default for
    /// the locale. Only if the locale has none, one of the same language spoken elsewhere (en-GB, it-CH). `nil`: none.
    static func bestVoice(for language: SpeechLanguage, among voices: [InstalledVoice], usual: String?) -> String? {
        let ordinary = voices.filter(\.isOrdinary)
        let exact = ordinary.filter { $0.language == language.voiceLocale }
        func finest(_ voices: [InstalledVoice]) -> InstalledVoice? { voices.max { $0.quality < $1.quality } }
        return finest(exact.filter { $0.quality > 1 })?.identifier ?? usual ?? exact.first?.identifier
            ?? finest(ordinary.filter { $0.language.hasPrefix(language.rawValue + "-") })?.identifier
    }

    static func voice(for language: SpeechLanguage) -> AVSpeechSynthesisVoice? {
        if let identifier = voiceIdentifiers.withLock({ $0[language] }),
            let voice = AVSpeechSynthesisVoice(identifier: identifier)
        {
            return voice
        }
        let voices = AVSpeechSynthesisVoice.speechVoices().map { voice in
            InstalledVoice(
                identifier: voice.identifier, language: voice.language, quality: voice.quality.rawValue,
                isOrdinary: voice.voiceTraits.isDisjoint(with: [.isNoveltyVoice, .isPersonalVoice]))
        }
        let usual = AVSpeechSynthesisVoice(language: language.voiceLocale)?.identifier
        guard let identifier = bestVoice(for: language, among: voices, usual: usual) else { return nil }
        voiceIdentifiers.withLock { $0[language] = identifier }
        return AVSpeechSynthesisVoice(identifier: identifier)
    }
}

/// Maps each `AVSpeechUtterance` to the signal its `speak` call waits on.
final class UtteranceTracker: NSObject, AVSpeechSynthesizerDelegate, Sendable {
    private struct Entry {
        let signal: OneShotSignal
        let watchdog: Task<Void, Never>
        /// Distinguishes this entry from a later utterance that reuses the same object address.
        let token: UUID
    }

    private let entries = Mutex<[ObjectIdentifier: Entry]>([:])

    /// Tracks `utterance`; if it is still pending after `timeoutSeconds`, calls `onExpire(id, token)`.
    func track(
        _ utterance: AVSpeechUtterance, signal: OneShotSignal, timeoutSeconds: Double,
        onExpire: @escaping @Sendable (ObjectIdentifier, UUID) -> Void
    ) {
        let id = ObjectIdentifier(utterance)
        let token = UUID()
        let watchdog = Task {
            try? await Task.sleep(for: .seconds(timeoutSeconds))
            guard !Task.isCancelled else { return }
            onExpire(id, token)
        }
        entries.withLock { $0[id] = Entry(signal: signal, watchdog: watchdog, token: token) }
    }

    /// Removes the entry if it is still the pending one for `token`, returning the signal to fire once the
    /// synthesizer has been stopped; `nil` if the utterance already ended or was interrupted.
    func expire(_ id: ObjectIdentifier, token: UUID) -> OneShotSignal? {
        entries.withLock { entries -> OneShotSignal? in
            guard let entry = entries[id], entry.token == token else { return nil }
            entries[id] = nil
            return entry.signal
        }
    }

    /// Fires every pending signal (the synthesizer is about to be stopped).
    func interruptAll() {
        let all = entries.withLock { entries -> [Entry] in
            let all = Array(entries.values)
            entries.removeAll()
            return all
        }
        for entry in all {
            entry.watchdog.cancel()
            entry.signal.fire()
        }
    }

    private func finish(_ id: ObjectIdentifier) {
        guard let entry = entries.withLock({ $0.removeValue(forKey: id) }) else { return }
        entry.watchdog.cancel()
        entry.signal.fire()
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        finish(ObjectIdentifier(utterance))
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        finish(ObjectIdentifier(utterance))
    }
}
