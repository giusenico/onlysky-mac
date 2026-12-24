import AVFoundation
import Foundation
import OnlySkyContract
import Speech

/// Speech-to-text with macOS's own on-device recogniser (`SpeechAnalyzer` + `SpeechTranscriber`), locked to
/// one language: Italian can never come back as English. A second engine next to `ParakeetTranscriber`, with
/// the same protocols; the app picks.
///
/// Measured on 420 synthetic clips per engine: better than Parakeet on Italian, above
/// all with noise and on commands of 1–3 words. Worse on English and on some app names (Firefox, Visual
/// Studio). It often leaves out the final full stop and nearly always the question mark: do not rely on "?"
/// to recognise a question.
///
/// Models: macOS owns them. Nothing here ever asks for a download or an installation: `prepare()` throws
/// `AppleTranscriberError.localeNotInstalled` if this Mac has neither the locale nor another one of its language
/// (`isInstalled(locale:)`). A Mac set to British English may have en-GB alone, which hears American as well as en-US does.
/// Until `prepare()` has succeeded, transcribing throws `SpeechModelError.notPrepared` at once.
///
/// Permissions: none, and no Info.plist key. Speech Recognition authorization belongs to `SFSpeechRecognizer`,
/// which is not used.
///
/// Input is 16 kHz mono Float32; shorter than 0.3 s returns an empty transcript, as with Parakeet. `language`
/// is `nil`: the locale is imposed, not detected. Decodes run one at a time in the same two lanes as
/// `ParakeetTranscriber`: a final jumps the partials waiting and cancels the one running; cancelling a caller
/// cancels its decode.
public final class AppleTranscriber: SpeechTranscribing, SpeechPreparing, SpeechRestarting, ScriptCheckedTranscribing {
    /// The framework's documented limit for `AnalysisContext.contextualStrings`, all tags together.
    static let maxContextualStrings = 100

    /// `true` if macOS already has the recogniser's model for this locale or another one of the same language. Reads the
    /// list of installed locales; loads and requests nothing.
    public static func isInstalled(locale: Locale) async -> Bool {
        await SystemAppleSpeechEngine().installedLocale(for: locale) != nil
    }

    /// As asked for: the one in use may be another of the same language.
    public let locale: Locale
    /// The locale's language alone, for `ScriptGuard`.
    public let expectedLanguages: [String]

    private let engine: any AppleSpeechEngine
    private let contextualStrings: @Sendable () -> [String]
    private let decodes = ReplaceableLanes()
    /// The installed locale in use.
    private let loader: OnceLoader<Locale>
    /// Also run by `prepare()`: loads the continuous listener's Silero VAD model if it is on disk.
    private let alsoPrepare: (@Sendable () async throws -> Void)?

    /// - Parameters:
    ///   - locale: the only language that will be recognised.
    ///   - contextualStrings: words to expect, such as app names; read at every decode, the first 100 are used.
    ///     On macOS 27.3 they changed nothing: the framework documents them for `DictationTranscriber` only.
    public convenience init(
        locale: Locale = Locale(identifier: "it-IT"), contextualStrings: @escaping @Sendable () -> [String] = { [] }
    ) {
        self.init(
            locale: locale, engine: SystemAppleSpeechEngine(), contextualStrings: contextualStrings,
            alsoPrepare: { _ = try await FluidSileroEngine.sharedModel.loadIfCached() })
    }

    init(
        locale: Locale = Locale(identifier: "it-IT"), engine: any AppleSpeechEngine,
        contextualStrings: @escaping @Sendable () -> [String] = { [] },
        alsoPrepare: (@Sendable () async throws -> Void)? = nil
    ) {
        self.locale = locale
        self.engine = engine
        self.contextualStrings = contextualStrings
        self.alsoPrepare = alsoPrepare
        expectedLanguages = [locale.language.languageCode?.identifier ?? locale.identifier]
        loader = OnceLoader {
            guard let installed = await engine.installedLocale(for: locale) else {
                throw AppleTranscriberError.localeNotInstalled(locale.identifier(.bcp47))
            }
            // Half a second of silence loads the model, so the first sentence does not pay for it.
            _ = try await engine.recognize([Float](repeating: 0, count: 8_000), locale: installed, contextualStrings: [])
            return installed
        }
    }

    /// `true` once the locale was found installed and its model is loaded.
    public var isPrepared: Bool { loader.loadedValue != nil }

    /// Checks that the locale is installed and loads its model. Never downloads. Idempotent; concurrent calls
    /// share one load; can be retried after a failure. Like `ParakeetTranscriber.prepare()`, it also loads the
    /// Silero VAD model if it is on disk, and a failure of that one is only logged.
    public func prepare() async throws {
        async let auxiliary: Void = prepareAuxiliaryModels()
        _ = try await loader.value()
        await auxiliary
    }

    private func prepareAuxiliaryModels() async {
        do {
            try await alsoPrepare?()
        } catch {
            speechLog.error(
                "VAD model preparation failed (\(String(reflecting: type(of: error)), privacy: .public)): \(String(describing: error), privacy: .private)")
        }
    }

    /// The recogniser is made anew for every decode: only the ones under way are left behind.
    public func restart() async throws {
        guard isPrepared else { throw SpeechModelError.notPrepared }
        decodes.replace()
    }

    public func transcribe(samples: [Float]) async throws -> Transcript {
        try await transcribeChecked(samples: samples).transcript
    }

    public func transcribeChecked(samples: [Float]) async throws -> CheckedTranscript {
        try await decode(samples, priority: .high)
    }

    /// The same decode in the low lane: it waits behind every final and is cancelled by one that arrives.
    func transcribePartialChecked(samples: [Float]) async throws -> CheckedTranscript {
        try await decode(samples, priority: .low)
    }

    private func decode(_ samples: [Float], priority: PrioritySerialQueue.Priority) async throws -> CheckedTranscript {
        guard samples.count >= ParakeetTranscriber.minimumSamples else {
            return CheckedTranscript(
                transcript: Transcript(text: "", language: nil, isFinal: true), originalText: "", scriptMismatch: false)
        }
        guard let locale = loader.loadedValue else { throw SpeechModelError.notPrepared }
        let recognized = try await decodes.run(priority) { [engine, contextualStrings] in
            try await engine.recognize(
                samples, locale: locale,
                contextualStrings: Array(contextualStrings().prefix(Self.maxContextualStrings)))
        }
        var checked = ScriptGuard.check(
            Transcript(text: recognized.text.trimmingCharacters(in: .whitespacesAndNewlines), language: nil, isFinal: true),
            expectedLanguages: expectedLanguages)
        checked.confidence = recognized.confidence
        return checked
    }
}

extension AppleTranscriber: PartialTranscribing {}

public enum AppleTranscriberError: Error, Equatable {
    /// macOS has no on-device model for this locale (BCP 47 code) or its language. Nothing was requested or downloaded.
    case localeNotInstalled(String)
}

// MARK: - Engine seam

/// The macOS recogniser behind `AppleTranscriber`; faked in tests.
protocol AppleSpeechEngine: Sendable {
    /// `locale`, or another one of its language if only that is installed.
    func installedLocale(for locale: Locale) async -> Locale?
    /// The whole of `samples` (16 kHz mono) as text. Must throw `CancellationError` if cancelled.
    func recognize(_ samples: [Float], locale: Locale, contextualStrings: [String]) async throws -> RecognizedSpeech
}

/// `SpeechAnalyzer` with one `SpeechTranscriber`, both made anew for every decode: a finished analyzer cannot
/// be used again. The model stays in memory between them (`.processLifetime`).
///
/// The locale is used without reserving it (`AssetInventory.reserve(locale:)`). macOS 27.3 accepts that but
/// logs that a future release will make it an error; `AppleTranscriber.prepare()` would then throw.
struct SystemAppleSpeechEngine: AppleSpeechEngine {
    func installedLocale(for locale: Locale) async -> Locale? {
        guard SpeechTranscriber.isAvailable else { return nil }
        // Not `AssetInventory.status`: it says "supported" for an installed locale this app has not reserved.
        return Self.nearest(to: locale, among: await SpeechTranscriber.installedLocales)
    }

    static func nearest(to locale: Locale, among installed: [Locale]) -> Locale? {
        let wanted = locale.identifier(.bcp47)
        if installed.contains(where: { $0.identifier(.bcp47) == wanted }) { return locale }
        // Always the same one, whatever the order of the list.
        return installed.filter { $0.language.languageCode == locale.language.languageCode }
            .min { $0.identifier(.bcp47) < $1.identifier(.bcp47) }
    }

    func recognize(_ samples: [Float], locale: Locale, contextualStrings: [String]) async throws -> RecognizedSpeech {
        let input = try Self.input(samples)
        let transcriber = SpeechTranscriber(
            locale: locale, transcriptionOptions: [], reportingOptions: [], attributeOptions: [.transcriptionConfidence])
        let analyzer = SpeechAnalyzer(
            modules: [transcriber], options: .init(priority: .userInitiated, modelRetention: .processLifetime))
        do {
            let recognized = try await withTaskCancellationHandler {
                if !contextualStrings.isEmpty {
                    let context = AnalysisContext()
                    context.contextualStrings[.general] = contextualStrings
                    try await analyzer.setContext(context)
                }
                async let recognized = Self.results(of: transcriber)
                if let end = try await analyzer.analyzeSequence(input) {
                    try await analyzer.finalizeAndFinish(through: end)
                } else {
                    await analyzer.cancelAndFinishNow()  // nothing was read: ends the results too
                }
                return try await recognized
            } onCancel: {
                // The analyzer does not watch the task: without this a cancelled decode would run to its end.
                Task { await analyzer.cancelAndFinishNow() }
            }
            try Task.checkCancellation()
            return recognized
        } catch {
            try Task.checkCancellation()  // whatever a cancelled analysis threw
            throw error
        }
    }

    /// Without `.volatileResults` every result is final; they arrive in order, spaces included.
    private static func results(of transcriber: SpeechTranscriber) async throws -> RecognizedSpeech {
        var text = ""
        var pieces: [(String, Double)] = []
        for try await result in transcriber.results {
            text += String(result.text.characters)
            for run in result.text.runs {
                guard let confidence = run.transcriptionConfidence else { continue }
                pieces.append((String(result.text[run.range].characters), confidence))
            }
        }
        return RecognizedSpeech(text: text, confidence: confidence(of: pieces))
    }

    /// The mean of the pieces' confidences, each counting for its length; `nil` without any.
    static func confidence(of pieces: [(text: String, confidence: Double)]) -> Double? {
        var letters = 0.0
        var total = 0.0
        for (text, confidence) in pieces {
            let length = Double(text.trimmingCharacters(in: .whitespacesAndNewlines).count)
            letters += length
            total += length * confidence
        }
        return letters == 0 ? nil : total / letters
    }

    /// One buffer in the format the recogniser takes, 16 kHz mono Int16: the analyzer converts nothing itself.
    private static func input(_ samples: [Float]) throws -> AsyncStream<AnalyzerInput> {
        let pcm = pcm16(samples)
        guard
            let format = AVAudioFormat(
                commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: true),
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(pcm.count)),
            let channel = buffer.int16ChannelData?[0]
        else { throw CocoaError(.featureUnsupported) }
        channel.update(from: pcm, count: pcm.count)
        buffer.frameLength = AVAudioFrameCount(pcm.count)
        let input = AnalyzerInput(buffer: buffer)
        return AsyncStream { continuation in
            continuation.yield(input)
            continuation.finish()
        }
    }

    static func pcm16(_ samples: [Float]) -> [Int16] {
        samples.map { $0.isNaN ? 0 : Int16(max(-1, min(1, $0)) * 32_767) }
    }
}
