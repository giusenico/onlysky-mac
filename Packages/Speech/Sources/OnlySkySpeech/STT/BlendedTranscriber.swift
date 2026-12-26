import Foundation
import OnlySkyContract
import Synchronization

/// Parakeet and Apple's recognisers on the same audio at the same time, and one text out of all.
///
/// `listen(for:)` says which languages may be spoken: Italian until it is called. With one, Apple's recogniser is that
/// language's; with both there are two of them, and each sentence is taken in the language it was spoken in, so the owner
/// can change from one to the next. What is kept of what was heard: `Hearing`.
///
/// Parakeet is the engine this can never do without: `isPrepared` and the failure of `prepare()` are its own.
/// A recogniser of Apple's that is not there (locale not installed, still loading, failed) is left out; with none,
/// every call is Parakeet's alone, as if this class were not there. It downloads nothing that
/// `ParakeetTranscriber.prepare()` does not download by itself.
///
/// Deadlines: from the first answer on, the engines still missing have a little more time (`parakeetGrace`,
/// `appleGrace`), then the others go alone. A decode left behind is cancelled; until it is back its engine is not
/// waited for at all, so an engine that hangs costs one deadline and not one per sentence. An engine that throws is no
/// answer: the other ones get the time they need.
///
/// Lanes are the engines' own: a final goes before the partials in each.
public final class BlendedTranscriber: SpeechTranscribing, SpeechPreparing, SpeechRestarting, ScriptCheckedTranscribing {
    typealias Engine = PartialTranscribing & SpeechPreparing & SpeechRestarting
    typealias Sleeper = @Sendable (Duration) async throws -> Void

    /// How much longer Parakeet may take once one of Apple's has answered.
    static let parakeetGrace = Duration.milliseconds(60)
    /// How much longer Apple's may take once another engine has answered; Parakeet is the fastest.
    static let appleGrace = Duration.milliseconds(150)
    /// Shorter names are too easily a piece of something else.
    static let minimumNameLetters = 4

    private enum Side: Hashable {
        case parakeet
        case apple(AppLanguage)

        var name: String {
            switch self {
            case .parakeet: "parakeet"
            case .apple(let language): "apple \(language.rawValue)"
            }
        }
        var grace: Duration { self == .parakeet ? BlendedTranscriber.parakeetGrace : BlendedTranscriber.appleGrace }
    }

    /// One engine's decodes that were cancelled before they answered and are still not back.
    private struct LeftBehind {
        var count = 0
        /// One of them ran past its deadline. A decode merely cancelled (by its caller, or by a final) does not
        /// count: it is usually back within milliseconds, and the next one can wait for it.
        var isLate = false
    }

    private enum Event: Sendable {
        case answer(Side, Result<CheckedTranscript, any Error>)
        case deadline(Side)
    }

    private struct Listening {
        /// The likeliest first; never empty, none twice.
        var languages: [AppLanguage] = [.italian]
        /// `prepare()` was called: a language chosen from now on is prepared at once.
        var isPreparing = false
        /// The language the partials of the sentence that begins with `opening` were last shown in.
        var shown: (opening: [Float], language: AppLanguage)?
    }

    private let parakeet: any Engine
    private let apple: [AppLanguage: any Engine]
    private let knownNames: @Sendable (AppLanguage) -> [String]
    private let sleep: Sleeper
    private let listening = Mutex(Listening())
    private let leftBehind = Mutex<[Side: LeftBehind]>([:])

    /// - Parameters:
    ///   - apple: Apple's recogniser for each language that may be asked for. Building one loads nothing.
    ///   - knownNames: the app names worth taking from the engine that wrote them, for a sentence in that language. Read
    ///     at every decode, partials included, so it must answer from memory.
    public convenience init(
        parakeet: ParakeetTranscriber, apple: [AppLanguage: AppleTranscriber],
        knownNames: @escaping @Sendable (AppLanguage) -> [String]
    ) {
        self.init(parakeet: parakeet, apple: apple.mapValues { $0 as any Engine }, knownNames: knownNames) { duration in
            try await Task.sleep(for: duration, tolerance: .milliseconds(2))
        }
    }

    init(
        parakeet: any Engine, apple: [AppLanguage: any Engine], knownNames: @escaping @Sendable (AppLanguage) -> [String],
        sleep: @escaping Sleeper
    ) {
        self.parakeet = parakeet
        self.apple = apple
        self.knownNames = knownNames
        self.sleep = sleep
    }

    /// Parakeet's, whatever `listen(for:)` says: Italian and English share one script, which is all its decoder's hint
    /// and `ScriptGuard` look at.
    public var expectedLanguages: [String] { parakeet.expectedLanguages }

    /// The languages to listen for from the next sentence on, the likeliest first (`SpokenLanguages.resolved`). Safe to
    /// call at any time: a sentence under way ends as it began. After `prepare()`, the recogniser of a language not
    /// heard so far is prepared in the background and joins when it is ready. Never downloads. An empty list changes
    /// nothing.
    public func listen(for languages: [AppLanguage]) {
        var chosen: [AppLanguage] = []
        for language in languages where !chosen.contains(language) { chosen.append(language) }
        guard !chosen.isEmpty else { return }
        let isPreparing = listening.withLock { listening in
            listening.languages = chosen
            return listening.isPreparing
        }
        if isPreparing { prepareApple(chosen) }
    }

    /// `true` once Parakeet is ready, whether or not Apple's are.
    public var isPrepared: Bool { parakeet.isPrepared }

    /// Prepares Parakeet, and throws what it throws. Apple's recognisers for the languages in force are prepared beside
    /// it and not waited for: each joins when it is ready, and if it fails that is only logged.
    public func prepare() async throws {
        let languages = listening.withLock { listening in
            listening.isPreparing = true
            return listening.languages
        }
        prepareApple(languages)
        try await parakeet.prepare()
    }

    private func prepareApple(_ languages: [AppLanguage]) {
        for language in languages {
            guard let engine = apple[language], !engine.isPrepared else { continue }
            Task {
                do {
                    try await engine.prepare()
                } catch {
                    speechLog.error(
                        "Apple's recogniser is not available for \(language.rawValue, privacy: .public) (\(String(reflecting: type(of: error)), privacy: .public)): the others work without it")
                }
            }
        }
    }

    /// Restarts all, and throws what Parakeet's throws. The decodes left behind come back with it.
    public func restart() async throws {
        for engine in apple.values { try? await engine.restart() }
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

    /// Stands for a final only when it is what a final would say: every engine that is there answered, and the language
    /// was not kept just because it was on screen. With one of them late or failed, a final may still hear them all.
    func transcribePartial(samples: [Float]) async throws -> PartialTranscript {
        try await decode(samples, isPartial: true) { try await $0.transcribePartialChecked(samples: samples) }
    }

    // MARK: - Running them all

    private func decode(
        _ samples: [Float], isPartial: Bool = false,
        with run: @escaping @Sendable (any Engine) async throws -> CheckedTranscript
    ) async throws -> PartialTranscript {
        let languages = listening.withLock { $0.languages }
        var engines: [(side: Side, engine: any Engine)] = [(.parakeet, parakeet)]
        for language in languages {
            if let engine = apple[language], engine.isPrepared { engines.append((.apple(language), engine)) }
        }
        guard parakeet.isPrepared, engines.count > 1, samples.count >= ParakeetTranscriber.minimumSamples else {
            return PartialTranscript(checked: try await run(parakeet))
        }
        let (events, sink) = AsyncStream.makeStream(of: Event.self)
        let decodes = engines.map { side, engine in
            let task = Task<Void, Never> {
                do {
                    sink.yield(.answer(side, .success(try await run(engine))))
                } catch {
                    sink.yield(.answer(side, .failure(error)))
                }
            }
            return (side: side, task: task)
        }
        var answers: [Side: Result<CheckedTranscript, any Error>] = [:]
        var late: Set<Side> = []
        var timers: [Task<Void, Never>] = []
        defer {
            for timer in timers { timer.cancel() }
            for (side, task) in decodes where answers[side] == nil { leave(side, task, isLate: late.contains(side)) }
        }

        // The loop also ends, without a result, as soon as the caller is cancelled.
        for await event in events {
            var isAnswer = false
            switch event {
            case .deadline(let side):
                late.insert(side)
            case .answer(let side, let answer):
                answers[side] = answer
                // A partial cancelled by a final: pointless in the other engines too.
                if isPartial, side == .parakeet, case .failure(let error) = answer, error is CancellationError { throw error }
                if case .success = answer { isAnswer = true }
            }
            let awaited = decodes.map(\.side).filter { answers[$0] == nil && !late.contains($0) && !isKnownLate($0) }
            if awaited.isEmpty {
                return try result(answers, of: decodes.map(\.side), languages: languages, samples: samples, isPartial: isPartial)
            }
            guard isAnswer, timers.isEmpty else { continue }
            timers = awaited.map { side in
                Task { [sleep] in
                    do { try await sleep(side.grace) } catch { return }
                    sink.yield(.deadline(side))
                }
            }
        }
        throw CancellationError()
    }

    /// What the answers that came amount to; at least one did.
    private func result(
        _ answers: [Side: Result<CheckedTranscript, any Error>], of asked: [Side], languages: [AppLanguage],
        samples: [Float], isPartial: Bool
    ) throws -> PartialTranscript {
        var hearing = Hearing()
        var missing = asked
        for (side, answer) in answers {
            guard case .success(let checked) = answer else { continue }
            missing.removeAll { $0 == side }
            switch side {
            case .parakeet: hearing.parakeet = checked
            case .apple(let language): hearing.apple[language] = checked
            }
        }
        let doubt = missing.isEmpty ? nil : "late or failed: " + missing.map(\.name).joined(separator: ", ")
        if let doubt { speechLog.debug("Decoded without all the engines, \(doubt, privacy: .public)") }
        if languages.count == 1 {
            if let checked = hearing.text(in: languages[0], knownNames: knownNames(languages[0])) {
                return PartialTranscript(checked: checked, doubt: doubt)
            }
        } else {
            let choice = hearing.choice(among: languages, shown: isPartial ? shown(for: samples) : nil, knownNames: knownNames)
            if let checked = choice.checked {
                if isPartial { show(choice.language, for: samples) }
                return PartialTranscript(checked: checked, doubt: doubt ?? (choice.isHeldByPartial ? "language kept" : nil))
            }
        }
        for side in [.parakeet] + languages.map(Side.apple) {
            if case .failure(let error) = answers[side] { throw error }
        }
        throw CancellationError()
    }

    /// A partial is decoded from the beginning of its sentence each time: the same first samples are the same sentence.
    private func shown(for samples: [Float]) -> AppLanguage? {
        listening.withLock { listening in
            listening.shown.flatMap { samples.starts(with: $0.opening) ? $0.language : nil }
        }
    }

    private func show(_ language: AppLanguage, for samples: [Float]) {
        let opening = Array(samples.prefix(ParakeetTranscriber.minimumSamples))
        listening.withLock { $0.shown = (opening, language) }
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

    /// For tests: the Italian choice alone.
    static func choose(
        parakeet: CheckedTranscript, apple: CheckedTranscript, knownNames: [String]
    ) -> CheckedTranscript {
        Hearing.italian(parakeet: parakeet, apple: apple, knownNames: knownNames)
    }
}

extension BlendedTranscriber: PartialTranscribing {}
