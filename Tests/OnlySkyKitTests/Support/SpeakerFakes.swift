// Whose voice it is, in tests: voices chosen per sentence, and the real `VoiceIdentifier` on a model made of numbers. No audio of
// anybody, no model on disk, nothing downloaded, the voice's file in a temporary folder.
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyKit
@testable import OnlySkySpeech

/// `FakeListener.hear(i)` is said by voice `i` of the script (the last one repeats).
final class FakeVoices: SpeakerIdentifying, @unchecked Sendable {
    enum Voice {
        case owner
        /// Somebody else: the same number is the same voice.
        case other(Int)
        case unsure(leansToOwner: Bool)
        case fails(any Error)
        case heard(HeardVoice)
    }

    struct State {
        var isModelOnDisk = true
        var isReady = true
        var isVoiceLearned = true
        var prepareFailure: (any Error)?
        var prepares = 0
        var downloads = 0
        var forgets = 0
        var identified: [Int] = []
    }

    let state: Locked<State>
    private let script: [Voice]
    /// The answer for these sentences waits for its latch.
    let holds: [Int: Latch]
    private let prepareHold: Latch?

    init(_ script: [Voice] = [.owner], holds: [Int: Latch] = [:], prepareHold: Latch? = nil, _ change: (inout State) -> Void = { _ in }) {
        self.script = script
        self.holds = holds
        self.prepareHold = prepareHold
        var state = State()
        change(&state)
        self.state = Locked(state)
    }

    var identified: [Int] { state.current.identified }
    var isModelOnDisk: Bool { state.current.isModelOnDisk }
    var isReady: Bool { state.current.isReady }
    var isVoiceLearned: Bool { state.current.isVoiceLearned }

    func prepare() async throws {
        state.withLock { $0.prepares += 1 }
        if let prepareHold { await prepareHold.wait() }
        if let failure = state.current.prepareFailure { throw failure }
        state.withLock { $0.isReady = true }
    }

    func downloadModel(progress: @escaping @Sendable (Double) -> Void) async throws {
        progress(0.5)
        state.withLock { ($0.isModelOnDisk, $0.isReady, $0.downloads) = (true, true, $0.downloads + 1) }
        progress(1)
    }

    func identify(_ segment: SpeechSegment) async throws -> HeardVoice {
        let index = Int(segment.samples.first ?? 0)
        state.withLock { $0.identified.append(index) }
        if let hold = holds[index] { await hold.wait() }
        switch script[min(index, script.count - 1)] {
        case .owner: return HeardVoice(verdict: .owner, print: Self.print(0), speechSeconds: 3)
        case .other(let who): return HeardVoice(verdict: .other, print: Self.print(who), speechSeconds: 3)
        case .unsure(let leans): return HeardVoice(verdict: .unsure(leansToOwner: leans), print: Self.print(0), speechSeconds: 0.8)
        case .fails(let error): throw error
        case .heard(let voice): return voice
        }
    }

    func enrolmentSentence(of segment: SpeechSegment) async throws -> EnrolmentSentence { throw SpeakerRecognizerError.noVoiceFound }

    func saveVoice(_ voice: OwnerVoice) throws { state.withLock { $0.isVoiceLearned = true } }

    func forgetVoice() throws { state.withLock { ($0.isVoiceLearned, $0.forgets) = (false, $0.forgets + 1) } }

    /// Prints of two different voices have nothing in common.
    static func print(_ who: Int) -> Voiceprint {
        var numbers = [Float](repeating: 0, count: 32)
        numbers[who] = 1
        return Voiceprint(numbers)!
    }
}

/// Speech's model as a table: `voice` is what every recording sounds like from now on.
final class FakeVoiceEngine: SpeakerEmbeddingEngine, @unchecked Sendable {
    let isCached: Locked<Bool>
    let loaded: Locked<Bool>
    let voice = Locked<[Float]>([1, 0, 0, 0])
    let downloads = Locked(0)
    let loads = Locked(0)

    init(isCached: Bool = true, isLoaded: Bool = false) {
        self.isCached = Locked(isCached)
        loaded = Locked(isLoaded)
    }

    var isModelCached: Bool { isCached.current }
    var isPrepared: Bool { loaded.current }

    func load() async throws {
        loads.withLock { $0 += 1 }
        loaded.withLock { $0 = true }
    }

    func download(progress: @escaping @Sendable (Double) -> Void) async throws {
        downloads.withLock { $0 += 1 }
        progress(0.5)
        isCached.withLock { $0 = true }
    }

    func embedding(of samples: [Float]) async throws -> [Float] { voice.current }
}

/// The live identifier on `engine`, its file in a folder of its own, deleted with it.
final class VoiceOnDisk {
    let engine: FakeVoiceEngine
    let folder: URL
    let store: VoiceprintStore
    let identifier: VoiceIdentifier

    init(_ engine: FakeVoiceEngine = FakeVoiceEngine()) {
        self.engine = engine
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("onlysky-voice-\(UUID().uuidString)", isDirectory: true)
        store = VoiceprintStore(url: folder.appendingPathComponent("voice.json"))
        identifier = VoiceIdentifier(store: store, recognizer: SpeakerRecognizer(engine: engine), modelOnDisk: { engine.isModelCached })
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    static var aVoice: OwnerVoice { OwnerVoice(voiceprint: Voiceprint([1, 0, 0, 0])!, agreement: 0.9) }

    /// A steady sound: `seconds` of speech, and the silence the listener leaves around it.
    static func recording(seconds: Double, loudness: Float = 0.2) -> [Float] {
        let quiet = [Float](repeating: 0, count: 6_400)
        return quiet + (0..<Int(seconds * 16_000)).map { loudness * sin(Float($0) * 0.08) } + quiet
    }
}

extension EventLog {
    /// Every `.voiceNotice`, in order.
    var voiceNotices: [String] {
        all.compactMap { event in
            if case .voiceNotice(let text) = event { return text }
            return nil
        }
    }

    /// Every `.voiceState`, in order.
    var voiceStates: [OwnerVoiceState] {
        all.compactMap { event in
            if case .voiceState(let state) = event { return state }
            return nil
        }
    }
}
