import Foundation
import OnlySkyContract
import Synchronization

/// Parakeet and Apple's recogniser on the same audio at the same time, and one text out of the two.
///
/// Apple is better on Italian, Parakeet on some app names and on the question mark, so
/// `choose` keeps Apple's text unless it is empty or only Parakeet's holds a known app name.
///
/// Parakeet is the engine this can never do without: `isPrepared` and the failure of `prepare()` are its own.
/// Without Apple's (locale not installed, still loading, failed) every call is Parakeet's alone, as if this
/// class were not there. It downloads nothing that `ParakeetTranscriber.prepare()` does not download by itself.
///
/// Deadlines: the engine that answers first waits a little for the other (`parakeetGrace`, `appleGrace`), then
/// goes alone. A decode left behind is cancelled; until it is back its engine is not waited for at all, so an
/// engine that hangs costs one deadline and not one per sentence. An engine that throws is no answer: the other
/// one gets the time it needs.
///
/// Lanes are the engines' own: a final goes before the partials in both.
public final class BlendedTranscriber: SpeechTranscribing, SpeechPreparing, SpeechRestarting, ScriptCheckedTranscribing {
    typealias Engine = PartialTranscribing & SpeechPreparing & SpeechRestarting
    typealias Sleeper = @Sendable (Duration) async throws -> Void

    /// How much longer Parakeet may take once Apple has answered.
    static let parakeetGrace = Duration.milliseconds(60)
    /// How much longer Apple may take once Parakeet, the faster of the two, has answered.
    static let appleGrace = Duration.milliseconds(150)
    /// Shorter names are too easily a piece of something else.
    static let minimumNameLetters = 4

    private enum Side { case parakeet, apple }

    /// One engine's decodes that were cancelled before they answered and are still not back.
    private struct LeftBehind {
        var count = 0
        /// One of them ran past its deadline. A decode merely cancelled (by its caller, or by a final) does not
        /// count: it is usually back within milliseconds, and the next one can wait for it.
        var isLate = false
    }

    private enum Event: Sendable {
        case answer(Side, Result<CheckedTranscript, any Error>)
        case deadline
    }

    private let parakeet: any Engine
    private let apple: any Engine
    private let knownNames: @Sendable () -> [String]
    private let sleep: Sleeper
    private let leftBehind = Mutex<[Side: LeftBehind]>([:])

    /// - Parameter knownNames: the app names worth taking from Parakeet. Read at every decode, partials
    ///   included, so it must answer from memory.
    public convenience init(
        parakeet: ParakeetTranscriber, apple: AppleTranscriber, knownNames: @escaping @Sendable () -> [String]
    ) {
        self.init(parakeet: parakeet, apple: apple, knownNames: knownNames) { duration in
            try await Task.sleep(for: duration, tolerance: .milliseconds(2))
        }
    }

    init(
        parakeet: any Engine, apple: any Engine, knownNames: @escaping @Sendable () -> [String],
        sleep: @escaping Sleeper
    ) {
        self.parakeet = parakeet
        self.apple = apple
        self.knownNames = knownNames
        self.sleep = sleep
    }

    public var expectedLanguages: [String] { parakeet.expectedLanguages }

    /// `true` once Parakeet is ready, whether or not Apple's is.
    public var isPrepared: Bool { parakeet.isPrepared }

    /// Prepares Parakeet, and throws what it throws. Apple's recogniser is prepared beside it and not waited
    /// for: it joins when it is ready, and if it fails that is only logged.
    public func prepare() async throws {
        Task { [apple] in
            do {
                try await apple.prepare()
            } catch {
                speechLog.error(
                    "Apple's recogniser is not available (\(String(reflecting: type(of: error)), privacy: .public)): Parakeet works alone")
            }
        }
        try await parakeet.prepare()
    }

    /// Restarts both, and throws what Parakeet's throws. The decodes left behind come back with it.
    public func restart() async throws {
        try? await apple.restart()
        try await parakeet.restart()
    }

    public func transcribe(samples: [Float]) async throws -> Transcript {
        try await transcribeChecked(samples: samples).transcript
    }

    public func transcribeChecked(samples: [Float]) async throws -> CheckedTranscript {
        try await decode(samples) { try await $0.transcribeChecked(samples: samples) }.checked
    }

    func transcribePartialChecked(samples: [Float]) async throws -> CheckedTranscript {
        try await transcribePartial(samples: samples).checked
    }

    /// Stands for a final only when it had what a final has: both engines' answers, or Parakeet's when Apple's
    /// engine is not there. With one of them late or failed, a final may still hear both.
    func transcribePartial(samples: [Float]) async throws -> PartialTranscript {
        try await decode(samples, isPartial: true) { try await $0.transcribePartialChecked(samples: samples) }
    }

    // MARK: - Running both

    private func decode(
        _ samples: [Float], isPartial: Bool = false,
        with run: @escaping @Sendable (any Engine) async throws -> CheckedTranscript
    ) async throws -> PartialTranscript {
        guard parakeet.isPrepared, apple.isPrepared, samples.count >= ParakeetTranscriber.minimumSamples else {
            return PartialTranscript(checked: try await run(parakeet), matchesFinal: true)
        }
        let (events, sink) = AsyncStream.makeStream(of: Event.self)
        func start(_ side: Side, _ engine: any Engine) -> Task<Void, Never> {
            Task {
                do {
                    sink.yield(.answer(side, .success(try await run(engine))))
                } catch {
                    sink.yield(.answer(side, .failure(error)))
                }
            }
        }
        let parakeetDecode = start(.parakeet, parakeet)
        let appleDecode = start(.apple, apple)
        var fromParakeet: Result<CheckedTranscript, any Error>?
        var fromApple: Result<CheckedTranscript, any Error>?
        var timer: Task<Void, Never>?
        var isLate = false
        defer {
            timer?.cancel()
            if fromParakeet == nil { leave(.parakeet, parakeetDecode, isLate: isLate) }
            if fromApple == nil { leave(.apple, appleDecode, isLate: isLate) }
        }

        // The loop also ends, without a result, as soon as the caller is cancelled.
        for await event in events {
            guard case .answer(let side, let answer) = event else {
                isLate = true
                return try result(parakeet: fromParakeet, apple: fromApple)
            }
            switch side {
            case .parakeet:
                fromParakeet = answer
                // A partial cancelled by a final: pointless in the other engine too.
                if isPartial, case .failure(let error) = answer, error is CancellationError { throw error }
            case .apple:
                fromApple = answer
            }
            let missing: (isStuck: Bool, grace: Duration)
            switch (fromParakeet, fromApple) {
            case (nil, _): missing = (isKnownLate(.parakeet), Self.parakeetGrace)
            case (_, nil): missing = (isKnownLate(.apple), Self.appleGrace)
            default: return try result(parakeet: fromParakeet, apple: fromApple)
            }
            if missing.isStuck { return try result(parakeet: fromParakeet, apple: fromApple) }
            guard case .success = answer else { continue }
            timer = Task { [sleep] in
                do { try await sleep(missing.grace) } catch { return }
                sink.yield(.deadline)
            }
        }
        throw CancellationError()
    }

    /// What the answers that came amount to; at least one did.
    private func result(
        parakeet: Result<CheckedTranscript, any Error>?, apple: Result<CheckedTranscript, any Error>?
    ) throws -> PartialTranscript {
        switch (parakeet, apple) {
        case (.success(let parakeet), .success(let apple)):
            return PartialTranscript(
                checked: Self.choose(parakeet: parakeet, apple: apple, knownNames: knownNames()), matchesFinal: true)
        case (.success(let alone), let other), (let other, .success(let alone)):
            speechLog.debug("Only one engine heard this: the other \(other == nil ? "was late" : "failed", privacy: .public)")
            return PartialTranscript(checked: alone, matchesFinal: false)
        case (.failure(let error), _), (nil, .failure(let error)):
            throw error
        case (nil, nil):
            throw CancellationError()
        }
    }

    /// Cancels a decode nobody waits for any more, and remembers it until it is back.
    private func leave(_ side: Side, _ decode: Task<Void, Never>, isLate: Bool) {
        leftBehind.withLock {
            $0[side, default: LeftBehind()].count += 1
            if isLate { $0[side]?.isLate = true }
        }
        decode.cancel()
        Task {
            await decode.value
            leftBehind.withLock {
                $0[side]?.count -= 1
                if $0[side]?.count == 0 { $0[side] = nil }
            }
        }
    }

    private func isKnownLate(_ side: Side) -> Bool { leftBehind.withLock { $0[side]?.isLate == true } }

    /// For tests.
    var decodesLeftBehind: Int { leftBehind.withLock { $0.values.reduce(0) { $0 + $1.count } } }

    // MARK: - Choosing

    /// Apple's text, unless it is empty or only Parakeet's holds a known name; if each holds one the other
    /// lacks, Apple's. A question mark Parakeet heard is added to Apple's text when that has no ending of its
    /// own: Apple nearly always leaves it out, and it tells a question from a statement.
    static func choose(
        parakeet: CheckedTranscript, apple: CheckedTranscript, knownNames: [String]
    ) -> CheckedTranscript {
        let heard = apple.transcript.text
        if heard.allSatisfy(\.isWhitespace) { return parakeet }
        let parakeetWords = words(parakeet.transcript.text)
        let appleWords = words(heard)
        if parakeetWords != appleWords {
            var onlyParakeet = false
            var onlyApple = false
            for name in knownNames where name.count(where: \.isLetter) >= minimumNameLetters {
                let name = words(name)
                switch (contains(parakeetWords, name), contains(appleWords, name)) {
                case (true, false): onlyParakeet = true
                case (false, true): onlyApple = true
                default: break
                }
            }
            if onlyParakeet, !onlyApple { return parakeet }
        }
        guard parakeet.transcript.text.last(where: { !$0.isWhitespace }) == "?" else { return apple }
        var question = heard
        while let last = question.last, last.isWhitespace || ",;:".contains(last) { question.removeLast() }
        guard let last = question.last, !".!?…".contains(last) else { return apple }
        return CheckedTranscript(
            transcript: Transcript(
                text: question + "?", language: apple.transcript.language, isFinal: apple.transcript.isFinal),
            originalText: apple.originalText, scriptMismatch: apple.scriptMismatch)
    }

    /// Lowercase words without accents; everything that is not a letter or a digit separates them.
    private static func words(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    private static func contains(_ words: [String], _ name: [String]) -> Bool {
        guard !name.isEmpty, words.count >= name.count else { return false }
        return (0...(words.count - name.count)).contains { words[$0..<($0 + name.count)].elementsEqual(name) }
    }
}

extension BlendedTranscriber: PartialTranscribing {}
